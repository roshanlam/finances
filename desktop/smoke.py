#!/usr/bin/env python3
"""Starts a built desktop program and checks it does its one job.

    python desktop/smoke.py desktop/dist/Finances/Finances        # or Finances.exe

It runs the program on an empty data folder, waits for the dashboard to answer
and for the window to load it, uploads a made-up Chase statement from tests/fixtures/banks, and requires the
program to have read it and reconciled it. That exercises everything a build
can get wrong: the dashboard files, the PDF libraries, and the program
re-running itself to read a file. The statement is invented; nothing personal
is involved. On Linux without a screen, run it under ``xvfb-run``.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.request
import uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)
URL = "http://127.0.0.1:8791"


def get(path: str) -> dict:
    with urllib.request.urlopen(URL + path, timeout=5) as r:
        return json.load(r)


def upload(name: str, blob: bytes) -> dict:
    mark = uuid.uuid4().hex
    body = (f'--{mark}\r\nContent-Disposition: form-data; name="file"; filename="{name}"\r\n'
            f"Content-Type: application/pdf\r\n\r\n").encode() + blob + f"\r\n--{mark}--\r\n".encode()
    req = urllib.request.Request(URL + "/api/upload", data=body, headers={
        "Content-Type": f"multipart/form-data; boundary={mark}", "Origin": URL})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)


def main() -> int:
    if len(sys.argv) != 2:
        sys.exit(__doc__.strip().split("\n\n")[1])
    from finances import layout
    with open(os.path.join(ROOT, "tests", "fixtures", "banks", "chase-checking.txt")) as f:
        statement = layout.to_pdf(f.read())

    data = tempfile.mkdtemp(prefix="finances-smoke-")
    proc = subprocess.Popen([os.path.abspath(sys.argv[1])],
                            env={**os.environ, "FINANCES_DATA": data}, cwd=data)
    try:
        deadline = time.monotonic() + 90
        while True:
            try:
                health = get("/api/health")
                break
            except OSError:
                if proc.poll() is not None:
                    sys.exit(f"the program exited with {proc.returncode} before the dashboard answered")
                if time.monotonic() > deadline:
                    sys.exit("the dashboard did not answer within 90 seconds")
                time.sleep(0.5)
        print("dashboard answers:", health)
        with urllib.request.urlopen(URL + "/", timeout=5) as r:
            page = r.read().decode()
        assert "<div id=\"root\">" in page or "/assets/" in page, "the dashboard page is not being served"

        # The window asks for these itself once the dashboard is on screen, so
        # seeing them in the log means the window really loaded it.
        log_path, seen = os.path.join(data, "finances.log"), False
        for _ in range(60):
            if os.path.exists(log_path):
                with open(log_path, encoding="utf-8", errors="replace") as f:
                    seen = "GET /api/payments" in f.read()
            if seen or proc.poll() is not None:
                break
            time.sleep(0.5)
        assert seen, "the window opened but never loaded the dashboard"
        print("the window loaded the dashboard")

        result = upload("chase-checking-made-up.pdf", statement)["results"][0]
        assert result["ok"], result
        assert "reconciles: OK" in result["log"], result["log"]
        rows = get("/api/health")["transactions"]
        assert rows > 0, "the statement was uploaded but no transactions were stored"
        print(f"read a made-up statement: {rows} transactions, reconciled")
        assert proc.poll() is None, "the program stopped while reading the statement"
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
        log = os.path.join(data, "finances.log")
        if os.path.exists(log) and sys.exc_info()[0] is not None:
            print(open(log, encoding="utf-8", errors="replace").read()[-2000:])
    print("ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
