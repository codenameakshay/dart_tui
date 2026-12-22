"""Drives a real Windows console from a test. Standard library only.

A test opens a `Console` on one of three hosts:

- `conpty`: a pseudoconsole (CreatePseudoConsole), as Windows Terminal, VS Code
  and SSH use. It needs no desktop, so it runs in CI.
- `conhost`: a classic console window (conhost.exe).
- `wt`: a Windows Terminal window.

The first process in the console is this file, run as an agent. It plays the
part of the shell: it starts the app under test in the same console, and it is
still attached after the app is gone, so it can read the console modes, the
cursor and the screen that the app left behind. The test talks to it over a
named pipe.
"""

from __future__ import annotations

import ctypes
from ctypes import wintypes
from multiprocessing.connection import Client, Listener
import os
from pathlib import Path
import subprocess
import sys
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
HOSTS = ("conpty", "conhost", "wt")

# Input modes (wincon.h).
PROCESSED_INPUT = 0x0001
LINE_INPUT = 0x0002
ECHO_INPUT = 0x0004
QUICK_EDIT = 0x0040
VT_INPUT = 0x0200
# Output modes.
PROCESSED_OUTPUT = 0x0001
VT_PROCESSING = 0x0004

VK = {
    "enter": (0x0D, "\r"), "esc": (0x1B, "\x1b"), "tab": (0x09, "\t"),
    "backspace": (0x08, "\x08"), "space": (0x20, " "),
    "pageup": (0x21, "\0"), "pagedown": (0x22, "\0"),
    "end": (0x23, "\0"), "home": (0x24, "\0"),
    "left": (0x25, "\0"), "up": (0x26, "\0"),
    "right": (0x27, "\0"), "down": (0x28, "\0"),
    "delete": (0x2E, "\0"), "f1": (0x70, "\0"), "f5": (0x74, "\0"),
}

_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_INVALID_HANDLE = ctypes.c_void_p(-1).value


class _KeyRecord(ctypes.Structure):
    _fields_ = [
        ("down", wintypes.BOOL), ("repeat", wintypes.WORD),
        ("vk", wintypes.WORD), ("scan", wintypes.WORD),
        ("char", wintypes.WCHAR), ("state", wintypes.DWORD),
    ]


class _MouseRecord(ctypes.Structure):
    _fields_ = [
        ("position", wintypes._COORD), ("buttons", wintypes.DWORD),
        ("state", wintypes.DWORD), ("flags", wintypes.DWORD),
    ]


class _Event(ctypes.Union):
    _fields_ = [("key", _KeyRecord), ("mouse", _MouseRecord)]


class _InputRecord(ctypes.Structure):
    _fields_ = [("type", wintypes.WORD), ("event", _Event)]


class _CursorInfo(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("visible", wintypes.BOOL)]


class _BufferInfo(ctypes.Structure):
    _fields_ = [
        ("size", wintypes._COORD), ("cursor", wintypes._COORD),
        ("attributes", wintypes.WORD), ("window", wintypes.SMALL_RECT),
        ("maximum", wintypes._COORD),
    ]


class _StartupInfo(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD), ("reserved", wintypes.LPWSTR),
        ("desktop", wintypes.LPWSTR), ("title", wintypes.LPWSTR),
        ("x", wintypes.DWORD), ("y", wintypes.DWORD),
        ("width", wintypes.DWORD), ("height", wintypes.DWORD),
        ("columns", wintypes.DWORD), ("rows", wintypes.DWORD),
        ("fill", wintypes.DWORD), ("flags", wintypes.DWORD),
        ("show", wintypes.WORD), ("reserved2_size", wintypes.WORD),
        ("reserved2", ctypes.c_void_p), ("stdin", wintypes.HANDLE),
        ("stdout", wintypes.HANDLE), ("stderr", wintypes.HANDLE),
        ("attributes", ctypes.c_void_p),
    ]


class _ProcessInfo(ctypes.Structure):
    _fields_ = [
        ("process", wintypes.HANDLE), ("thread", wintypes.HANDLE),
        ("pid", wintypes.DWORD), ("tid", wintypes.DWORD),
    ]


_HANDLER = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.DWORD)

