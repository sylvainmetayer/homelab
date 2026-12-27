# AGENTS.md

Guidance for coding agents (Claude Code loads this file in every session). It is an **index**: what the repo is, the commands, the rules whose breach causes an outage or a leak, and where every detail lives. Read the file the map points to before changing that area.

## What this repo is

A personal homelab infrastructure-as-code project (French comments/docs, English code). Deployment targets:

1. **Pangolin** — a Hetzner Cloud VM running Pangolin Zero Trust (Traefik-based reverse proxy / tunnel), provisioned by `tofu/pangolin` and configured by `ansible/pangolin.yaml`.
2. **Proxmox** — a local Docker VM provisioned by `tofu/proxmox` and configured by `ansible/docker.yml`, running the self-hosted apps (`docs/apps.md` lists every app, its role and its host), plus a Newt LXC container (`proxmox_newt_lxc.tf`, configured by `ansible/lxc.yml`) that serves the `proxmox-lxc` site: the LAN private resources, through which the CI reaches the home hosts.
3. **Flip** — a Hetzner Cloud VM with **no public IP** (private network only), provisioned by `tofu/pangolin/flip.tf` and configured by `ansible/flip.yml`, dedicated to Flip Planning (production, with its Keycloak under `/auth` once its secrets exist, `tofu/keycloak_planning/README.md`; the public demo has its own server, below), plus Promptoramix (the Linkx tournament AI bot: no database, its one volume a move log left out of the backups) and OpenPost (social media scheduler, `posts.sylvain.cloud`: one container, its own PostgreSQL inside since v8; `ansible/roles/openpost/README.md`). Pangolin reaches it through the Newt running on it (site `flip`); it reaches the Internet through Pangolin, which NATs for the private network (`hcloud_network_route` in `tofu/pangolin/nat.tf`, roles `nat_gateway` on Pangolin and `nat_client` on flip).

4. **demo-planning** — a netcup VPS (VPS Lite 1) ordered in the netcup console, a static host of `ansible/inventory/hosts` whose IP stays out of this public repo: SOPS key `demo_planning_ansible_host`, read by `host_vars/demo-planning` (no Tofu; `ansible/demo-planning.yml`, run by hand only; SSH open to Pangolin only, Ansible jumps through it like for flip), carrying the public Flip Planning demo: open to every country without SSO, reset to a reference dump every 30 min, no backup, egress filtered on the host (`flip_planning_demo` role, ADR 0038); the public Ardoise demo (`demo-ardoise.sylvain.dev`, role `ardoise` with `ardoise_demo: true`, never set on the household's instance: every visitor is the account `demo`, invented data reset every hour, ADR 0042); and Guestroll (`guestroll.sylvain.cloud`, event photos by QR code, ADR 0039): files in a versioned OVH S3 bucket (`tofu/guestroll_storage`), SQLite database in Borg (the host's only backup), deployed only once its SOPS keys exist; the demo is stopped by hand on an event day (`ansible/roles/guestroll/README.md`).

Also: a Raspberry Pi (`ansible/pi.yml`, Immich, Blocky), the Ugreen NAS (`ansible/nas.yml`, Jellyfin), the Proxmox host itself (`ansible/pve.yml`), and a Hetzner Storage Box used purely as an Ansible group (`backups`) for remote backup folder provisioning.

Stack: **OpenTofu** (infra) → **Ansible** (host config + app deploy via Docker Compose) → **SOPS/Age** (secrets) → **Borgmatic** (backups to Hetzner Storage Box).

Pour les humains : la carte du homelab est dans `docs/architecture.md`, les procédures d'incident dans `docs/runbooks/`, les décisions d'architecture (ADR, une par fichier, index et modèle dans `docs/adr/README.md`) dans `docs/adr/` : une nouvelle décision structurante y ajoute un fichier.

## Commands

All commands run through **mise** (not make). Tool versions are pinned in `mise.toml`; run `mise install` once, then `uv sync` for the Python venv.

