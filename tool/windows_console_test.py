#!/usr/bin/env python3
"""Runs dart_tui in a real Windows console. Windows only.

    python tool/windows_console_test.py                    # ConPTY, as in CI
    python tool/windows_console_test.py --host conhost     # a classic window
    python tool/windows_console_test.py --host wt          # Windows Terminal
    python tool/windows_console_test.py Aot.test_resize    # one test

`Jit` runs the probe in the Dart VM and `Aot` as a compiled exe. Each test
opens its own console, compares the console modes before and after, and checks
that the cursor is visible again. See windows_console.py for what is real in
each host. `dart` comes from PATH.
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

if os.name != "nt":
    raise SystemExit("the Windows console tests need Windows")

import windows_console as wc

ROOT = Path(__file__).resolve().parents[1]
DART = shutil.which("dart") or "dart"
TIMEOUT = 30.0
HOST = "conpty"
if __name__ == "__main__":  # before the classes: skips depend on it
    _parser = argparse.ArgumentParser(add_help=False)
    _parser.add_argument("--host", choices=wc.HOSTS, default=HOST)
    _options, sys.argv[1:] = _parser.parse_known_args()
    HOST = _options.host
CONTROL_C_EXIT = 0xC000013A
# The shell's settings must not change what the app does.
ENVIRONMENT = dict.fromkeys(
    ("CI", "NO_COLOR", "FORCE_COLOR", "CLICOLOR_FORCE", "TERM", "COLORTERM",
     "TERM_PROGRAM", "ACCESSIBLE", "DART_TUI_ACCESSIBLE",
     *(("WT_SESSION",) if HOST != "wt" else ())))
CHILD = [sys.executable, "-I", str(ROOT / "tool" / "windows_console.py"),
         "--child"]


def setUpModule() -> None:
    global TMP
    TMP = Path(tempfile.mkdtemp(prefix="dart_tui_console"))
    unittest.addModuleCleanup(shutil.rmtree, TMP, ignore_errors=True)


_built: dict[tuple[str, str], list[str]] = {}


def build(source: str, runtime: str) -> list[str]:
    """The command that runs [source], compiled once per runtime."""
    if (source, runtime) not in _built:
        name = Path(source).stem
        output = TMP / (f"{name}.dill" if runtime == "jit" else f"{name}.exe")
        subprocess.run(
            [DART, "compile", "kernel" if runtime == "jit" else "exe",
             source, "-o", str(output)],
            cwd=ROOT, check=True, capture_output=True,
            stdin=subprocess.DEVNULL)
        _built[source, runtime] = (
            [DART, str(output)] if runtime == "jit" else [str(output)])
    return _built[source, runtime]


class App:
    """The probe, or another command, in a console of its own."""

    def __init__(self, test: unittest.TestCase):
        self.test = test
        self.console = wc.Console(HOST)
        test.addCleanup(self.console.close)
        self.log = Path(tempfile.mkdtemp(dir=TMP)) / "log.txt"
        self.before = self.console.modes()

    def run(self, command: list[str], cwd: Path = ROOT, **env: str) -> None:
        path = f"{Path(DART).parent}{os.pathsep}{os.environ['PATH']}"
        self.console.run(
            command, str(cwd), {**ENVIRONMENT, "PATH": path, **env})

    def lines(self) -> list[str]:
        try:
            return self.log.read_text("utf-8").splitlines()
        except FileNotFoundError:
            return []

    def wait(self, what: str, found) -> None:
        deadline = time.monotonic() + TIMEOUT
        while time.monotonic() < deadline:
            if found():
                return
            time.sleep(0.03)
        self.test.fail(f"no {what}; log={self.lines()}\n"
                       f"screen:\n{self.console.text().rstrip()}")

    def wait_screen(self, pattern: str) -> None:
        self.wait(f"{pattern!r} on the screen",
                  lambda: re.search(pattern, self.console.text()))

    def wait_line(self, line: str) -> None:
        self.wait(f"{line!r} in the log", lambda: line in self.lines())

    def finish(self, code: int = 0, *, modes: dict | None = None) -> None:
        """Waits for the exit and checks what the app left behind."""
        self.test.assertEqual(
            self.console.wait_exit(), code, self.console.text().rstrip())
        self.test.assertEqual(self.console.modes(), modes or self.before)
        self.test.assertTrue(
            self.console.screen()["visible"], "the cursor is hidden")


class _ProgramTests:
    runtime: str

    def start(self, *args: str, output_mode: int | None = None) -> App:
        command = build("tool/windows_console_probe.dart", self.runtime)
        app = App(self)
        if output_mode is not None:
            app.console.set_modes(app.before["input"], output_mode)
            app.before = app.console.modes()
        app.run([*command, str(app.log), *args])
        return app

    def ready(self, *args: str, **kwargs) -> App:
        app = self.start(*args, **kwargs)
        app.wait_screen("READY")
        app.wait("a first size", app.lines)
        return app

    def test_keys(self) -> None:
        app = self.ready("program")
        during = app.console.modes()
        self.assertFalse(during["input"] & (
            wc.LINE_INPUT | wc.ECHO_INPUT | wc.PROCESSED_INPUT | wc.QUICK_EDIT))
        self.assertTrue(during["input"] & wc.VT_INPUT)
        self.assertTrue(during["output"] & wc.VT_PROCESSING)
        for key, line in [
            ("a", "key:a:61"), ("up", "key:up:"), ("down", "key:down:"),
            ("left", "key:left:"), ("right", "key:right:"),
            ("esc", "key:esc:"), ("home", "key:home:"), ("end", "key:end:"),
            ("delete", "key:delete:"), ("f1", "key:f1:"), ("f5", "key:f5:"),
            ("tab", "key:tab:"), ("backspace", "key:backspace:"),
            ("enter", "key:enter:"), ("\u00e9", "key:\u00e9:e9"),
            ("\u4e16", "key:\u4e16:4e16"),
        ]:
            with self.subTest(key=key):
                app.console.type(key)
                app.wait_line(line)
        app.console.type("ctrl+c")
        app.wait_line("key:ctrl+c:63")
        app.finish()

    def test_emoji(self) -> None:
        app = self.ready("program")
        app.console.type("a\U0001f44db", "\U0001f44d\U0001f600")
        app.wait_line("key:\U0001f600:1f600")
        app.console.type("q")
        app.finish()
        self.assertEqual(
            [line.split(":")[2] for line in app.lines() if "key:" in line],
            ["61", "1f44d", "62", "1f44d", "1f600", "71"])

    def test_a_burst_of_keys_arrives_whole_and_in_order(self) -> None:
        app = self.ready("program")
        text = "0123456789" * 40
        app.console.type(text)
        app.console.type("q")
        app.finish()
        keys = [line.split(":")[1] for line in app.lines() if "key:" in line]
        self.assertEqual("".join(keys), text + "q")

    @unittest.skipUnless(HOST == "conpty", "needs the terminal's own input")
    def test_long_paste_keeps_every_emoji(self) -> None:
        # The odd lead makes surrogate pairs straddle the reader's batches.
        app = self.ready("program")
        text = "a" + "\U0001f44d\u00e9\U0001f600" * 700
        app.console.pty.send(f"\x1b[200~{text}\x1b[201~".encode())
        want = "paste:" + ",".join(f"{ord(char):x}" for char in text)
        app.wait("the whole paste", lambda: want in app.lines())
        app.console.type("q")
        app.finish()

    @unittest.skipUnless(HOST == "conpty", "needs the terminal's own input")
    def test_paste_mouse_and_ctrl_space(self) -> None:
        # A console translates these on the way in from its terminal, so
        # records written to the input buffer cannot stand in for them.
        app = self.ready("program", "mouse")
        app.console.pty.send(
            "\x1b[200~h\u00e9\U0001f44d\x1b[201~".encode())
        app.wait_line("paste:68,e9,1f44d")
        app.console.pty.send(b"\x1b[<0;5;3M\x1b[<0;5;3m")
        app.wait_line("MouseClickMsg:MouseButton.left@4,2")
        app.wait_line("MouseReleaseMsg:MouseButton.left@4,2")
        app.console.pty.send(b"\0")
        app.wait_line("key:ctrl+space:20")
        app.console.type("q")
        app.finish()

    def test_resize(self) -> None:
        for args in (["program"], ["program", "alt", "cell"]):
            with self.subTest(args=args):
                app = self.ready(*args)
                app.console.resize(70, 20)
                app.wait("a resize", lambda: len(set(app.lines())) > 1)
                time.sleep(0.5)
                columns, rows = app.console.screen()["size"]
                app.wait_line(f"size:{columns}x{rows}")
                app.wait_screen(f"size={columns}x{rows}")
                app.console.type("q")
                app.finish()

    def test_window_size_option_wins_and_an_equal_size_is_not_sent(self) -> None:
        app = self.ready("program", "fixed-size")
        app.console.resize(70, 20)
        time.sleep(0.5)
        app.console.type("q")
        app.finish()
        self.assertEqual(
            {line for line in app.lines() if "size:" in line}, {"size:33x11"})
        app = self.ready("program")
        time.sleep(0.5)
        app.console.type("q")
        app.finish()
        self.assertEqual(sum("size:" in line for line in app.lines()), 1)

    def test_process_ends_after_kill_and_a_caught_exception(self) -> None:
        # A reader or a resize timer that lived on would keep it running.
        for how in ("kill", "throw"):
            with self.subTest(how=how):
                app = self.start("end", how)
                app.finish()
                self.assertEqual(app.lines()[-1], f"ended:{how}")

    def test_keys_typed_between_readers_reach_the_next_one(self) -> None:
        app = self.start("type-ahead")
        app.wait_screen("STEP1")
        app.console.type("y")
        for gap, keys in [("gap1", "n"), ("gap2", "abc"), ("gap3", "y")]:
            app.wait_line(gap)
            app.console.type(keys)
            if gap == "gap2":
                app.wait_line("key:c:63")
                app.console.type("q")
        app.finish()
        self.assertEqual(
            [line for line in app.lines()
             if not line.startswith(("size:", "gap"))],
            ["async:true", "sync:false", "key:a:61", "key:b:62", "key:c:63",
             "key:q:71", "async:true"])

    def test_a_key_right_after_an_async_prompt_goes_to_the_sync_one(self) -> None:
        app = self.start("handover")
        app.wait_screen("ASYNC0")
        for i in range(20):
            app.console.type("y")
            app.wait_line(f"async{i}:true")
            app.console.type("n")
            app.wait_line(f"sync{i}:false")
        app.finish()

    def test_sync_prompt_after_a_program_that_ends_at_once(self) -> None:
        app = self.start("instant")
        app.wait_screen("STEP")
        app.console.type("y")
        app.finish()
        self.assertEqual(app.lines()[-1], "sync:true")

    def test_alt_screen_gives_the_shell_its_screen_back(self) -> None:
        app = App(self)
        app.console.write("SHELL_HISTORY\r\n")
        app.run([*build("tool/windows_console_probe.dart", self.runtime),
                 str(app.log), "program", "alt"])
        app.wait_screen("READY")
        self.assertNotIn("SHELL_HISTORY", app.console.text())
        app.console.type("q")
        app.finish()
        self.assertIn("SHELL_HISTORY", app.console.text())
        self.assertNotIn("READY", app.console.text())

    def test_exception_in_update_restores_the_console(self) -> None:
        app = self.ready("program")
        app.console.type("x")
        app.finish(255)
        self.assertIn("boom", app.console.text())

    def test_console_without_vt_output(self) -> None:
        # What a classic console starts with.
        app = self.ready("program", output_mode=wc.PROCESSED_OUTPUT | 2)
        self.assertTrue(app.console.modes()["output"] & wc.VT_PROCESSING)
        app.console.type("q")
        app.finish()
        self.assertNotIn("\x1b", app.console.text())

    def test_colours_of_a_console(self) -> None:
        # A console sets no TERM, so the build of Windows decides.
        command = build("tool/windows_console_probe.dart", self.runtime)
        caller = {"COLORTERM": "truecolor", "TERM_PROGRAM": "vscode"}
        if HOST != "wt":
            caller["WT_SESSION"] = "from-caller"
        for env, profile in [
            ({}, "trueColor"), ({"TERM": "xterm"},
                                "trueColor" if HOST == "wt" else "ansi"),
            ({"NO_COLOR": "1"}, "noColor"),
        ]:
            with self.subTest(env=env):
                with mock.patch.dict(os.environ, caller):
                    app = App(self)
                app.run([*command, str(app.log), "colour"], **env)
                app.finish()
                self.assertEqual(app.lines(), [f"profile:{profile}"])
                self.assertIn("COLOURED", app.console.text())
                self.assertNotIn("[", app.console.text())

    def test_output_to_a_file_has_no_colours(self) -> None:
        caller = {"CLICOLOR_FORCE": "1", "COLORTERM": "truecolor",
                  "TERM_PROGRAM": "vscode"}
        if HOST != "wt":
            caller["WT_SESSION"] = "from-caller"
        with mock.patch.dict(os.environ, caller):
            app = App(self)
        command = build("tool/windows_console_probe.dart", self.runtime)
        probe = [Path(command[0]).name, os.path.relpath(
            command[-1], app.log.parent)] if len(command) == 2 else [
                os.path.relpath(command[0], app.log.parent)]
        app.run(["cmd", "/d", "/c", *probe, app.log.name, "colour",
                 ">", "out.txt"], app.log.parent)
        # Not finish(): cmd.exe leaves its own console mode.
        self.assertEqual(app.console.wait_exit(), 0, app.console.text())
        self.assertEqual(app.lines(), ["profile:noColor"])
        output = (app.log.parent / "out.txt").read_bytes()
        self.assertIn(b"COLOURED", output)
        self.assertNotIn(b"\x1b", output)

    def test_exec_child_gets_all_its_input(self) -> None:
        app = self.ready("program", "--child", *CHILD, "read-line")
        for count in (1, 2):
            app.console.type("r")
            app.wait("a child", lambda: app.console.text().count(
                "CHILD_READY") == count)
            app.console.type(f"hello{count}", "enter")
            app.wait("the child's exit",
                     lambda: app.lines().count("exec:0") == count)
            self.assertIn(f"CHILD_GOT:hello{count}", app.console.text())
        app.console.type("z")
        app.wait_line("key:z:7a")
        app.console.type("q")
        app.finish()

    def test_exec_child_that_turns_vt_output_off(self) -> None:
        app = self.ready("program", "--child", *CHILD, "vt-off")
        app.console.type("r")
        app.wait_line("exec:0")
        app.wait_screen("READY count=1")
        self.assertTrue(app.console.modes()["output"] & wc.VT_PROCESSING)
        app.console.type("q")
        app.finish()
        self.assertNotIn("\x1b", app.console.text())

    def _prompts(self, kind: str) -> None:
        for prompt, keys, value in [
            ("select", ["down", "enter"], "B"),
            ("multi", ["space", "down", "x", "enter"], "[A, B]"),
            ("confirm", ["y"], "true"),
            ("input", ["h\u00e9\U0001f44d", "enter"], "h\u00e9\U0001f44d"),
            ("hidden", ["pw", "enter"], "pw"),
            ("select", ["esc"], "null"),
        ]:
            with self.subTest(prompt=prompt, keys=keys):
                app = self.start("prompt", prompt, kind)
                app.wait_screen("PROMPT")
                app.console.type(*keys)
                app.finish()
                self.assertEqual(app.lines(), [f"result:{value}"])
                self.assertNotIn("pw", app.console.text())

    def test_sync_prompts(self) -> None:
        self._prompts("sync")

    def test_async_prompts(self) -> None:
        self._prompts("async")

    def test_ctrl_c_in_prompts(self) -> None:
        for args, code, log in [
            (("prompt", "input", "sync"), 130, []),
            (("prompt", "input", "async"), 0, ["result:null"]),
            (("logger", "sync"), 130, []),
            (("logger", "async"), 130, []),
        ]:
            with self.subTest(args=args):
                app = self.start(*args)
                app.wait_screen("PROMPT")
                app.console.type("ctrl+c")
                app.finish(code)
                self.assertEqual(app.lines(), log)

    def test_sync_and_async_prompts_and_a_program_in_turn(self) -> None:
        app = self.start("chain")
        for marker, keys in [
            ("STEP1", ["down", "enter"]), ("STEP2", ["y"]),
            ("STEP3", ["hi", "enter"]), ("READY", ["a", "q"]),
            ("STEP5", ["n"]),
        ]:
            app.wait_screen(marker)
            app.console.type(*keys)
        app.finish()
        self.assertEqual(
            [line for line in app.lines() if not line.startswith("size:")],
            ["sync1:B", "async:true", "sync2:hi", "key:a:61", "key:q:71",
             "sync3:false"])

    def test_plain_prompts_use_the_line_editor(self) -> None:
        app = self.start("plain")
        app.wait_screen("FIRST:")
        app.console.type("ax", "backspace", "\u00e9\U0001f44d", "enter")
        app.wait_screen("SECOND:")
        app.console.type("b\U0001f44d", "enter")
        app.finish()
        self.assertEqual(
            app.lines(), ["async:a\u00e9\U0001f44d", "sync:b\U0001f44d"])

    def test_plain_prompts_end_of_input_and_ctrl_c(self) -> None:
        app = self.start("plain")
        app.wait_screen("FIRST:")
        app.console.type("ctrl+z", "enter")
        app.finish()
        self.assertEqual(app.lines(), ["async:null", "sync:null"])
        if HOST != "conpty":
            return  # written records do not raise the Ctrl+C signal
        app = self.start("plain")
        app.wait_screen("FIRST:")
        app.console.type("ab", "ctrl+c")
        app.finish(CONTROL_C_EXIT)
        self.assertEqual(app.lines(), [])

    def test_hidden_plain_prompts_turn_the_echo_back_on(self) -> None:
        for kind in ("async", "sync"):
            for keys, value in [(["pw", "enter"], "pw"),
                                (["ctrl+z", "enter"], "null")]:
                with self.subTest(kind=kind, keys=keys):
                    app = self.start("hidden", kind)
                    app.wait_screen(f"{kind.upper()}:")
                    self.assertFalse(
                        app.console.modes()["input"] & wc.ECHO_INPUT)
                    app.console.type(*keys)
                    app.finish()  # also compares the modes
                    self.assertTrue(
                        app.console.modes()["input"] & wc.ECHO_INPUT)
                    self.assertEqual(app.lines(), [f"{kind}:{value}"])
                    self.assertNotIn("pw", app.console.text())

    @unittest.skipUnless(HOST == "conpty", "needs a real Ctrl+C signal")
    def test_cmd_shows_typed_text_after_ctrl_c_in_a_hidden_prompt(self) -> None:
        # Ctrl+C ends the app with the echo off. The shell turns it on again.
        command = build("tool/windows_console_probe.dart", self.runtime)
        for kind in ("async", "sync"):
            with self.subTest(kind=kind):
                app = App(self)
                app.run(["cmd", "/d", "/k", "prompt SHELL$G"], app.log.parent)
                app.wait_screen("SHELL>")
                # Short relative paths avoid cmd.exe quoting and line wrapping;
                # App.run already puts Dart's directory first on PATH.
                probe = os.path.relpath(command[-1], app.log.parent)
                words = ([Path(command[0]).name, probe]
                         if len(command) == 2 else [probe])
                app.console.type(
                    f"{' '.join(words)} {app.log.name} hidden {kind}", "enter")
                app.wait_screen(f"{kind.upper()}:")
                self.assertFalse(
                    app.console.modes()["input"] & wc.ECHO_INPUT)
                app.console.type("ctrl+c")
                app.wait_screen(rf"(?ms){kind.upper()}:.*^SHELL>$")
                app.console.type("rem typed")
                app.wait_screen("SHELL>rem typed")
                self.assertEqual(app.lines(), [])
                app.console.type("enter", "exit 0", "enter")
                self.assertEqual(app.console.wait_exit(), 0)

    def test_half_typed_line_does_not_block_the_end(self) -> None:
        app = self.start("cooked-quit")
        app.wait("a start", app.lines)
        app.console.type("abc")
        app.finish()
        # The line it dropped must not reach the next prompt either.
        app = self.start("cooked-quit", "then-sync")
        app.wait("a start", app.lines)
        app.console.type("abc")
        app.wait_screen("NEXT:")
        app.console.type("d", "enter")
        app.finish()
        self.assertEqual(app.lines()[-1], "sync:d")

    def test_create(self) -> None:
        command = build("bin/dart_tui.dart", self.runtime)
        app = App(self)
        cwd = app.log.parent
        app.run([*command, "create", "--no-pub-get"], cwd)
        app.wait_screen(r"Project name\?")
        app.console.type("demo", "enter")
        app.wait_screen(r"Starter\?")
        app.console.type("up", "enter")
        app.wait_screen(r"Run git init\?")
        app.console.type("n")
        app.finish()
        self.assertIn("Created demo.", app.console.text())
        self.assertIn(
            "A command-line app",
            (cwd / "demo" / "pubspec.yaml").read_text(encoding="utf-8"))

    def test_keys_typed_while_the_renderer_closes(self) -> None:
        for args, key in [([], "q"), (["alt"], "q"), (["alt"], "x"),
                          (["kill"], None)]:
            with self.subTest(args=args, key=key):
                app = self.start("slow-close", *args)
                app.wait_screen("READY")
                app.wait("a first size", app.lines)
                if key:
                    app.console.type(key)
                app.wait_line("closing")
                app.console.type("y")
                app.finish()
                self.assertEqual(app.lines()[-1], "sync:true")

    def test_released_terminal_keeps_its_keys(self) -> None:
        app = self.start("release")
        app.wait_line("released")
        app.console.type("ab")
        app.wait_line("restored")
        app.console.type("c")
        app.wait_line("key:c:63")
        app.console.type("q")
        app.finish()
        self.assertEqual(
            [line for line in app.lines() if line.startswith("key:")],
            ["key:a:61", "key:b:62", "key:c:63", "key:q:71"])

    def test_released_program_with_nothing_pending_stays(self) -> None:
        app = self.start("release", "idle")
        app.wait_line("released")
        time.sleep(1.5)
        self.assertIsNone(app.console.poll())
        app.console.kill_tree()

    def test_two_pasted_lines_answer_two_plain_prompts(self) -> None:
        app = self.start("plain-paste")
        app.wait_screen("FIRST:")
        app.console.type("one\rtwo\r")
        app.finish()
        self.assertEqual(app.lines(), ["async:one", "sync:two"])

    def test_overridden_stdin_is_not_bypassed_by_console(self) -> None:
        app = self.start("overridden-stdin")
        app.finish()
        lines = app.lines()
        self.assertGreaterEqual(len(lines), 3, lines)
        self.assertEqual(lines[0], "answer:Ada")
        tag, ready, ms = lines[1].split(":")
        self.assertEqual(tag, "ready")
        self.assertEqual(ready, "true")
        self.assertLess(int(ms), 500)
        self.assertEqual(lines[2], "empty:null")

    def test_line_mode_without_processed_input_and_long_lines(self) -> None:
        app = self.start("line-no-processed")
        app.wait_line("ready")
        app.console.type("hi", "enter")
        app.finish()
        lines = app.lines()
        self.assertIn("bytes:104,105,13", lines)
        self.assertIn("readLine:true", lines)

        # >4096 UTF-16 units with a surrogate pair straddling unit 4095/4096.
        app = self.start("long-line")
        text = "a" + "\U0001f44d" * 2100
        app.wait_screen("L1:")
        app.console.type(text, "enter")
        app.wait_screen("L2:")
        app.console.type(text, "enter")
        app.finish()
        self.assertEqual(
            app.lines(), ["async:4201:2100:false", "sync:4201:2100:false"])

    def test_dead_reader_does_not_deadlock_hold_or_next_reader(self) -> None:
        app = self.start("dead-reader")
        app.wait_line("spawned")
        app.console.type("a")
        app.wait_line("next-ready")
        app.console.type("k", "enter")
        app.finish()
        lines = app.lines()
        hold2 = [line for line in lines if line.startswith("hold2:")]
        self.assertEqual(len(hold2), 1, lines)
        self.assertLess(int(hold2[0].split(":")[1]), 300)
        self.assertIn("next:k", lines)

    def test_held_console_stream_does_not_busy_spin(self) -> None:
        app = self.start("held-spin")
        app.finish()
        lines = app.lines()
        self.assertTrue(lines, "expected cpu measurement")
        tag, ms = lines[-1].split(":")
        self.assertEqual(tag, "cpu")
        self.assertLess(int(ms), 80)

    def test_input_ready_respects_timeout_during_non_char_events(self) -> None:
        app = self.start("input-ready-flood")
        app.wait_line("ready")
        app.console.start_mouse_flood(500, 64)
        app.wait(
            "a result",
            lambda: any(line.startswith("result:") for line in app.lines()))
        app.console.wait_mouse_flood()
        app.finish()
        lines = app.lines()
        results = [line for line in lines if line.startswith("result:")]
        self.assertEqual(len(results), 1, lines)
        _, ready, ms = results[0].split(":")
        self.assertEqual(ready, "false")
        self.assertLess(int(ms), 250)

    def test_raw_read_respects_timeout_during_non_char_flood(self) -> None:
        app = self.start("raw-flood")
        app.wait_line("ready")
        app.console.start_mouse_flood(500, 64)
        app.wait(
            "a result",
            lambda: any(line.startswith("result:") for line in app.lines()))
        app.console.wait_mouse_flood()
        app.finish()
        result_line = next(
            line for line in app.lines() if line.startswith("result:"))
        _, value, ms = result_line.split(":")
        self.assertEqual(value, "null")
        self.assertLess(int(ms), 250)

    def test_raw_key_records_edge_cases(self) -> None:
        app = self.start("raw-records")
        app.wait_line("step1")
        # Ctrl+OEM (0xFF) is dropped; Ctrl+Space (0x20) maps to NUL (0).
        app.console.key_records([
            [True, 1, 0xFF, 0, 0x0008],
            [True, 1, 0x20, 0, 0x0008],
        ])
        app.wait_line("step2")
        # Alt+numpad key-up ('\u00e9') followed by a repeat=3 'a' key-down.
        app.console.key_records([
            [False, 1, 0x12, 0x00E9, 0],
            [True, 3, 0x41, 0x61, 0],
        ])
        app.wait_line("step3a")
        app.console.key_records([[True, 1, 0, 0xD83D, 0]])
        app.wait_line("step3b")
        app.console.key_records([[True, 1, 0, 0xDC4D, 0]])
        app.wait_line("step4")
        app.console.key_records([
            [True, 1, 0, 0xD83D, 0],
            [True, 1, 0x41, 0x61, 0],
        ])
        app.finish()
        lines = app.lines()
        for expected in (
            "s1:0", "s2:\u00e9aaa", "s3a:null", "s3b:1f44d", "s4:fffd,61",
        ):
            self.assertIn(expected, lines)


class Jit(_ProgramTests, unittest.TestCase):
    runtime = "jit"


class Aot(_ProgramTests, unittest.TestCase):
    runtime = "aot"


APP = """\
import 'dart:io';

