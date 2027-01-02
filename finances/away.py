"""
away.py — the phone view from anywhere, with nothing to install.

The phone view on the home network needs the phone on the same Wi-Fi. This is
the other way: the computer makes a read-only copy of what the phone view
shows, encrypts it, and leaves it on a relay. The phone fetches the copy and
opens it with a key that is only ever in the code it scanned.

    secret  32 random bytes, made here, kept with the store, shown in the link
    id      where the copy sits on the relay       HKDF(secret, "id")
    write   what lets this computer replace it     HKDF(secret, "write")
    key     what opens it (AES-256-GCM)            HKDF(secret, "key")

The relay is given the id, the write token and the sealed copy. It never sees
the secret or the key, so it cannot read a number; the worst it can do is lose
the copy or hand out an old one. The link is ``<relay>/#away=<secret>``: the
part after ``#`` is not sent to any server by a browser.

The copy is as fresh as the last time this computer sent it: it is sent when
the view is turned on, and again while the dashboard runs whenever the store
has changed. The computer does not need to be on when the phone looks.
"""

from __future__ import annotations

import base64
import datetime as dt
import json
import os
import secrets
import urllib.error
import urllib.request
import zlib

SETTING = "away_view"
VERSION = 1
MAX_BYTES = 8 * 1024 * 1024
# The relay everyone can use with no setup: relay/cloudflare, run by the
# project. FINANCES_RELAY names your own instead (see `finances relay`).
DEFAULT_RELAY = "https://relay.finances-statements.workers.dev"

# The GET endpoints the dashboard calls with no arguments, or with the default ones.
PLAIN = ["health", "summary", "statements", "categories", "needs", "months", "recurring",
         "anomalies", "wrapped", "budgets", "goals", "subscriptions/review", "payments",
         "networth", "sources", "feed", "clients"]


def relay_url() -> str:
    return (os.environ.get("FINANCES_RELAY") or DEFAULT_RELAY).rstrip("/")


def _b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def _unb64(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def derive(secret: str) -> dict:
    """The three things a secret stands for: {"id", "write", "key"}."""
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.kdf.hkdf import HKDF
    raw = _unb64(secret)
    if len(raw) != 32:
        raise ValueError("not a finances link")

    def part(info: str, length: int) -> bytes:
        return HKDF(hashes.SHA256(), length, salt=None,
                    info=f"finances away {info}".encode()).derive(raw)

    return {"id": _b64(part("id", 16)), "write": _b64(part("write", 24)), "key": part("key", 32)}


def snapshot(db: str) -> dict:
    """Every answer the read-only view needs, by file name."""
    from finances.api import Api, _txn_dict
    from finances.categorizer import NON_SPEND
    from finances.lineitems import items_by_txn

    api = Api(db, os.path.join(os.path.dirname(os.path.abspath(db)), "PDFs"))
    files: dict = {}
    for name in PLAIN:
        method = {"subscriptions/review": "subscription_review",
                  "sources": "statement_sources"}.get(name, name)
        files[name.replace("/", "__")] = getattr(api, method)({})
    files["recurring__interest"] = api.recurring({"includeInterest": "true"})
    files["merchants"] = api.merchants({"limit": "500"})
    for year in api.wrapped({}).get("years") or []:
        files[f"wrapped__{year}"] = api.wrapped({"year": str(year)})

    with api.engine() as eng:
        items = items_by_txn(eng.db) if eng.db is not None else {}
        rows = []
        for t in eng.transactions:
            d = _txn_dict(t)
            found = items.get((t.date, t.description, round(t.amount, 2), t.account_last4, t.seq))
            if found:
                d["items"] = found
            rows.append(d)
    files["transactions"] = {"transactions": rows, "nonSpend": sorted(NON_SPEND)}
    return files


def seal(files: dict, key: bytes, as_of: str | None = None) -> bytes:
    """nonce (12 bytes) + AES-256-GCM of the deflated JSON."""
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    from finances.api import _json_default
    as_of = as_of or dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    plain = json.dumps({"v": VERSION, "asOf": as_of, "files": files},
                       default=_json_default, separators=(",", ":")).encode()
    packer = zlib.compressobj(9, zlib.DEFLATED, -15)      # raw deflate: every platform opens it
    packed = packer.compress(plain) + packer.flush()
    nonce = secrets.token_bytes(12)
    return nonce + AESGCM(key).encrypt(nonce, packed, None)


def unseal(blob: bytes, key: bytes) -> dict:
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    packed = AESGCM(key).decrypt(blob[:12], blob[12:], None)
    return json.loads(zlib.decompress(packed, -15))


def link(relay: str, secret: str) -> str:
    return f"{relay}/#away={secret}"


def _call(method: str, relay: str, parts: dict, body: bytes | None = None) -> None:
    req = urllib.request.Request(f"{relay}/b/{parts['id']}", data=body, method=method, headers={
        "Authorization": f"Bearer {parts['write']}",
        "Content-Type": "application/octet-stream",
        "User-Agent": "finances"})
    try:
        with urllib.request.urlopen(req, timeout=30) as res:
            res.read()
    except urllib.error.HTTPError as e:
        if method == "DELETE" and e.code == 404:
            return
        raise OSError(f"the relay refused ({e.code})") from None
    except (urllib.error.URLError, TimeoutError) as e:
        raise OSError(f"could not reach the relay at {relay}: {getattr(e, 'reason', e)}") from None


def publish(db: str, relay: str, secret: str) -> int:
    """Send a fresh sealed copy. Returns its size in bytes."""
    parts = derive(secret)
    blob = seal(snapshot(db), parts["key"])
    if len(blob) > MAX_BYTES:
        raise ValueError("this store is too large to send to a phone this way")
    _call("PUT", relay, parts, blob)
    return len(blob)


def remove(relay: str, secret: str) -> None:
    """Take the copy off the relay. The link stops working at once."""
    _call("DELETE", relay, derive(secret))


def new_secret() -> str:
    return _b64(secrets.token_bytes(32))
