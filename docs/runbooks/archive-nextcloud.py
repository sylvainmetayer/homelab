#!/usr/bin/env python3
"""Archive complète de Nextcloud, lisible sans Nextcloud (en root sur la VM docker : quitter-nextcloud.md).

Agendas en .ics, carnets en .vcf, fichiers tels quels (sans les exports automatiques de Cospend),
et la base entière. Lecture seule côté Nextcloud. N'affiche que des nombres.
"""
import os, re, shutil, subprocess, sys, time

DATA = "/opt/apps/nextcloud/data"
OUT = "/root/archive-nextcloud-" + time.strftime("%Y%m%d")
OCC = ["docker", "exec", "-u", "abc", "nextcloud", "php", "/app/www/public/occ", "--no-warnings"]


def run(cmd, **kw):
    return subprocess.run(cmd, check=True, capture_output=True, timeout=600, **kw).stdout


def sql(query):
    out = run(["docker", "exec", "nextcloud_db", "sh", "-c",
               'mariadb -N -B -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE" -e "$0"', query])
    return [l.split("\t") for l in out.decode().splitlines()]


def safe(name):
    return re.sub(r"[^\w.-]", "_", name)


def verdict(what, got, want):
    ok = got == want > 0  # zéro sur zéro : rien n'a été lu, pas un succès
    print("%-8s %s : %d sur %d" % ("OK" if ok else "ÉCART", what, got, want))
    return ok


os.umask(0o077)
if os.path.exists(OUT):
    sys.exit(OUT + " existe déjà : rien n'est fait")
os.makedirs(OUT)
ok = True

# Agendas : un objet = un UID ; l'export natif regroupe une série et ses exceptions
want = got = files = 0
for cid, uid, uri in sql("SELECT id, SUBSTRING(principaluri, 18), uri FROM oc_calendars "
                         "WHERE principaluri LIKE 'principals/users/%' AND deleted_at IS NULL"):
    n = int(sql("SELECT COUNT(DISTINCT uid) FROM oc_calendarobjects WHERE calendarid=%d "
                "AND calendartype=0 AND deleted_at IS NULL" % int(cid))[0][0])
    if not n:
        continue
    ics = run(OCC + ["calendar:export", uid, uri])
    d = os.path.join(OUT, "agendas", safe(uid))
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, safe(uri) + ".ics"), "wb").write(ics)
    text = ics.decode("utf-8", "replace").replace("\r\n ", "").replace("\r\n\t", "").replace("\n ", "")
    uids = set()
    for block in re.findall(r"BEGIN:(VEVENT|VTODO|VJOURNAL)\r?\n(.*?)END:\1", text, re.S):
        m = re.search(r"^UID[^:\n]*:(.*?)\r?$", block[1], re.M)
        if m:
            uids.add(m.group(1))
    want, got, files = want + n, got + len(uids), files + 1
ok &= verdict("événements et tâches (%d agendas)" % files, got, want)

want = got = files = 0
for bid, uid, uri in sql("SELECT id, SUBSTRING(principaluri, 18), uri FROM oc_addressbooks "
                         "WHERE principaluri LIKE 'principals/users/%'"):
    cards = [bytes.fromhex(r[0]).decode("utf-8", "replace").strip()
             for r in sql("SELECT HEX(carddata) FROM oc_cards WHERE addressbookid=%d" % int(bid))]
    if not cards:
        continue
    d = os.path.join(OUT, "contacts", safe(uid))
    os.makedirs(d, exist_ok=True)
    text = "\r\n".join(cards) + "\r\n"
    open(os.path.join(d, safe(uri) + ".vcf"), "w", newline="").write(text)
    want, got, files = want + len(cards), got + len(re.findall(r"(?m)^END:VCARD", text)), files + 1
ok &= verdict("contacts (%d carnets)" % files, got, want)

want = got = 0
for uid in sorted(os.listdir(DATA)):
    src = os.path.join(DATA, uid, "files")
    if not os.path.isdir(src):
        continue
    dst = os.path.join(OUT, "fichiers", safe(uid))
    shutil.copytree(src, dst, symlinks=True,
                    ignore=lambda d, names: [n for n in names if "Cospend" in d and n.endswith(".csv")])
    want += sum(1 for d, _, fs in os.walk(src) for f in fs if not ("Cospend" in d and f.endswith(".csv")))
    got += sum(len(fs) for _, _, fs in os.walk(dst))
ok &= verdict("fichiers (hors exports automatiques de Cospend)", got, want)

dump = os.path.join(OUT, "base.sql.gz")
with open(dump, "wb") as f:
    subprocess.run(["docker", "exec", "nextcloud_db", "bash", "-o", "pipefail", "-c",
                    'mariadb-dump --single-transaction --quick -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE" | gzip -6'],
                   check=True, stdout=f, timeout=900)
end = subprocess.run("zcat %s | tail -1 | grep -c 'Dump completed'" % dump, shell=True, capture_output=True, text=True)
ok &= verdict("base entière", int(end.stdout or 0), 1)
size = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(OUT) for f in fs if not os.path.islink(os.path.join(d, f)))
print("%s : %d Mo" % (OUT, size // 2**20))
sys.exit(0 if ok else 1)