import 'package:dart_tui/dart_tui.dart';

enum Mode { a, b }

Future<void> main() async {
  /*before_run*/
  await Program(options: [/*options*/]).run(Counter());
}

final class Counter extends Model {
  int count = 0;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      if (msg.key == 'q' || msg.key == 'ctrl+c') return (this, () => quit());
      if (msg.key == 'x') throw StateError('boom');
      if (msg.key == 'e') exit(7);
      if (msg.key == '+') count++;
    }
    return (this, null);
  }

  @override
  View view() => newView('VIEW-ONE count=$count ${Mode.a.name}');
}
"""
# A change the VM cannot reload.
ENUM = "enum Mode { a, b }"
CLASS = ("class Mode {\n  static const a = Mode();\n  const Mode();\n"
         "  String get name => 'a';\n}")


class _DevTests:
    """`dart_tui dev`. The app itself always runs in the Dart VM."""

    runtime: str

    def start(self, options: str = "", before_run: str = "") -> App:
        command = build("bin/dart_tui.dart", self.runtime)
        app = App(self)
        self.app = app.log.parent
        (self.app / "bin").mkdir()
        (self.app / "pubspec.yaml").write_text(
            "name: counter\nenvironment:\n  sdk: '>=3.5.0 <4.0.0'\n"
            f"dependencies:\n  dart_tui:\n    path: '{ROOT.as_posix()}'\n",
            encoding="utf-8")
        self.source = self.app / "bin" / "counter.dart"
        self.source.write_text(
            APP.replace("/*before_run*/", before_run)
            .replace("/*options*/", options),
            encoding="utf-8")
        subprocess.run(
            [DART, "pub", "get", "--offline"], cwd=self.app, check=True,
            capture_output=True, stdin=subprocess.DEVNULL)
        app.console.write("SHELL_HISTORY\r\n")
        app.run([*command, "dev"], self.app)
        return app

    def edit(self, old: str, new: str) -> None:
        # On Dart 3.5 file times have whole seconds here, and the VM skips a
        # file that is not newer than the last reload.
        time.sleep(1.1)
        source = self.source.read_text(encoding="utf-8")
        self.assertIn(old, source)
        self.source.write_text(source.replace(old, new), encoding="utf-8")

    def test_reload_and_compile_error(self) -> None:
        app = self.start()
        app.wait_screen("VIEW-ONE count=0")
        app.console.type("+", "+")
        app.wait_screen("VIEW-ONE count=2")
        self.edit("VIEW-ONE", "VIEW-TWO")
        app.wait_screen("VIEW-TWO count=2")
        self.edit("=> newView(", "=> + newView(")
        app.wait_screen(r"Compile error .*dev\.log.*'\+' is not a prefix")
        app.console.type("+")
        app.wait_screen("VIEW-TWO count=3")
        self.edit("=> + newView('VIEW-TWO", "=> newView('VIEW-THREE")
        app.wait_screen(r"(?s)^(?!.*Compile error).*VIEW-THREE count=3")
        app.console.type("ctrl+c")
        app.finish()

    def test_restart_gives_the_shell_a_cooked_console(self) -> None:
        # A restart kills the app, which cannot restore the console itself.
        for options in ("", "withAltScreen()"):
            with self.subTest(options=options):
                app = self.start(options)
                app.wait_screen("VIEW-ONE count=0")
                self.edit(ENUM, CLASS)
                app.wait_screen("restarted: .*Mode")
                app.console.type("+")
                app.wait_screen("VIEW-ONE count=1")
                app.console.type("ctrl+c")
                app.finish()
                self.assertIn("SHELL_HISTORY", app.console.text())

    def test_app_that_calls_exit_gives_the_shell_its_screen_back(self) -> None:
        # exit() skips the app's own restore; dev puts the console back.
        for options, rows in [
            ("", ["SHELL_HISTORY", "VIEW-ONE count=0 a", "PROMPT>"]),
            ("withAltScreen()", ["SHELL_HISTORY", "PROMPT>"]),
        ]:
            with self.subTest(options=options):
                app = self.start(options)
                app.wait_screen("VIEW-ONE count=0")
                if options:
                    self.assertNotIn("SHELL_HISTORY", app.console.text())
                app.console.type("e")
                app.finish(7)  # also the modes and the cursor
                self.assertTrue(app.console.modes()["input"] & wc.ECHO_INPUT)
                self.assertEqual(
                    app.console.screen()["cursor"], (0, len(rows) - 1))
                # What a shell writes next goes below the old lines.
                app.console.write("PROMPT>")
                self.assertEqual(app.console.text().rstrip().split("\n"), rows)

    def test_app_that_throws(self) -> None:
        app = self.start()
        app.wait_screen("VIEW-ONE count=0")
        app.console.type("x")
        app.finish(255)

    @property
    def service_file(self) -> Path:
        return self.app / ".dart_tool" / "dart_tui" / "service.json"

    def read_service_file(self) -> str:
        try:
            return self.service_file.read_text("utf-8")
        except OSError:
            return ""

    def devtools(self) -> App:
        """`dart_tui devtools` in a second console, next to the app."""
        inspector = App(self)
        inspector.run(
            [*build("bin/dart_tui.dart", self.runtime), "devtools"], self.app)
        return inspector

    def test_devtools_follows_a_restart_and_the_end_of_the_app(self) -> None:
        app = self.start()
        app.wait_screen("VIEW-ONE count=0")
        inspector = self.devtools()
        inspector.wait_screen("connected  Counter")
        # What the user types stays hidden.
        app.console.type("+")
        inspector.wait_screen(r"KeyPressMsg \[hidden\]")
        inspector.console.type("3")
        inspector.wait_screen(r"view [\d.]+ [\u00b5m]?s \u00b7 \d+ B")
        inspector.console.type("1")
        self.edit(ENUM, CLASS)
        app.wait_screen("restarted: .*Mode")
        inspector.wait_screen(
            r"(?s)KeyPressMsg \[hidden\].*\u2500\u2500 connected")
        app.console.type("up")
        inspector.wait_screen("KeyPressMsg up")

        app.console.type("ctrl+c")
        app.finish()
        inspector.wait_screen("the app ended")
        inspector.wait_screen(r"KeyPressMsg ctrl\+c")
        self.assertFalse(self.service_file.exists())
        inspector.console.type("2")
        inspector.wait_screen("QuitMsg")
        inspector.console.type("q")
        inspector.finish()

    def test_devtools_that_ends_first_leaves_the_app_alone(self) -> None:
        app = self.start()
        app.wait_screen("VIEW-ONE count=0")
        killed = self.devtools()
        killed.wait_screen("connected  Counter")
        killed.console.kill_tree()
        app.console.type("+")
        app.wait_screen("VIEW-ONE count=1")

        inspector = self.devtools()
        inspector.wait_screen("connected  Counter")
        inspector.console.type("ctrl+c")
        inspector.finish()
        app.console.type("+")
        app.wait_screen("VIEW-ONE count=2")
        app.console.type("ctrl+c")
        app.finish()

    def test_devtools_without_an_app_or_with_a_stale_file(self) -> None:
        app = self.start()
        app.wait_screen("VIEW-ONE count=0")
        app.wait("the app's address",
                 lambda: "http" in self.read_service_file())
        app.console.kill_tree()
        stale = self.devtools()
        stale.finish(69)
        self.assertIn("The app does not answer", stale.console.text())
        self.service_file.unlink()
        missing = self.devtools()
        missing.finish(64)
        self.assertIn("No running app found", missing.console.text())

    @unittest.skipUnless(HOST == "conpty", "needs a real Ctrl+C signal")
    def test_ctrl_c_before_the_app_has_started(self) -> None:
        app = self.start(
            before_run="print('STARTING'); "
            "await Future<void>.delayed(const Duration(seconds: 10));")
        app.wait_screen("STARTING")
        app.console.type("ctrl+c")
        app.finish(CONTROL_C_EXIT)


class DevJit(_DevTests, unittest.TestCase):
    runtime = "jit"


class DevAot(_DevTests, unittest.TestCase):
    runtime = "aot"


if __name__ == "__main__":
    unittest.main(verbosity=2)
