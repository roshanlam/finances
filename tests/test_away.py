"""
The phone view away from home: a sealed copy on a relay that cannot read it.
"""

from __future__ import annotations

import http.client
import os
import threading
import unittest
from unittest import mock

import support

from finances import api, away, relay
from finances.database import FinanceDB


class AwayTest(support.TempDirMixin, unittest.TestCase):
    def setUp(self):
        super().setUp()
        self.db = self.tmp_path("a.db")
        with FinanceDB(self.db) as db:
            db.upsert_transactions([support.txn("2026-01-05", 4.5, "SQ *CAFE")])
        self.store = self.tmp_path("relay")
        self.httpd = relay.make_server("127.0.0.1", 0, self.store, viewer=self.tmp_path("none"))
        self.port = self.httpd.server_address[1]
        self.relay = f"http://127.0.0.1:{self.port}"
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
        self.addCleanup(self.httpd.server_close)
        self.addCleanup(self.httpd.shutdown)
        api._phone["store"] = self.db
        self.addCleanup(api._away.update, secret="", relay="", sent_at="", sent_mtime=0.0, error="")

    def req(self, method, path, body=None, token=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        conn.request(method, path, body=body, headers=headers)
        res = conn.getresponse()
        data = res.read()
        conn.close()
        return res.status, data

    # -- the seal ---------------------------------------------------------
    def test_a_secret_always_stands_for_the_same_three_things(self):
        s = away.new_secret()
        a, b = away.derive(s), away.derive(s)
        self.assertEqual(a, b)
        self.assertEqual(len(a["key"]), 32)
        self.assertNotEqual(a["id"], a["write"])
        self.assertNotEqual(away.derive(away.new_secret())["id"], a["id"])
        with self.assertRaises(ValueError):
            away.derive("short")

    def test_known_answer_so_the_phone_and_the_page_derive_the_same(self):
        # The iOS app and the web page compute these themselves; this pins them.
        parts = away.derive("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8")
        self.assertEqual(parts["id"], KNOWN["id"])
        self.assertEqual(parts["write"], KNOWN["write"])
        self.assertEqual(parts["key"].hex(), KNOWN["key"])

    def test_what_is_sealed_opens_only_with_the_key(self):
        key = away.derive(away.new_secret())["key"]
        blob = away.seal({"summary": {"spent": 4.5}}, key, as_of="2026-01-06T00:00:00Z")
        self.assertNotIn(b"spent", blob)
        opened = away.unseal(blob, key)
        self.assertEqual(opened["files"]["summary"], {"spent": 4.5})
        self.assertEqual(opened["asOf"], "2026-01-06T00:00:00Z")
        with self.assertRaises(Exception):
            away.unseal(blob, away.derive(away.new_secret())["key"])
        with self.assertRaises(Exception):
            away.unseal(blob[:-1] + bytes([blob[-1] ^ 1]), key)

    def test_the_copy_holds_what_the_read_only_view_asks_for(self):
        files = away.snapshot(self.db)
        for name in ("summary", "months", "categories", "needs", "networth", "payments"):
            self.assertIn(name, files)
        self.assertEqual(len(files["transactions"]["transactions"]), 1)

    # -- the relay --------------------------------------------------------
    def test_the_relay_holds_only_what_it_cannot_read(self):
        secret = away.new_secret()
        away.publish(self.db, self.relay, secret)
        parts = away.derive(secret)
        status, blob = self.req("GET", f"/b/{parts['id']}")
        self.assertEqual(status, 200)
        self.assertNotIn(b"CAFE", blob)
        on_disk = b"".join(open(os.path.join(self.store, f), "rb").read()
                           for f in os.listdir(self.store))
        self.assertNotIn(b"CAFE", on_disk)
        self.assertNotIn(parts["write"].encode(), on_disk)
        rows = away.unseal(blob, parts["key"])["files"]["transactions"]["transactions"]
        self.assertEqual(rows[0]["description"], "SQ *CAFE")

    def test_only_the_first_writer_can_replace_or_delete(self):
        parts = away.derive(away.new_secret())
        path = f"/b/{parts['id']}"
        self.assertEqual(self.req("PUT", path, b"x" * 40, parts["write"])[0], 204)
        self.assertEqual(self.req("PUT", path, b"y" * 40, "someone-elses-token-000")[0], 403)
        self.assertEqual(self.req("PUT", path, b"y" * 40)[0], 403)
        self.assertEqual(self.req("DELETE", path, token="someone-elses-token-000")[0], 403)
        self.assertEqual(self.req("GET", path)[1], b"x" * 40)
        self.assertEqual(self.req("PUT", path, b"z" * 40, parts["write"])[0], 204)
        self.assertEqual(self.req("GET", path)[1], b"z" * 40)
        self.assertEqual(self.req("DELETE", path, token=parts["write"])[0], 204)
        self.assertEqual(self.req("GET", path)[0], 404)

    def test_the_relay_refuses_too_much_and_odd_paths(self):
        parts = away.derive(away.new_secret())
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        conn.putrequest("PUT", f"/b/{parts['id']}")
        conn.putheader("Authorization", f"Bearer {parts['write']}")
        conn.putheader("Content-Length", str(away.MAX_BYTES + 1))
        conn.endheaders()
        self.assertEqual(conn.getresponse().status, 413)
        conn.close()
        self.assertEqual(self.req("GET", "/b/../../etc/passwd")[0], 404)
        self.assertEqual(self.req("PUT", "/b/short", b"x" * 40, parts["write"])[0], 404)
        self.assertEqual(self.req("GET", "/api/summary")[0], 404)

    def test_old_copies_are_swept(self):
        secret = away.new_secret()
        away.publish(self.db, self.relay, secret)
        self.assertEqual(relay.sweep(self.store), 0)
        for f in os.listdir(self.store):
            os.utime(os.path.join(self.store, f), (1, 1))
        self.assertEqual(relay.sweep(self.store), 1)
        self.assertEqual(os.listdir(self.store), [])

    # -- the dashboard's switch ---------------------------------------------
    def test_on_sends_a_copy_and_off_takes_it_down(self):
        with mock.patch.dict(os.environ, {"FINANCES_RELAY": self.relay}):
            status = api.away_start(self.db)
        self.assertTrue(status["on"])
        self.assertTrue(status["url"].startswith(f"{self.relay}/#away="))
        secret = status["url"].split("#away=")[1]
        path = f"/b/{away.derive(secret)['id']}"
        self.assertEqual(self.req("GET", path)[0], 200)
        with FinanceDB(self.db) as db:
            self.assertEqual(db.get_setting(away.SETTING)["secret"], secret)

        # The same link after a restart.
        api._away.update(secret="", relay="")
        self.assertEqual(api.away_start(self.db)["url"], status["url"])

        self.assertFalse(api.away_stop()["on"])
        self.assertEqual(self.req("GET", path)[0], 404)
        with FinanceDB(self.db) as db:
            self.assertIsNone(db.get_setting(away.SETTING))

    def test_no_relay_says_so_and_keeps_nothing(self):
        with mock.patch.dict(os.environ, {"FINANCES_RELAY": ""}), \
             mock.patch.object(away, "DEFAULT_RELAY", ""):
            self.assertFalse(api.away_status()["available"])
            with self.assertRaisesRegex(ValueError, "relay"):
                api.away_start(self.db)

    def test_a_relay_that_is_down_is_an_error_and_nothing_is_kept(self):
        with mock.patch.dict(os.environ, {"FINANCES_RELAY": "http://127.0.0.1:9"}):
            with self.assertRaises(OSError):
                api.away_start(self.db)
        self.assertFalse(api.away_status()["on"])
        with FinanceDB(self.db) as db:
            self.assertIsNone(db.get_setting(away.SETTING))

    def test_the_phone_view_cannot_reach_the_switch(self):
        self.assertIn("/api/phone", api.PHONE_BLOCKED)


KNOWN = {"id": "i0-w_6u8-4KGGIIml-SzeA", "write": "-TeYHXkn5FPurYO-qe8FgNOlG822a1cq",
         "key": "efb8c62caa9201671f241a996d07492678c333a57de944d9438b26c29922ea56"}

if __name__ == "__main__":
    unittest.main()
