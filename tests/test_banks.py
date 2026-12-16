"""
Banks: one file per bank, a made-up statement per bank, and the scrambled
layout people attach when their bank does not read.

Every layout in tests/fixtures/banks/ is invented by hand (see its header). Each
one is rendered to a PDF and parsed the way a real statement is: it has to be
read as its bank, find the number of transactions its header says, and
reconcile against its own printed totals.
"""

from __future__ import annotations

import glob
import io
import os
import random
import re
import unittest
from contextlib import redirect_stdout

import support

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "banks")
LAYOUTS = sorted(glob.glob(os.path.join(FIXTURES, "*.txt")))
# Layouts from banks with no file: what a newcomer's first statement looks like.
SHAPES = sorted(glob.glob(os.path.join(os.path.dirname(FIXTURES), "shapes", "*.txt")))

if support.has_pdfplumber():
    from finances import banks, layout, parse


@unittest.skipUnless(support.has_pdfplumber(), "pdfplumber is not installed")
class BankFilesTest(unittest.TestCase):
    def test_every_bank_file_is_well_formed(self):
        names, allowed = set(), {"name", "statements", "investments", "notes", "guide", "slug"}
        for b in banks.load():
            with self.subTest(bank=b["slug"]):
                self.assertTrue(b.get("name"))
                self.assertNotIn(b["name"], names, "two files name the same bank")
                names.add(b["name"])
                self.assertLessEqual(set(b), allowed, "unknown keys")
                self.assertTrue(b.get("statements") or b.get("investments") or b.get("guide"))
                for key in ("statements", "investments"):
                    if b.get(key):
                        re.compile(b[key])
                        # Searched in lowercased text, so an uppercase letter never matches.
                        self.assertEqual(re.sub(r"\\.", "", b[key]),
                                         re.sub(r"\\.", "", b[key]).lower())
                if b.get("guide"):
                    self.assertLessEqual(set(b["guide"]), set(banks.GUIDE_KEYS))
                    self.assertTrue(b["guide"].get("url", "").startswith("https://"))

    def test_the_parser_reads_its_bank_list_from_the_files(self):
        self.assertEqual(parse.ISSUERS, banks.issuers())
        self.assertEqual(parse.detect_issuer("statement from americanexpress.com"), "Amex")
        self.assertEqual(parse.detect_issuer("Visit capitalone.com"), "Capital One")
        self.assertEqual(parse.investment_issuer("Fidelity Brokerage Services"), "Fidelity")

    def test_guides_come_from_the_same_files(self):
        from finances import sources
        g = sources.guide("Chase")
        self.assertEqual(g["bank"], "Chase")
        self.assertTrue(g["steps"])


