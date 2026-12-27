"""Tests of the content checks of restore_test.py ("expected_tables" of
.github/restore-test/apps.json; Lint workflow:
python -I -m unittest discover -s .github/scripts -p 'test_*.py')."""
import json
import pathlib
import re
import shutil
import sqlite3
import subprocess
import tempfile
import unittest
from unittest import mock

import restore_test as rt

MANIFEST = json.loads((pathlib.Path(__file__).parents[1] / "restore-test" / "apps.json").read_text())
ENTRY = {"expected_tables": {"festival": ["edition"]}}


class IsDatabase(unittest.TestCase):
    def test_dump_by_its_name(self):
        self.assertTrue(rt.is_database("festival", "festival"))

    def test_sqlite_copy_by_its_file_name(self):
        self.assertTrue(rt.is_database("db.sqlite", "opt_apps_papra_app-data_db_db.sqlite"))

    def test_another_file_ending_alike_is_not_it(self):
        self.assertFalse(rt.is_database("db.sqlite", "opt_apps_papra_app-data_db_tasks.sqlite"))
        self.assertFalse(rt.is_database("db.db", "srv_data_foodb.db"))


class CheckExpectedPresent(unittest.TestCase):
    def test_present(self):
        rt.check_expected_present(ENTRY, ["festival"])

    def test_no_expected_tables(self):
        rt.check_expected_present({}, [])

    def test_second_database_of_a_kind_gone_fails(self):
        entry = {"expected_tables": {"festival": ["edition"], "keycloak": ["realm"]}}
        with self.assertRaisesRegex(rt.RestoreError, "keycloak : base de expected_tables absente"):
            rt.check_expected_present(entry, ["festival"])

    def test_one_of_two_sqlite_files_gone_fails(self):
        entry = {"expected_tables": {"data.db": ["users"]}}
        with self.assertRaisesRegex(rt.RestoreError, "data.db"):
            rt.check_expected_present(entry, ["srv_beszel_auxiliary.db"])


class CheckContent(unittest.TestCase):
    def test_expected_table_with_rows_passes_and_reports_counts(self):
        report = rt.check_content(ENTRY, "festival", "pg", {"edition": True, "autre": False})
        self.assertEqual(report, "pg : 2 tables, 1 non vides")

    def test_expected_table_missing_fails(self):
        with self.assertRaisesRegex(rt.RestoreError, "attendue absente \\(edition\\)"):
            rt.check_content(ENTRY, "festival", "pg", {"autre": True})

    def test_expected_table_empty_fails_even_if_another_has_rows(self):
        with self.assertRaisesRegex(rt.RestoreError, "attendue vide \\(edition\\)"):
            rt.check_content(ENTRY, "festival", "pg", {"edition": False, "autre": True})

    def test_no_table_fails(self):
        with self.assertRaisesRegex(rt.RestoreError, "aucune table"):
            rt.check_content({}, "x", "pg", {})

    def test_schema_without_any_row_fails(self):
        with self.assertRaisesRegex(rt.RestoreError, "aucune ligne"):
            rt.check_content({}, "x", "pg", {"a": False, "b": False})

    def test_allow_empty_covers_that_database_only(self):
        entry = {"allow_empty_databases": ["queue.db"]}
        rt.check_content(entry, "srv_queue.db", "s", {})
        rt.check_content(entry, "srv_queue.db", "s", {"tasks": False})
        with self.assertRaises(rt.RestoreError):
            rt.check_content(entry, "srv_db.db", "s", {"a": False})

    def test_allow_empty_does_not_waive_expected_tables(self):
        entry = {**ENTRY, "allow_empty_databases": ["festival"]}
        with self.assertRaisesRegex(rt.RestoreError, "attendue absente"):
            rt.check_content(entry, "festival", "pg", {})


class TablesWithRows(unittest.TestCase):
    def test_no_table_runs_no_query(self):
        query = mock.Mock()
        self.assertEqual(rt.tables_with_rows(query, {}), {})
        query.assert_not_called()

    def test_one_statement_mapped_back_to_the_names(self):
        query = mock.Mock(return_value="1\n")
        found = rt.tables_with_rows(query, {"b": '"b"', "a": '"a"'})
        self.assertEqual(found, {"a": False, "b": True})
        query.assert_called_once()

    def test_identifiers_are_quoted(self):
        self.assertEqual(rt.quoted("user"), '"user"')
        self.assertEqual(rt.quoted('a"b'), '"a""b"')
        self.assertEqual(rt.quoted("a`b", "`"), "`a``b`")


