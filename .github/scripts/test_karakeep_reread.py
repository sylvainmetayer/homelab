"""Tests de ansible/roles/karakeep/files/karakeep_reread.py, sans réseau."""
import importlib.util
import io
import os
import unittest
import urllib.parse
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

spec = importlib.util.spec_from_file_location(
    "karakeep_reread", Path(__file__).resolve().parents[2] / "ansible/roles/karakeep/files/karakeep_reread.py")
kr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(kr)

ARGS = ["--api-url", "http://k.test", "--public-url", "https://keep.test", "--ntfy-url", "https://ntfy.test", "--topic", "scripts"]


def link(number, **content):
    return {"id": f"id{number}", "createdAt": f"2025-01-{number:02d}T10:00:00.000Z", "title": None,
            "content": {"type": "link", "url": f"https://www.site{number}.test/a", "title": f"Titre {number}", **content}}


class RereadTest(unittest.TestCase):
    def run_with(self, pages, *extra):
        """Karakeep rend `pages` l'une après l'autre ; retourne les URL lues, le message ntfy et la sortie."""
        read, sent = [], []

        def call(url, token, body=None):
            if body is not None:
                sent.append((url, token, body))
                return {}
            read.append((url, token))
            return pages[len(read) - 1]

        out = io.StringIO()
        with mock.patch.object(kr, "call", call), mock.patch.dict(os.environ, KARAKEEP_API_KEY="kk", NTFY_TOKEN="nt"), redirect_stdout(out):
            kr.main([*ARGS, *extra])
        return read, sent, out.getvalue()

    def test_three_links_among_the_oldest_unarchived(self):
        note = {"id": "n", "createdAt": "2025-01-01T00:00:00.000Z", "content": {"type": "text", "text": "x"}}
        read, sent, _ = self.run_with(
            [{"bookmarks": [note, link(1), link(2)], "nextCursor": "c+1"},
             {"bookmarks": [link(3), link(4), link(5)], "nextCursor": "c2"}], "--pool", "4")
        queries = [dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(url).query)) for url, _ in read]
        self.assertEqual((queries[0]["archived"], queries[0]["sortOrder"]), ("false", "asc"))
        self.assertEqual([q.get("cursor") for q in queries], [None, "c+1"])
        self.assertEqual({token for _, token in read}, {"kk"})
        (url, token, body), = sent
        self.assertEqual((url, token, body["topic"]), ("https://ntfy.test/", "nt", "scripts"))
        pages = [a["url"] for a in body["actions"]]
        self.assertEqual(len(set(pages)), 3)
        self.assertEqual(pages, sorted(pages))
        self.assertLessEqual(set(pages), {f"https://keep.test/dashboard/preview/id{n}" for n in (1, 2, 3, 4)})

    def test_fewer_links_than_three(self):
        _, sent, _ = self.run_with([{"bookmarks": [link(7)], "nextCursor": None}])
        self.assertEqual(sent[0][2]["message"], "1. Titre 7\n   site7.test, gardé le 07/01/2025")

    def test_nothing_is_sent_when_empty_or_dry(self):
        self.assertEqual(self.run_with([{"bookmarks": [], "nextCursor": None}])[1], [])
        _, sent, out = self.run_with([{"bookmarks": [link(1)], "nextCursor": None}], "--dry-run")
        self.assertEqual(sent, [])
        self.assertNotIn("Titre", out)

    def test_a_link_without_title_nor_url_still_reads(self):
        self.assertEqual(kr.describe(link(1, title=None)), ("site1.test", "site1.test, gardé le 01/01/2025"))
        self.assertEqual(kr.describe(link(1, title=None, url=None)), ("Sans titre", "gardé le 01/01/2025"))
        self.assertEqual(len(kr.describe(link(1, title="a " * 90))[0]), 90)


if __name__ == "__main__":
    unittest.main()