_k32.CreateFileW.restype = wintypes.HANDLE
_k32.CreateFileW.argtypes = [
    wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p,
    wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE,
]
_k32.CloseHandle.argtypes = [wintypes.HANDLE]
_k32.GetConsoleMode.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
_k32.SetConsoleMode.argtypes = [wintypes.HANDLE, wintypes.DWORD]
_k32.WriteConsoleInputW.argtypes = [
    wintypes.HANDLE, ctypes.POINTER(_InputRecord), wintypes.DWORD,
    ctypes.POINTER(wintypes.DWORD),
]
_k32.GetConsoleScreenBufferInfo.argtypes = [
    wintypes.HANDLE, ctypes.POINTER(_BufferInfo),
]
_k32.GetConsoleCursorInfo.argtypes = [
    wintypes.HANDLE, ctypes.POINTER(_CursorInfo),
]
_k32.ReadConsoleOutputCharacterW.argtypes = [
    wintypes.HANDLE, wintypes.LPWSTR, wintypes.DWORD, wintypes._COORD,
    ctypes.POINTER(wintypes.DWORD),
]
_k32.SetConsoleCtrlHandler.argtypes = [ctypes.c_void_p, wintypes.BOOL]
_k32.GetConsoleWindow.restype = wintypes.HWND
_k32.CreatePipe.argtypes = [
    ctypes.POINTER(wintypes.HANDLE), ctypes.POINTER(wintypes.HANDLE),
    ctypes.c_void_p, wintypes.DWORD,
]
_k32.ReadFile.argtypes = [
    wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD,
    ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p,
]
_k32.WriteFile.argtypes = _k32.ReadFile.argtypes
_k32.CreatePseudoConsole.restype = ctypes.c_long
_k32.CreatePseudoConsole.argtypes = [
    wintypes._COORD, wintypes.HANDLE, wintypes.HANDLE, wintypes.DWORD,
    ctypes.POINTER(ctypes.c_void_p),
]
_k32.ResizePseudoConsole.restype = ctypes.c_long
_k32.ResizePseudoConsole.argtypes = [ctypes.c_void_p, wintypes._COORD]
_k32.ClosePseudoConsole.restype = None
_k32.ClosePseudoConsole.argtypes = [ctypes.c_void_p]
_k32.InitializeProcThreadAttributeList.argtypes = [
    ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD,
    ctypes.POINTER(ctypes.c_size_t),
]
_k32.UpdateProcThreadAttribute.argtypes = [
    ctypes.c_void_p, wintypes.DWORD, ctypes.c_size_t, ctypes.c_void_p,
    ctypes.c_size_t, ctypes.c_void_p, ctypes.c_void_p,
]
_k32.CreateProcessW.argtypes = [
    wintypes.LPCWSTR, wintypes.LPWSTR, ctypes.c_void_p, ctypes.c_void_p,
    wintypes.BOOL, wintypes.DWORD, ctypes.c_void_p, wintypes.LPCWSTR,
    ctypes.POINTER(_StartupInfo), ctypes.POINTER(_ProcessInfo),
]


def _check(ok: object) -> None:
    if not ok:
        raise ctypes.WinError(ctypes.get_last_error())


# ---------------------------------------------------------------------------
# The agent: runs inside the console.


