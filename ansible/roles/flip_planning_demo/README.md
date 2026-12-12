# Role `flip_planning_demo`

The host side of the public Flip Planning demo (`ansible/demo-planning.yml`, ADR 0038). The instance itself is the `flip_planning` role. This role is applied twice: once before Docker for the egress filter, once after the instance for the reset timer.

## Egress filter

- **Where:** the nftables table `inet demo_egress`, file `/etc/demo-egress.nft`, loaded by `demo-egress.service` before `docker.service`.
- **Ordering:** the unit is `After=nftables.service`: Debian's `nftables.service` starts with `flush ruleset` and would wipe the filter if it ran later.
- **Why its own table:** it is replaced in one block (`delete table` then the definition), so Docker's and ufw's tables are never touched. That is also why it is never loaded by `nftables.service`: Debian's `/etc/nftables.conf` starts with `flush ruleset`.
- **Host (output chain):**
  - allowed: DNS, NTP, HTTP(S), for apt and the images;
  - allowed, when `flip_planning_demo_host_ssh_hosts` names any (empty by default): TCP `flip_planning_demo_host_ssh_port` (23) to those names only, resolved (IPv4 and IPv6) at each `--tags egress` run. `demo-planning.yml` gives it the Storage Box, for the borgmatic backup of Guestroll's database (ADR 0039). The host only: no container gets an outgoing SSH;
  - blocked: the private network, and any other SSH. The SSH replies to the bastion are `established`.
