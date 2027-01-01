# Hosted apps

Each app is an Ansible role (`ansible/roles/<role>`) deployed by the playbook of its host, and its Pangolin route is an entry in `tofu/pangolin_config/website_<name>.tf`. Unless noted, Pangolin asks for SSO login before it lets a request through.

## Docker VM (`ansible/docker.yml`)

| App | Role | What it is |
|---|---|---|
| [Homepage](https://gethomepage.dev/) | `homepage` | Start page on `home.sylvain.cloud`: one link per public app, generated from `local.websites`, plus read-only widgets; no Docker socket, nothing to back up. [Detail](#homepage-detail). |
| [FreshRSS](https://freshrss.org/) | `rss` | RSS reader |
| Betisier | `betisier` | Small web app with a MariaDB database ([docker-betisier-tp](https://github.com/sylvainmetayer/docker-betisier-tp)), public without SSO |
| Neonova | `neonova` | Static demo of the future Neonova site, with its production preview and tools sites; behind SSO and PIN. [Detail](#neonova-detail). |
| Vitrine asso | `vitrine_asso` | Static demo of an association's site (name kept out of the repo), behind the SSO and a PIN. [Detail](#vitrine-asso-detail). |
| [Monica](https://www.monicahq.com/) 6 | `monica_crm` | Personal CRM, current version, on `crm.sylvain.cloud`, which took over every contact of the 3.7 (removed on 2026-12-26); Pocket ID login, MCP server for Claude (`/mcp` with a Pangolin token, its OAuth paths open without SSO); dates calendar for the phone over CalDAV (`/dav/calendars`, Monica API key, no SSO). Detail: `ansible/roles/monica_crm/README.md`. |
| [BookStack](https://www.bookstackapp.com/) | `wiki` | Wiki |
| [Nextcloud](https://nextcloud.com/) | `nextcloud` | File sync, behind the SSO; sync clients (app passwords only, `token_auth_enforced`) and public share links pass by path (`tofu/pangolin_config/website_nextcloud.tf`) |
| Nextcloud to Infomaniak copy | `dav_copy` | **Temporary** (running since 12/11/2026, expected end late December 2026 / early January 2027): one-way copy of Nextcloud's calendars, tasks and contacts to Infomaniak (`dav-copy.timer`), no container. Not a backup. [Detail](#nextcloud-to-infomaniak-copy-detail). |
| [Papra](https://papra.app/) | `papra` | The document app (replaced Paperless-ngx in November 2026): scanned documents with OCR, tags, full-text search, on `papra.sylvain.cloud`. [Detail](#papra-detail). |
| [Dawarich](https://dawarich.app/) | `dawarich` | Location history |
| [TREK](https://github.com/liketrek/TREK) | `trek` | Trip planner |
| [HealthLog](https://github.com/MBombeck/HealthLog) | `healthlog` | Health log (weight, blood pressure, sleep, labs) on `sante.sylvain.cloud`; only the Withings notifications, the Android sync app's four routes, the mood reminder's answer buttons and the MCP's OAuth surface are open without SSO. [Detail](#healthlog-detail). |
| [Karakeep](https://karakeep.app/) | `karakeep` | Bookmarks and read-later |
| [Wishlist](https://github.com/cmintey/wishlist) | `wishlist` | Gift wishlists shared with family; a public list's link opens without SSO |
| [Homebox](https://homebox.software/) | `homebox` | **Paused since 2026-12-26.** Home inventory (items, locations, receipts, warranties) on `homebox.sylvain.cloud`. [Detail](#homebox-detail). |
| [Ardoise](https://github.com/sylvainmetayer/ardoise) | `ardoise` | Shared expenses of the household on `ardoise.sylvain.cloud`: our own Go server answering the Cospend API, so the Android app MoneyBuster keeps working (ADR 0041); web behind the SSO (trusts Pangolin's `Remote-User`), MoneyBuster, guest links and its own API (`/api/v1`, for its Android app, Pocket ID login by PKCE) through opened paths. [Role README](../ansible/roles/ardoise/README.md). |
| Popote | `popote` | Meals of the week, shopping list (usable offline in the shop) and recipes on `popote.sylvain.cloud`: our own Go server (private repo and image), behind the SSO (trusts Pangolin's `Remote-User`; open to the Pocket ID group `popote`), except the meals' calendar feed `/agenda/<secret>.ics` (`local.popote_calendar_paths`); recipe pages, dishes and the fridge photographed are read by Claude through the AI gateway, barcodes looked up on Open Food Facts, the city's forecast read from Open-Meteo. [Role README](../ansible/roles/popote/README.md). |
| Fraîcheur | `fraicheur` | Room temperatures and what to do about them (shutters, windows, airing, thermostat) on `maison.sylvain.cloud`: our own Go server (private repo and image), behind the SSO (trusts Pangolin's `Remote-User`; open to the Pocket ID group `fraicheur`), except the answer buttons of its notifications `/c/<token>` (`local.fraicheur_answer_paths`). Reads the Tapo H100 hub on the LAN and Open-Meteo's forecast, advises on the ntfy topic `fraicheur`, commands nothing. [Role README](../ansible/roles/fraicheur/README.md). |
| [Grocy](https://grocy.info/) | `grocy` | **Paused since 2026-12-26.** Groceries and household ERP on `grocy.sylvain.cloud`; no login form of its own (trusts Pangolin's `Remote-User`). [Detail](#grocy-detail). |
| [Speedtest Tracker](https://github.com/alexjustesen/speedtest-tracker) | `speedtest_tracker` | Internet line speed history (Ookla tests four times a day) on `speedtest.sylvain.cloud`. [Detail](#speedtest-tracker-detail). |
| [Yamtrack](https://github.com/FuzzyGrim/Yamtrack) | `yamtrack` | **Paused since 2026-12-26.** Media tracker (films, series, anime, manga, games, books) on `yamtrack.sylvain.cloud`. [Detail](#yamtrack-detail). |
| [Open WebUI](https://openwebui.com/) | `openwebui` | Chat interface for the household on `openwebui.sylvain.cloud`; models only through Pangolin's AI Gateway; Pocket ID login. [Detail](#open-webui-detail). |
| [Beszel](https://beszel.dev/) | `beszel` | Host monitoring hub on `monitoring.sylvain.cloud`, one agent per host (`beszel_agent`). [Detail](#beszel-detail). |
| [VictoriaLogs](https://docs.victoriametrics.com/victorialogs/) | `victoria_logs` | Centralised logs of every host, 30 days, queried in LogsQL on `logs.sylvain.cloud/select/vmui/`; no backup. [Detail](#victorialogs-detail). |
| [Enclosed](https://github.com/CorentinTh/enclosed) | `enclosed` | End-to-end encrypted one-read notes on `pwpush.sylvain.cloud`; creating is behind the SSO, reading is open. [Detail](#enclosed-detail). |
| [PairDrop](https://github.com/schlagmichdoch/PairDrop) | `pairdrop` | Send files and text between devices (WebRTC) on `pairdrop.sylvain.cloud`. Stateless. [Detail](#pairdrop-detail). |
| [BentoPDF](https://github.com/alam00000/bentopdf) | `bentopdf` | PDF tools running in the browser on `bentopdf.sylvain.cloud`. Stateless. [Detail](#bentopdf-detail). |

## Pangolin VM (`ansible/pangolin.yaml`)

| App | Role | What it is |
|---|---|---|
| [Pocket ID](https://pocket-id.org/) | `pocket_id` | OIDC identity provider, passkeys only (ADR 0030), on `id.sylvain.cloud`, **outside the SSO wall**; never a Pangolin resource. [Detail](#pocket-id-detail). |
| [ntfy](https://ntfy.sh/) | `ntfy` | Push notifications of the homelab on `ntfy.sylvain.cloud`, off the house since ADR 0037; nothing without an account. [Detail](#ntfy-detail). |
| [Pangolin](https://pangolin.net/) | `pangolin` | The reverse proxy itself and its dashboard (`hall.sylvain.cloud`; `pangolin.sylvain.cloud`, the old name, stays for SSH and until its retirement: [runbook](runbooks/renommage-pangolin-hall.md)) |

## Raspberry Pi (`ansible/pi.yml`) and newt LXC

| App | Role | What it is |
|---|---|---|
| [Immich](https://immich.app/) | `immich` | Photo library. Machine learning runs first on the NAS (`immich_ml`), the Pi's own as the fallback. [Detail](#immich-detail). |
| [Immich Power Tools](https://github.com/immich-power-tools/immich-power-tools) | `immich` | Bulk management of Immich on `power-tools.sylvain.cloud`; each person signs in with their own Immich account. [Detail](#immich-power-tools-detail). |
| [Immich Selfie Timelapse](https://hub.docker.com/r/arnaudcayrol/immich-selfie-timelapse) | `immich` | Selfie timelapse videos from an Immich person's photos, on `timelapse.sylvain.cloud`. [Detail](#immich-selfie-timelapse-detail). |
| Gazette | `immich` | Own page to pick recent Immich photos and share them to the Famileo app, on `gazette.sylvain.cloud`. [Detail](#gazette-detail) |
| [Blocky](https://0xerr0r.github.io/blocky/) | `blocky` (also on the newt LXC, `ansible/lxc.yml`) | DNS resolver of the house with ad, tracker and malware blocking, two instances, today the DNS of Sylvain's workstation only (set on the workstation; the Bbox DHCP switch is postponed, to re-evaluate around March 2027). No public resource, no UI. [Detail](#blocky-detail). |

## flip (`ansible/flip.yml`)

| App | Role | What it is |
|---|---|---|
| Flip Planning | `flip_planning` | Team scheduling app ([planning-equipes](https://github.com/sylvainmetayer/planning-equipes)), production |
| Flip Planning Keycloak | `flip_planning` | Identity provider of the production, under `/auth` (realm `planning`, `tofu/keycloak_planning`); deployed once its secrets exist, the app plugged in by `flip_planning_oidc_enabled` |
| Promptoramix | `promptoramix` | AI bot for the Marmelab Linkx tournament, public without SSO, requests checked by HMAC signature |
| [OpenPost](https://openpo.st/) | `openpost` | Social media scheduler on `posts.sylvain.cloud` (the household); `/media/*` open without SSO. [Detail](#openpost-detail). |

## demo-planning (`ansible/demo-planning.yml`, by hand)

| App | Role | What it is |
|---|---|---|
| [Guestroll](https://achedon12.github.io/guestroll/) | `guestroll` | Event photo sharing on `guestroll.sylvain.cloud`: guests scan a QR code and upload from the browser, no account; guest and gallery paths open without SSO. [Detail](#guestroll-detail). |
| Flip Planning demo | `flip_planning`, `flip_planning_demo` | Public demo on `demo-planning.sylvain.dev`, open to every country without SSO, database reset every 30 min, no backup. [Detail](#flip-planning-demo-detail). |
| Ardoise demo | `ardoise` | Public demo of Ardoise on `demo-ardoise.sylvain.dev`: no account (every visitor is `demo`), open to every country without SSO, invented data reset every hour, no attachment, no backup; [ADR 0042](adr/0042-demo-publique-d-ardoise.md). |

## NAS (`ansible/nas.yml`, by hand)

| App | Role | What it is |
|---|---|---|
| [Jellyfin](https://jellyfin.org/) | `jellyfin` | Media server (films, series, music, books, audiobooks), **private**: `https://media.sylvain.cloud`, at home and through the Pangolin client. [Detail](#jellyfin-detail). |
| [MediaManager](https://github.com/maxdorninger/MediaManager) | `mediamanager` | **Paused** since 2026-12-28, replaced by [HolyArrs](https://github.com/HolyArrs/HolyArrs) on trial (same role): films and series requested, searched, downloaded behind a VPN and imported into their own folder of `media`; private, like Jellyfin. [Detail](#mediamanager-detail). |
| [rclone](https://rclone.org/) | `kdrive_sync`, `media_cold` | Not an app: nightly one-way copy of kDrive (WebDAV) into the `kdrive` shared folder, and nightly encrypted copy of the `media` share to OVH Cold Archive. [Detail](#rclone-detail). |
| [git](https://git-scm.com/) | `git_mirror` | Not an app: nightly mirror (`git clone --mirror`, every branch) of Sylvain's GitHub repositories, then in Borg. Nothing is ever deleted on the NAS. [Role README](../ansible/roles/git_mirror/README.md). |

## Cloudflare Pages (`tofu/docs`)

| App | Role | What it is |
|---|---|---|
| [Eleventy](https://www.11ty.dev/) | none (`docs-site/`) | This `docs/` folder as a public static site on `docs.sylvain.cloud` (no SSO, `noindex`). Stateless. [Detail](#eleventy-detail). |

## PikaPods

| App | Role | What it is |
|---|---|---|
| [Actual Budget](https://actualbudget.org/) | none (not deployed by this repo) | Household budget on `budget.sylvain.cloud`, a pod hosted by PikaPods; not deployed by this repo. [Detail](#actual-budget-detail). |

## Detail

### Homepage detail

Start page on `home.sylvain.cloud`: one link per public app, generated from `local.websites` (the `homepage` field of each entry, `homepage_links` output read by `docker.yml`), plus Jellyfin and the Pangolin dashboard. Widgets queried server-side (Beszel through a dedicated PocketBase superuser, the Uptime Kuma status page `sylvain-dev`, read-only Proxmox, Pangolin, Speedtest Tracker, Immich, Jellyfin and Karakeep keys, two Nextcloud calendars (Perso, Top nous), read through the `ical-filter` sidecar that drops their tasks (VTODO); each one dropped when its key is empty: [architecture.md](supervision.md#homepage-et-ses-widgets), [role README](../ansible/roles/homepage/README.md)); no Docker socket, nothing to back up

### Neonova detail

Static demo of the future Neonova site (nginx image from a private repo and private GHCR package), its production preview `apercu-neonova.sylvain.dev` (second container, drafts left out) and its tools site `outils-neonova.sylvain.dev` (third container, which also serves the former help site's pages under `/fiches/`; `aide-neonova.sylvain.dev` redirects there), all behind SSO and PIN

### Vitrine asso detail

Static demo of an association's site (nginx image from a private repo and private GHCR package, its name kept out of this repo in the SOPS key `vitrine_asso_image`), behind the SSO and a PIN

### Nextcloud to Infomaniak copy detail

**Temporary**, no container: `dav-copy.timer` (hourly once on) copies Nextcloud's calendars, tasks and contacts one way to Infomaniak (`dav_copy.py`, standard library only), during the parallel run before the phones switch over (started 12/11/2026, expected to end late December 2026 or early January 2027); monitor « Copie DAV : Nextcloud vers Infomaniak » (`cron_dav_copy.tf`). Not a backup. Played only when its four SOPS keys exist, timer on only once its state file is in place ([role README](../ansible/roles/dav_copy/README.md))

### Papra detail

The document app (it replaced Paperless-ngx in November 2026): scanned documents with OCR (Tesseract, `fra,eng`), tags and tagging rules, full-text search, on `papra.sylvain.cloud`, behind the SSO with no path opened (the local MCP server of `scripts/papra-mcp` passes it with a Pangolin access token). One container, SQLite and originals under `app-data/`, watched folder `ingestion/<org id>/`, fed by an optional mail intake (`papra-intake.timer`, IMAPS on a dedicated Infomaniak address, sender allow-list; off until `papra_intake_enabled`). New OVH bills dropped there by `papra-ovh.timer` (OVH API, read-only key, once a day; off until the three `papra_ovh_*` SOPS keys exist). Amount, expiry date and tags filled by `papra-enrich.timer` through the Pangolin AI gateway (tagged documents only, sensitive tags excluded; Papra's own AI module stays off). Sign-up closed (`papra_registration_enabled: false`): the first account is made by reopening it for one run (`-e papra_registration_enabled=true`)

### HealthLog detail

Health log on `sante.sylvain.cloud` (weight, blood pressure, sleep, labs; Withings by OAuth2, Health Connect export import, Claude through a personal Anthropic API key), behind the SSO and its own login; only the Withings notifications (`/api/withings/webhook/**`, one segment, guarded by a 64-hex secret in the path), the four routes of the Android app HealthLog Sync (one-time pairing code, then the phone's own token), the answer buttons of the mood reminder (`/api/notifications/action/**`, a signed single-use token in the path) and the MCP connector's OAuth discovery, registration and token endpoints are open without SSO; `/mcp` itself (read-only, `health:read`) takes a Pangolin access token, for Claude.ai and Open WebUI. PolyForm Noncommercial license: personal use only ([role README](../ansible/roles/healthlog/README.md))

### Guestroll detail

Event photo sharing on `guestroll.sylvain.cloud`: guests scan the event's QR code and upload from their browser, with no app and no account; the guest and gallery paths open without SSO from any country, the admin stays behind the SSO. Pocket ID sign-in (the household), local owner account kept. On the demo's netcup VPS, off the house (`ansible/demo-planning.yml`, by hand); files in a private, versioned OVH S3 bucket (`tofu/guestroll_storage`), SQLite database in Borg, a full nightly ZIP by the app in a second bucket; mail through Infomaniak and a ntfy webhook; the demo is switched off by hand on an event day; [ADR 0039](adr/0039-guestroll-sur-demo-planning.md)

### Pocket ID detail

A Traefik router of the `pangolin` role straight to the container, **outside the SSO wall and the FR/DE filter** (it serves the wall's login), never a Pangolin resource: [architecture.md](architecture.md#le-fournisseur-didentite-une-exception). On the wall, a Pocket ID login auto-provisions an external Pangolin user whose roles are rewritten at each login from its Pocket ID groups (one per app role, same name; EE license needed for several roles); internal accounts are untouched. SQLite backed up by the shared borgmatic template, in the restore test, not in Renovate's automerge. Deployed only if the SOPS key `pocket_id_encryption_key` exists. Procedure and rescue: [runbooks/pocket-id.md](runbooks/pocket-id.md); app-by-app support: [login-unifie-applis.md](login-unifie-applis.md).

### Homebox detail

Home inventory (items, locations, receipts, warranties) on `homebox.sylvain.cloud`, behind the SSO with no path opened (the local MCP server of `scripts/homebox-mcp` passes it with a Pangolin access token). Pocket ID sign-in (pilot, local login kept) once its two client keys exist. Sign-up closed (`homebox_allow_registration: false`): the first account is made by reopening it for one run (`-e homebox_allow_registration=true`), the next ones by a group invitation

### Grocy detail

Groceries and household ERP on `grocy.sylvain.cloud`: stock (best-before and opened tracking, Open Food Facts barcode lookup), shopping lists, recipes and meal plan, chores, batteries, equipment (tasks off). Settings in `GROCY_*` variables (`grocy_settings`), SQLite under `config/data/`. Behind the SSO with no path opened, then no login form of its own: Grocy trusts the `Remote-User` header that Pangolin's badger sets after its check (and strips from clients), and creates the account on first sight (`grocy_proxy_auth_enabled`, role defaults for the break glass). The Android app passes the SSO with Pangolin header authentication (HTTP Basic credentials in its server URL, `tofu output -raw grocy_mobile_server_url`), then a Grocy API key ([acces-mobile.md](acces-mobile.md)); the local MCP server of `scripts/grocy-mcp` passes the SSO with a Pangolin access token instead

### Speedtest Tracker detail

Internet line speed history (Ookla tests at 03:15, 09:15, 15:15 and 20:15, Paris time, never while borgmatic uploads or vzdump copies the VM; results kept with no limit) on `speedtest.sylvain.cloud`, behind the SSO with no path opened, plus its own account (no sign-up; the admin account is made by the first migration, password in the SOPS key `speedtest_tracker_admin_password`). Alert thresholds and notification channels are set in its UI only

### Yamtrack detail

Media tracker (films, series, anime, manga, games, books) on `yamtrack.sylvain.cloud`, behind the SSO with no path opened (its own role `yamtrack`, no member), then Yamtrack's own login; registration closed (`yamtrack_registration_enabled`). One container (nginx, gunicorn, celery) and its Redis (cache and queue, no volume). SQLite under `db/`, backed up by borgmatic (`.backup` copy + compose + `.env`), restore-tested. Jellyfin watched marks: the Jellyfin Webhook plugin (NAS) posts on the LAN to a small nginx of the project (`yamtrack-webhook`, `<VM LAN IP>:8787`, only `POST /webhook/jellyfin/<token>`, only from the NAS IP), never through Pangolin; one token and one plugin destination per person, set by hand in Jellyfin ([role README](../ansible/roles/yamtrack/README.md))

### Open WebUI detail

Chat interface for the household on `openwebui.sylvain.cloud`, behind the SSO, only a conversation shared with anyone (`/s/<id>`, `local.openwebui_share_paths`) open without it from any country (role `openwebui`, same Pocket ID group; the Android app Conduit passes it with a Pangolin access token, [acces-mobile.md](acces-mobile.md)), then login through Pocket ID (local sign-up closed, password form kept as the break glass). Slim image (no Ollama, no local embeddings, no RAG); web search through a private SearXNG in the same compose (internal network shared with Open WebUI alone, an egress network for SearXNG alone, no Pangolin resource, no published port, stateless, snippets only); models only through Pangolin's AI Gateway (`ia.sylvain.cloud`, virtual key `openwebui`: Claude Haiku, Sonnet and Opus 5.5, Infomaniak's open models and `maison` on Sylvain's PC, capped by the gateway: 2 M tokens hard and 10 USD soft per sliding 30 days). Admin-only « Journaux » tool: the VictoriaLogs MCP server (`mcp-victorialogs`, `victoria_logs` role) over an internal network shared with Open WebUI alone; also admin-only: Monica and HealthLog by MCP, Karakeep search, Popote's meals and groceries, the guides of docs.sylvain.cloud, the state of the monitors, backups and hosts. One container; SQLite (`data/webui.db`) copied by borgmatic (`VACUUM INTO` + compose + `.env`), restore-tested ([role README](../ansible/roles/openwebui/README.md))

### ntfy detail

Push notifications of the homelab on `ntfy.sylvain.cloud` (off the house since ADR 0037: a Pangolin resource whose target is the container itself, on the instance's `local` site, with no Newt and no Pangolin probe), relayed to the phones through ntfy.sh (`upstream-base-url`: it only sees message ids). Nothing without an account (`auth-default-access: deny-all`); accounts, grants and tokens declared in `server.yml` by the role: `sylvain` (phone app, read on every topic with `sylvain:*:ro`, read-write on the producer topics) and one write-only token per producer on its own topic (`uptime-kuma`, `scripts`, `github`: the CI's Trivy workflow; `canary`: the Canarytokens.org webhook, `ansible/roles/canary/README.md`; `healthlog`: HealthLog's notifications; `mediamanager`: MediaManager's import notices; `guestroll`: Guestroll's webhook; `ardoise`: Ardoise's expense notices, one topic for every project; `fraicheur`: Fraîcheur's advice). The web interface is behind the SSO; `/`, each producer topic and `/*/json`, `/*/ws`, `/*/auth` are open without SSO, from any country, for the apps and publishers, guarded by ntfy's own auth. Uptime Kuma alerts every monitor on ntfy (`tofu/pangolin_config/notifications.tf`), what matters most also on Telegram (`local.alert_notification_ids`), the SSH login monitors on Telegram only

### Beszel detail

Host monitoring hub (CPU, memory, disks, network, containers, S.M.A.R.T.) on `monitoring.sylvain.cloud`; one agent per host (`beszel_agent`: docker, pi, pangolin, flip, demo-planning, newt-lxc, NAS, the Proxmox host). Behind the SSO, plus its own Beszel account; the hub port is also published on the LAN (192.168.1.216:8090), where only the Beszel account protects it

### VictoriaLogs detail

Centralised logs of every host, 30 days, queried in LogsQL on `logs.sylvain.cloud/select/vmui/`: behind the SSO, then vmauth's own account. vmauth (`victoria-logs-auth`) is the only way in, also published on the LAN (192.168.1.216:9428) for the agents, each with a write-only account. One Vector agent per host (`log_agent`: docker, pi, pangolin with Traefik's access log and CrowdSec, flip, newt-lxc, NAS) ships journald and container logs; pangolin and flip through Pangolin (PASS on `/insert/jsonline` plus a per-agent access token). Its official MCP server (`mcp-victorialogs`, read-only vmauth account, internal networks only) lets Sylvain query the logs in natural language from Open WebUI. No backup: logs are reproducible

### Enclosed detail

End-to-end encrypted notes on `pwpush.sylvain.cloud`, deleted after one read, expired after a few days: hands a renewed token or key over as a link (`enclosed-share` on the VM reads it on stdin and prints only the link). Creating (the form, `POST /api/notes`) is behind the SSO; reading a note (`/<id>`, `/assets/*`, `GET /api/notes/<id>[/exists]`) is open without SSO from any country (`local.enclosed_read_paths`). No Enclosed account. Ephemeral secrets on purpose: not backed up, not in the restore test ([role README](../ansible/roles/enclosed/README.md))

### PairDrop detail

Send files and text between devices (WebRTC peer to peer) on `pairdrop.sylvain.cloud`, behind the SSO with no path opened, its own role `pairdrop` with no member (Pangolin admins only). Stateless: not backed up, not in the restore test. No TURN server (not added): across different networks a transfer may fail ([role README](../ansible/roles/pairdrop/README.md))

### BentoPDF detail

PDF tools (merge, split, compress, convert, sign, OCR...) on `bentopdf.sylvain.cloud`, behind the SSO with no path opened, its own role `bentopdf` with no member (Pangolin admins only). Static nginx: every operation runs in the browser, the files never reach the VM. The WASM modules and the OCR engine and language data are fetched by the browser from `cdn.jsdelivr.net` (the OCR fonts from `rawcdn.githack.com`). Stateless: not backed up, not in the restore test ([role README](../ansible/roles/bentopdf/README.md))

### Eleventy detail

Built by Cloudflare Pages on every push touching `docs/` or `docs-site/` ([`tofu/docs`](../tofu/docs/README.md)); the Lint workflow runs the same build, so a broken link or anchor fails the PR. To read a runbook from a phone during an incident or hand a page to a guest; independent of the house and of Pangolin ([site README](../docs-site/README.md)).

### Immich detail

Photo library. Its machine learning runs first on the NAS (role `immich_ml`, OpenVINO on the N100, port 3003 with no auth, served to the Pi alone by `nas-proxy`, never in Pangolin), the Pi's own as the fallback; an Immich bump is deployed there by hand ([role README](../ansible/roles/immich_ml/README.md))

### Blocky detail

DNS resolver of the house with ad, tracker and malware blocking (HaGeZi lists), two instances, a container on the Pi and a binary on the LXC; today the DNS of Sylvain's workstation only (set on the workstation; the Bbox DHCP switch is postponed, to re-evaluate around March 2027). No public resource, no UI: the allowlist is a role variable. See [runbooks/dns-blocky.md](runbooks/dns-blocky.md)

### Immich Power Tools detail

Bulk management of Immich (people, merge suggestions, missing locations, dates, albums, analytics) on `power-tools.sylvain.cloud`. Each person signs in with their own Immich account (OAuth through Immich, hence Pocket ID; no API key since 2026-11-06) and acts with their own rights; it reads the Immich database directly, queries scoped to the signed-in user. Behind the SSO with its own role `immich-power-tools` (the household, from the Pocket ID group), no path opened, no home-IP rule. Nothing persisted (tmpfs), no backup ([role README](../ansible/roles/immich/README.md))

### Immich Selfie Timelapse detail

Selfie timelapse videos built from an Immich person's photos, through an Immich API key (SOPS `immich_timelapse_api_key`). No login of its own: `timelapse.sylvain.cloud` behind the SSO, its own role `immich-selfie-timelapse` with no member (Pangolin admins only); no port published on the LAN

### Gazette detail

Our own small Go server ([README of the role](../ansible/roles/immich/README.md#gazette), private repository, public image) on `gazette.sylvain.cloud`: a grid of Immich photos filtered by person, period, town, album or description, 1 to 4 photos per message with a text assembled from three fields, shared by hand to the Famileo app through the phone's share sheet. Photos already sent go to an Immich album. Never calls Famileo. A « Voyages » tab makes an Immich album of a finished TREK trip, on a click only; ntfy reminders on Sunday at 18:00 and the day after a return. Behind the SSO with its own role `gazette` without member. Nothing persisted, no backup

### Flip Planning demo detail

Public demo (`demo-planning.sylvain.dev`), on its own netcup VPS (shared with Guestroll since ADR 0039) (`ansible/demo-planning.yml`, run by hand; served by its own Newt, SSH open to Pangolin only): open to every country without SSO, the application's demo mode, database reset to the reference dump every 30 min, no backup, egress filtered on the host; [ADR 0038](adr/0038-demo-planning-publique.md).

### OpenPost detail

Social media scheduler on `posts.sylvain.cloud` (the household): one container, its own PostgreSQL inside since v8; `/media/*` open without SSO so the networks can fetch the media; Pocket ID login set by the role from the Tofu outputs, registration kept open behind the SSO wall; writing assistant (image alt text, shortening a post) through Pangolin's AI Gateway (`ia.sylvain.cloud`, virtual key `openpost`, model `claude-haiku-5-5`; the prompts go to Anthropic) ([role README](../ansible/roles/openpost/README.md))

### Jellyfin detail

Not public, one name everywhere: **`https://media.sylvain.cloud`**, with or without `:8443`, at home and outside with the Pangolin client (role `jellyfin`; the private resource of that alias, TCP 443 and 8443, served by the NAS's own Newt, site `nas`). The public A record points at the NAS's LAN IP (`tofu/dns/media.tf`); TLS by the NAS's Traefik (role `nas_proxy`, container `nas-proxy`, Let's Encrypt DNS-01 with the OVH key `nas_ovh_*`), and the host's 443 is held by the relay `nas-proxy-443`: how both work, and what happens when UGOS takes the 443 back, in [architecture.md](architecture.md#le-nas-prive-partout). Without a port at home only while UGOS's HTTPS redirect setting stays unticked; `:8443` never depends on it. Fallback: `http://192.168.1.137:8096` on the LAN. Jellyfin's "Known proxies" must hold Traefik's fixed IP on Jellyfin's `media` network, `172.30.96.10`. Jellyfin accounts of its own; Pocket ID sign-in through the SSO-Auth plugin (role `jellyfin`, group `jellyfin`), local passwords and Quick Connect kept ([login-unifie-applis.md](login-unifie-applis.md)). User guide (apps, casting, file naming, transcoding, ffmpeg): [media.md](media.md). Its config and database (`/volume1/docker/jellyfin/config`, SQLite copied by `sqlite3`, `VACUUM INTO` in WAL) are backed up nightly by borgmatic in a container on the NAS (monitor « Backup Jellyfin », `tofu/pangolin_config/backup_jellyfin.tf`; restore-tested). Books, audiobooks, music and game clips are in borg (repository `media`); films and series are not: `media_cold` copies them, with the rest of `media` (except its `mediamanager/` folder, HolyArrs' own), to OVH Cold Archive every night ([ADR 0043](adr/0043-copie-froide-des-films.md)).

### MediaManager detail

**Paused since 2026-12-28, replaced by [HolyArrs](https://github.com/HolyArrs/HolyArrs) on trial** (`https://holyarrs.sylvain.cloud`, private, same role `mediamanager` and same compose project, `mediamanager_holyarrs_enabled`): one app that searches and imports in place of MediaManager and Prowlarr, inside gluetun's network, with the same qBittorrent and the same folder; Pocket ID login, Pangolin role `mediamanager-admin` ([role README](../ansible/roles/mediamanager/README.md#holyarrs-essai)). The rest of this paragraph is the paused setup.

**On trial**: films and series requested in MediaManager, searched by Prowlarr (public trackers), downloaded by qBittorrent through gluetun (WireGuard, ProtonVPN by default with port forwarding, kill switch: qBittorrent and Prowlarr only have gluetun's network, and are not deployed at all until the SOPS key `mediamanager_wireguard_private_key` is set), imported by hardlink into its own folder of the `media` share (`/volume1/media/mediamanager`), read by Jellyfin through two libraries of its own (« Nouveautés films », « Nouveautés séries »). PostgreSQL 17. Private only, like Jellyfin ([architecture.md](architecture.md#le-nas-prive-partout)): `https://mediamanager.sylvain.cloud` (or `:8443`) through the NAS's Traefik (`nas_proxy`), at home and through the Pangolin client (role `mediamanager`, site `nas`). The qBittorrent and Prowlarr UIs go the same way (`https://qbittorrent.sylvain.cloud`, `https://prowlarr.sylvain.cloud`; Pangolin role `mediamanager-admin`, Sylvain only; behind Pocket ID through oauth2-proxy on the NAS's Traefik, group `mediamanager-admin`; their own logins kept; SSH tunnel to the NAS's `127.0.0.1` as fallback). Config backed up by borgmatic, and its PostgreSQL database as a `pg_dump -Fc` written by a `borgmatic.service` drop-in just before each NAS run (the NAS's borgmatic container has no `docker exec`). The dump stays out of `.github/restore-test/apps.json` while the trial lasts. Trial procedure, VPN leak check and removal: [role README](../ansible/roles/mediamanager/README.md).

### Actual Budget detail

Household budget on `budget.sylvain.cloud`, a pod hosted by PikaPods; the DNS CNAME to PikaPods is set outside Tofu (`tofu/dns/caa.tf`), and only its Uptime Kuma monitor (`external_monitors.tf`) and its Pocket ID client (`pocket_id.tf`, OpenID set in its UI, group `actual`) are in the repository. Backup: the pod's PikaPods Backups option, on (confirmed by Sylvain on 2026-11-11; destination and retention are set in PikaPods, outside the repository); not in Borg nor in the restore test; an export made in the app was reloaded offline on 2026-12-28, the pod's own backup never ([matrice-des-donnees.md](matrice-des-donnees.md))

### rclone detail

`media_cold`: the `media` share (all but the `mediamanager/` folder, used by HolyArrs, and the temporary folders) to OVH Cold Archive, encrypted, at 05:00, never deleting ([ADR 0043](adr/0043-copie-froide-des-films.md), [runbook](runbooks/restaurer-films-froids.md)).

`kdrive_sync`, not an app: a nightly one-way copy of kDrive (WebDAV) into the `kdrive` shared folder, minus the films and digiKam trash excluded in `host_vars/nas`, `rclone copy` only (nothing is ever deleted on the NAS; a file replaced in kDrive keeps its previous version under `versions/`), `kdrive-sync.timer` at 04:00, monitor « kDrive vers NAS ». Not in borg (decision of 07/11: too big for the Storage Box); protected by this mirror plus UGOS Btrfs snapshots set by hand. Setup and recovery: [runbooks/kdrive-nas.md](runbooks/kdrive-nas.md)

The NAS admin page and Proxmox are not public: they are Pangolin private resources (`nas.sylvain.cloud`, `pve.internal`, `tofu/pangolin_config/private_resources.tf`), served by the Newt LXC. The NAS admin page (UGOS) is **`https://nas.sylvain.cloud`** (or `:8443`), at home and through the Pangolin client, via the same NAS Traefik (public A record to the NAS's LAN IP, `tofu/dns/nas.tf`); fallback `http://192.168.1.137:9999`.

This is the reference list of the apps (AGENTS.md points here). To add, pause or remove an app, see the `new-app` and `remove-app` skills under `.claude/skills/` and [conventions/app-lifecycle.md](conventions/app-lifecycle.md).