```bash
mise run init-pangolin  # tofu/pangolin; then plan-pangolin, apply-pangolin
mise run init-proxmox   # tofu/proxmox; then plan-proxmox, apply-proxmox
mise run init-ref       # tofu/ref (GITHUB_TOKEN exporté avant); then plan-ref, apply-ref
mise run init-planning  # tofu/planning (GITHUB_TOKEN exporté avant); then plan-planning, apply-planning
mise run init-ardoise   # tofu/ardoise, the ardoise.sylvain.dev showcase (GITHUB_TOKEN exporté avant); then plan-ardoise, apply-ardoise
mise run tofu <module> <command…>  # any other module: mise run tofu pangolin_config plan (no init, no provider-fork before)
mise run provider-fork # fetch the Pangolin provider fork; needed before any `tofu init` of tofu/pangolin_config (lint and tofu-test run it)
mise run lint        # tofu fmt -check -recursive + init -backend=false && validate of every module
mise run fix-lint    # tofu fmt -recursive
mise run ansible-lint
mise run lint-ci     # zizmor, actionlint, hadolint
mise run molecule [role]   # Molecule scenario of one role (all when omitted); builds the test image first
mise run tofu-test         # tofu test of every tofu/<module> that has a tests/ dir
mise run generate_password # prints the sha512 hash to store as host_user_password_hash
mise run secrets-scan      # gitleaks over the whole history
mise run ssh-audit | audit-pocket-id | install-hooks | molecule-image  # sshd policy check of docker/pi/newt-lxc/Pangolin (LAN, no login) | passive security audit of Pocket ID (rerun after each upgrade) | pre-commit gitleaks hook | build the Molecule test image
mise run test-cle-secours <keyfile>  # quarterly secours age key test, sets dernier_test (docs/runbooks/test-cle-secours.md)
```

`mise run lint` validates the same modules as the `OpenTofu lint` job (pangolin, proxmox, pangolin_config, dns, github, ref, s3_state, keepass_backup, guestroll_storage, media_cold_storage, site, 1y, keycloak_planning, planning, ardoise, docs, kdvc), without touching any state. Modules with no plan task (`pangolin_config`, `dns`, `github`…): `mise exec -- tofu -chdir=tofu/<module> plan`. CI script tests: `python -I -m unittest discover -s .github/scripts -p 'test_*.py'`.