class _Agent:
    def __init__(self) -> None:
        self.child: subprocess.Popen | None = None

    @staticmethod
    def _open(name: str) -> int:
        # GENERIC_READ | GENERIC_WRITE, shared, OPEN_EXISTING. CONOUT$ is the
        # active screen buffer, so open it again for each call.
        handle = _k32.CreateFileW(name, 0xC0000000, 3, None, 3, 0, None)
        _check(handle != _INVALID_HANDLE)
        return handle

    def modes(self) -> dict[str, int]:
        """The modes and code pages of the console, as the shell sees them."""
        result = {
            "input_cp": _k32.GetConsoleCP(),
            "output_cp": _k32.GetConsoleOutputCP(),
        }
        for key, name in (("input", "CONIN$"), ("output", "CONOUT$")):
            handle = self._open(name)
            try:
                mode = wintypes.DWORD()
                _check(_k32.GetConsoleMode(handle, ctypes.byref(mode)))
                result[key] = mode.value
            finally:
                _k32.CloseHandle(handle)
        return result

    def set_modes(self, input: int, output: int) -> None:
        for name, value in (("CONIN$", input), ("CONOUT$", output)):
            handle = self._open(name)
            try:
                _check(_k32.SetConsoleMode(handle, value))
            finally:
                _k32.CloseHandle(handle)

    def screen(self) -> dict[str, object]:
        """The visible rows, the cursor and the window size."""
        handle = self._open("CONOUT$")
        try:
            info, cursor = _BufferInfo(), _CursorInfo()
            _check(_k32.GetConsoleScreenBufferInfo(handle, ctypes.byref(info)))
            _check(_k32.GetConsoleCursorInfo(handle, ctypes.byref(cursor)))
            window = info.window
            columns = window.Right - window.Left + 1
            text = ctypes.create_unicode_buffer(columns + 1)
            read = wintypes.DWORD()
            rows = []
            for row in range(window.Top, window.Bottom + 1):
                _check(_k32.ReadConsoleOutputCharacterW(
                    handle, text, columns, wintypes._COORD(window.Left, row),
                    ctypes.byref(read)))
                rows.append(text[: read.value].rstrip())
            return {
                "rows": rows,
                "cursor": (info.cursor.X - window.Left,
                           info.cursor.Y - window.Top),
                "visible": bool(cursor.visible),
                "size": (columns, len(rows)),
            }
        finally:
            _k32.CloseHandle(handle)

    def _write_records(self, records: list[_InputRecord]) -> None:
        handle = self._open("CONIN$")
        try:
            array = (_InputRecord * len(records))(*records)
            written = wintypes.DWORD()
            _check(_k32.WriteConsoleInputW(
                handle, array, len(records), ctypes.byref(written)))
        finally:
            _k32.CloseHandle(handle)

    def keys(self, keys: list[str]) -> None:
        """Types [keys]: names from VK, `ctrl+x`, or plain text."""
        records = []
        for key in keys:
            state = 0
            if key in VK:
                strokes = [VK[key]]
            elif key.startswith("ctrl+") and len(key) == 6:
                strokes = [(ord(key[5].upper()), chr(ord(key[5]) & 0x1F))]
                state = 0x0008  # LEFT_CTRL_PRESSED
            else:
                # One record per UTF-16 unit, as a console gets an emoji.
                units = key.encode("utf-16-le")
                strokes = [
                    (0, chr(units[i] | units[i + 1] << 8))
                    for i in range(0, len(units), 2)
                ]
            for vk, char in strokes:
                for down in (True, False):
                    record = _InputRecord(type=0x0001)
                    record.event.key = _KeyRecord(down, 1, vk, 0, char, state)
                    records.append(record)
        self._write_records(records)

    def mouse(self, x: int, y: int, buttons: int) -> None:
        record = _InputRecord(type=0x0002)
        record.event.mouse = _MouseRecord(wintypes._COORD(x, y), buttons, 0, 0)
        self._write_records([record])

    def window(self) -> int:
        """The console's window. Only a classic console has a real one."""
        return _k32.GetConsoleWindow() or 0

    def write(self, text: str) -> None:
        """Writes [text] to the console, as a shell prompt would."""
        handle = self._open("CONOUT$")
        try:
            data = text.encode()
            written = wintypes.DWORD()
            _check(_k32.WriteFile(
                handle, data, len(data), ctypes.byref(written), None))
        finally:
            _k32.CloseHandle(handle)

    def run(self, argv: list[str], cwd: str, env: dict[str, str | None]) -> int:
        """Starts the app in this console, with the console's own handles."""
        merged = dict(os.environ)
        for name, value in env.items():
            merged.pop(name, None)
            if value is not None:
                merged[name] = value
        self.child = subprocess.Popen(argv, cwd=cwd, env=merged)
        return self.child.pid

    def poll(self) -> int | None:
        assert self.child is not None
        return self.child.poll()

    def kill_tree(self) -> None:
        if self.child is not None and self.child.poll() is None:
            subprocess.run(
                ["taskkill", "/T", "/F", "/PID", str(self.child.pid)],
                capture_output=True, stdin=subprocess.DEVNULL,
            )
            self.child.wait(10)


def _agent_main(address: str, key: str) -> None:
    # Ctrl+C reaches every process in the console. The agent must live on, but
    # with a handler, not SetConsoleCtrlHandler(NULL, TRUE): the app under test
    # would inherit that.
    handler = _HANDLER(lambda event: event in (0, 1))
    _k32.SetConsoleCtrlHandler(None, False)
    _k32.SetConsoleCtrlHandler(handler, True)
    agent = _Agent()
    with Client(address, authkey=key.encode()) as pipe:
        while True:
            try:
                name, args = pipe.recv()
            except EOFError:
                break
            if name == "quit":
                break
            try:
                pipe.send((True, getattr(agent, name)(*args)))
            except Exception as error:  # reported to the test
                pipe.send((False, f"{type(error).__name__}: {error}"))
    agent.kill_tree()


# ---------------------------------------------------------------------------
# The test's side.


