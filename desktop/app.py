"""finances for Windows and Linux: the dashboard in a window, nothing to install.

The same thing the Mac app in ``macos/`` does, for the other two desktops. The
program carries Python and the finances package. On launch it starts the
dashboard on this computer only (127.0.0.1) and shows it in a window; closing
the window stops it. The store and the statements dropped onto the dashboard
stay in the user's own data folder:

    Windows   %APPDATA%\\finances
    Linux     ~/.local/share/finances        (or $XDG_DATA_HOME/finances)

Run it from a checkout with ``python desktop/app.py`` (needs ``pywebview``), or
build the program with ``python desktop/build.py``.
"""

from __future__ import annotations

import html
import os
import runpy
import socket
import sys
import threading
import time
import urllib.request
import webbrowser

APP_NAME = "finances"
PREFERRED_PORT = 8791          # the same port as the Mac app, when it is free
REPO = "https://github.com/roshanlam/finances"


def run_module_if_asked() -> None:
    """Behave as ``python -m module args`` when started that way.

    The dashboard reads an uploaded statement by running
    ``sys.executable -m finances.parse``. In the built program ``sys.executable``
    is this program, so without this an upload would open a second window
    instead of reading the file.
    """
    if len(sys.argv) >= 3 and sys.argv[1] == "-m":
        module = sys.argv[2]
        sys.argv = [module, *sys.argv[3:]]
        runpy.run_module(module, run_name="__main__", alter_sys=True)
        sys.exit(0)


def data_folder() -> str:
    """Where the store and the statements live, per user."""
    if os.environ.get("FINANCES_DATA"):                     # another folder, for a second store
        return os.path.abspath(os.environ["FINANCES_DATA"])
    if sys.platform == "win32":
        base = os.environ.get("APPDATA") or os.path.expanduser("~\\AppData\\Roaming")
    elif sys.platform == "darwin":
        base = os.path.expanduser("~/Library/Application Support")
    else:
        base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(base, APP_NAME)


def free_port(preferred: int = PREFERRED_PORT) -> int:
    """``preferred`` if nothing is listening there, otherwise any free port.

    The same port each time keeps the dashboard's own saved settings, which the
    web view stores per address.
    """
    for port in (preferred, 0):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            if sys.platform != "win32":
                # As the dashboard itself does, so a port the last run just
                # released counts as free. On Windows this option would let two
                # programs share a port, so it is left off there.
                s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            try:
                s.bind(("127.0.0.1", port))
            except OSError:
                continue
            return s.getsockname()[1]
    return preferred


class Log:
    """What the dashboard prints, kept in a file and, briefly, in memory.

    A windowed program on Windows has no console at all (``sys.stdout`` is
    None), so printing would fail without somewhere to print to.
    """

    def __init__(self, path: str):
        self._file = open(path, "w", encoding="utf-8", errors="replace")
        self._lines: list[str] = []
        self._lock = threading.Lock()

    def write(self, text: str) -> int:
        with self._lock:
            self._file.write(text)
            self._file.flush()
            self._lines = (self._lines + text.splitlines())[-12:]
        return len(text)

    def flush(self) -> None:
        pass

    def isatty(self) -> bool:
        return False

    def tail(self) -> str:
        with self._lock:
            return "\n".join(self._lines)


PAGE = """<!doctype html><html><head><meta charset="utf-8"><style>
  html, body {{ height: 100%; margin: 0; }}
  body {{ display: flex; align-items: center; justify-content: center; color: #111c17;
    font-family: Georgia, "Times New Roman", serif;
    background: radial-gradient(60rem 40rem at 0% 0%, rgba(10,122,85,.2), transparent 60%), #e4e8ea; }}
  @media (prefers-color-scheme: dark) {{ body {{ color: #e8efeb;
    background: radial-gradient(60rem 40rem at 0% 0%, rgba(26,165,122,.2), transparent 60%), #0f1412; }} }}
  main {{ text-align: center; max-width: 640px; padding: 32px; }}
  .mark {{ width: 64px; height: 64px; border-radius: 18px; background: #0a7a55; color: #fff;
    font-size: 38px; line-height: 60px; margin: 0 auto 18px; }}
  h1 {{ font-size: 22px; font-weight: 400; margin: 0 0 14px; }}
  pre {{ text-align: left; font: 12px ui-monospace, Consolas, monospace; white-space: pre-wrap;
    background: rgba(127,127,127,.14); border-radius: 12px; padding: 12px; }}
  a {{ color: #0a7a55; }}
</style></head><body><main><div class="mark">f</div>{body}</main></body></html>"""

