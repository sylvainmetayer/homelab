"""Restore test of one borg repository (.github/workflows/restore-test.yaml).

Usage: restore_test.py <app>, from the repository root, with in the
environment:

  BORG_REPO_BASE   ssh://<user>@<host>:23/.  (the read-only sub-account,
                   whose home is backup/: repositories are <host>/<repo>)
  BORG_PASSPHRASE  the repository passphrase
  BORG_RSH         ssh command with the sub-account key

Steps, on the latest archive:
  0. fail if it is older than MAX_ARCHIVE_AGE: a backup that stopped (a dump
     failing every night) leaves an old archive that restores fine. Not for
     an entry marked "paused": its app is stopped on purpose and writes no
     archive (the scheduled run skips it, a manual run still restores it);
  1. check that the archive holds a dump or a SQLite copy of every kind
     listed in the entry's "databases" (and none of another kind): a kind
     whose dumps or copies all stopped being written must fail, not pass on
     the files (per kind, not per database: a second dump or copy of a kind
     still present goes unnoticed);
  2. extract a sample of regular files (borg checks every chunk it decrypts);
  3. replay every PostgreSQL / MySQL dump in a throwaway container of the
     role's database image;
  4. run PRAGMA integrity_check on every SQLite copy;
  4b. replay the "dump_file" of the entry, a pg_dump custom-format file that
     a hook wrote into the data folder (OpenPost), the same way as 3;
  5. check the content of each database of steps 3 and 4: every table of the
     entry's expected_tables exists and holds a row, and some table holds one
     (unless the database is listed in the entry's allow_empty_databases). A
     database of expected_tables that the archive does not hold fails;
  6. if the entry has a "start": run the app from the archive (its image, read
     in the archived compose.yaml, and its .env) against the restored
     PostgreSQL or copies of its SQLite files, on an internal Docker network,
     and wait for its probe to answer. HealthLog and Pocket ID open an
     encrypted value at boot with the key of the archived .env: a lost key or
     a database the app cannot read fails here.
Exits non-zero on any failure; the workflow's last job pushes the overall
result to the "Restore test" monitor.
"""

import datetime
import json
import os
import pathlib
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time

MANIFEST = pathlib.Path(".github/restore-test/apps.json")
SAMPLE_FILES = 20
SAMPLE_MAX_BYTES = 5 * 1024 * 1024
DB_READY_TIMEOUT = 180
APP_READY_TIMEOUT = 300
# Backups start every night at 01:00 Europe/Paris (borgmatic_timer_schedule,
# 23:00 or 00:00 UTC; 02:30 on the NAS), the test at 10:00 UTC: the last
# archive is ~10 h old (~8 h for the NAS), the one before ~34 h. 28 h makes
# one missed night enough to fail, while
# leaving a manual rerun the same day, or a backup started late, in time.
MAX_ARCHIVE_AGE = datetime.timedelta(hours=28)

# Dumps written by borgmatic: <...>/postgresql_databases/<host>/<name>.
DUMP_RE = re.compile(r"(?:^|/)(postgresql|mysql)_databases/[^/]+/([^/]+)$")
SQLITE_STAGING = "var/lib/borgmatic-sqlite/"
# Database names end up in SQL: nothing but identifiers.
SAFE_NAME = re.compile(r"[A-Za-z0-9_-]+")
# Name of the restored database on the app's network (not "db": Prisma's CLI
# rewrites that host to localhost when /.dockerenv is missing).
DB_ALIAS = "restore-db"
# Kinds an entry's "databases" may list: the engines of DUMP_RE and the
# SQLite copies of the borgmatic role's staging directory.
DATABASE_KINDS = {"postgresql", "mysql", "sqlite"}

# Database image of the role, picked from its compose template.
IMAGE_RE = {
    "postgresql": re.compile(r"^\s*image:\s*\"?([^\s\"]*(?:postgres|postgis)[^\s\"]*)\"?\s*$"),
    "mysql": re.compile(r"^\s*image:\s*\"?([^\s\"]*(?:mariadb|mysql)[^\s\"]*)\"?\s*$"),
}


