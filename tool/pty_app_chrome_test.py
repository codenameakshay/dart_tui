#!/usr/bin/env python3
"""Drives example/app_chrome.dart with real mouse bytes in a PTY (Unix)."""

from __future__ import annotations

import codecs
import errno
import fcntl
import os
from pathlib import Path
import pty
import re
import select
import signal
import struct
import subprocess
import tempfile
import termios
import time
import unicodedata
import unittest


ROOT = Path(__file__).resolve().parents[1]
ROWS, COLUMNS = 14, 72
TIMEOUT = 20.0

_TOKEN = re.compile(
    r"\x1b\[([0-9;:?<>=$ ]*)([@-~])|\x1b[\]P].*?(?:\x07|\x1b\\)|\x1bO.|\x1b.|(.)",
    re.DOTALL,
)


def _split_complete(text: str) -> tuple[str, str]:
    """Splits off a trailing incomplete escape sequence, if any."""
    i = 0
    n = len(text)
    while True:
        esc = text.find("\x1b", i)
        if esc < 0:
            return text, ""
        if esc + 1 == n:
            return text[:esc], text[esc:]
        nxt = text[esc + 1]
        if nxt == "[":
            j = esc + 2
            while j < n and 0x20 <= ord(text[j]) <= 0x3F:
                j += 1
            if j == n:
                return text[:esc], text[esc:]
            i = j + 1
        elif nxt in ("]", "P"):
            j = esc + 2
            while j < n:
                ch = text[j]
                if ch == "\x07":
                    i = j + 1
                    break
                if ch == "\x1b":
                    if j + 1 == n:
                        return text[:esc], text[esc:]
                    if text[j + 1] == "\\":
                        i = j + 2
                        break
                j += 1
            else:
                return text[:esc], text[esc:]
        elif nxt == "O":
            if esc + 2 == n:
                return text[:esc], text[esc:]
            i = esc + 3
        else:
            i = esc + 2


class _Screen:
    """The part of a terminal that the renderer uses."""

    def __init__(self) -> None:
        self.resize(ROWS, COLUMNS)

    def resize(self, rows: int, columns: int) -> None:
        self.rows, self.columns = rows, columns
        self.cells = [[" "] * columns for _ in range(rows)]
        self.x = self.y = 0

    def feed(self, text: str) -> None:
        for match in _TOKEN.finditer(text):
            params, final, char = match.groups()
            if final:
                self._csi(params, final)
            elif char == "\r":
                self.x = 0
            elif char == "\n":
                self.y = min(self.y + 1, self.rows - 1)
            elif char and char >= " ":
                self._put(char)

    def _csi(self, params: str, final: str) -> None:
        numbers = [int(n) if n.isdigit() else 0 for n in params.split(";")]
        if final == "H":
            row, column = (numbers + [1])[:2]
            self.y = min(max(row, 1), self.rows) - 1
            self.x = min(max(column, 1), self.columns) - 1
        elif final == "K":
            for x in range(self.x, self.columns):
                self.cells[self.y][x] = " "
        elif final == "J" and numbers[0] == 2:
            self.cells = [[" "] * self.columns for _ in range(self.rows)]

    def _put(self, char: str) -> None:
        width = 2 if unicodedata.east_asian_width(char) in "WF" else 1
        if self.x < self.columns:
            self.cells[self.y][self.x] = char
            if width == 2 and self.x + 1 < self.columns:
                self.cells[self.y][self.x + 1] = ""
        self.x += width

    @property
    def lines(self) -> list[str]:
        return ["".join(row).rstrip() for row in self.cells]


class AppChromePtyTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls._temp.cleanup)
        cls.kernel = str(Path(cls._temp.name) / "app_chrome.dill")
        subprocess.run(
            ["dart", "compile", "kernel", "-o", cls.kernel,
             "example/app_chrome.dart"],
            cwd=ROOT, check=True, stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
        )

    @staticmethod
    def _close_fd(fd: int) -> None:
        try:
            os.close(fd)
        except OSError as exc:
            if exc.errno != errno.EBADF:
                raise

    @staticmethod
    def _stop_process(process: subprocess.Popen[bytes]) -> None:
        if process.poll() is None:
            process.kill()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)

    def setUp(self) -> None:
        self.master, self.slave = pty.openpty()
        self.addCleanup(self._close_fd, self.master)
        self.addCleanup(self._close_fd, self.slave)
        self._size(ROWS, COLUMNS)
        self.cooked = termios.tcgetattr(self.slave)
        env = {**os.environ, "TERM": "xterm-256color"}
        for name in ("NO_COLOR", "CI", "ACCESSIBLE", "DART_TUI_ACCESSIBLE"):
            env.pop(name, None)
        self.process = subprocess.Popen(
            ["dart", self.kernel], cwd=ROOT, env=env,
            stdin=self.slave, stdout=self.slave, stderr=self.slave,
        )
        self.addCleanup(self._stop_process, self.process)
        self.raw = b""
        self._decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")
        self._pending = ""
        self.screen = _Screen()

    def _size(self, rows: int, columns: int) -> None:
        fcntl.ioctl(self.master, termios.TIOCSWINSZ,
                    struct.pack("HHHH", rows, columns, 0, 0))

    def _resize(self, rows: int, columns: int) -> None:
        self.screen.resize(rows, columns)
        self._size(rows, columns)
        os.kill(self.process.pid, signal.SIGWINCH)

    def _feed_bytes(self, chunk: bytes) -> None:
        decoded = self._decoder.decode(chunk)
        if not decoded:
            return
        complete, self._pending = _split_complete(self._pending + decoded)
        if complete:
            self.screen.feed(complete)

    def _flush_decoder(self) -> None:
        tail = self._pending + self._decoder.decode(b"", final=True)
        self._pending = ""
        if tail:
            self.screen.feed(tail)

    def _pump(self, wait: float) -> bool:
        if not select.select([self.master], [], [], wait)[0]:
            return False
        try:
            chunk = os.read(self.master, 65536)
        except OSError as exc:
            if exc.errno == errno.EIO:
                self._flush_decoder()
                return False
            raise
        if not chunk:
            self._flush_decoder()
            return False
        self.raw += chunk
        self._feed_bytes(chunk)
        return True

    def _drain(self, wait: float = 0.05) -> None:
        while self._pump(wait):
            pass
        self._flush_decoder()

    def _until(self, test, what: str) -> None:
        deadline = time.monotonic() + TIMEOUT
        while not test():
            code = self.process.poll()
            if code is not None:
                self._drain(0.05)
                if test():
                    return
                output = self.raw.decode("utf-8", errors="replace").replace(
                    "\x1b", "\\x1b"
                )
                self.fail(
                    f"child exited ({code}) before {what}:\n"
                    + "\n".join(self.screen.lines)
                    + f"\noutput:\n{output}"
                )
            if time.monotonic() > deadline:
                self.fail(f"no {what}:\n" + "\n".join(self.screen.lines))
            self._pump(0.05)

    def _mouse(self, code: int, x: int, y: int, final: str = "M") -> None:
        os.write(self.master, f"\x1b[<{code};{x + 1};{y + 1}{final}".encode())

    def _click(self, x: int, y: int) -> None:
        self._mouse(0, x, y)
        self._mouse(0, x, y, "m")

    def _drag(self, *path: tuple[int, int]) -> None:
        self._mouse(0, *path[0])
        for x, y in path[1:]:
            self._mouse(32, x, y)

    def _divider(self) -> int:
        return re.sub("┃", "│", self.screen.lines[8]).find("│")

    def test_click_drag_scroll_resize_and_quit(self) -> None:
        lines = lambda: self.screen.lines  # noqa: E731
        self._until(lambda: lines()[-1].endswith("%") and self._divider() == 22,
                    "first frame")
        self._until(lambda: b"\x1b[?1006h" in self.raw, "mouse mode")

        # A row of the list, then a button in the status bar.
        self._click(5, 3)
        self._until(lambda: "› Mouse" in lines()[3], "clicked chapter")
        self._click(8, ROWS - 1)
        self._until(lambda: "› 日本語 text" in lines()[4], "next chapter")

        # The divider follows the pointer off its column and off the panes.
        self._drag((22, 5), (30, 5), (40, 13))
        self._until(lambda: "┃" in lines()[8] and self._divider() == 40,
                    "dragged divider")
        self._mouse(0, 40, 13, "m")
        self._until(lambda: "┃" not in lines()[8], "released divider")
        self._mouse(32, 20, 5)

        # The list is wider now, and its rows still are where they are drawn.
        self._click(39, 2)
        self._until(lambda: "› Layout" in lines()[2], "chapter after a drag")
        self.assertEqual(self._divider(), 40)

        # The thumb goes to the exact end, and the wheel back up.
        self._drag((COLUMNS - 1, 0), (COLUMNS - 1, 6), (50, ROWS - 1))
        self._mouse(0, 50, ROWS - 1, "m")
        self._until(lambda: lines()[-1].endswith("100%"), "scrolled text")
        self.assertTrue(lines()[ROWS - 2].endswith("█"), lines())
        self._mouse(64, 50, 5)
        self._until(lambda: not lines()[-1].endswith("100%"), "wheel")

        # A tiny window and back: the same split.
        self._resize(3, 9)
        self._until(lambda: lines()[0] == " Chapters", "tiny screen")
        self._resize(ROWS, COLUMNS)
        self._until(lambda: self._divider() == 40, "same divider")

        os.write(self.master, b"q")
        deadline = time.monotonic() + TIMEOUT
        while self.process.poll() is None and time.monotonic() < deadline:
            self._pump(0.05)
        self.assertEqual(self.process.poll(), 0)
        self._drain(0.2)

        self.assertNotIn(b"dart-tui-zone", self.raw)
        self.assertNotIn(b"\x1b]8;", self.raw)
        for enable, disable in (
            (b"\x1b[?1002h", b"\x1b[?1002l"),
            (b"\x1b[?1006h", b"\x1b[?1006l"),
            (b"\x1b[?1049h", b"\x1b[?1049l"),
            (b"\x1b[?25l", b"\x1b[?25h"),
        ):
            enabled = self.raw.rfind(enable)
            self.assertGreaterEqual(enabled, 0, enable)
            self.assertGreater(self.raw.rfind(disable), enabled, disable)
        # macOS sets PENDIN itself after raw mode.
        now = termios.tcgetattr(self.slave)
        now[3] &= ~getattr(termios, "PENDIN", 0x20000000)
        self.cooked[3] &= ~getattr(termios, "PENDIN", 0x20000000)
        self.assertEqual(now[:6], self.cooked[:6])


if __name__ == "__main__":
    unittest.main()
