#!/usr/bin/env python3
"""Builds the Windows or Linux program from desktop/app.py, on that system.

    python desktop/build.py          # -> desktop/dist/Finances/

Needs the dashboard built first (``cd web && npm ci && npm run build``) and, in
the Python that runs this, ``pip install pyinstaller pywebview`` plus finances
itself (``pip install .``). On Linux also ``pip install PyQt6 PyQt6-WebEngine
qtpy``: the window is drawn with Qt there, so nothing has to be installed on
the computer that runs the program. The release workflow
(.github/workflows/desktop.yml) does all of this on a tag.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def trim_qt(qt: str) -> None:
    """Drop the parts of Qt that come along but are never loaded.

    The web engine's translations in every language but English, and the 3D,
    designer and multimedia libraries. desktop/smoke.py checks the program
    still opens the dashboard afterwards.
    """
    import glob
    locales = os.path.join(qt, "translations", "qtwebengine_locales")
    for path in glob.glob(os.path.join(qt, "translations", "*")):
        if path != locales:
            shutil.rmtree(path) if os.path.isdir(path) else os.remove(path)
    for path in glob.glob(os.path.join(locales, "*.pak")):
        if os.path.basename(path) != "en-US.pak":
            os.remove(path)
    for name in ("Quick3D", "3D", "Designer", "Multimedia", "Bluetooth", "Charts", "DataVisualization",
                 "Graphs", "Pdf", "Sensors", "SerialPort", "SpatialAudio", "TextToSpeech", "Nfc",
                 "RemoteObjects", "Sql", "Test", "Help"):
        for path in glob.glob(os.path.join(qt, "lib", f"libQt6{name}*")):
            os.remove(path)


def main() -> int:
    web = os.path.join(ROOT, "web", "dist")
    if not os.path.isdir(web):
        sys.exit("The dashboard is not built. Run:  cd web && npm ci && npm run build")
    # The package serves the dashboard from finances/web_dist, as the wheel does.
    bundled = os.path.join(ROOT, "finances", "web_dist")
    shutil.rmtree(bundled, ignore_errors=True)
    shutil.copytree(web, bundled)

    sep = ";" if sys.platform == "win32" else ":"
    cmd = [
        sys.executable, "-m", "PyInstaller", "--noconfirm", "--clean",
        "--name", "Finances", "--windowed",
        "--distpath", os.path.join(HERE, "dist"),
        "--workpath", os.path.join(HERE, "build"),
        "--specpath", os.path.join(HERE, "build"),
        "--paths", ROOT,
        "--icon", os.path.join(HERE, "icon.ico" if sys.platform == "win32" else "icon.png"),
        "--add-data", os.path.join(HERE, "icon.png") + sep + ".",
        # finances loads its tools by name and reads uploads with
        # "-m finances.parse", so every module goes in, with the dashboard and
        # the bank files.
        "--collect-submodules", "finances",
        "--collect-data", "finances",
        # What reads a PDF, and the tables it needs.
        "--collect-data", "pdfminer",
        "--collect-data", "pdfplumber",
        "--collect-all", "pypdfium2",
        "--collect-all", "pypdfium2_raw",
    ]
    if sys.platform.startswith("linux"):
        # The window is reached through qtpy, by name, so name the Qt parts.
        for mod in ("qtpy", "PyQt6.QtWidgets", "PyQt6.QtNetwork", "PyQt6.QtWebChannel",
                    "PyQt6.QtWebEngineCore", "PyQt6.QtWebEngineWidgets"):
            cmd += ["--hidden-import", mod]
        # Parts of Qt a dashboard never touches; leaving them out keeps the
        # download a few hundred megabytes smaller.
        for mod in ("Qt3DAnimation", "Qt3DCore", "Qt3DExtras", "Qt3DInput", "Qt3DLogic",
                    "Qt3DRender", "QtBluetooth", "QtCharts", "QtDataVisualization", "QtDesigner",
                    "QtGraphs", "QtHelp", "QtMultimedia", "QtMultimediaWidgets", "QtNfc",
                    "QtPdf", "QtPdfWidgets", "QtQuick3D", "QtRemoteObjects", "QtSensors",
                    "QtSerialPort", "QtSpatialAudio", "QtSql", "QtTest", "QtTextToSpeech",
                    "QtWebEngineQuick", "QtXml"):
            cmd += ["--exclude-module", "PyQt6." + mod]
    cmd.append(os.path.join(HERE, "app.py"))
    code = subprocess.call(cmd, cwd=ROOT)
    if code == 0 and sys.platform.startswith("linux"):
        trim_qt(os.path.join(HERE, "dist", "Finances", "_internal", "PyQt6", "Qt6"))
        shutil.copy(os.path.join(HERE, "install-linux.sh"), os.path.join(HERE, "dist", "Finances", "install.sh"))
    if code == 0:
        print("built", os.path.join(HERE, "dist", "Finances"))
    return code


if __name__ == "__main__":
    sys.exit(main())