STARTING = PAGE.format(body="<h1>Opening your finances</h1>")


def failed_page(what: str, detail: str) -> str:
    return PAGE.format(body=(
        f"<h1>{html.escape(what)}</h1><pre>{html.escape(detail) or 'Nothing was printed.'}</pre>"
        f'<p>Close the window and open finances again. If it keeps happening, '
        f'<a href="{REPO}/issues">report a problem</a>.</p>'))


def wait_until_ready(url: str, seconds: float = 30.0) -> bool:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        try:
            with urllib.request.urlopen(url + "api/health", timeout=2) as r:
                if r.status == 200:
                    return True
        except OSError:
            pass
        time.sleep(0.2)
    return False


def open_folder(path: str) -> None:
    os.makedirs(path, exist_ok=True)
    if sys.platform == "win32":
        os.startfile(path)                                  # noqa: S606
    else:
        import subprocess
        subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", path])


def main() -> int:
    run_module_if_asked()

    folder = data_folder()
    statements = os.path.join(folder, "PDFs")
    os.makedirs(statements, exist_ok=True)
    # The dashboard keeps what it writes beside the store, so the store's
    # folder is the working folder. Set before finances.api is imported: it
    # reads where statements go once, at import.
    os.chdir(folder)
    os.environ["FINANCES_PDF_DIR"] = statements

    log = Log(os.path.join(folder, "finances.log"))
    sys.stdout = sys.stderr = log

    import webview
    from webview.menu import Menu, MenuAction, MenuSeparator

    port = free_port()
    url = f"http://127.0.0.1:{port}/"
    db = os.path.join(folder, "finances.db")
    problem: list[str] = []

    def serve() -> None:
        try:
            from finances import api
            api.serve(db, port, False, "127.0.0.1")
        except BaseException as e:                          # noqa: BLE001
            problem.append(f"{type(e).__name__}: {e}")

    threading.Thread(target=serve, name="finances-dashboard", daemon=True).start()

    window = webview.create_window(
        APP_NAME, html=STARTING, width=1320, height=900, min_size=(420, 560),
        background_color="#e4e8ea", text_select=True, zoomable=True)

    def show_dashboard() -> None:
        if wait_until_ready(url):
            window.load_url(url)
        else:
            what = "The dashboard could not start" if problem else "The dashboard did not answer in time"
            window.load_html(failed_page(what, "\n".join(problem + [log.tail()]).strip()))

    menu = [
        Menu("File", [
            MenuAction("Show Statements Folder", lambda: open_folder(statements)),
            MenuAction("Show Data Folder", lambda: open_folder(folder)),
        ]),
        Menu("View", [
            MenuAction("Reload", lambda: window.load_url(window.get_current_url() or url)),
            MenuSeparator(),
            MenuAction("Open in Browser", lambda: webbrowser.open(url)),
        ]),
        Menu("Help", [
            MenuAction("finances on GitHub", lambda: webbrowser.open(REPO + "#readme")),
            MenuAction("Report a Problem", lambda: webbrowser.open(REPO + "/issues")),
        ]),
    ]

    # The Excel export and reports are downloads; links to anywhere else open
    # in the browser, which is the default.
    webview.settings["ALLOW_DOWNLOADS"] = True
    icon = os.path.join(getattr(sys, "_MEIPASS", os.path.dirname(os.path.abspath(__file__))), "icon.png")
    webview.start(
        show_dashboard, menu=menu,
        # Qt on Linux: it comes inside the program, where GTK's web view would
        # have to be installed on the computer first.
        gui="qt" if sys.platform.startswith("linux") else None,
        # Keep the dashboard's saved settings (theme, Ask conversations) between runs.
        private_mode=False, storage_path=os.path.join(folder, "webview"),
        icon=icon if os.path.exists(icon) else None)
    # The window is closed. The dashboard runs in this process, so it stops here.
    return 0


if __name__ == "__main__":
    sys.exit(main())
