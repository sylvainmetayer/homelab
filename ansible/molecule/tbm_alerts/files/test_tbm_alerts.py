"""tbm_alerts.py : ce qui sonne, une seule fois, et ce que devient une panne du flux."""

import contextlib
import http.client
import io
import os
import tempfile
import unittest
from unittest import mock

import tbm_alerts as tbm

NOW = 1798380000  # 27/12/2026 14:00 UTC
LINES = {"L31": "Bus 31", "L60": "Tram B"}
CONFIG = {"url": "https://tbm.example/gm.json", "account_key": "k", "lines": LINES,
          "ntfy_url": "https://ntfy.example", "ntfy_topic": "scripts"}


def message(number, lines=("L31",), channel="Perturbation", until="2027-01-01T00:00:00Z", title="Travaux", detail="Déviée"):
    return {
        "InfoMessageIdentifier": {"value": f"m{number}"},
        "InfoChannelRef": {"value": channel},
        "ValidUntilTime": until,
        "Content": {
            "LineRef": [{"value": line} for line in lines],
            "Message": [{"MessageType": "shortMessage", "MessageText": {"value": title}},
                        {"MessageType": "longMessage", "MessageText": {"value": detail}}],
        },
    }


def feed(*messages):
    return {"Siri": {"ServiceDelivery": {"GeneralMessageDelivery": [{"GeneralMessage": list(messages)}]}}}


class Tbm(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.state = os.path.join(folder.name, "state.json")

    def play(self, reply, now=NOW, ntfy=None):
        """(code de sortie, messages publiés)."""
        sent = []

        def call(url, headers=None, body=None):
            if body is None:
                if isinstance(reply, Exception):
                    raise reply
                return reply
            if ntfy:
                raise ntfy
            self.assertEqual((url, headers), ("https://ntfy.example/", {"Authorization": "Bearer t"}))
            sent.append(body)
            return {}

        quiet = io.StringIO()
        with mock.patch.object(tbm, "call", call), contextlib.redirect_stdout(quiet), contextlib.redirect_stderr(quiet):
            return tbm.run(CONFIG, "t", self.state, now), sent

    def test_followed_lines_only_and_once(self):
        reply = feed(message(1), message(2, lines=("L99",)), message(3, channel="Information"),
                     message(4, until="2026-12-27T00:00:00Z"), message(5, lines=("L60", "L99"), title="Fête", detail=""))
        code, sent = self.play(reply)
        self.assertEqual(code, 0)
        self.assertEqual([(s["title"], s["message"], s["topic"]) for s in sent],
                         [("TBM : Bus 31, Tram B", "Bus 31 : Travaux\nDéviée\n\nTram B : Fête", "scripts")])
        self.assertEqual(self.play(reply, NOW + 600), (0, []))

    def test_one_malformed_message_does_not_hide_the_others(self):
        broken = message(2)
        del broken["InfoMessageIdentifier"]
        code, sent = self.play(feed(message(1), broken, message(3, title="Grève")))
        self.assertEqual(code, 0)
        self.assertEqual(len(sent), 1)
        self.assertIn("Grève", sent[0]["message"])
        # Plus d'illisibles que de lisibles : la perturbation lisible part quand même.
        self.assertIn("Neige", self.play(feed(broken, broken, message(4, title="Neige")), NOW + 600)[1][0]["message"])
        # Tous illisibles : c'est le flux qui a changé, comme avant.
        self.assertEqual(self.play(feed(broken), NOW + 90000), (1, []))

    def test_changed_text_rings_again(self):
        self.play(feed(message(1)))
        self.assertEqual(self.play(feed(message(1, detail="Fin avancée")))[1][0]["message"], "Bus 31 : Travaux\nFin avancée")

    def test_another_followed_line_rings_again(self):
        self.play(feed(message(1)))
        self.assertEqual(self.play(feed(message(1, lines=("L31", "L60"))))[1][0]["title"], "TBM : Bus 31, Tram B")

    def test_message_back_after_a_gap_stays_quiet(self):
        self.play(feed(message(1)))
        self.play(feed(), NOW + 86400)
        self.assertEqual(self.play(feed(message(1)), NOW + 2 * 86400), (0, []))

    def test_many_messages_keep_the_titles_and_fit(self):
        self.assertEqual(self.play(feed(*[message(i, detail="x" * 900) for i in range(4)]))[1][0]["message"],
                         "\n\n".join(["Bus 31 : Travaux"] * 4))
        long = self.play(feed(*[message(i, title=f"T{i}", detail="y" * 2000) for i in range(5, 8)]))[1][0]["message"]
        self.assertLessEqual(len(long), 3000)
        self.assertEqual([part.splitlines()[0] for part in long.split("\n\n")], [f"Bus 31 : T{i}" for i in range(5, 8)])

    def test_failed_delivery_is_tried_again(self):
        reply, down = feed(message(1)), OSError("coupé")
        with self.assertRaises(OSError):
            self.play(reply, ntfy=down)
        self.assertEqual(len(self.play(feed(message(1)))[1]), 1)

    def test_feed_down_fails_only_after_a_day(self):
        self.play(feed(message(1)))
        for broken in (OSError("coupé"), http.client.IncompleteRead(b""), {"Siri": None}):
            self.assertEqual(self.play(broken, NOW + 3600), (0, []))
            self.assertEqual(self.play(broken, NOW + 86401), (1, []))
        self.assertEqual(self.play(feed(message(1)), NOW + 86402), (0, []))
        self.assertEqual(self.play(OSError(), NOW + 86403), (0, []))


if __name__ == "__main__":
    unittest.main()
