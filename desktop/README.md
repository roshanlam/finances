# finances for Windows and Linux

The same thing as the Mac app in `macos/`: the dashboard in a window, with
Python inside, so there is nothing to install. Opening the program starts the
dashboard on this computer only (127.0.0.1) and shows it; closing the window
stops it.

- **Your data** is in `%APPDATA%\finances` on Windows and
  `~/.local/share/finances` on Linux: the store (`finances.db`), the statements
  you drop on the dashboard (`PDFs/`), and `finances.log`. File > Show
  Statements Folder opens it.
- **Windows** draws the window with WebView2, which Windows 10 and 11 already
  have. Unzip the download and open `Finances.exe`. Because the program is not
  signed with a publisher's certificate, Windows shows "Windows protected your
  PC" the first time: choose More info, then Run anyway.
- **Linux** carries Qt for the window, so the download is large (about
  200 MB). Unpack it and run `./Finances`, or `./install.sh` to add it to your
  applications menu (`./install.sh --remove` takes it out again).

## Building it

On the system you are building for, with the dashboard built first:

```bash
cd web && npm ci && npm run build && cd ..
pip install pyinstaller pywebview .
pip install PyQt6 PyQt6-WebEngine qtpy        # Linux only
python desktop/build.py                       # -> desktop/dist/Finances/
python desktop/smoke.py desktop/dist/Finances/Finances      # Finances.exe on Windows
```

`smoke.py` starts the program on an empty folder, waits for the window to load
the dashboard, and has it read a made-up statement. On Linux without a screen,
run it under `xvfb-run -a`. On Linux, build on the oldest system you want to
support, with the libraries listed in `.github/workflows/desktop.yml`
installed, so the program carries them along.

`.github/workflows/desktop.yml` does all of this for Windows, Linux and the
Mac on every tag, and attaches the results to the release.

To try the window without building anything: `pip install pywebview` and
`python desktop/app.py`.

## What has and has not been checked

The Linux program was built and run in a Debian container (ARM, under a
virtual screen), where it passed `smoke.py`. The Windows program has only been
exercised through the same code on a Mac; its first real build is the
workflow's. Neither has been tried by hand on a real Windows or Linux desktop
yet.