class _PseudoConsole:
    """A ConPTY with [command] running in it."""

    def __init__(self, command: str, columns: int, rows: int):
        self.data = bytearray()
        self._lock = threading.Lock()
        their_in, self._input = wintypes.HANDLE(), wintypes.HANDLE()
        self._output, their_out = wintypes.HANDLE(), wintypes.HANDLE()
        _check(_k32.CreatePipe(
            ctypes.byref(their_in), ctypes.byref(self._input), None, 0))
        _check(_k32.CreatePipe(
            ctypes.byref(self._output), ctypes.byref(their_out), None, 0))
        self._console = ctypes.c_void_p()
        result = _k32.CreatePseudoConsole(
            wintypes._COORD(columns, rows), their_in, their_out, 0,
            ctypes.byref(self._console))
        if result != 0:
            raise OSError(f"CreatePseudoConsole failed: {result & 0xFFFFFFFF:#x}")
        _k32.CloseHandle(their_in)
        _k32.CloseHandle(their_out)
        size = ctypes.c_size_t()
        _k32.InitializeProcThreadAttributeList(None, 1, 0, ctypes.byref(size))
        attributes = ctypes.create_string_buffer(size.value)
        _check(_k32.InitializeProcThreadAttributeList(
            attributes, 1, 0, ctypes.byref(size)))
        _check(_k32.UpdateProcThreadAttribute(
            attributes, 0, 0x00020016,  # PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE
            self._console, ctypes.sizeof(ctypes.c_void_p), None, None))
        startup = _StartupInfo()
        startup.cb = ctypes.sizeof(startup)
        # STARTF_USESTDHANDLES with null handles: without it the child gets
        # this process's own redirected stdio instead of the console.
        startup.flags = 0x0100
        startup.attributes = ctypes.cast(attributes, ctypes.c_void_p)
        self._process = _ProcessInfo()
        _check(_k32.CreateProcessW(
            None, ctypes.create_unicode_buffer(command), None, None, False,
            0x00080000,  # EXTENDED_STARTUPINFO_PRESENT
            None, None, ctypes.byref(startup), ctypes.byref(self._process)))
        self._reader = threading.Thread(target=self._read, daemon=True)
        self._reader.start()

    def _read(self) -> None:
        buffer = ctypes.create_string_buffer(65536)
        count = wintypes.DWORD()
        while _k32.ReadFile(
                self._output, buffer, len(buffer), ctypes.byref(count), None):
            if count.value == 0:
                break
            chunk = buffer.raw[: count.value]
            with self._lock:
                self.data += chunk
            # Newer consoles ask who hosts them and wait for the reply.
            if b"\x1b[c" in chunk:
                self.send(b"\x1b[?61;22c")

    def send(self, data: bytes) -> None:
        count = wintypes.DWORD()
        _check(_k32.WriteFile(
            self._input, data, len(data), ctypes.byref(count), None))

    def output(self) -> bytes:
        with self._lock:
            return bytes(self.data)

    def resize(self, columns: int, rows: int) -> None:
        result = _k32.ResizePseudoConsole(
            self._console, wintypes._COORD(columns, rows))
        if result != 0:
            raise OSError(f"ResizePseudoConsole failed: {result & 0xFFFFFFFF:#x}")

    def close(self) -> None:
        _k32.ClosePseudoConsole(self._console)  # the reader drains meanwhile
        self._reader.join(10)
        for handle in (self._input, self._output,
                       self._process.process, self._process.thread):
            _k32.CloseHandle(handle)