There is no mise task running a playbook and no `site.yml`: from `ansible/`, run the playbook of the host group you change (`00-setup.yaml`, `docker.yml`, `flip.yml`, `demo-planning.yml`, `pangolin.yaml`, `pi.yml`, `lxc.yml`, `nas.yml`, `pve.yml`, `backup.yaml`, `pc-nas.yml`, `pc-support.yml`), with `--check`, `--tags <role>`, `-v`. **No `-i`**: `ansible.cfg` sets `inventory = ./inventory` (`proxmox.py`, `hetzner.py` and `hosts` together); `-i inventory/hosts` alone would only know the static hosts (Pi, LXC, NAS, Proxmox host, demo-planning). Every run is logged to `ansible/run.log`. Detail (inventory, flip's bastion jump, the host table): `docs/conventions/ansible.md`.

## Hard rules (one line each; the pointer has the detail)

- **Never commit on `main`, nor in the main checkout**: one git worktree per branch, a PR per change. Sylvain runs the applies and deploys himself unless he delegates them in the session.
- **Merge to `main` deploys**: a push touching `ansible/roles/**`, a host playbook, `ansible/host_vars/<host>/`, `ansible/group_vars/all/**`, `ansible/tasks/**`, `ansible/requirements.yml` runs `deploy-docker-app` against the real hosts, with the tags `resolve_docker_tags.py` derives (a role's `README.md` deploys nothing; a playbook's changed role entries deploy their tags, any other playbook change or a host_vars change the whole playbook, a shared file all four playbooks whole; `docs/**` or `docs-site/**` deploys nothing on a host: Cloudflare Pages rebuilds docs.sylvain.cloud; a bump of the `secrets/` submodule deploys nothing). `nas.yml`, `pve.yml`, `lxc.yml`, `pc-support.yml` and `demo-planning.yml` are never run by CI: by hand only. Between 19:00 and 08:00 Paris time the run is cancelled and the next one (a morning `schedule`, a later push) deploys everything since the last success; `workflow_dispatch` is always immediate (ADR 0029). → `docs/conventions/ci.md`
- **SOPS precedence**: keys of `secrets/ansible.sops.yaml` land in the `include_vars` layer and beat role defaults, host_vars, play and role-entry `vars:`; so a SOPS key never bears the name of a variable a playbook or role sets (prefix per instance, hand it over in the role entry's `vars:`). `check_sops_shadowing.py` fails on it. → `docs/conventions/secrets.md`
- **Facts are read as `ansible_facts[...]`**: `inject_facts_as_vars = False` (`ansible.cfg`, and Molecule), so a bare `ansible_<fact>` is undefined. → `docs/conventions/secrets.md`
- **Secrets live in the `secrets/` submodule** (private `homelab-secrets`, ADR 0018): `git submodule update --init` in every clone and worktree; a secret change is a commit pushed there, then the submodule bump here in a PR; never bring a SOPS file or the inventory back into this public repo. → `docs/conventions/secrets.md`
- **Every SOPS key has a `secrets/secrets-rotation.yaml` entry** (added/removed with the key; `last_rotated` + `estimated: false` after a rotation). → `docs/conventions/secrets.md`, `docs/runbooks/rotation-des-secrets.md`
- **Secrets in Ansible**: `compose.yaml`/`.env` templated `0600` with `diff: false`; every `set_fact` of a push URL or token `no_log: true` (else `--diff`/`-v` write them to `run.log` and the CI logs). Never a secret-looking literal in Molecule (GitGuardian). → new-app skill
- **Pangolin provider: declare every optional+computed attribute.** Undeclared, the plan says « No changes » whatever the live value (two outages: flip-planning's targets destroyed, targets stored with no probe scheme → 503). `pangolin_resource` takes them from `local.resource_pins` (`resource_defaults.tf`), targets get their `hc_*` from `websites.tf`. Not needed on Uptime Kuma monitors: `breml/uptimekuma` 0.8.1 gives each a fixed default it re-reads from the API, so a UI change shows in the plan (re-check on a provider upgrade). → `tofu/pangolin_config/README.md`
- **Going back to an upstream provider that wipes `pangolin_site_resource` bindings on update** (1.6.1 did: empty `roleIds`/`userIds`/`clientIds`) needs `replace_triggered_by` back on every binding first; the fork keeps them. → `tofu/pangolin_config/README.md`
- **Public Pangolin resources let FR and DE only** (`rules.tf`), except the public Flip Planning demo `demo-planning.sylvain.dev` (no SSO, one PASS `/*` at priority 3 opens it to every country, `pangolin_resource_rule.demo_planning_worldwide`, ADR 0038), the public Ardoise demo `demo-ardoise.sylvain.dev` (the same way, `demo_ardoise_worldwide`, ADR 0042) and the AI gateway `ia.sylvain.cloud` (mode `inference`: Pangolin refuses any rule on it; virtual keys and monthly budgets: tokens `hard`, USD `soft`, 30 sliding days, since 1.27.0; named in `local.unruled_resources`); every path ACCEPT (no SSO, from anywhere) goes through `local.path_bypasses`, read off the image version in `path_bypass_images.json`. → `tofu/pangolin_config/README.md`
- **The drill copy of the docker VM is isolated by `drill_mode`** (group `drill`, `docker.yml -e drill_target=drill`): no Newt, borgmatic masked and read-only (`borg-readonly`, `restore-test` subaccount), `terraform_outputs = {}`, reporting roles skipped, Hetzner firewall allowing SSH in and no SMTP/IMAP out; never `backup.yaml` for it, never Newt on it (one exception, a dead Pi: `pi.yml -e drill_newt=true`, `docs/runbooks/pi-mort.md`). A new app that sends something on its own goes in the runbook and is excluded from `docker.yml` if nothing else stops it. → `docs/runbooks/reconstruction-vm-docker.md`, `ansible/roles/docker_drill/README.md`
- **The solver bench servers carry a copy of the production database** (`tofu/pangolin/bench.tf`, off by default, group `bench`): their egress is filtered on the host by cloud-init (no SMTP/IMAP/SSH, no private network), no Newt, no backup, never a playbook; destroy them once measured and check the state. → `tofu/pangolin/README.md`
- **Never point Ansible at `flip.internal`** (served by flip's own Newt: a play restarting newt or docker cuts its own connection). → `docs/conventions/ansible.md`
- **`ansible/known_hosts` is strict** (`StrictHostKeyChecking=yes`, bastion jump included): a rebuilt host's key is read on the host, never `ssh-keyscan`. → `tofu/pangolin/README.md`, `docs/runbooks/cle-hote-ssh-changee.md`
- **Resource limits doctrine** (Docker VM: 3 cores / 12 GiB on an entry-level SATA SSD): `mem_limit` ≈ 2× measured peak on every service, `mem_reservation` on DBs, no `cpus:` except `cpus: 2.00` + `cpu_shares: 512` on batch workers. → `docs/conventions/resource-limits.md`
- **No `import` block in a tested module**: it makes `tofu test` panic; use the `tofu import` CLI documented in the module's README. → `docs/conventions/tests.md`
- **Renovate automerge is an allowlist of stateless images** (and action patches); never add a DB image, `flip_planning`, or an image of `path_bypass_images.json`. A merged image that crashes: revert **and** drop it from the allowlist. → `docs/conventions/ci.md`
- **`.github/workflows/actions.lock` follows every `uses:`** (SHA kept inline, ADR 0036): after adding a workflow or changing a `uses:`, run `gh actions-lock --ignore-local-actions --no-narrow` (extension pinned `v0.5.1`) and read the diff; never edit or delete the lock, never `--accept-moved`. → `docs/conventions/ci.md`
- **Pausing an app moves four switches together** (`<service>_enabled: false`, `enabled = false` in `local.websites`, the paused list in `pangolin_config`'s invariants, `"paused": true` in `apps.json`) plus Renovate's « Paused apps » rules. → `docs/runbooks/app-en-pause.md`, `docs/conventions/app-lifecycle.md`
- **Backups are Borgmatic through the one shared template** (`borgmatic` role, `tasks_from: app.yml`), never a live DB directory, never borgmatic's `sqlite_databases`. → `ansible/roles/borgmatic/README.md`, `borgmatic-backup` skill
- **Public HTTP routing is Tofu-managed** (`website_<service>.tf` entry of `local.websites`), never Docker labels; the app joins the external `newt` network, its DB never does. → `pangolin-route` skill
- **A role applied more than once** (`flip_planning`): overrides as role-entry `vars:`, never `host_vars`, a `set_fact` or a SOPS key of the same name. → `docs/conventions/app-lifecycle.md`

## Skills and agent

- `new-app` (`.claude/skills/new-app/`): add an app; holds the former « Adding a new app role » section. Delegates to `pangolin-route` (Pangolin resource, targets, SSO, monitors) and `borgmatic-backup`.
- `remove-app`: decommission an app (`decommission_app` role, `--tags decommission`), then grep the repo for the name.
- `pangolin-config-plan`: worktree on `origin/main`, `tofu plan` of `tofu/pangolin_config`, the traps of a plan that lies, and the narrow cases an agent may apply alone.
- `pocket-id-app`: connect an app to Pocket ID (client and groups in Tofu, secret to the role via `terraform_outputs`, admin/user through groups or claims, break glass kept), with the questions to ask first and the pitfalls already hit.
- `provider-fork-release`: fix the Pangolin provider fork, build and publish its prerelease by hand, bump the homelab to it with an empty full plan.
- `homelab-reviewer` agent: review a diff before `tofu apply` / `ansible-playbook`.

## Current state worth knowing

- `tofu/pangolin_config` runs a build of the fork of the Pangolin provider (`1.7.0-sylvain.7`), source still `stackopshq/pangolin`, until upstream takes the fixes. → `docs/adr/0021-provider-pangolin-du-fork.md`
- The state of `tofu/pangolin_config` is encrypted like every other state (audit sc1, migrated on 2026-11-12): `encryption.tf` with a passphrase of its own (`TF_VAR_pangolin_config_state_passphrase`, same value as `tofu_state_passphrase` of `secrets/ansible.sops.yaml`; the CI's Age key reads that one, never the common one), no fallback (a state in clear is refused); `tofu/site` and `tofu/github` decrypt it for their `terraform_remote_state`. Ansible no longer downloads it: `ansible/tasks/pangolin_config_outputs.yml` runs `tofu output -json` in the module, which must be initialised (`mise run provider-fork`, then `mise exec -- tofu -chdir=tofu/pangolin_config init`; the CI step « Init tofu/pangolin_config to read its outputs » does it, with the passphrase). → `docs/conventions/ansible.md`, `docs/conventions/opentofu.md`
- Certificates: one Let's Encrypt wildcard per zone (`*.sylvain.cloud`, `*.sylvain.dev`) by DNS-01 on Pangolin (resolver `letsencrypt-dns`, OVH key `pangolin_ovh_*`, set in both `domain1` of the `pangolin` role and `tofu/pangolin_config/domains.tf`) and on the NAS (`nas_proxy_wildcard_domain`); CAA `issuewild` in `tofu/dns/caa.tf`. Traefik serves a per-name certificate left in `acme.json` before the wildcard: the former ones were removed on 2026-11-13, only the apexes, `memoire.epsi` and the three private-resource names `print`/`bbox-internal`/`nas-internal` (HTTP-01 routers) remain on Pangolin, none on the NAS. → ADR 0031, `ansible/roles/pangolin/README.md`
- The Pangolin dashboard is `hall.sylvain.cloud` (`pangolin_dashboard_url`); `pangolin.sylvain.cloud` (`pangolin_dashboard_legacy_url`) is still served for the API/WebSocket of the Newt and OLM not yet migrated (`newt_endpoint`, OLM action and CI workflow, family support sheets stay on it, and so does SSH), its pages 302 to hall; `pangolin_gerbil_endpoint` stays on it. Never empty the legacy variable before the clients migrated. → `ansible/roles/pangolin/README.md`, `docs/runbooks/renommage-pangolin-hall.md`
- Papra (role `papra`, `papra.sylvain.cloud`) is the document app (it replaced Paperless-ngx, removed 2026-11-07). Its OCR fetches models from `cdn.jsdelivr.net` per document. → `ansible/roles/papra/README.md`
- MediaManager (role `mediamanager`, NAS, `https://mediamanager.sylvain.cloud` private, via `nas_proxy` like Jellyfin) is on trial, in its own folder of the `media` share (`media/mediamanager`, read by the Jellyfin libraries « Nouveautés films/séries », never a collection folder); qBittorrent/Prowlarr behind gluetun (ProtonVPN, NL/CH), their UIs at `https://qbittorrent.sylvain.cloud` / `https://prowlarr.sylvain.cloud` the same way for the Pangolin role `mediamanager-admin` only, rendered because `mediamanager_wireguard_private_key` is set (its certificate expires yearly); its PostgreSQL is dumped by a `borgmatic.service` drop-in before each NAS run (the borgmatic container has no docker). → `ansible/roles/mediamanager/README.md`

- ntfy (role `ntfy`, `ntfy.sylvain.cloud`) runs on the **Pangolin VM** since 2026-11-17 (ADR 0037, after a power cut at home took the notifications down with everything else): `pangolin.yaml --tags ntfy`, `/opt/ntfy`, plain `docker compose up -d` on the stack's `pangolin` network like Pocket ID, no `dc@`. Still a Pangolin resource (`local.websites`), but its target is on the instance's `local` site, with **no Pangolin probe** (`hc_enabled` off for local-site targets in `websites.tf`: no Newt runs it, and a probed target there stays `unhealthy`, i.e. 503). → `ansible/roles/ntfy/README.md`

- Pocket ID (role `pocket_id`, Pangolin VM, `id.sylvain.cloud`) is the identity provider (ADR 0030, replaces 0016; pilot closed 2026-11-07, the wall's login page jumps straight to it through `skip_to_idp_id`): **never a Pangolin resource** (it serves the SSO wall's login), a Traefik router of the `pangolin` role (`pangolin_idp_host`) outside the FR/DE filter, rendered only if the SOPS key `pocket_id_encryption_key` exists; Homebox (Sylvain only), TREK (the household; admin role from the Pocket ID group `trek-admin`), HealthLog (Sylvain only), Dawarich (the household), Beszel (Sylvain only; its provider and secret live only in the hub's PocketBase data, entered by hand), Immich and Wishlist (the household; set in their own admin UI, secret entered by hand; Immich admin from the group `immich-admin`), Karakeep, Papra, Yamtrack (the household, settings from the Tofu outputs; Yamtrack links by hand from its settings), Open WebUI (the household, settings from the Tofu outputs; the first account is admin, so Sylvain signs in first), Flip Planning (not the app: the Keycloak realm `planning` federates Pocket ID, IdP `pocket-id` in `tofu/keycloak_planning`, client secret read from `pangolin_config`'s state, so apply that module first; group `flip-planning`), Monica 6 (role `monica_crm`, `crm.sylvain.cloud`, own group `monica-crm`, settings from the Tofu outputs; no linking by email: the hand-made account links Pocket ID from its security settings; local password kept), OpenPost (the household, on flip, settings from the Tofu outputs; no linking by email: an existing account links its identity from its profile; local password kept), Ardoise (its Android app only, the web stays behind the wall: public PKCE client `ardoise-android`, the server redeems the code on `/api/v1/auth/oidc` and returns an app password; `/api/v1/*` is opened without SSO, token on every other route), Guestroll (the household, on demo-planning, settings from the Tofu outputs; reads no group, roles stay in the app; first login creates an organizer account, the local owner `admin` links its identity from its account page; local login kept), MediaManager (trial, image `master` pinned by digest; `registration_enabled = false`: OIDC creates no account, an admin adds people in Settings → Users), Nextcloud (user_oidc, links by uid = Pocket ID username), FreshRSS (image's mod_auth_openidc + `http_auth`: no web password form, break glass in the role README), BookStack (`AUTH_METHOD=oidc`, exclusive, links by `external_auth_id`), Grocy (no OIDC: trusts Pangolin's `Remote-User`, which badger strips from clients), Actual Budget (PikaPods, set in its UI, own Pocket ID group `actual`), Proxmox (OpenID realm `pocketid` from `pve_hardening`, tag `pve_oidc`, groups `proxmox-admin`/`proxmox-auditor`), Immich Power Tools (no API key: each person signs in through Immich's OAuth), VictoriaLogs (vmauth SSO; Basic kept for agents, Homepage and ci_key_audit on their own paths), Jellyfin (NAS; SSO-Auth plugin from the `jellyfin` role, groups `jellyfin`/`jellyfin-admin`, local passwords and Quick Connect kept), Prowlarr, qBittorrent (oauth2-proxy forwardAuth on the NAS Traefik, group `mediamanager-admin`; Pocket ID only: Prowlarr auth `External`, qBittorrent bypass for the proxy network; `mediamanager_local_login: true` brings both logins back, mediamanager README) as apps, every other app behind the wall as a public « vitrine » client listed in « My apps » to its group (`pocketid_client.launcher`), the Pangolin wall through `pangolin_idp` with auto-provision on, roles rewritten at each login from the Pocket ID groups named after the app roles (one `pocketid_group` per Pangolin role; EE license needed); clients and groups declared in `tofu/pangolin_config/pocket_id.tf` (`pocket-id-app` skill). → `docs/runbooks/pocket-id.md`, `ansible/roles/pocket_id/README.md`

## Map: topic → file to read

| Topic | File |
|---|---|
| Apps, their role and host | `docs/apps.md` |
| Human map of the homelab (FR) | `docs/architecture.md`; hand-written SVG diagrams in `docs/carte.md` (`docs/schemas/`, to fix when a host or an app moves) |
| Data matrix: per dataset, copies, what survives the loss of the house, gaps (FR) | `docs/matrice-des-donnees.md` |
| Incident procedures (FR) | `docs/runbooks/README.md` |
| Past incidents (symptom, cause, what was missing, action), leaving for days (absence mode) | `docs/incidents/README.md`, `docs/runbooks/mode-absence.md` |
| Architecture decisions | `docs/adr/README.md` |
| Playbooks per host group, inventory, flip bastion, `pangolin_config` state read, config layering | `docs/conventions/ansible.md` |
| Secrets: SOPS files, age recipients, `load_vars`, precedence, rotation inventory | `docs/conventions/secrets.md` |
| Molecule and `tofu test` conventions | `docs/conventions/tests.md` |
| CI workflows, deploy logic, Renovate automerge, restore test, scheduled checks | `docs/conventions/ci.md` |
| Resource limits doctrine, measuring disk I/O | `docs/conventions/resource-limits.md` |
| Container hardening: `no-new-privileges`, `cap_drop`, exceptions, how to test | `docs/conventions/container-hardening.md` |
| Second environment of an app, pausing, removing | `docs/conventions/app-lifecycle.md` |
| What `decommission_app` deletes, its guards and traps | `ansible/roles/decommission_app/README.md` |
| OpenTofu backends, state encryption | `docs/conventions/opentofu.md` |
| `dc@.service` systemd pattern, NAS system scope, weekly unused-image prune | `ansible/roles/docker_service/README.md` |
| App data on the NAS (NFS) | `ansible/roles/nas_storage/README.md` |
| Borgmatic template rules, NAS container mode, Storage Box subaccounts | `ansible/roles/borgmatic/README.md` |
| Host hardening (ufw, fail2ban, devsec, ssh-audit), LAN hosts' SSH | `ansible/roles/security/README.md` |
| Newt and its socket proxy; Newt as a systemd service (LXC) | `ansible/roles/newt/README.md`, `ansible/roles/newt_service/README.md` |
| Internet egress of flip: NAT on Pangolin, route and DNS on flip | `ansible/roles/nat_gateway/README.md`, `ansible/roles/nat_client/README.md` |
| Weekly S.M.A.R.T. alert on disk wear and bad sectors (pve, pi, nas; a rise, not every pass) | `ansible/roles/smart_check/README.md`, `docs/runbooks/sante-des-disques.md` |
| SSH login alerts | `ansible/roles/ssh_login_notify/README.md` |
| Host tuning: zram, disk swap, journald cap, Pi kernel command line | `ansible/roles/host_tuning/README.md` |
| Uptime Kuma pushes from scripts and units (`uptime-push`, options, worst case) | `ansible/roles/uptime_push/README.md` |
| Homepage widgets | `ansible/roles/homepage/README.md` |
| Monitoring, alerts, logs, Homepage widgets (FR: Beszel, Uptime Kuma probes, VictoriaLogs) | `docs/supervision.md` |
| Monitoring (Beszel hub + agents) | `ansible/roles/beszel/README.md` |
| Logs (VictoriaLogs + Vector) | `ansible/roles/victoria_logs/README.md` |
| Weekly memory report | `ansible/roles/mem_report/README.md` |
| CI SSH key logins against GitHub runs (`ci-key-audit.timer`) | `ansible/roles/ci_key_audit/README.md` |
| Log alerts (VictoriaLogs rules: Traefik 5xx bursts, OOM kills, borgmatic silent; `log-alerts.timer`) | `ansible/roles/log_alerts/README.md` |
| TBM disruptions of the followed lines (`tbm-alerts.timer`, ntfy) | `ansible/roles/tbm_alerts/README.md` |
| Monthly cost report (Hetzner, subscriptions; ntfy + Homepage card) | `ansible/roles/cost_report/README.md` |
| ntfy: topics, grants, removing one, « no subscriber » alert | `ansible/roles/ntfy/README.md` |
| CrowdSec, GeoLite2, response headers (HSTS) on Pangolin | `ansible/roles/pangolin/README.md` |
| Flip Planning instances | `ansible/roles/flip_planning/README.md` |
| NAS: TLS proxy, Jellyfin network, kDrive mirror, GitHub repositories mirror | `ansible/roles/nas_proxy/README.md`, `ansible/roles/jellyfin/README.md`, `ansible/roles/kdrive_sync/README.md`, `ansible/roles/git_mirror/README.md` |
| Canary traps (Canarytokens AWS keys, trap file, fake SSH account) | `ansible/roles/canary/README.md`, `docs/runbooks/jeton-piege.md` |
| Proxmox host: vzdump restore test; pending apt updates notices (pve, docker, pi, flip, pangolin); hardening (sshd, PVE firewall, repos, SDN) | `ansible/roles/vzdump_restore_test/README.md`, `ansible/roles/update_notify/README.md`, `ansible/roles/pve_hardening/README.md` |
| Pocket ID (identity provider, setup order, rescue) | `ansible/roles/pocket_id/README.md`, `docs/runbooks/pocket-id.md` |
| Papra (document app) | `ansible/roles/papra/README.md` |
| Monica 6 (`crm.sylvain.cloud`: first start, Pocket ID, MCP for Claude, API rate limit, backup) | `ansible/roles/monica_crm/README.md` |
| Ardoise (shared expenses, our own Go server answering the Cospend API for MoneyBuster: `Remote-User` web login, paths opened for the app and guest links, ntfy, cutover from Cospend) | `ansible/roles/ardoise/README.md`, `docs/runbooks/bascule-cospend-ardoise.md` |
| Guestroll (event photos by QR code, on demo-planning: guest paths without SSO, Pocket ID, break glass, S3 bucket, stopping the demo on an event day) | `ansible/roles/guestroll/README.md` |
| Open WebUI (chat, AI Gateway key, Pocket ID, break glass) | `ansible/roles/openwebui/README.md` |
| MediaManager trial (NAS, VPN, sandbox) | `ansible/roles/mediamanager/README.md` |
| Docs site (docs.sylvain.cloud): public Eleventy site of `docs/` on Cloudflare Pages (links, anchors, build, `noindex`) | `docs-site/README.md`, `tofu/docs/README.md` |
| Proxmox VM, LXC, vzdump job | `tofu/proxmox/README.md` |
| Hetzner VMs, NAT, Storage Box; Pangolin server rebuild | `tofu/pangolin/README.md` (+ `STORAGE_BOX_SETUP.md`) |
| Pangolin config: resources, rules, path bypasses, private resources, bindings | `tofu/pangolin_config/README.md` |
| DNS, mail authentication, CAA | `tofu/dns/README.md`, `docs/runbooks/dmarc.md` |
| GitHub repos, rulesets, Actions environments | `tofu/github/README.md` |
| Pages sites | `tofu/site/README.md`, `tofu/ref/README.md`, `tofu/1y/README.md`, `tofu/planning/README.md`, `tofu/ardoise/README.md`, `tofu/docs/README.md`, `tofu/kdvc/README.md` |
| KeePass restic bucket | `tofu/keepass_backup/README.md` |
| Guestroll S3 bucket (OVH, versioned), its S3 user | `tofu/guestroll_storage/README.md` |
| Cold copy of the NAS films and series (OVH Cold Archive bucket, S3 user; the NAS role `media_cold`; recovery in French) | `tofu/media_cold_storage/README.md`, `ansible/roles/media_cold/README.md`, `docs/runbooks/restaurer-films-froids.md` |
| Restore test | `.github/restore-test/README.md` |
