#!/usr/bin/env python3
"""PTY tests for pubgrade. POSIX only; needs `dart` on PATH, no network.

Compiles the app, serves a few packages from this machine, and drives the app
in a pseudo-terminal against the real `dart pub`. After every run it checks
the files byte for byte and that the terminal is usable again.

    python3 tool/pty_test.py
"""

from __future__ import annotations

import fcntl
import hashlib
import os
from pathlib import Path
import pty
import re
import select
import shutil
import signal
import struct
import subprocess
import tempfile
import termios
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
TIMEOUT = 60.0

PUBSPEC = b"""\
name: demo
environment:
  sdk: ^3.5.0

dependencies:
  alpha: ^1.0.0 # keep me\r
  slow: ^1.0.0
  zero: "^0.1.0"
dev_dependencies:
  test: ^1.0.0"""


class App:
    """The app in a pseudo-terminal."""

    def __init__(self, project: Path, env: dict[str, str], *args: str):
        self.output = b""
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(project)
            os.execve(PubgradeTest.app, ["pubgrade", *args], env)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ,
                    struct.pack("HHHH", 30, 110, 0, 0))
        self.before = termios.tcgetattr(self.fd)

    def _read(self, seconds: float) -> bool:
        if not select.select([self.fd], [], [], seconds)[0]:
            return True
        try:
            data = os.read(self.fd, 65536)
        except OSError:
            return False
        self.output += data
        return bool(data)

    def wait(self, text: str) -> None:
        """Waits until [text] was drawn after the last key."""
        end = time.monotonic() + TIMEOUT
        wanted = re.compile(text)
        while not wanted.search(self.text()):
            if time.monotonic() > end or not self._read(0.2):
                raise AssertionError(f"no {text!r} in:\n{self.text()[-3000:]}")

    def text(self) -> str:
        plain = re.sub(rb"\x1b\[[0-9;?<=>]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(\x07|\x1b\\)"
                       rb"|\x1bP[^\x1b]*\x1b\\|\x1b[^\[\]P]", b"", self.output)
        return plain.decode("utf-8", "replace")

    def key(self, keys: str) -> None:
        self.output = b""
        os.write(self.fd, keys.encode())

    def finish(self) -> int:
        """Reads to the end and returns the exit code."""
        end = time.monotonic() + TIMEOUT
        while time.monotonic() < end:
            done, status = os.waitpid(self.pid, os.WNOHANG)
            if done:
                while select.select([self.fd], [], [], 0)[0] and self._read(0):
                    pass
                return os.waitstatus_to_exitcode(status)
            self._read(0.05)
        os.kill(self.pid, signal.SIGKILL)
        raise AssertionError(f"still running:\n{self.text()[-3000:]}")