@unittest.skipUnless(support.has_pdfplumber(), "pdfplumber is not installed")
class FixturesTest(unittest.TestCase):
    def test_there_are_fixtures(self):
        self.assertGreaterEqual(len(LAYOUTS), 5)

    def test_every_fixture_is_read_as_its_bank_and_reconciles(self):
        known = {b["name"] for b in banks.load()}
        for path in LAYOUTS:
            with self.subTest(fixture=os.path.basename(path)):
                with open(path, encoding="utf-8") as fh:
                    text = fh.read()
                want = layout.header(text)
                self.assertIn(want.get("bank"), known, "the header names a bank with no file")
                self.assertTrue(want.get("transactions", "").isdigit())
                r = layout.check(text, path)
                self.assertEqual(r["problems"], [])
                for t in r["txns"]:
                    self.assertTrue(t.description.strip(), "a row with no description")

    def test_a_spaced_sign_stays_with_the_amount(self):
        """Capital One prints "- $640.00". The minus belongs to the amount.

        It was left on the description ("CAPITAL ONE ONLINE PYMT -") while the
        amount was already -640.00.
        """
        path = os.path.join(FIXTURES, "capital-one.txt")
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        r = layout.check(text, path)
        amounts = {t.description: t.amount for t in r["txns"]}
        self.assertEqual(amounts["CAPITAL ONE ONLINE PYMT"], -640.00)
        self.assertNotIn("CAPITAL ONE ONLINE PYMT -", amounts)
        self.assertEqual(amounts["SQ *CORNER BAKERY Portland OR"], 9.75)
        # The same word before a charge ("+ $9.75") is the amount's sign too.
        self.assertIn("SQ *CORNER BAKERY", text)
        plus = text.replace("$9.75", "+ $9.75", 1)
        baked = {t.description: t.amount for t in layout.parse_layout(plus, path)[0]}
        self.assertEqual(baked["SQ *CORNER BAKERY Portland OR"], 9.75)
        self.assertFalse(any(d.endswith(" +") or d == "+" for d in baked))

    def test_daily_cash_is_not_the_amount_or_part_of_the_name(self):
        """Apple Card prints "2%  $0.60  $30.00": a rate, a reward, the charge.

        The reward was read as the purchase, and the rate stayed on the name.
        """
        path = os.path.join(FIXTURES, "apple-card.txt")
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        want = {"ACH DEPOSIT INTERNET TRANSFER": -64.00, "FERN AND PEPPER MARKET": 30.00,
                "LAGOON BAKERY": 15.00, "QUARTZ HILL SUPPLY": 55.00}
        self.assertEqual({t.description: t.amount for t in layout.check(text, path)["txns"]}, want)
        # The table runs on to a page that does not repeat its heading.
        row = "        06/18/2026     QUARTZ HILL SUPPLY"
        self.assertIn(row, text)
        later = text.replace(row, f"{layout.PAGE_BREAK}\n{row}", 1)
        self.assertEqual({t.description: t.amount for t in layout.parse_layout(later, path)[0]}, want)

    def test_fixtures_are_named_after_their_bank(self):
        slugs = {b["name"]: b["slug"] for b in banks.load()}
        for path in LAYOUTS:
            with open(path, encoding="utf-8") as fh:
                bank = layout.header(fh.read())["bank"]
            self.assertTrue(os.path.basename(path).startswith(slugs[bank]),
                            f"{os.path.basename(path)} should start with {slugs[bank]}")


def lines(text: str) -> list[str]:
    """A layout's text lines; blank lines are spacing and do not survive a PDF."""
    return [ln for page in layout.body_pages(text) for ln in page + [layout.PAGE_BREAK] if ln]


@unittest.skipUnless(support.has_pdfplumber(), "pdfplumber is not installed")
class LayoutTest(support.TempDirMixin, unittest.TestCase):
    def amex(self) -> str:
        with open(os.path.join(FIXTURES, "amex.txt"), encoding="utf-8") as fh:
            return fh.read()

    def pdf(self, text: str, name: str = "statement.pdf") -> str:
        path = os.path.join(self.tmpdir, name)
        with open(path, "wb") as fh:
            fh.write(layout.to_pdf(text))
        return path

    def test_a_pdf_turns_back_into_the_same_layout(self):
        text = self.amex()
        again = layout.from_pdf(self.pdf(text), scramble=False)
        self.assertEqual(lines(again), lines(text))

    def test_scrambling_keeps_the_layout_and_drops_the_details(self):
        path = self.pdf(self.amex())
        out = layout.from_pdf(path, rng=random.Random(3))
        body = "\n".join("\n".join(p) for p in layout.body_pages(out))
        for secret in ("Jordan", "JORDAN", "Example Street", "BLUE BOTTLE", "NETFLIX",
                       "1,204.18", "54.31", "41005"):
            self.assertNotIn(secret, body)
        for kept in ("American Express", "Previous Balance", "New Balance",
                     "Payments/Credits", "03/12/26", "03/15/26*"):
            self.assertIn(kept, body)
        # Same columns, same rows read, same bank: only the content changed.
        self.assertEqual([len(ln) for ln in lines(out)], [len(ln) for ln in lines(self.amex())])
        r = layout.check(out, path)
        self.assertEqual((r["bank"], r["transactions"]), ("Amex", 7))

    def test_a_repeated_value_is_scrambled_the_same_way(self):
        out = layout.from_pdf(self.pdf(self.amex()), rng=random.Random(5))
        prev = next(ln for ln in lines(out) if "Previous Balance" in ln).split()[-1]
        paid = next(ln for ln in lines(out) if "Payments/Credits" in ln).split()[-1]
        self.assertEqual("-" + prev, paid)

    def test_the_header_says_what_was_read(self):
        out = layout.from_pdf(self.pdf(self.amex()), rng=random.Random(1))
        h = layout.header(out)
        self.assertEqual(h["bank"], "Amex")
        self.assertEqual(h["transactions"], "7")
        self.assertEqual(h["verdict on the original"], "reconciles")
        self.assertIn("new_balance", h["summary figures found"])

    def test_report_bank_writes_a_file_and_check_reads_it(self):
        src = self.pdf(self.amex(), "Amex-March.pdf")
        out = os.path.join(self.tmpdir, "layout.txt")
        with redirect_stdout(io.StringIO()) as buf:
            self.assertEqual(layout.main([src, "-o", out]), 0)
        self.assertIn("Amex: 7 transactions read, reconciles", buf.getvalue())
        with redirect_stdout(io.StringIO()):
            # Scrambled amounts no longer add up, which --check reports.
            self.assertEqual(layout.main(["--check", out]), 1)
            self.assertEqual(layout.main(["--check", os.path.join(FIXTURES, "amex.txt")]), 0)


