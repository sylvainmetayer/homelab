"""Tests of deploy_window.py and of the crons that reopen the window
(Lint workflow: python -I -m unittest discover -s .github/scripts -p 'test_*.py')."""

import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

import yaml

from deploy_window import PARIS, is_open

WORKFLOW = Path(__file__).parent.parent / "workflows" / "deploy-docker-app.yaml"


def utc(*args):
    return datetime(*args, tzinfo=timezone.utc)


class WindowTest(unittest.TestCase):
    def test_winter_bounds(self):  # CET = UTC+1
        self.assertFalse(is_open(utc(2026, 1, 15, 6, 59), "push"))  # 07:59
        self.assertTrue(is_open(utc(2026, 1, 15, 7, 0), "push"))  # 08:00
        self.assertTrue(is_open(utc(2026, 1, 15, 17, 59), "push"))  # 18:59
        self.assertFalse(is_open(utc(2026, 1, 15, 18, 0), "push"))  # 19:00

    def test_summer_bounds(self):  # CEST = UTC+2
        self.assertFalse(is_open(utc(2026, 7, 15, 5, 59), "push"))  # 07:59
        self.assertTrue(is_open(utc(2026, 7, 15, 6, 0), "push"))  # 08:00
        self.assertTrue(is_open(utc(2026, 7, 15, 16, 59), "push"))  # 18:59
        self.assertFalse(is_open(utc(2026, 7, 15, 17, 0), "push"))  # 19:00

    def test_dst_change_days(self):
        # 2026-03-29: CET -> CEST at 01:00 UTC; 2026-10-25: CEST -> CET.
        self.assertFalse(is_open(utc(2026, 3, 29, 5, 59), "push"))
        self.assertTrue(is_open(utc(2026, 3, 29, 6, 0), "push"))
        self.assertFalse(is_open(utc(2026, 10, 25, 6, 59), "push"))
        self.assertTrue(is_open(utc(2026, 10, 25, 7, 0), "push"))

    def test_weekend_is_like_a_weekday(self):
        self.assertFalse(is_open(utc(2026, 11, 7, 20, 0), "push"))  # Saturday 21:00
        self.assertTrue(is_open(utc(2026, 11, 8, 10, 0), "push"))  # Sunday 11:00

    def test_dispatch_is_always_open(self):
        self.assertTrue(is_open(utc(2026, 1, 15, 2, 0), "workflow_dispatch"))
        self.assertFalse(is_open(utc(2026, 1, 15, 2, 0), "schedule"))


class CronTest(unittest.TestCase):
    """Nothing is lost only if, every day, a scheduled run lands inside the
    window: it deploys what the night held back."""

    @classmethod
    def setUpClass(cls):
        doc = yaml.safe_load(WORKFLOW.read_text())
        cls.crons = [s["cron"] for s in doc[True]["schedule"]]  # YAML reads `on` as True

    def slots(self):
        for cron in self.crons:
            minute, hours, *rest = cron.split()
            self.assertEqual(rest, ["*", "*", "*"], "daily crons only")
            for h in hours.split(","):
                yield int(h), int(minute)

    def test_every_day_has_an_open_slot(self):
        day = utc(2026, 1, 1)
        while day.year < 2032:
            opened = [h for h, m in self.slots() if is_open(day.replace(hour=h, minute=m), "schedule")]
            self.assertTrue(opened, f"no cron lands in the window on {day:%Y-%m-%d}")
            day += timedelta(days=1)

    def test_catch_up_does_not_read_a_push_only_field(self):
        # A schedule event has no `after`: reading it would empty the catch-up.
        self.assertNotIn("github.event.after", WORKFLOW.read_text())

    def test_dispatch_without_tags_catches_main_up(self):
        # Only a dispatch with forced tags skips the diff; without tags it is
        # a catch-up like schedule (ci.md), not a green "nothing to deploy".
        steps = yaml.safe_load(WORKFLOW.read_text())["jobs"]["deploy"]["steps"]
        step = next(s for s in steps if s.get("name") == "Determine changed files")
        self.assertIn("INPUT_TAGS", step["env"])
        self.assertIn('"$EVENT_NAME" = "workflow_dispatch" ] && [ -n "$INPUT_TAGS"', step["run"])
        self.assertIn('"$EVENT_NAME" != "push"', step["run"])

    def test_a_crash_is_not_a_closed_window(self):
        # An uncaught exception exits 1: "closed" has a code of its own.
        script = Path(__file__).parent / "deploy_window.py"
        self.assertIn("sys.exit(0 if ok else 3)", script.read_text())
        self.assertIn('[ "$rc" -eq 3 ] ||', WORKFLOW.read_text())

    def test_a_moved_file_also_redeploys_what_it_left(self):
        for line in WORKFLOW.read_text().splitlines():
            if "--name-only" in line:
                self.assertEqual(line.count("--name-only"), line.count("--no-renames"), line)

    def test_jobs_have_a_timeout(self):
        for name, job in yaml.safe_load(WORKFLOW.read_text())["jobs"].items():
            self.assertIn("timeout-minutes", job, name)

    def test_a_cron_hits_the_opening_summer_and_winter(self):
        for d in (utc(2026, 1, 15), utc(2026, 7, 15)):
            hours = [d.replace(hour=h, minute=m).astimezone(PARIS).hour for h, m in self.slots()]
            self.assertIn(8, hours)


if __name__ == "__main__":
    unittest.main()