class Console:
    """A console on [host] with an agent in it. Close it when done."""

    def __init__(self, host: str = "conpty", *, columns: int = 100,
                 rows: int = 30):
        if host not in HOSTS:
            raise ValueError(f"unknown console host {host!r}")
        self.host = host
        self.pty: _PseudoConsole | None = None
        self._window = 0
        name = uuid.uuid4().hex
        address = rf"\\.\pipe\dart_tui_console_{name}"
        command = [sys.executable, "-I", str(Path(__file__).resolve()),
                   "--agent", address, name]
        with Listener(address, authkey=name.encode()) as listener:
            if host == "conpty":
                self.pty = _PseudoConsole(
                    subprocess.list2cmdline(command), columns, rows)
            elif host == "conhost":
                # ShellExecute passes no stdio on. With redirected stdio,
                # conhost.exe serves a pseudoconsole and opens no window.
                result = ctypes.WinDLL("shell32").ShellExecuteW(
                    None, "open", "conhost.exe",
                    subprocess.list2cmdline(command), None,
                    4)  # SW_SHOWNOACTIVATE
                if result <= 32:
                    raise OSError(f"conhost.exe did not start: {result}")
            else:
                subprocess.Popen(["wt.exe", "-w", "new", "--size",
                                  f"{columns},{rows}", "nt", "--title", name,
                                  "--suppressApplicationTitle", *command],
                                 stdin=subprocess.DEVNULL)
            accepted: list[object] = []

            def accept() -> None:
                try:
                    accepted.append(listener.accept())
                except Exception as error:
                    accepted.append(error)

            thread = threading.Thread(target=accept, daemon=True)
            thread.start()
            thread.join(30)
            if not accepted or isinstance(accepted[0], Exception):
                if self.pty is not None:
                    self.pty.close()
                raise RuntimeError(
                    f"no agent in the {host} console: {accepted}")
            self._pipe = accepted[0]
            if host == "wt":
                self._window = _find_window(name)
        if host == "conhost":
            self._window = self._call("window")
            self.resize(columns, rows)

    def __getattr__(self, name: str):
        if name.startswith("_") or not hasattr(_Agent, name):
            raise AttributeError(name)

        return lambda *args: self._call(name, *args)

    def _call(self, name: str, *args: object):
        """Calls a method of the agent in the console."""
        self._pipe.send((name, args))
        if not self._pipe.poll(20):
            raise TimeoutError(f"the console agent did not answer {name}")
        ok, value = self._pipe.recv()
        if not ok:
            raise RuntimeError(f"{name}: {value}")
        return value

    def text(self) -> str:
        return "\n".join(self._call("screen")["rows"])

    def type(self, *keys: str) -> None:
        """Types [keys] the way this host delivers them: bytes through the
        ConPTY's input pipe, or records in the console's input buffer."""
        if self.pty is None:
            self._call("keys", list(keys))
            return
        sequences = {
            "enter": "\r", "esc": "\x1b", "tab": "\t", "backspace": "\x7f",
            "space": " ", "up": "\x1b[A", "down": "\x1b[B", "right": "\x1b[C",
            "left": "\x1b[D", "home": "\x1b[H", "end": "\x1b[F",
            "pageup": "\x1b[5~", "pagedown": "\x1b[6~", "delete": "\x1b[3~",
            "f1": "\x1bOP", "f5": "\x1b[15~",
        }
        for key in keys:
            if key.startswith("ctrl+") and len(key) == 6:
                self.pty.send(bytes([ord(key[5]) & 0x1F]))
            else:
                self.pty.send(sequences.get(key, key).encode())
            if key == "esc":
                time.sleep(0.2)  # a lone Escape, not the start of a sequence

    def resize(self, columns: int, rows: int) -> None:
        if self.pty is not None:
            self.pty.resize(columns, rows)
        else:
            _scale_window(self._window, columns, rows, self)

    def wait_exit(self, timeout: float = 30) -> int:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            code = self._call("poll")
            if code is not None:
                return code
            time.sleep(0.05)
        raise AssertionError(
            f"the app did not exit in {timeout} s; screen:\n{self.text()}")

    def close(self) -> None:
        try:
            self._pipe.send(("quit", ()))
        except OSError:
            pass
        if self.pty is not None:
            self.pty.close()
        self._pipe.close()


def _find_window(title: str) -> int:
    """The top-level window with [title] in its title, or 0."""
    user32 = ctypes.WinDLL("user32")
    found = 0
    text = ctypes.create_unicode_buffer(256)

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def visit(hwnd: int, _: int) -> bool:
        nonlocal found
        user32.GetWindowTextW(wintypes.HWND(hwnd), text, 256)
        if title in text.value:
            found = hwnd
        return True

    user32.EnumWindows(visit, 0)
    return found


def _scale_window(hwnd: int, columns: int, rows: int, console: Console) -> None:
    """Resizes a console's window to about [columns] x [rows]."""
    if not hwnd:
        raise RuntimeError("the console's window was not found")
    user32 = ctypes.WinDLL("user32")
    rect = wintypes.RECT()
    user32.GetWindowRect(wintypes.HWND(hwnd), ctypes.byref(rect))
    now = console.screen()["size"]
    width = (rect.right - rect.left) * columns // now[0]
    height = (rect.bottom - rect.top) * rows // now[1]
    # SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
    user32.SetWindowPos(wintypes.HWND(hwnd), None, 0, 0, width, height, 0x16)


def _child_main(kind: str) -> None:
    """A child of the app under test that shares its console."""
    if kind == "read-line":
        print("CHILD_READY", flush=True)
        print(f"CHILD_GOT:{input()}", flush=True)
    elif kind == "vt-off":  # as an old console program can leave it
        _Agent().set_modes(_Agent().modes()["input"], PROCESSED_OUTPUT | 2)


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--agent":
        _agent_main(sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 3 and sys.argv[1] == "--child":
        _child_main(sys.argv[2])
    else:
        raise SystemExit("used by windows_console_test.py")