@unittest.skipUnless(shutil.which("sqlite3"), "sqlite3 absent")
class CheckSqlite(unittest.TestCase):
    def test_reads_rows_and_leaves_out_the_engine_tables(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "copy.db"
            with sqlite3.connect(path) as db:
                db.executescript('create table "user" (id integer primary key autoincrement);'
                                 'create table vide (id integer);'
                                 'insert into "user" default values;')
            with mock.patch("builtins.print"):
                self.assertEqual(rt.check_sqlite(path, "s"), {"user": True, "vide": False})


class Quiet(unittest.TestCase):
    def test_sqlite_queries_do_not_show_in_the_log(self):
        outputs = [subprocess.CompletedProcess([], 0, stdout=text, stderr="") for text in ("ok\n", "user\n", "0\n")]
        with mock.patch("subprocess.run", side_effect=outputs), mock.patch("builtins.print") as printed:
            self.assertEqual(rt.check_sqlite("/srv/secret_path.db", "s"), {"user": True})
        self.assertNotIn("secret_path", " ".join(str(arg) for c in printed.call_args_list for arg in c.args))


def fake_engine(listing, filled):
    """subprocess.run of a throwaway database: the SQL statements it received
    go in the returned list."""
    statements = []

    def fake_run(args, **_):
        stdout = ""
        sql = args[-1]
        if "UPTIME" in sql:
            stdout = "60\n"
        elif "pg_class" in sql or "information_schema.tables" in sql:
            stdout = listing
        elif "exists" in sql:
            statements.append(sql)
            stdout = filled
        return subprocess.CompletedProcess(args, 0, stdout=stdout, stderr="")
    return fake_run, statements


class RestoreEngines(unittest.TestCase):
    def shown(self, printed):
        return " ".join(str(arg) for c in printed.call_args_list for arg in c.args)

    def test_postgresql_names_a_table_outside_public_with_its_schema(self):
        fake_run, statements = fake_engine("public\tuser\naudit\tlog\n", "1\n")
        with mock.patch("subprocess.run", fake_run), mock.patch("builtins.print") as printed:
            content = rt.restore_postgresql("postgres:18", "immich", "/tmp/dump")
        self.assertEqual(content, {"audit.log": False, "user": True})
        self.assertIn('"public"."user"', statements[0])
        self.assertIn('"audit"."log"', statements[0])
        self.assertEqual(len(statements), 1)
        self.assertNotIn("audit", self.shown(printed))

    def test_postgresql_without_a_table_asks_nothing_more(self):
        fake_run, statements = fake_engine("", "")
        with mock.patch("subprocess.run", fake_run), mock.patch("builtins.print"):
            self.assertEqual(rt.restore_postgresql("postgres:18", "x", "/tmp/dump"), {})
        self.assertEqual(statements, [])

    def test_mysql_reads_each_table_of_the_listing(self):
        fake_run, statements = fake_engine("oc_a\noc b\n", "0\n")
        with tempfile.NamedTemporaryFile("w") as dump, mock.patch("subprocess.run", fake_run), \
                mock.patch("builtins.print") as printed:
            content = rt.restore_mysql("mariadb:12", "nextcloud", dump.name)
        self.assertEqual(content, {"oc b": True, "oc_a": False})
        self.assertIn("`nextcloud`.`oc b`", statements[0])
        self.assertNotIn("oc_a", self.shown(printed))


class RestoreDumpFile(unittest.TestCase):
    """The "dump_file" of an entry: a custom-format file of the archive, replayed like a dump."""
    ENTRY = {"host": "flip", "repo": "openpost", "role": "openpost", "databases": [],
             "dump_file": {"path": "opt/apps/openpost/data/backup/openpost.dump", "name": "openpost",
                           "image_role": "mediamanager"},
             "expected_tables": {"openpost": ["users"]}}

    def run_restore(self, files):
        listing = "".join(f"- {size} {path}\0" for size, path in files)
        archive = {"name": "a", "time": "2999-01-01T00:00:00"}
        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch.dict("os.environ", {"BORG_REPO_BASE": "ssh://x"}), \
                mock.patch.object(rt, "latest_archive", return_value=archive), \
                mock.patch.object(rt, "borg", return_value=subprocess.CompletedProcess([], 0, listing, "")) as borg, \
                mock.patch.object(rt, "role_image", return_value="postgres:17") as image, \
                mock.patch.object(rt, "restore_postgresql", return_value={"users": True}) as replay, \
                mock.patch("builtins.print"):
            return rt.restore(self.ENTRY, pathlib.Path(tmp)), borg, image, replay

    def test_dump_replayed_in_the_image_of_the_named_role(self):
        report, borg, image, replay = self.run_restore([(9, "opt/apps/openpost/data/backup/openpost.dump")])
        image.assert_called_once_with("mediamanager", "postgresql")
        self.assertEqual(replay.call_args.args[:2], ("postgres:17", "openpost"))
        self.assertIn("postgresql openpost : 1 tables, 1 non vides", report)
        self.assertIn("opt/apps/openpost/data/backup/openpost.dump", borg.call_args.args)

    def test_dump_missing_from_the_archive_fails(self):
        with self.assertRaisesRegex(rt.RestoreError, "dump_file absent"):
            self.run_restore([(9, "opt/apps/openpost/data/backup/other.txt")])


class CheckExpectedPath(unittest.TestCase):
    FILES = [(10, "opt/apps/immich/compose.yaml"), (5, "opt/apps/immich/library/upload/a.jpg")]

    def test_file_under_the_folder(self):
        rt.check_expected_path({"expected_path": "opt/apps/immich/library"}, self.FILES)

    def test_folder_missing_fails_though_other_files_exist(self):
        with self.assertRaisesRegex(rt.RestoreError, "aucun fichier sous opt/apps/immich/library"):
            rt.check_expected_path({"expected_path": "opt/apps/immich/library"}, self.FILES[:1])

    def test_a_sibling_sharing_the_prefix_does_not_count(self):
        with self.assertRaises(rt.RestoreError):
            rt.check_expected_path({"expected_path": "opt/apps/immich/lib"}, self.FILES)

    def test_a_single_file_path(self):
        rt.check_expected_path({"expected_path": "opt/apps/immich/compose.yaml"}, self.FILES)

    def test_no_expected_path(self):
        rt.check_expected_path({}, [])


class Manifest(unittest.TestCase):
    def test_expected_path_is_a_relative_archive_path(self):
        for app, entry in MANIFEST.items():
            with self.subTest(app=app):
                path = entry.get("expected_path", "x")
                self.assertIsInstance(path, str)
                self.assertFalse(path.startswith("/") or path.endswith("/"))

    def test_every_app_with_a_database_says_what_it_must_hold(self):
        for app, entry in MANIFEST.items():
            with self.subTest(app=app):
                expected = entry.get("expected_tables")
                self.assertEqual(bool(expected), bool(entry["databases"] or entry.get("dump_file")))
                for key, tables in (expected or {}).items():
                    self.assertTrue(key)
                    # A list: a bare string would pass, its characters being strings.
                    self.assertIsInstance(tables, list)
                    self.assertTrue(tables)
                    self.assertTrue(all(isinstance(table, str) and table for table in tables))



class ServiceImage(unittest.TestCase):
    COMPOSE = """services:
  healthlog-db:
    image: postgres:19.0-alpine@sha256:aaa
  app:
    image: "ghcr.io/x/app:v1@sha256:bbb"
    networks:
      - healthlog
networks:
  healthlog:
    internal: true
"""

    def image(self, service):
        with tempfile.NamedTemporaryFile("w", suffix=".yaml") as compose:
            compose.write(self.COMPOSE)
            compose.flush()
            return rt.service_image(compose.name, service)

    def test_image_of_each_service(self):
        self.assertEqual(self.image("app"), "ghcr.io/x/app:v1@sha256:bbb")
        self.assertEqual(self.image("healthlog-db"), "postgres:19.0-alpine@sha256:aaa")

    def test_unknown_service_fails(self):
        with self.assertRaisesRegex(rt.RestoreError, "introuvable"):
            self.image("healthlog")


class StartEntries(unittest.TestCase):
    def test_start_is_complete_and_never_disabled_by_a_typo(self):
        for app, entry in MANIFEST.items():
            start = entry.get("start")
            if start is None:
                continue
            self.assertEqual(set(start) - {"env", "sqlite"}, {"dir", "service", "probe"}, app)
            self.assertEqual("sqlite" in start, entry["databases"] == ["sqlite"], app)
            self.assertTrue(all(isinstance(arg, str) for arg in start["probe"]), app)
            # The role's compose.yaml names the service whose image the archive carries.
            compose = pathlib.Path(__file__).parents[2] / "ansible/roles" / entry["role"] / "templates/compose.yaml"
            # "docker run --env-file" keeps the quotes that compose strips: override those values.
            for template in compose.parent.glob("*env*"):
                quoted = set(re.findall(r"^(\w+)=[\"']", template.read_text(), re.MULTILINE))
                self.assertLessEqual(quoted, set(start.get("env", {})), app)
            self.assertIn(f"\n  {start['service']}:", compose.read_text(), app)


class StartApp(unittest.TestCase):
    """The app of an archive runs on a network with no way out, and nothing is left behind."""

    def run_start(self, fail_probe=False):
        calls = []
        start = MANIFEST["healthlog"]["start"]

        def probe(container, *args, **kwargs):
            if fail_probe and container.startswith("restore-app-"):
                raise rt.RestoreError("x")

        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch.object(rt, "run", side_effect=lambda *args, **kwargs: calls.append(args) or mock.Mock(stdout="")), \
                mock.patch.object(rt, "borg"), \
                mock.patch.object(rt, "service_image", return_value="ghcr.io/x/app:v1"), \
                mock.patch.object(rt, "wait_until", side_effect=probe):
            try:
                rt.restore_postgresql("postgres:19", "healthlog", pathlib.Path(tmp) / "dump",
                                      lambda network: rt.start_app(start, "repo::a", pathlib.Path(tmp), network, "healthlog"))
            except rt.RestoreError:
                pass
        return calls

    def test_network_is_internal_and_nothing_is_published(self):
        calls = [call for call in self.run_start() if call[:2] in (("docker", "network"), ("docker", "run"))]
        self.assertEqual(calls[0][:3], ("docker", "network", "create"))
        self.assertIn("--internal", calls[0])
        network = calls[0][-1]
        runs = [call for call in calls if call[1] == "run"]
        self.assertEqual(len(runs), 2)
        for call in runs:
            self.assertEqual(call[call.index("--network") + 1], network)
            for forbidden in ("-p", "-P", "--publish", "--publish-all", "--privileged"):
                self.assertNotIn(forbidden, call)

    def test_everything_is_removed_when_the_probe_fails(self):
        calls = self.run_start(fail_probe=True)
        removed = [call[-1] for call in calls if call[:3] == ("docker", "rm", "-f")]
        self.assertEqual(len(removed), 2)
        self.assertIn(("docker", "network", "rm", [c for c in calls if c[:3] == ("docker", "network", "create")][0][-1]), calls)


class StartSqliteApp(unittest.TestCase):
    """The app gets second copies of its SQLite files, on a network with no way out."""

    COPIES = ["staging/opt_pocket-id_data_pocket-id.db", "staging/opt_pocket-id_data_francis.db"]

    def start(self, tmp, copies):
        calls = []
        for path in copies:
            (tmp / path).parent.mkdir(exist_ok=True)
            (tmp / path).write_text(path)
        with mock.patch.object(rt, "run", side_effect=lambda *args, **kwargs: calls.append(args)), \
                mock.patch.object(rt, "borg"), \
                mock.patch.object(rt, "service_image", return_value="ghcr.io/x/app:v1"), \
                mock.patch.object(rt, "wait_until"):
            rt.start_sqlite_app(MANIFEST["pocket_id"]["start"], "repo::a", tmp, copies)
        return calls

    def test_databases_take_their_own_name_in_the_mounted_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            calls = self.start(pathlib.Path(tmp), self.COPIES)
            app = next(call for call in calls if call[:2] == ("docker", "run"))
            folders = dict(reversed(arg.split(":")) for flag, arg in zip(app, app[1:]) if flag == "-v")
            self.assertEqual((pathlib.Path(folders["/app/data"]) / "pocket-id.db").read_text(), self.COPIES[0])
            self.assertEqual((pathlib.Path(folders["/app/data"]) / "francis.db").read_text(), self.COPIES[1])
            self.assertEqual(list(pathlib.Path(folders["/app/cache"]).iterdir()), [])
        create = next(call for call in calls if call[:3] == ("docker", "network", "create"))
        self.assertIn("--internal", create)
        self.assertEqual(app[app.index("--network") + 1], create[-1])
        self.assertEqual(calls[-1], ("docker", "network", "rm", create[-1]))

    def test_a_missing_copy_fails_instead_of_starting_an_empty_app(self):
        with tempfile.TemporaryDirectory() as tmp, self.assertRaisesRegex(rt.RestoreError, "0 copie"):
            self.start(pathlib.Path(tmp), self.COPIES[:1])
