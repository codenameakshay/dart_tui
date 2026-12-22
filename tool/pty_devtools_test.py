#!/usr/bin/env python3
"""PTY tests for `dart_tui devtools` (the inspector). POSIX only.

Runs an app under `dart_tui dev` in one pseudo-terminal and the inspector in
a second one, and checks both screens, exit codes and terminal modes.

    python3 tool/pty_devtools_test.py
"""

from __future__ import annotations

import os
import signal
import stat
import subprocess
import time
import unittest

from pty_dev_test import DevPtyTest as _Dev
from pty_dev_test import DevSession


class DevtoolsPtyTest(unittest.TestCase):
    # The fixture app, its setup and the terminal checks of the dev tests,
    # without running those tests again.
    setUpClass = classmethod(_Dev.setUpClass.__func__)
    tearDownClass = classmethod(_Dev.tearDownClass.__func__)
    setUp = _Dev.setUp
    write = _Dev.write
    edit = _Dev.edit
    start = _Dev.start
    assert_restored = _Dev.assert_restored

    @property
    def service_file(self):
        return self.app / ".dart_tool" / "dart_tui" / "service.json"

    def devtools(self, *args: str) -> DevSession:
        session = DevSession(self.app, self.snapshot, ("devtools", *args))
        self.addCleanup(session.close)
        return session

    def quit_app(self, app: DevSession) -> None:
        app.send(b"\x03")
        self.assertEqual(app.exit_code(), 0)
        self.assert_restored(app)

    def test_follows_a_restart_and_the_end_of_the_app(self) -> None:
        app = self.start()
        inspector = self.devtools()
        inspector.wait_screen(r"connected  Counter")
        self.assertEqual(
            stat.S_IMODE(self.service_file.stat().st_mode), 0o600)

        # What the user types stays hidden. A busy machine can need
        # milliseconds or more for an update, so any unit is fine.
        app.send(b"+")
        app.wait_screen(r"count=1")
        inspector.wait_screen(r"\d [µm]?s  KeyPressMsg \[hidden\]")
        inspector.send(b"3")
        inspector.wait_screen(r"\d [µm]?s +view [\d.]+ [µm]?s · \d+ B")
        inspector.send(b"1")

        # A restart: a new process and address, the same history.
        self.edit(
            "enum Mode { a, b }",
            "class Mode {\n  static const a = Mode();\n  const Mode();\n"
            "  String get name => 'a';\n}",
        )
        app.wait_screen(r"restarted: .*Mode")
        inspector.wait_screen(
            r"(?s)KeyPressMsg \[hidden\].*program stopped.*── connected")
        app.send(b"\x1b[A")
        inspector.wait_screen(r"KeyPressMsg up")

        self.quit_app(app)
        inspector.wait_screen(r"the app ended")
        inspector.wait_screen(r"KeyPressMsg ctrl\+c")
        self.assertFalse(self.service_file.exists())
        inspector.send(b"q")
        self.assertEqual(inspector.exit_code(), 0)
        self.assert_restored(inspector)

    def test_a_killed_inspector_leaves_the_app_alone(self) -> None:
        app = self.start()
        inspector = self.devtools()
        inspector.wait_screen(r"connected  Counter")
        os.kill(inspector.pid, signal.SIGKILL)
        self.assertEqual(inspector.exit_code(), -signal.SIGKILL)
        app.send(b"++")
        app.wait_screen(r"count=2")

        # Another one can attach; SIGTERM restores its terminal.
        second = self.devtools()
        second.wait_screen(r"connected  Counter")
        app.send(b"+")
        second.wait_screen(r"KeyPressMsg \[hidden\]")
        os.kill(second.pid, signal.SIGTERM)
        self.assertEqual(second.exit_code(), 0)
        self.assert_restored(second)
        self.quit_app(app)

    def test_a_killed_dev_leaves_a_stale_file_that_devtools_reports(self) -> None:
        self.assertEqual(self.devtools().exit_code(), 64)

        app = self.start()
        deadline = time.monotonic() + 20
        while b"http" not in self.service_file.read_bytes():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(0.05)
        os.killpg(app.pid, signal.SIGKILL)
        app.exit_code()
        self.assertTrue(self.service_file.exists())

        started = time.monotonic()
        inspector = self.devtools()
        self.assertEqual(inspector.exit_code(), 69)
        self.assertLess(time.monotonic() - started, 20)
        self.assertIn("was killed", inspector.screen.text())
        self.assertNotIn(b"\x1b[?1049h", inspector.data)

    def test_plain_lines_in_a_pipe(self) -> None:
        app = self.start()
        command = ["dart", str(self.snapshot), "devtools"]
        lines = subprocess.Popen(
            command, cwd=self.app, stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        self.addCleanup(lines.kill)
        raw = subprocess.Popen(
            [*command, "--raw"], cwd=self.app, stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        self.addCleanup(raw.kill)
        self.assertEqual(lines.stdout.readline(), "# connected: Counter\n")
        self.assertEqual(raw.stdout.readline(), "# connected: Counter\n")
        # `| head -1`: the reader goes away, and it stops without an error.
        head = subprocess.Popen(
            command, cwd=self.app, stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        self.addCleanup(head.kill)
        self.assertEqual(head.stdout.readline(), "# connected: Counter\n")
        head.stdout.close()
        for _ in range(20):
            app.send(b"+")
            app._read(0.1)
            if head.poll() is not None:
                break
        self.assertEqual(head.wait(10), 0)
        self.assertEqual(head.stderr.read(), "")
        head.stderr.close()

        # SIGTERM stops a piped inspector cleanly.
        termed = subprocess.Popen(
            command, cwd=self.app, stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        self.addCleanup(termed.kill)
        self.assertEqual(termed.stdout.readline(), "# connected: Counter\n")
        termed.send_signal(signal.SIGTERM)
        _, termed_err = termed.communicate(timeout=20)
        self.assertEqual((termed.returncode, termed_err), (0, ""))

        app.wait_screen(r"count=[1-9]")
        self.quit_app(app)
        out, err = lines.communicate(timeout=20)
        self.assertEqual((lines.returncode, err), (0, ""))
        self.assertRegex(out, r"msg   KeyPressMsg \[hidden\] \(")
        self.assertNotRegex(out, r"KeyPressMsg \+")
        self.assertRegex(out, r"frame view ")
        self.assertRegex(out, r"cmd   KeyPressMsg ctrl\+c → QuitMsg")
        self.assertTrue(out.endswith("# the app ended\n"), out[-200:])
        self.assertNotIn("\x1b", out)

        raw_out, raw_err = raw.communicate(timeout=20)
        self.assertEqual((raw.returncode, raw_err), (0, ""))
        self.assertRegex(raw_out, r"msg   KeyPressMsg \+ \(")
        self.assertTrue(raw_out.endswith("# the app ended\n"), raw_out[-200:])
        self.assertNotIn("\x1b", raw_out)


del _Dev


if __name__ == "__main__":
    unittest.main(verbosity=2)
