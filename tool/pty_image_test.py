#!/usr/bin/env python3
"""Pictures in a real terminal (PTY): what is sent, and what is left behind."""

from __future__ import annotations

import os
from pathlib import Path
import re
import signal
import subprocess
import tempfile
import unittest

import pty_program_runtime_test as runtime

DETECT = ("TMUX", "STY", "ZELLIJ", "TERM_PROGRAM", "LC_TERMINAL", "NO_COLOR",
          "FORCE_COLOR", "CLICOLOR_FORCE", "COLORTERM", "WT_SESSION",
          "ZELLIJ_SESSION_NAME", "ACCESSIBLE", "DART_TUI_ACCESSIBLE", "DART_TUI_IMAGES")
SEND = b"\x1b_Ga=T,U=1,f=100,i="
DELETE = b"\x1b_Ga=d,d=I,i="
PLACEHOLDER = "\U0010eeee".encode()


def setUpModule() -> None:
    folder = tempfile.TemporaryDirectory()
    unittest.addModuleCleanup(folder.cleanup)
    kernel = Path(folder.name) / "probe.dill"
    subprocess.run(
        ["dart", "compile", "kernel", "-o", str(kernel),
         str(runtime.ROOT / "tool" / "pty_image_probe.dart")],
        check=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
    runtime.PROBES[""] = kernel


class ImagePtyTest(unittest.TestCase):
    assert_cooked_mode = runtime.ProgramRuntimePtyTest.assert_cooked_mode

    def start(self, **env: str) -> runtime._Probe:
        saved = dict(os.environ)
        for name in DETECT:
            os.environ.pop(name, None)
        os.environ.update(env)
        try:
            probe = runtime._Probe("image")
        finally:
            os.environ.clear()
            os.environ.update(saved)
        self.addCleanup(probe.close)
        return probe

    def assert_clean_end(self, probe: runtime._Probe) -> None:
        output = probe.finish()
        sent = set(re.findall(re.escape(SEND) + rb"(\d+)", output))
        deleted = re.findall(re.escape(DELETE) + rb"(\d+)", output)
        self.assertEqual(len(sent), 1)
        self.assertEqual(deleted, list(sent))
        self.assertLess(output.index(DELETE), output.index(b"\x1b[?1049l"))
        self.assertGreater(output.rindex(b"\x1b[?25h"),
                           output.rindex(b"\x1b[?25l"))
        self.assert_cooked_mode(probe)

    def test_every_way_to_quit_removes_the_picture(self) -> None:
        for name, end in {
            "q": lambda probe: probe.send(b"q"),
            "ctrl+c": lambda probe: probe.send(b"\x03"),
            "SIGINT": lambda probe: os.kill(probe.pid, signal.SIGINT),
            "SIGTERM": lambda probe: os.kill(probe.pid, signal.SIGTERM),
        }.items():
            with self.subTest(name):
                probe = self.start(TERM="xterm-ghostty")
                probe.read_until(SEND)
                self.assertIn(PLACEHOLDER, probe.data)
                end(probe)
                self.assert_clean_end(probe)

    def test_a_new_size_does_not_send_the_file_again(self) -> None:
        probe = self.start(TERM="xterm-kitty")
        probe.read_until(SEND)
        probe.send(b"+")
        probe.read_until(b"\x1b_Ga=p,U=1,i=")
        probe.send(b"q")
        self.assert_clean_end(probe)
        self.assertEqual(probe.data.count(SEND), 1)

    def test_suspend_and_resume_re_sends_and_removes_once(self) -> None:
        probe = self.start(TERM="xterm-ghostty")
        probe.read_until(SEND)
        probe.send(b"\x1a")
        probe.wait_for_stop()
        stopped = bytes(probe.data)
        self.assert_cooked_mode(probe)
        self.assertIn(b"\x1b[?1049l", stopped)
        self.assertNotIn(DELETE, stopped)
        probe.continue_process()
        probe.read_until_count(SEND, 2)
        resumed = bytes(probe.data)[len(stopped):]
        self.assertIn(b"\x1b[?1049h", resumed)
        self.assertGreater(resumed.index(SEND), resumed.index(b"\x1b[?1049h"))
        probe.send(b"q")
        output = probe.finish()
        sent = set(re.findall(re.escape(SEND) + rb"(\d+)", output))
        deleted = re.findall(re.escape(DELETE) + rb"(\d+)", output)
        self.assertEqual(len(sent), 1)
        self.assertEqual(deleted, list(sent))
        self.assertGreater(output.index(DELETE), output.rindex(b"\x1b[?1049h"))
        self.assertLess(output.index(DELETE), output.rindex(b"\x1b[?1049l"))
        self.assertGreater(output.rindex(b"\x1b[?25h"),
                           output.rindex(b"\x1b[?25l"))
        self.assert_cooked_mode(probe)

    def test_other_terminals_get_no_picture_data(self) -> None:
        for name, env, shown in [
            ("tmux", {"TERM": "tmux-256color", "TMUX": "x"}, "▀"),
            ("tmux in Ghostty",
             {"TERM": "xterm-ghostty", "TERM_PROGRAM": "tmux", "TMUX": "x",
              "COLORTERM": "truecolor"}, "▀"),
            ("tmux over SSH in kitty",
             {"TERM": "tmux-256color", "TERM_PROGRAM": "ghostty",
              "KITTY_WINDOW_ID": "1"}, "▀"),
            ("VS Code", {"TERM": "xterm-256color", "TERM_PROGRAM": "vscode"},
             "▀"),
            ("turned off",
             {"TERM": "xterm-ghostty", "DART_TUI_IMAGES": "none"}, "Sunset"),
        ]:
            with self.subTest(name):
                probe = self.start(**env)
                probe.read_until(shown.encode())
                probe.send(b"q")
                output = probe.finish()
                self.assertNotIn(b"\x1b_G", output)
                self.assertNotIn(b"\x1b]1337", output)
                self.assertNotIn(PLACEHOLDER, output)
                self.assert_cooked_mode(probe)


if __name__ == "__main__":
    unittest.main()