# What a printed borg/ssh line must not show in a public log: the repository
# URL, the sub-account (user@host, the Storage Box host name) and archived
# paths. Borg's message and exception class names stay: they diagnose.
REDACTIONS = [
    (re.compile(r"ssh://[^\s'\"]+"), "ssh://…"),
    # Not from the closing quote of one string to the opening one of the
    # next: "'list' and/or 'extract'" keeps its words.
    (re.compile(r"""(?<!\w)(['"])[^'"]*[/\\][^'"]*\1(?!\w)"""), r"\1…\1"),
    (re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)*(?::\d+)?"), "<compte>@<hôte>"),
    (re.compile(r"\b[\w-]+\.your-storagebox\.de\b"), "<hôte>"),
    (re.compile(r"(?<![\w/:])~?/\S*|\b[\w.-]+(?:/[\w.-]+){2,}/?"), "<chemin>"),
]


def redact(text):
    for pattern, replacement in REDACTIONS:
        text = pattern.sub(replacement, text)
    return text


class RestoreError(Exception):
    pass


def run(*args, stdin=None, check=True, cwd=None, quiet=False, show_error=False):
    # The logs of a public repository are public: a quiet command (archive
    # paths in its arguments) does not show its arguments, and no command
    # shows its stderr (rows of a dump, names of files), except the last line
    # of one that asks for it (show_error: borg's own message when the
    # repository cannot be opened), redacted like borg's command line (the
    # repository URL is an argument). Reproduce a failure from a workstation.
    shown = " ".join(args[:2] if quiet else args)
    # Borg's only: a docker line carries no secret, and redacting it would
    # turn an image digest (name@sha256:…) into "<compte>@<hôte>".
    print("+", redact(shown) if args[0] == "borg" else shown, "…" if quiet else "", flush=True)
    # surrogateescape: an archive path that is not UTF-8 round-trips to borg
    # extract unchanged instead of raising UnicodeDecodeError.
    result = subprocess.run(args, stdin=stdin, capture_output=True, text=True,
                            errors="surrogateescape", cwd=cwd)
    if check and result.returncode != 0:
        lines = result.stderr.strip().splitlines()
        # Redacted before cut: a cut must not leave half a URL unmatched.
        detail = redact(lines[-1])[:200] if show_error and lines else "(sortie masquée)"
        raise RestoreError(f"{' '.join(args[:2])} a échoué ({result.returncode}): {detail}")
    return result


def borg(*args, check=True, cwd=None, quiet=False, show_error=False):
    # Read-only sub-account: borg 1.x cannot write its lock there.
    # The NAS (UGOS) tags its files with a "ug.archive_bit" xattr that a stock
    # Linux refuses: borg extract would warn and exit 1 on sound data.
    flags = ["--noxattrs"] if args[0] == "extract" else []
    return run("borg", args[0], "--bypass-lock", *flags, *args[1:], check=check, cwd=cwd, quiet=quiet,
               show_error=show_error)


def role_image(role, engine):
    images = set()
    for template in pathlib.Path("ansible/roles", role, "templates").glob("compose.yaml*"):
        for line in template.read_text().splitlines():
            match = IMAGE_RE[engine].match(line)
            if match:
                images.add(match.group(1))
    if len(images) != 1:
        raise RestoreError(f"image {engine} du rôle {role} introuvable ou ambiguë : {sorted(images)}")
    return images.pop()


def wait_until(container, *probe, ready=lambda stdout: True, timeout=DB_READY_TIMEOUT):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = run("docker", "exec", container, *probe, check=False)
        if result.returncode == 0 and ready(result.stdout):
            return
        time.sleep(3)
    # Not its logs: they are not shown in a public log.
    raise RestoreError(f"{container} pas prêt en {timeout} s")


def quoted(name, quote='"'):
    return quote + name.replace(quote, quote * 2) + quote


def tables_with_rows(query, tables):
    """{name: holds a row} for {name: quoted identifier}, in one statement: one
    command line per table would flood the log (Nextcloud has hundreds)."""
    names = sorted(tables)
    if not names:
        return {}
    # Never a count(*): immich's tables are big, and a count would say more
    # than this log needs to. `select N where` is valid in all three engines.
    statement = " union all ".join(f"select {index} where exists (select 1 from {tables[name]})"
                                   for index, name in enumerate(names))
    filled = {int(line) for line in query(statement).split()}
    return {name: index in filled for index, name in enumerate(names)}


