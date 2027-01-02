#!/usr/bin/env python3
"""
demo_site.py — the dashboard as a static site, on the made-up demo data.

Nothing runs on a server: the page is the normal dashboard built with
VITE_DEMO=1, and every /api answer it needs is written beside it as JSON from a
freshly made demo store (see web/src/lib/demo.ts). Every number in it is
invented by ``finances demo``; no real statement is read.

    uv run python scripts/demo_site.py                  # -> site/
    uv run python scripts/demo_site.py --out /tmp/site
    cd site && vercel link --yes --project finances-demo && vercel deploy --prod

Rebuild it after a release so the demo shows the current dashboard.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)

from finances import away, export                             # noqa: E402
from finances.api import _json_default                         # noqa: E402
from finances.database import FinanceDB                        # noqa: E402

VERCEL = {
    # Files are served first; any other path is a page of the app.
    "rewrites": [{"source": "/(.*)", "destination": "/index.html"}],
    "headers": [{"source": "/(.*)", "headers": [
        {"key": "X-Content-Type-Options", "value": "nosniff"},
        {"key": "Referrer-Policy", "value": "no-referrer"}]}],
}


def snapshot(db: str, out: str) -> int:
    os.makedirs(out, exist_ok=True)
    files = away.snapshot(db)          # the same answers a phone away from home gets
    for name, payload in files.items():
        with open(os.path.join(out, name + ".json"), "w") as fh:
            json.dump(payload, fh, default=_json_default, separators=(",", ":"))
    rows = files["transactions"]["transactions"]

    with FinanceDB(db) as store:
        txns = sorted(store.transactions(), key=lambda t: (t.date, t.source_file, t.seq))
        export.workbook(txns, store.statement_models(), db, os.path.join(out, "export.xlsx"))
    return len(rows)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[1])
    ap.add_argument("--out", default=os.path.join(ROOT, "site"))
    args = ap.parse_args()
    out = os.path.abspath(args.out)

    env = dict(os.environ, VITE_DEMO="1")
    web = os.path.join(ROOT, "web")
    if not os.path.isdir(os.path.join(web, "node_modules")):
        subprocess.run(["npm", "ci"], cwd=web, check=True)
    shutil.rmtree(out, ignore_errors=True)
    subprocess.run(["npm", "run", "build", "--", "--outDir", out, "--emptyOutDir"],
                   cwd=web, env=env, check=True)

    with tempfile.TemporaryDirectory() as tmp:
        db = os.path.join(tmp, "demo.db")
        subprocess.run([sys.executable, "-m", "finances", "demo", "--db", db],
                       cwd=ROOT, check=True, stdout=subprocess.DEVNULL,
                       env=dict(os.environ, PYTHONPATH=ROOT))
        n = snapshot(db, os.path.join(out, "demo-api"))

    with open(os.path.join(out, "vercel.json"), "w") as fh:
        json.dump(VERCEL, fh, indent=1)
    with open(os.path.join(out, "robots.txt"), "w") as fh:
        fh.write("User-agent: *\nAllow: /\n")
    print(f"{out}: the dashboard and {n} made-up transactions")
    return 0


if __name__ == "__main__":
    sys.exit(main())
