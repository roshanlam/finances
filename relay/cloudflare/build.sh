#!/bin/bash
# Build the viewer the relay serves: the dashboard, marked as the away view.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
(cd "$ROOT/web" && npm run build -- --outDir "$HERE/site" --emptyOutDir)
python3 - "$HERE/site" <<'PY'
import base64, hashlib, re, sys
site = sys.argv[1]
p = site + "/index.html"; s = open(p).read()
assert "</head>" in s
s = s.replace("</head>", "<script>window.FINANCES_AWAY=1</script></head>", 1)
open(p, "w").write(s)
# Only the scripts written into this page may run, each named by its hash.
inline = re.findall(r"<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>", s, re.S)
hashes = " ".join("'sha256-%s'" % base64.b64encode(hashlib.sha256(x.encode()).digest()).decode()
                  for x in inline)
csp = ("default-src 'self'; script-src 'self' " + hashes + "; style-src 'self' 'unsafe-inline'; "
       "img-src 'self' data:; font-src 'self' data:; connect-src 'self'; "
       "frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
open(site + "/_headers", "w").write(
    "/*\n  X-Content-Type-Options: nosniff\n  Referrer-Policy: no-referrer\n"
    "  X-Frame-Options: DENY\n  Content-Security-Policy: " + csp + "\n")
PY
printf 'User-agent: *\nDisallow: /\n' > "$HERE/site/robots.txt"
echo "built $HERE/site"