def service_image(compose, service):
    """Image of one service of a rendered compose.yaml (the archived one)."""
    current = None
    for line in pathlib.Path(compose).read_text().splitlines():
        if match := re.match(r"^  ([\w-]+):\s*$", line):
            current = match.group(1)
        elif current == service and (match := re.match(r"^\s+image:\s*\"?([^\s\"]+)\"?\s*$", line)):
            return match.group(1)
    raise RestoreError(f"image du service {service} introuvable dans compose.yaml")


def start_app(start, location, workdir, network, name="", mounts=()):
    """Run the app of the archive on the restored database and wait for its
    probe. The network is internal (no way out, so no sync, mail or push) and
    "env" of the entry overrides the archived .env (no worker, no SMTP). The
    app's output is never shown: it holds data and secrets."""
    folder = start["dir"].rstrip("/")
    borg("extract", location, f"{folder}/compose.yaml", f"{folder}/.env", cwd=workdir, quiet=True)
    image = service_image(workdir / folder / "compose.yaml", start["service"])
    container = f"restore-app-{secrets.token_hex(4)}"
    env = [arg for key, value in start.get("env", {}).items()
           for arg in ("-e", f"{key}={value.format(db=DB_ALIAS, name=name)}")]
    try:
        # As in the role's compose.yaml: no capability, no privilege gain.
        run("docker", "run", "-d", "--name", container, "--network", network,
            "--cap-drop", "ALL", "--security-opt", "no-new-privileges:true",
            *mounts, "--env-file", str(workdir / folder / ".env"), *env, image)
        wait_until(container, *start["probe"], timeout=APP_READY_TIMEOUT)
    finally:
        run("docker", "rm", "-f", container, check=False)
    return "appli démarrée, sonde ok"


def start_sqlite_app(start, location, workdir, copies):
    """Same, for an app whose databases are SQLite files: "sqlite" gives, for
    each folder of the container, the databases to put there ([]: an empty
    folder the app writes to). The app works on second copies."""
    mounts = ["--user", f"{os.getuid()}:{os.getgid()}"]
    for index, (target, names) in enumerate(start["sqlite"].items()):
        folder = workdir / f"mount-{index}"
        folder.mkdir()
        for name in names:
            found = [path for path in copies if is_database(name, pathlib.PurePosixPath(path).name)]
            if len(found) != 1:
                raise RestoreError(f"start : {len(found)} copie(s) de {name} au lieu d'une")
            shutil.copyfile(workdir / found[0], folder / name)
        mounts += ["-v", f"{folder}:{target}"]
    network = f"restore-net-{secrets.token_hex(4)}"
    try:
        run("docker", "network", "create", "--internal", network)
        return start_app(start, location, workdir, network, mounts=mounts)
    finally:
        run("docker", "network", "rm", network, check=False)