class PubgradeTest(unittest.TestCase):
    app = ""

    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="pubgrade_pty_")).resolve()
        cls.app = str(cls.tmp / "pubgrade")
        subprocess.run(["dart", "compile", "exe", "bin/pubgrade.dart", "-o", cls.app],
                       cwd=ROOT, check=True, stdin=subprocess.DEVNULL,
                       stdout=subprocess.DEVNULL)
        cls.server = subprocess.Popen(
            ["dart", "test/support/fake_pub.dart"], cwd=ROOT,
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
        url = cls.server.stdout.readline().strip()
        cls.env = {
            **{k: v for k, v in os.environ.items()
               if k not in ("NO_COLOR", "CI", "ACCESSIBLE", "DART_TUI_ACCESSIBLE")},
            "TERM": "xterm-256color",
            "PUB_HOSTED_URL": url,
            "PUB_CACHE": str(cls.tmp / "cache"),
        }

    @classmethod
    def tearDownClass(cls):
        cls.server.kill()
        cls.server.wait()
        cls.server.stdout.close()
        shutil.rmtree(cls.tmp)

    def project(self, **files: bytes) -> Path:
        root = Path(tempfile.mkdtemp(dir=self.tmp))
        (root / "pubspec.yaml").write_bytes(PUBSPEC)
        (root / "test").mkdir()
        (root / "test" / "fails_with.txt").write_bytes(
            files.get("fails_with", b"never"))
        for command in ("get", "downgrade"):
            subprocess.run(["dart", "pub", command], cwd=root, env=self.env,
                           check=True, stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL)
        return root

    def start(self, root: Path, *args: str) -> App:
        app = App(root, self.env, *args)
        self.addCleanup(os.close, app.fd)
        return app

    @staticmethod
    def sums(root: Path) -> dict[str, str]:
        return {
            name: hashlib.sha256((root / name).read_bytes()).hexdigest()
            for name in ("pubspec.yaml", "pubspec.lock",
                         ".dart_tool/package_config.json")
        }

    def assert_usable(self, app: App) -> None:
        """Cooked mode, a visible cursor, and back on the normal screen."""
        flags = termios.ICANON | termios.ECHO | termios.ISIG
        self.assertEqual(termios.tcgetattr(app.fd)[3] & flags, flags)
        # Nothing at all was hidden, or it was shown again last.
        self.assertGreaterEqual(app.output.rfind(b"\x1b[?25h"),
                                app.output.rfind(b"\x1b[?25l"))
        self.assertGreaterEqual(app.output.rfind(b"\x1b[?1049l"),
                                app.output.rfind(b"\x1b[?1049h"))

    def test_upgrade(self):
        root = self.project()
        app = self.start(root)
        app.wait("0 selected")
        app.key("b")
        app.wait("2 selected")
        app.key("\r")
        app.wait(r"\+  alpha: \^1\.2\.0 # keep me")
        app.key("t")
        app.wait("on")
        app.key("\r")
        self.assertEqual(app.finish(), 0)
        self.assertIn("Upgraded 2 packages.", app.text())
        self.assertEqual(
            (root / "pubspec.yaml").read_bytes(),
            PUBSPEC.replace(b"alpha: ^1.0.0", b"alpha: ^1.2.0")
            .replace(b"^0.1.0", b"^0.1.1"))
        self.assertIn('version: "1.2.0"', (root / "pubspec.lock").read_text())
        self.assert_usable(app)

    def test_failing_tests_roll_back(self):
        root = self.project(fails_with=b'version: "1.2.0"')
        before = self.sums(root)
        app = self.start(root, "--test")
        app.wait("0 selected")
        app.key("b")
        app.wait("2 selected")
        app.key("\r")
        app.wait("apply")
        app.key("\r")
        app.wait("r roll back")
        self.assertIn("Actual: 41", app.text())
        self.assertNotEqual(self.sums(root), before)
        app.key("r")
        self.assertEqual(app.finish(), 1)
        self.assertEqual(self.sums(root), before)
        self.assert_usable(app)

    def in_the_middle(self) -> tuple[Path, dict[str, str], App]:
        """Stops while pub downloads slow 2.0.0, which takes a minute."""
        root = self.project()
        before = self.sums(root)
        app = self.start(root)
        app.wait("0 selected")
        app.key("a")
        app.wait("3 selected")
        app.key("\r")
        app.wait("apply")
        app.key("\r")
        app.wait("stop and roll back")
        tool = root / ".dart_tool/pubgrade/backup/tool.json"
        end = time.monotonic() + TIMEOUT
        while not tool.exists():
            self.assertLess(time.monotonic(), end)
            time.sleep(0.05)
        time.sleep(0.5)
        self.assertNotEqual(self.sums(root), before)
        return root, before, app

    def test_ctrl_c_in_the_middle(self):
        root, before, app = self.in_the_middle()
        app.key("\x03")
        self.assertEqual(app.finish(), 130)
        self.assertIn("Your files are as they were.", app.text())
        self.assertEqual(self.sums(root), before)
        self.assert_usable(app)

    def test_changelog(self):
        root = self.project()
        before = self.sums(root)
        app = self.start(root)
        app.wait("0 selected")
        app.key("c")
        app.wait("BREAKING: remove")
        self.assertIn("breaking by its version number", app.text())
        # The changelog tries to clear the screen; only the app may do that.
        self.assertNotIn(b"Add \x1b[2J", app.output)
        app.key("\x1b")
        app.wait("0 selected")
        self.assertEqual(self.sums(root), before)
        app.key("q")
        self.assertEqual(app.finish(), 130)
        self.assert_usable(app)

    def downloads(self) -> str:
        """The running `pub cache add` commands of these tests."""
        return subprocess.run(["pgrep", "-fl", "cache add slow --version 2.0.0"],
                              stdout=subprocess.PIPE, text=True).stdout

    def test_ctrl_c_during_a_changelog_download(self):
        root = self.project()
        before = self.sums(root)
        for keys in ("\x03", "\x1b"):
            app = self.start(root)
            app.wait("0 selected")
            app.key("j")
            app.key("c")
            app.wait("Downloading slow 2.0.0")
            end = time.monotonic() + TIMEOUT
            while not self.downloads():
                self.assertLess(time.monotonic(), end)
                time.sleep(0.05)
            app.key(keys)
            if keys == "\x1b":
                app.wait("0 selected")
                while self.downloads():
                    self.assertLess(time.monotonic(), end)
                    time.sleep(0.05)
                app.key("q")
            self.assertEqual(app.finish(), 130)
            self.assertEqual(self.downloads(), "")
            self.assertEqual(self.sums(root), before)
            self.assert_usable(app)

    def test_ctrl_c_during_the_changelog_command(self):
        root = self.project()
        app = self.start(root, "changelog", "slow")
        end = time.monotonic() + TIMEOUT
        while not self.downloads():
            self.assertLess(time.monotonic(), end)
            app._read(0.05)
        app.key("\x03")
        self.assertIn(app.finish(), (130, -signal.SIGINT))
        end = time.monotonic() + 10
        while self.downloads():
            self.assertLess(time.monotonic(), end)
            time.sleep(0.05)
        self.assert_usable(app)

    def test_sigterm_in_the_middle(self):
        root, before, app = self.in_the_middle()
        app.output = b""
        os.kill(app.pid, signal.SIGTERM)
        self.assertEqual(app.finish(), 143)
        self.assertEqual(self.sums(root), before)
        self.assert_usable(app)

    def test_sigkill_then_the_next_run_offers_to_restore(self):
        root, before, app = self.in_the_middle()
        os.kill(app.pid, signal.SIGKILL)
        self.assertEqual(app.finish(), -signal.SIGKILL)
        self.assertNotEqual(self.sums(root), before)
        # The worst crash: the pubspec itself is cut off.
        (root / "pubspec.yaml").write_bytes(PUBSPEC[:40])

        app = self.start(root)
        app.wait("did not finish")
        app.wait("Restore the files")
        app.key("\r")
        app.wait("0 selected")
        self.assertEqual(self.sums(root), before)
        app.key("q")
        self.assertEqual(app.finish(), 130)
        self.assertFalse((root / ".dart_tool/pubgrade/backup").exists())
        self.assert_usable(app)

    def test_flags_on_a_terminal_ask_nothing(self):
        root = self.project()
        app = self.start(root, "--safe", "--test")
        self.assertEqual(app.finish(), 0)
        self.assertIn("Upgraded 2 packages.", app.text())
        self.assertNotIn(b"\x1b[?1049h", app.output)
        self.assert_usable(app)

    def test_ctrl_c_with_flags(self):
        root = self.project()
        before = self.sums(root)
        app = self.start(root, "-p", "slow")
        app.wait("Get packages")
        time.sleep(0.5)
        # The terminal sends SIGINT to the app and to pub.
        app.key("\x03")
        self.assertEqual(app.finish(), 130)
        self.assertEqual(self.sums(root), before)
        self.assert_usable(app)

    def test_plain_mode_asks_line_by_line(self):
        root = self.project()
        app = self.start(root, "--plain")
        app.wait("Which packages")
        app.wait("zero")
        time.sleep(0.3)
        app.key("1\n")
        app.wait("Apply these changes")
        time.sleep(0.3)
        app.key("y\n")
        self.assertEqual(app.finish(), 0)
        self.assertIn(b"alpha: ^2.0.0 # keep me\r\n",
                      (root / "pubspec.yaml").read_bytes())
        self.assertNotIn(b"\x1b[?1049h", app.output)

    def test_plain_mode_ctrl_c_exits(self):
        root = self.project()
        before = self.sums(root)
        app = self.start(root, "--plain")
        app.wait("Enter numbers")
        time.sleep(0.2)
        app.key("\x03")
        self.assertEqual(app.finish(), 130)
        self.assertEqual(self.sums(root), before)
        self.assert_usable(app)

    def test_no_color_disables_tui_colors(self):
        root = self.project()
        app = self.start(root, "--no-color")
        app.wait("0 selected")
        raw = app.output
        app.key("q")
        self.assertEqual(app.finish(), 130)
        self.assertNotRegex(
            raw, rb"\x1b\[(?:[0-9;]*;)?(?:38|48|3[0-7]|4[0-7]|9[0-7]|10[0-7])(?:;[0-9;]*)*m")
        self.assert_usable(app)

    def test_concurrent_interactive_run_reports_busy(self):
        root, before, first = self.in_the_middle()
        try:
            second = self.start(root)
            self.assertEqual(second.finish(), 75)
            self.assertIn("Another pubgrade is changing", second.text())
            self.assertNotIn("did not finish", second.text())
        finally:
            first.key("\x03")
            self.assertEqual(first.finish(), 130)
        self.assertEqual(self.sums(root), before)
        self.assert_usable(first)


if __name__ == "__main__":
    unittest.main(verbosity=2)