def shape(name: str) -> str:
    with open(os.path.join(os.path.dirname(FIXTURES), "shapes", name), encoding="utf-8") as fh:
        return fh.read()


def signs(r) -> str:
    return "".join("+" if t.amount > 0 else "-" for t in r["txns"])


@unittest.skipUnless(support.has_pdfplumber(), "pdfplumber is not installed")
class UnknownBankShapesTest(unittest.TestCase):
    """Statements from banks the parser has no file for still have to read.

    Each layout prints both a money-in and a money-out total, so reconciling
    proves every line's sign, not only the count.
    """

    def test_every_shape_reconciles_on_both_totals(self):
        self.assertGreaterEqual(len(SHAPES), 4)
        for path in SHAPES:
            with self.subTest(shape=os.path.basename(path)):
                with open(path, encoding="utf-8") as fh:
                    r = layout.check(fh.read(), path)
                self.assertEqual(r["problems"], [])
                st = r["statement"]
                self.assertIsNotNone(st.purchases)
                self.assertIsNotNone(st.payments)

    def test_separate_money_in_and_out_columns_give_the_sign(self):
        # Unsigned figures, mostly money out: the old balance vote called the
        # whole statement "card style" and made the salary a charge.
        r = layout.check(shape("uk-money-in-money-out.txt"))
        self.assertEqual(signs(r), "+-+++")
        st = r["statement"]
        self.assertEqual((st.previous_balance, st.new_balance), (850.0, 2518.8))

    def test_a_bank_printing_withdrawals_negative_is_read_its_way(self):
        r = layout.check(shape("bank-negative-withdrawals.txt"))
        self.assertEqual(signs(r), "-+++")
        self.assertEqual(r["statement"].previous_balance, 1000.0)

    def test_the_printed_convention_needs_both_totals_to_agree(self):
        # Change the money-in total: flipping the signs would still match money
        # out, but one total is not enough to re-read a whole statement.
        text = shape("bank-negative-withdrawals.txt").replace(
            "Deposits and other additions                             2,000.00",
            "Deposits and other additions                             2,100.00")
        r = layout.check(text)
        self.assertEqual(signs(r), "----")
        self.assertNotEqual(r["statement"].reconciled, 1)

    def test_a_card_refund_printed_negative_stays_a_refund(self):
        # Signs that already reconcile are never re-read.
        r = layout.check(shape("card-credit-marked-cr.txt"))
        self.assertEqual(signs(r), "-+++")
        self.assertEqual(r["statement"].payments, -420.0)


if __name__ == "__main__":
    unittest.main()