def restore_postgresql(image, name, dump, app=None):
    """app: callable(network) run while the database is up, that starts the app."""
    container = f"restore-pg-{secrets.token_hex(4)}"
    network = f"restore-net-{secrets.token_hex(4)}" if app else None
    # Inside the try: a failed create or run must still remove what exists.
    try:
        if network:
            run("docker", "network", "create", "--internal", network)
        run("docker", "run", "-d", "--name", container, "-e", "POSTGRES_PASSWORD=restore-test",
            *(["--network", network, "--network-alias", DB_ALIAS] if network else []), image)
        # The entrypoint first runs a temporary server (initdb, init scripts:
        # postgis takes seconds) listening on the Unix socket only, then stops
        # it and starts the real one. A socket probe answers during that first
        # phase and createdb/pg_restore die with the restart: probe over TCP,
        # which only the real server listens on.
        wait_until(container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres")
        run("docker", "cp", str(dump), f"{container}:/tmp/dump", quiet=True)
        run("docker", "exec", container, "createdb", "-U", "postgres", name)
        # borgmatic dumps in pg_dump's custom format by default.
        run("docker", "exec", container, "pg_restore", "-U", "postgres", "--no-owner",
            "--no-privileges", "--exit-on-error", "-d", name, "/tmp/dump", quiet=True)
        # Tables of the dump only: those an extension creates (postgis's
        # spatial_ref_sys, topology, tiger) would make an empty dump pass.
        # Quiet: table names of an app's plugins, nothing the log needs.
        query = lambda sql: run("docker", "exec", container, "psql", "-U", "postgres", "-d", name,
                                "-tA", "-F", "\t", "-c", sql, quiet=True).stdout
        listing = query("select n.nspname, c.relname from pg_class c "
                        "join pg_namespace n on n.oid = c.relnamespace "
                        "where c.relkind in ('r', 'p') "
                        "and n.nspname not in ('pg_catalog', 'information_schema') "
                        "and not exists (select 1 from pg_depend d where d.classid = 'pg_class'::regclass "
                        "and d.objid = c.oid and d.deptype = 'e')")
        # A table outside public is named with its schema in expected_tables.
        tables = {}
        for line in filter(None, listing.splitlines()):
            schema, table = line.split("\t")
            tables[table if schema == "public" else f"{schema}.{table}"] = f"{quoted(schema)}.{quoted(table)}"
        content = tables_with_rows(query, tables)
        if app:
            app(network)
        return content
    finally:
        run("docker", "rm", "-f", container, check=False)
        if network:
            run("docker", "network", "rm", network, check=False)


def restore_mysql(image, name, dump):
    container = f"restore-db-{secrets.token_hex(4)}"
    # No root password: linuxserver's image only sets it on root@'%' and
    # leaves root@localhost without one, so a password is refused from inside
    # the container. Without MYSQL_ROOT_PASSWORD it gives root@'%' none
    # either, and the official image needs MARIADB_ALLOW_EMPTY_ROOT_PASSWORD.
    # The container publishes no port and lives as long as the test.
    run("docker", "run", "-d", "--name", container, "-e", "MARIADB_ALLOW_EMPTY_ROOT_PASSWORD=1", image)
    try:
        client = ("mariadb", "-uroot", "--protocol=tcp", "-h127.0.0.1")
        # linuxserver's init runs a temporary server first, then shuts it
        # down and s6 starts the real one: wait for an uptime that temporary
        # server never reaches.
        wait_until(container, *client, "-N", "-e",
                   "select variable_value from information_schema.global_status "
                   "where variable_name = 'UPTIME'",
                   ready=lambda stdout: stdout.strip().isdigit() and int(stdout.strip()) >= 10)
        # borgmatic dumps with --databases: the dump creates its database.
        with open(dump) as sql:
            run("docker", "exec", "-i", container, *client, stdin=sql, quiet=True)
        query = lambda sql: run("docker", "exec", container, *client, "-N", "-e", sql, quiet=True).stdout
        listing = query("select table_name from information_schema.tables "
                        f"where table_schema = '{name}' and table_type = 'BASE TABLE'")
        return tables_with_rows(query, {table: f"{quoted(name, '`')}.{quoted(table, '`')}"
                                        for table in listing.splitlines()})
    finally:
        run("docker", "rm", "-f", container, check=False)


def check_sqlite(path, label):
    # Not the path: a staging file name carries its source path (FreshRSS's
    # data/users/<user>/db.sqlite), hence quiet and a label.
    integrity = run("sqlite3", "-readonly", str(path), "PRAGMA integrity_check;", quiet=True).stdout.strip()
    if integrity != "ok":
        # Its messages name tables, indexes and rows: only their count.
        raise RestoreError(f"{label} : integrity_check en échec ({len(integrity.splitlines())} lignes)")
    query = lambda sql: run("sqlite3", "-readonly", str(path), sql, quiet=True).stdout
    # Not sqlite_sequence and the like: the engine's own, they say nothing of the data.
    listing = query("select name from sqlite_master where type = 'table' and name not like 'sqlite\\_%' escape '\\'")
    return tables_with_rows(query, {table: quoted(table) for table in listing.splitlines()})


def archive_age(timestamp):
    started = datetime.datetime.fromisoformat(timestamp)
    if started.tzinfo is None:
        # borg renders it in the local time of the machine running borg,
        # the runner, whose time zone is UTC.
        started = started.replace(tzinfo=datetime.timezone.utc)
    return datetime.datetime.now(datetime.timezone.utc) - started


def repository(entry):
    return f"{os.environ['BORG_REPO_BASE']}/{entry['host']}/{entry['repo']}"


def latest_archive(repo):
    # borg >= 1.2 leaves *.checkpoint archives (interrupted runs) out of a
    # listing unless --consider-checkpoints: this is the last complete one.
    archives = json.loads(borg("list", "--last", "1", "--json", repo, show_error=True).stdout)["archives"]
    if not archives:
        raise RestoreError("aucune archive")
    return archives[0]


def check_age(entry, archive, age):
    if age > MAX_ARCHIVE_AGE and not entry.get("paused", False):
        raise RestoreError(f"dernière archive {archive} vieille de {age} : la sauvegarde ne tourne plus")


def check_databases(entry, dumps, sqlite):
    # Required, and exactly what the archive holds: a missing key or a typo
    # must not turn the check off, and a dump the manifest does not know of
    # means the manifest no longer describes the role's borgmatic config.
    expected = entry.get("databases")
    # isinstance first: an unhashable item ({} or []) must not raise a
    # TypeError, reported as an unexpected error.
    if not isinstance(expected, list) or not all(isinstance(kind, str) and kind in DATABASE_KINDS
                                                  for kind in expected):
        raise RestoreError(f"databases doit être une liste parmi {sorted(DATABASE_KINDS)} : {expected!r}")
    found = {engine for engine, _, _ in dumps} | ({"sqlite"} if sqlite else set())
    missing = sorted(set(expected) - found)
    if missing:
        raise RestoreError(f"aucun dump ni copie {', '.join(missing)} dans l'archive")
    unexpected = sorted(found - set(expected))
    if unexpected:
        raise RestoreError(f"{', '.join(unexpected)} présent dans l'archive mais absent de databases (apps.json)")


def is_database(key, engine_name):
    """Does a key of expected_tables or allow_empty_databases name this database?

    A dump goes by its database name. A SQLite copy by the end of its staging
    name, which carries its source path (srv_trek_data_travel.db): the file name
    only, the same for each copy of a glob (FreshRSS's users/*/db.sqlite). The
    staging name turns "/" into "_", so a file old_travel.db next to travel.db
    also answers to travel.db: a key cannot tell them apart.
    """
    return engine_name == key or engine_name.endswith(f"_{key}")


def check_expected_present(entry, names):
    # What the per-kind check of check_databases misses: the second database
    # of a kind whose first one is still there.
    missing = sorted(key for key in entry.get("expected_tables", {})
                     if not any(is_database(key, name) for name in names))
    if missing:
        raise RestoreError(f"{', '.join(missing)} : base de expected_tables absente de l'archive")


def check_expected_path(entry, files):
    """The archive holds a file under the app's data folder (apps.json
    "expected_path"): a renamed or unmounted source is skipped by borg with no
    error, the dump and compose.yaml alone would still pass."""
    prefix = entry.get("expected_path")
    if prefix and not any(path == prefix or path.startswith(prefix.rstrip("/") + "/") for _, path in files):
        raise RestoreError(f"aucun fichier sous {prefix} dans l'archive (dossier de données absent ou vide)")


def check_content(entry, name, label, content):
    """content is {table: holds a row}. Table names here come from apps.json
    (public) or the check's own count, never from a row."""
    expected = [table for key, tables in entry.get("expected_tables", {}).items()
                if is_database(key, name) for table in tables]
    missing = sorted(table for table in expected if table not in content)
    if missing:
        raise RestoreError(f"{label} : table attendue absente ({', '.join(missing)})")
    empty = sorted(table for table in expected if not content[table])
    if empty:
        raise RestoreError(f"{label} : table attendue vide ({', '.join(empty)})")
    # By name, not for the whole app: a second database added later, or a
    # non-list value ("false" is truthy), must not slip through.
    if not any(is_database(key, name) for key in entry.get("allow_empty_databases", [])):
        if not content:
            raise RestoreError(f"{label} : aucune table après restauration")
        if not any(content.values()):
            raise RestoreError(f"{label} : aucune ligne dans aucune table")
    return f"{label} : {len(content)} tables, {sum(content.values())} non vides"


def restore(entry, workdir):
    repo = repository(entry)
    latest = latest_archive(repo)
    archive = latest["name"]
    check_age(entry, archive, archive_age(latest["time"]))
    location = f"{repo}::{archive}"
    report = [archive]

    # NUL-separated: a file name may hold a newline.
    listing = borg("list", "--format", "{type} {size} {path}{NUL}", location, quiet=True).stdout.split("\0")
    files = []
    for line in filter(None, listing):
        kind, size, path = line.split(" ", 2)
        if kind == "-":
            files.append((int(size), path))

    dumps = [(m.group(1), m.group(2), path) for _, path in files if (m := DUMP_RE.search(path))]
    sqlite = [path for _, path in files if path.startswith(SQLITE_STAGING + entry["repo"] + "/")]
    check_databases(entry, dumps, sqlite)
    dump_file = entry.get("dump_file")
    if dump_file and not any(path == dump_file["path"] for _, path in files):
        raise RestoreError("dump_file absent de l'archive (le hook de sauvegarde n'a plus rien écrit)")
    check_expected_present(entry, [name for _, name, _ in dumps] + [pathlib.PurePosixPath(path).name for path in sqlite]
                           + ([dump_file["name"]] if dump_file else []))
    check_expected_path(entry, files)
    candidates = [path for size, path in files
                  if 0 < size <= SAMPLE_MAX_BYTES and not DUMP_RE.search(path)
                  and not path.startswith(SQLITE_STAGING) and not (dump_file and path == dump_file["path"])]
    # Random, not the head of the listing: every run reads other chunks.
    sample = secrets.SystemRandom().sample(candidates, min(SAMPLE_FILES, len(candidates)))
    if not sample and not dumps and not sqlite and not dump_file:
        raise RestoreError(f"{archive} ne contient aucun fichier")

    if sample:
        (workdir / "sample").mkdir()
        borg("extract", location, *sample, cwd=workdir / "sample", quiet=True)
        report.append(f"{len(sample)} fichiers extraits")

    if dumps or sqlite:
        borg("extract", location, *[path for _, _, path in dumps], *sqlite, cwd=workdir, quiet=True)

    if dump_file:
        name = dump_file["name"]
        if not SAFE_NAME.fullmatch(name):
            raise RestoreError(f"nom de base inattendu : {name!r}")
        borg("extract", location, dump_file["path"], cwd=workdir, quiet=True)
        # The image comes from another role's compose.yaml, which Renovate follows.
        image = role_image(dump_file["image_role"], "postgresql")
        report.append(check_content(entry, name, f"postgresql {name}",
                                    restore_postgresql(image, name, workdir / dump_file["path"])))

    start = entry.get("start")
    if start and "sqlite" not in start and [engine for engine, _, _ in dumps] != ["postgresql"]:
        raise RestoreError("start suppose un seul dump, PostgreSQL, ou des bases SQLite (« sqlite »)")
    for engine, name, path in dumps:
        if not SAFE_NAME.fullmatch(name):
            raise RestoreError(f"nom de base inattendu : {name!r}")
        image = role_image(entry["role"], engine)
        if engine == "postgresql":
            app = start and (lambda network: report.append(start_app(start, location, workdir, network, name)))
            content = restore_postgresql(image, name, workdir / path, app or None)
        else:
            content = restore_mysql(image, name, workdir / path)
        report.append(check_content(entry, name, f"{engine} {name}", content))

    for index, path in enumerate(sqlite, 1):
        label = f"sqlite n°{index}"
        report.append(check_content(entry, pathlib.PurePosixPath(path).name, label, check_sqlite(workdir / path, label)))
    if start and "sqlite" in start:
        report.append(start_sqlite_app(start, location, workdir, sqlite))

    return ", ".join(report)


def main(argv):
    if len(argv) != 1:
        print("usage: restore_test.py <app>", file=sys.stderr)
        return 2
    app = argv[0]
    entry = json.loads(MANIFEST.read_text())[app]
    with tempfile.TemporaryDirectory(prefix=f"restore-{app}-") as tmp:
        try:
            message = restore(entry, pathlib.Path(tmp))
        except RestoreError as error:
            print(f"::error::{app}: {error}", flush=True)
            return 1
        except Exception as error:  # noqa: BLE001
            # No traceback nor message in a public log (a path, a line of
            # output): the type is enough to reproduce it from a workstation.
            print(f"::error::{app}: erreur inattendue ({type(error).__name__})", flush=True)
            return 1
    print(f"{app}: {message}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
