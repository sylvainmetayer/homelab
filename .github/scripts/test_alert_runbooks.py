"""Every runbook an alert links to exists (local.alert_runbooks, alerts.tf): a
renamed page would be a dead link on the day of the outage. Here rather than in
`tofu test`, which every edit of a runbook would then rerun."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "tofu/pangolin_config"


class AlertRunbooks(unittest.TestCase):
    def test_pages_exist(self):
        table = re.search(r"alert_runbooks = \[\n(.*?)\n  \]", (CONFIG / "notifications.tf").read_text(), re.S)
        pages = re.findall(r'\["[^"]+", "([^"]+)"\]', table[1])
        pages += re.findall(r'"runbooks/([a-z0-9-]+)/"', (CONFIG / "alerts.tf").read_text())
        self.assertGreater(len(pages), 10)
        self.assertEqual([p for p in pages if not (ROOT / f"docs/runbooks/{p}.md").is_file()], [])


if __name__ == "__main__":
    unittest.main()
