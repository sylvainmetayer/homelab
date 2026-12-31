"""Tests de log_alerts.py (rôle log_alerts), lancés par verify.yml du scénario.
À la main : copier ce fichier à côté de ansible/roles/log_alerts/files/log_alerts.py,
puis python3 -I -m unittest discover -s . -p 'test_*.py'.
"""

import json
import os
import tempfile
import time
import unittest
from unittest import mock

import log_alerts

RULES = [
    {"name": "a", "title": "A", "priority": 3, "query": "qa", "window_seconds": 300, "threshold": 1, "repeat_seconds": 3600},
    {"name": "b", "title": "B", "priority": 3, "query": "qb", "window_seconds": 300, "threshold": 1, "repeat_seconds": 3600},
]


class MainStateTest(unittest.TestCase):
    def test_state_is_saved_when_a_later_rule_crashes(self):
        rows = {"qa": [{"router": "h1", "n": "5"}], "qb": [{"router": "h2"}]}  # sans n : KeyError
        with tempfile.TemporaryDirectory() as directory:
            config = os.path.join(directory, "config.json")
            with open(config, "w", encoding="utf-8") as file:
                json.dump({"rules": RULES}, file)
            env = {"LOG_ALERTS_VL_PASSWORD": "x", "LOG_ALERTS_NTFY_TOKEN": "x", "STATE_DIRECTORY": directory}
            with mock.patch.object(log_alerts, "CONFIG_FILE", config), \
                    mock.patch.dict(os.environ, env), \
                    mock.patch.object(log_alerts, "query_rows", lambda c, s, rule, now: rows[rule["query"]]), \
                    mock.patch.object(log_alerts, "publish") as publish:
                with self.assertRaises(KeyError):
                    log_alerts.main()
            publish.assert_called_once()
            with open(os.path.join(directory, "state.json"), encoding="utf-8") as file:
                self.assertEqual(list(json.load(file)), ["a|h1"])


class BoundedTest(unittest.TestCase):
    def test_what_does_not_fit_is_counted(self):
        self.assertEqual(log_alerts.bounded(["a", "b"]), "a\nb")
        lines = log_alerts.bounded([f"unité {n}" for n in range(25)]).splitlines()
        self.assertEqual((len(lines), lines[-1]), (21, "… et 5 de plus"))

    def test_long_lines_stay_under_the_limit_of_ntfy(self):
        text = log_alerts.bounded(["é" * 200] * 20)
        self.assertLess(len(text.encode()), 4096)
        self.assertIn("de plus", text)


def local(day, hour, minute):
    """Janvier 2026, heure locale : le 5 est un lundi."""
    return time.mktime((2026, 1, day, hour, minute, 0, 0, 0, -1))


WEEKLY = {
    "name": "u", "title": "U", "priority": 3, "query": "qu", "window_seconds": 57600,
    "last_line": r"^up: (?!à jour$)(.+)", "weekly_from": "Mon 10:15", "repeat_seconds": 518400,
}


def line(host, message, when="2026-01-05T07:00:00Z"):
    return {"host": host, "_msg": message, "_time": when}


class WeeklyTest(unittest.TestCase):
    def run_at(self, now, rows, state):
        with mock.patch.object(log_alerts, "query_rows", return_value=rows) as query, \
                mock.patch.object(log_alerts, "publish") as publish:
            delivered, errors = log_alerts.run({"rules": [WEEKLY]}, {}, state, now)
        self.assertEqual(errors, [])
        return query.called, [call.args[3] for call in publish.call_args_list]

    def test_before_the_moment_and_on_other_days_the_rule_is_not_judged(self):
        rows = [line("docker", "up: 1 mises à jour, 0 de sécurité")]
        for now in (local(5, 10, 14), local(4, 12, 0), local(6, 10, 15)):
            self.assertEqual(self.run_at(now, rows, {}), (False, []))

    def test_one_message_from_the_last_line_of_each_host_then_dedup(self):
        rows = [
            line("pve", "up: 2 mises à jour, 1 de sécurité", "2026-01-05T08:00:00Z"),
            line("pve", "up: 9 mises à jour, 0 de sécurité"),
            line("docker", "up: 5 mises à jour, 0 de sécurité"),
            line("pi", "up: 3 mises à jour, 0 de sécurité"),
            line("pi", "up: à jour", "2026-01-05T08:00:00Z"),
            line("flip", "down: apt-get update en échec"),
        ]
        state = {}
        self.assertEqual(self.run_at(local(5, 10, 15), rows, state), (True, [[
            "docker : 5 mises à jour, 0 de sécurité", "pve : 2 mises à jour, 1 de sécurité",
        ]]))
        self.assertEqual(self.run_at(local(5, 23, 55), rows, state), (True, []))
        # Le lundi suivant, la répétition de 6 jours est passée.
        self.assertEqual(len(self.run_at(local(12, 10, 15), rows, state)[1]), 1)

    def test_a_silent_host_is_named(self):
        rows = [line("pi", "up: à jour"), line("flip", "down: apt-get update en échec")]
        with mock.patch.dict(WEEKLY, expect_hosts=["pi", "flip", "pve"]):
            self.assertEqual(self.run_at(local(5, 10, 15), rows, {}), (True, [["pve : aucun bilan reçu"]]))

    def test_all_up_to_date_sends_nothing(self):
        self.assertEqual(self.run_at(local(5, 10, 15), [line("pi", "up: à jour")], {}), (True, []))