- **Containers (forward chain):**
  - allowed: the Docker bridges, the DNS resolvers `flip_planning_demo_dns_servers` (Docker's embedded DNS queries from the container's namespace, so Newt could not resolve Pangolin without them), and Pangolin's public IP on TCP 443 and on gerbil's UDP ports. That is what Newt uses.
  - containers, HTTPS to `flip_planning_demo_https_hosts` (Bugsink, for the demo's errors; `demo-planning.yml` adds the OVH S3 endpoint of Guestroll's buckets and `api.github.com` for its update notice), resolved to IPv4 on the host at each `--tags egress` run: a changed IP loses the events (or fails Guestroll's uploads) until the next run;
  - containers, TCP `flip_planning_demo_smtp_port` (587) to `flip_planning_demo_smtp_hosts` (empty by default; `demo-planning.yml` gives it Infomaniak, for Guestroll's mail), resolved the same way. The rule is by destination: every container of the host reaches that server, only the one holding an account sends;
  - blocked: everything else. Whatever the app's environment says, no other SMTP, webhook or third-party API gets out.
- **Pangolin's IP** comes from the inventory (`hostvars['pangolin'].ansible_host`). After a Pangolin rebuild with a new IP, rerun `--tags egress`.
- **To check it:** `sudo nft list table inet demo_egress`.

## Reset

`demo-planning-reset.timer` is a user unit of `sylvain`, like `dc@`. It fires every 30 min (`flip_planning_demo_reset_schedule`) and runs `{{ docker_base_path }}/demo_planning_reset/reset.sh`, which:

1. runs `docker compose stop app`;
2. drops and recreates the database (`dropdb --force`, `createdb -O festival`), then, between the two, creates the group role `planning_application` if it is missing (application 7.0: the dump names it in its grants, and a role belongs to the server, not to the database, so it must exist before `pg_restore`; the login `planning_app` is made, with its password, by the `db-roles` service of the instance's compose at each start of the stack, the reset never needs that password), then restores `reference.dump` into it (`pg_restore --no-owner --role=festival --exit-on-error`): the application's own procedure (`site/src/docs/installer/instance-de-demo.md`); a `pg_restore --clean` would keep a table a newer version added, and the next migration would fail;
3. recreates the app container (`docker compose up --detach --force-recreate --no-deps app`), whether the restore succeeded or not, so its logs never cover more than half an hour. An `EXIT` trap does it too when the script is killed (systemd `TimeoutStartSec`) after the stop.

A missing dump makes the script fail before stopping anything.

The outage is about 20 s. Uptime Kuma's monitor (300 s interval, one retry at 60 s) tolerates it.

- **To run it by hand:** `systemctl --user start demo-planning-reset`.
- **To read what it did:** `journalctl --user -u demo-planning-reset`.

### The reference dump

Made once on the host by the application's `scripts/demo/generer-dump.sh` (a throwaway stack: PostgreSQL, Mailpit, the app; the showcase scenario, a solve, the published plan, the three local accounts `rh@`, `responsable@`, `lecteur@example.org`, and the fixed animateur space `/animateur/00000000-0000-4000-8000-0000000de305`). Neither in the image nor in this repo. Redo it when the showcase scenario changes; a dump made by an older version stays valid (the app migrates it at start-up), (a 6.x dump gets V194, and with it the grants and row policies, at the first start after each reset; redo it with the 7.0 tag once the demo runs the 7.0 image, so that every reset starts from an already migrated base).

```bash
/opt/apps/demo_planning_reset/dump.sh <version>   # the version of the deployed image
systemctl --user start demo-planning-reset
```

`dump.sh` (written by the role) clones the application at that tag, runs its `generer-dump.sh` with the image of the same version and the PostgreSQL major of the role's `compose.yaml` (`flip_planning_demo_dump_postgres_image`), and puts the dump in place only if it succeeds. The three e-mail accounts get a password equal to their name (`rh`, `responsable`, `lecteur`, shown on the `/demo` page): the application refuses a password under 12 characters when it is chosen, not at login, so the script writes their bcrypt hashes (`flip_planning_demo_dump_password_hashes`, public by construction) into the throwaway database just before the `pg_dump`, and checks each login before the copy. It stops if the application's script no longer has its `== Dump` step. The throwaway stack (a second JVM, a 40 s solve) runs on the host of the public demo, which has no CPU or memory to spare: start it outside the `:00`/`:30` resets and after a quiet period, not during a load test. A dump made by an older version stays valid, but is migrated at each reset: redo it after a version bump.

## Visitor cap

A Traefik of its own (`dc@demo_planning_proxy`, file provider only, no Docker socket, no access log) sits between newt and the app: the Pangolin target of the demo is `demo-planning-proxy:8080`. Load test of 2026-11-27, before 4.2.2 (2 vCPU, 4 GB, app at 2 GB): about 20 visitors hold (p95 < 1.5 s), a peak of 60 arrivals in one minute kills the app (OOM).

- `inFlightReq` with `sourceCriterion.requestHost`: one counter for the whole demo, `flip_planning_demo_proxy_max_in_flight` (100) requests in flight. Past it, `errors` answers 429 with the static page `demo-saturee.html.j2` (served by its own nginx, it reloads itself every 60 s).
- `GET /api/planning/persisted` (the whole plan, read at each opening of the Planning screen) has a counter of its own, `flip_planning_demo_proxy_plan_max_in_flight` (8). It was the call that exhausted the app's memory up to 4.2.0 (4.5 MB per read, the OOM of 2026-11-27); since 4.2.2 it is compact and compressed (324 kB, 18 kB on the wire), and the application's own load report of 2026-11-28 holds peaks of 60 and 80 visitors with no cap at all. This counter is therefore no longer what protects the memory: an extra belt, kept because the 100 / 8 setting is the one measured below. Loosening it is to be measured first.
- `/api/jobs/stream` (the solver's SSE stream, open as long as the screen is) has its own router outside the cap: counted in it, a handful of open screens would block everyone.
- Static files (`.js`, `.css`, images, fonts, source maps, outside `/api`) have their own router outside the cap too: a browser asks for dozens at once, and on 2026-11-30 a single visitor got 17 answers 429 in one second on its `chunk-*.js` while the host was busy, which leaves a broken page. `/`, `/api` and the login stay capped. Their counter is wide (`flip_planning_demo_proxy_static_max_in_flight`, 300) rather than absent: any path ending in `.js` takes this router, whether the file exists or not. The three counters add up (100 + 8 + 300 requests in flight at most).
- Uptime Kuma goes through Pangolin, so a saturated demo shows as down (429) for the time it lasts.
- Load test of 2026-11-30 (k6 scenarios of the application, `src/test/charge/`, run on the host itself against the proxy, so the timings are pessimistic; a page loaded in parallel, its 47 static files asked for at once):

  | Caps (general / plan) | Shot | Refused (429) | Logins accepted | Static files in 429 | App |
  |---|---|---|---|---|---|
  | 30 / none | 20 visitors, 2 min | 40 % | 17 % | not measured | up, 0.94 GiB |
  | 100 / 8 | 20 visitors, 2 min, just after a reset | 2 % | 100 % | 0 of 470 | up, 1.2 GiB |
  | 100 / 8 | 0 to 60 visitors in 1 min, then 1 min | 67 % | 3 % | 0 of 470 | up, 1.1 GiB, no restart |

  The peak that killed the 4.2.0 on 2026-11-27 ends here in the « saturated » page; whether the 4.2.3 would have held it with no cap, as the application's own report of 2026-11-28 says (kept outside this repo, with the application's analyses), was not measured on this host.

  Same day, same scenarios through the public address (Pangolin, CrowdSec, the tunnel), from a machine at home, whose address CrowdSec's bouncer already trusts (static files then at 300):

  | Caps (general / plan / static) | Shot | Refused (429) | Logins accepted | p95 | Static files in 429 | App |
  |---|---|---|---|---|---|---|
  | 100 / 8 / 300 | 20 visitors, 2 min | 0.04 % (2 of 4092) | 100 % | 2.7 s | 0 of 470 | up, no restart |
  | 100 / 8 / 300 | 0 to 60 visitors in 1 min, then 1 min | 35 % | 17 % | 7.0 s | 0 of 470 | up, 1.2 GiB, no restart |

  The shooting machine was itself loaded, so the p95 is an upper bound. Pangolin's VM stayed at a load of about 1, with no CrowdSec alert. Not played: the `calculs` and `espace` scenarios. To redo after an application version that adds calls per page.
- Load test of 2026-12-01, application 5.6.1 (k6 scenarios of the v5.6.1 tag, one pass of about a minute per step, host readings every 7 to 10 s; caps 100 / 8 / 300). What gives way first is the application's CPU: the database and the application's memory are not the limit, and the proxy only turns part of the wait into 429s.

  Administrators touring Accueil, Planning, Diagnostic and Règles, through the public address, then from the host straight to the application's container (no proxy, no Pangolin; k6 used under 6 % of a core there):

  | Administrators | Public: p95 | Public: failed | App alone: p95 | App alone: failed | App CPU peak | App memory peak |
  |---|---|---|---|---|---|---|
  | 5 | 1.5 s | 0 | not measured | | | |
  | 10 | 1.4 s | 0 | 0.5 s | 0 | 165 % | 1.2 GiB |
  | 20 | 2.5 s | 1.1 % | 2.1 s | 0 | 168 % | 1.6 GiB |
  | 40 | 7.3 s | 10.4 % | 7.8 s | 0 | 190 % | 1.7 GiB |

  The proxy turns part of the wait into refusals at 40, it is not what slows the application: without it the p95 is the same. The two slow calls are `POST /api/constraints/diagnostic` (p95 4.2 s at 20, 10.3 s at 40, app alone) and `GET /api/editions/courant/coherence` (4.2 s, 6.7 s); `GET /api/planning/persisted` stays at 0.4 s. PostgreSQL stays mostly under 20 % of a core. A first `coherence` call right after a reset took 14 s (cold start).

  The animateur space, one shared space (the demo's only one), 3 administrators browsing in the background, public address:

  | Visitors | Sessions opened at first try | p95 | Requests/s | App CPU peak | Host load peak |
  |---|---|---|---|---|---|
  | 50 | 94 % | 0.5 s | 48 | 119 % | 9.7 |
  | 100 | 55 % | 1.3 s | 61 | 109 % | 24.8 |
  | 200 | 15 % | 1.4 s | 73 | 107 % | 30.4 |
  | 400 | 3 % | 1.2 s | 94 | 105 % | 27.7 |

  No 5xx, no restart, the application at 1.4 GiB at most. What gives way is the opening of a session: every visitor asks a code for the same space, each request replaces the previous one or is refused as too frequent, and most answers are fast refusals. It measures the demo's single space, not a team where each person has their own: the share of sessions opened is a code-throttling effect, not a capacity curve, and the p95 stays flat because refusals are fast. The 3 administrators kept working (0.34 % failed, p95 2.2 s). The proxy peaked at 114 MiB of its 128 MiB, hence its limit raised to 256 MiB.

  Solver: of 10 solves asked at the same instant, 2 are accepted (one running, one queued), 8 refused cleanly; during the 60 s of solving, 10 administrators browse with no measurable difference (p95 1.5 s against 1.4 s). Not measured: pages as a browser loads them.

  The animateur space again, one space per visitor (the 72 animateurs of the demo, `ESPACE_TOKENS`; above 72, several visitors share a space):

  | Visitors | p95 | Requests/s | Reads refused | App CPU peak | Host load peak |
  |---|---|---|---|---|---|
  | 50 | 0.35 s | 42 | 0 | 123 % | 6 |
  | 72 | 0.45 s | 57 | 0 | 107 % | 10 |
  | 144 | 1.7 s | 66 | under 1 % | 105 % | 22 |
  | 288 | 2.1 s | 147 | about 60 % | 100 % | 34 |

  A team of the demo's size opens its spaces at once without trouble; the limit sits between 144 and 288 visitors. Two things lower the share of sessions opened and are not load: 11 of the 72 demo animateurs have no e-mail address, so their space refuses the code (400), and a space refuses a fourth unused code within 10 minutes (`ESPACE_CODE_MAX_DEMANDES`), which several visitors on one space reach at once. The share of sessions opened is therefore not reported here.
- **To change the caps:** `flip_planning_demo_proxy_max_in_flight` (general), `flip_planning_demo_proxy_plan_max_in_flight` (whole plan) and `flip_planning_demo_proxy_static_max_in_flight` (static files), then `--tags proxy`.

## Warm-up

After recreating the app, `reset.sh` waits for it to be healthy, then signs in as `admin` (the password shown on the demo, `flip_planning_demo_warmup_password`) and reads the home page and `/api/planning/persisted` `flip_planning_demo_warmup_rounds` (5) times, straight to the container (host to Docker bridge, allowed by the egress filter). A failed warm-up is logged and does not fail the reset.

## Molecule

The `flip_planning_demo` scenario checks:
- that the filter unit is enabled, active and ordered before Docker;
- the rules that matter;
- that a reload leaves a single table;
- the syntax of the script;
- that the timer is enabled and active.

It runs no restore, since there is no instance in the scenario.
