# CI (GitHub Actions) and Renovate

Moved from `AGENTS.md` (agent-facing notes, kept in English); the index there links here.

Two rules to keep in mind before the detail:

- A merge to `main` that touches the deployed paths **deploys to the real hosts** ([Deploy on merge](#deploy-on-merge-deploy-docker-appyaml)). A change under `docs/` deploys nothing: the docs site is built by Cloudflare Pages ([Docs site](#docs-site)).
- Every `uses:` is pinned by SHA **and** recorded in `.github/workflows/actions.lock`: regenerate the lock by hand after touching one ([Actions lock](#actions-lock-adr-0036)).

## Workflows at a glance

| Workflow | Trigger | What it does | Fails or reports when |
|---|---|---|---|
| `.github/workflows/lint.yaml` (Lint) | every PR; push to `main` touching `.github/**`, `ansible/**`, `tofu/**`, `docs/**`, `docs-site/**`, `mise.toml`, `pyproject.toml`, `.sops.yaml`, `.gitmodules`, `secrets`, `.hadolint.yaml` or the Molecule Dockerfile; by hand | four jobs: `Ansible lint`, `Mitogen strategy`, `OpenTofu lint`, `CI lint` ([Lint](#lint-lintyaml)) | any check below; `Ansible lint`, `OpenTofu lint` and `CI lint` are required by the `main` ruleset |
| `.github/workflows/test.yaml` (Tests) | PR, Monday 03:30 UTC, by hand, `full-tests` label | Molecule scenarios (sharded) and `tofu test` per module, per test file for `pangolin_config` ([Tests](#tests-testyaml-and-molecule-imageyaml)) | a failing scenario or module; `Tests` is a required check, green when the matrices are empty |
| `molecule-image.yaml` | push to `main` touching the Molecule Dockerfile or the workflow, Monday 03:00 UTC, by hand | publishes the Molecule image on GHCR | build or push failure |
| `deploy-docker-app.yaml` | push to `main` on deployed paths, `schedule` (daily, morning), by hand | deploys the changed roles to docker, pi, pangolin, flip ([Deploy on merge](#deploy-on-merge-deploy-docker-appyaml)) | a failing `Deploy <host>` step; cancelled inside the quiet window |
| `codeql.yaml` | Monday 04:30 UTC, by hand, PR and push to `main` touching `.github/scripts/**` or the workflow | CodeQL on `actions` and `python` ([CodeQL](#codeql)) | CodeQL alerts |
| `.github/workflows/restore-test.yaml` | the 1st and 15th at 10:00 UTC, by hand, PR touching its files | restores the latest borg archive of every app ([Scheduled checks](#scheduled-checks)) | archive too old or missing a dump, restore or integrity failure; pushes to the `Restore test` monitor |
| `.github/workflows/storage-box-quota.yaml` | Monday 06:00 UTC, by hand | Storage Box usage and snapshots | usage at 80 % or more, stale or missing snapshots; `Storage Box` monitor |
| `secrets-rotation.yaml` | Monday 06:30 UTC, by hand | rotation due dates of the SOPS keys | a secret due within 30 days or overdue; `Rotation des secrets` monitor |
| `.github/workflows/trivy.yaml` | Monday 05:00 UTC, by hand, PR touching its files | scans every pinned image and the configuration | ntfy alert on fixable CRITICAL findings |
| `.github/workflows/renovate-digest.yaml` | Monday 13:00 UTC, by hand | weekly Renovate digest to ntfy | API error (still publishes) |

Local equivalents: `mise run lint` (formatting and `validate` of the Tofu modules), `mise run ansible-lint`, `mise run lint-ci` (zizmor, actionlint, hadolint), `mise run molecule [role]`, `mise run tofu-test`, `mise run secrets-scan`.

## Lint (`lint.yaml`)

A new push to a PR cancels its running Lint (`concurrency`); outside a PR each run has its own group, so a burst of merges does not cancel the Lint of the intermediate commits of `main`. There is no `paths-ignore` for the documentation: `Ansible lint`, `OpenTofu lint` and `CI lint` are required by the `main` ruleset, and a PR where they did not start would wait for them forever.

| Job | Timeout | Content |
|---|---|---|
| `Ansible lint` | 15 min | `ansible-lint` in two halves at once (`--exclude roles`, `--exclude molecule`: anything else goes through both), then the checks of the table below: all but the first (SOPS shadowing) run even when an earlier step failed (`!cancelled()`), the secrets checkout included |
| `Mitogen strategy` | 8 min | see [below](#mitogen-strategy-job) |
| `OpenTofu lint` | 10 min | `tofu fmt -check -recursive tofu` and `tofu validate`, fork of the Pangolin provider fetched, then `init -backend=false -lockfile=readonly` and `validate` of pangolin, proxmox, pangolin_config, dns, github, ref, s3_state, keepass_backup, guestroll_storage, media_cold_storage, site, 1y, keycloak_planning, planning, ardoise, docs |
| `CI lint` | 10 min | zizmor, actionlint, hadolint, `Verify the actions lock` ([tooling](#ci-lint-tooling), [lock](#actions-lock-adr-0036)) |

The OpenTofu version of every job is read from `mise.toml`, and the modules require `~> 1.13`.

### Checks of the `Ansible lint` job

| Check | Script | Fails when |
|---|---|---|
| SOPS shadowing | `.github/scripts/check_sops_shadowing.py` | a key of `secrets/ansible.sops.yaml` or `fake_secrets.yml` bears the name of a play, `roles:` entry, block, task or `import_role` `vars:`, of a role's `vars/`, or a top-level key of `host_vars`/`group_vars` ([secrets.md](secrets.md)) |
| Rotation inventory | `.github/scripts/check_secret_rotation.py` | a SOPS key is missing from the inventory, an entry's key is gone, or an entry is invalid (details in [Secrets rotation](#scheduled-checks)) |
| Age recipients | `.github/scripts/check_age_recipients.py` | a `*.sops.yaml` is not encrypted for exactly the recipients of the first `.sops.yaml` rule matching it (read from its plaintext `sops:` metadata, nothing decrypted), or a rule lacks `secours` or lists a recipient that is not post-quantum (`age1pq1…`) |
| No SOPS file in the public repo | inline `git ls-files` step | a `*.sops.yaml` is tracked outside the `secrets/` submodule (ADR 0018); no `*.sops.yaml` is allowlisted in gitleaks |
| Immich versions | `.github/scripts/check_immich_versions.py` | `immich-server` and `immich-machine-learning` are not at one version in every compose that cites them: Renovate's group is not atomic (`compose/immich/README.md`) |
| Container hardening | `.github/scripts/check_container_hardening.py` | a compose service lacks `no-new-privileges` without a listed exception with its reason, a risky privilege (`docker.sock` mount, `privileged`, host namespace, device, `cap_add` outside Docker's default set, unconfined profile) is not listed in `ALLOWED`, or an exception is stale ([container-hardening.md](container-hardening.md)) |
| Restore coverage | `.github/scripts/check_restore_coverage.py` | a borg backup is neither restore-tested nor excluded (`pangolin_config`'s `tofu test` keeps `apps.json` equal to the backup monitors; `.github/restore-test/README.md`) |
| Docs site build | `npm ci --ignore-scripts && npm run build` in `docs-site/` | a broken link or anchor, an absolute link or a link to a folder of `docs/` ([Docs site](#docs-site)) |
| CI script tests (`.github/scripts/test_*.py`) | `python -I -m unittest discover -s .github/scripts -p 'test_*.py'`, then the same in each `scripts/*-mcp` | a failing test: `resolve_docker_tags.py` decides what a merge deploys, `select_tests.py` what a PR tests, and the home-made MCP servers' call allowlist is guarded by their tests alone |

### SOPS files in CI (ADR 0018)

They live in the private `homelab-secrets` repository, mounted as the `secrets/` submodule.

- The jobs that read them (Lint's `Ansible lint`, `deploy-docker-app`, `secrets-rotation`) call `.github/actions/secrets-checkout` after the main checkout: it reads the commit the submodule pins (`git ls-tree HEAD secrets`) and checks it out into `secrets/` with the read-only deploy key `HOMELAB_SECRETS_SSH_KEY`, credentials not persisted.
- The key is a **repository** secret (`tofu/github/repository_homelab_secrets.tf`): an environment is main-only and Lint runs on PRs.
- A fork PR gets no secret, so its `Ansible lint` fails.
- Tests (Molecule on `fake_secrets.yml`, `tofu test` on `override_data`) never clone it; `select_tests.py` classifies a submodule bump (`secrets`) as test-free.

### Mitogen strategy job

Plays `.github/mitogen-test/playbook.yml` under the production strategy (`ansible.cfg`, `mitogen_linear`) against two local hosts, `-e mitogen_test_become=true`; fails if Mitogen is not loaded. It runs on every PR (Lint's `pull_request` has no paths filter), so a Renovate bump of `ansible`/`mitogen` (group `ansible-mitogen`, `uv.lock`) is tested here. It is **not** a required check of the `main` ruleset (`tofu/github/ruleset_homelab.tf` requires `Ansible lint`, `OpenTofu lint`, `Tests` and `CI lint`): red, it does not block the merge, read it before merging. The ssh connection stays untested ([tests.md](tests.md)).

### CI lint tooling

- zizmor (actions pinned by SHA, template injection, persisted checkout credentials), actionlint (`.github/actionlint.yaml` declares the `ubuntu-26.04` label) and hadolint on the Molecule Dockerfile (`.hadolint.yaml`). actionlint and hadolint are pinned binaries checked by sha256; zizmor has no sum, uvx installs it from PyPI (`ZIZMOR_VERSION`, 1.33.1). Locally: `mise run lint-ci`.
- Renovate follows their versions (and Trivy's, sops's, the `uv==` of the workflows, kept equal to `mise.toml`'s) with regex managers on a `# renovate:` comment: a bump changes the version only, its sha256 is redone by hand on the PR branch.
- Every `actions/checkout` sets `persist-credentials: false`; a matrix value reaches a `run:` through `env:`, never as `${{ … }}` inside the script.
- Secrets scanning: `mise run secrets-scan` (gitleaks over the whole history; `.gitleaks.toml` lists each known false positive with its reason) and `mise run install-hooks` (gitleaks pre-commit hook on staged changes). GitGuardian covers the PRs; gitleaks is not a CI job.

### Actions lock (ADR 0036)

Every `uses:` stays pinned by SHA with its version in a comment, **and** the lock `.github/workflows/actions.lock`, written by the `gh actions-lock` extension, records each action's commit. The extension is pinned by `GH_ACTIONS_LOCK_VERSION` of `lint.yaml` (`v0.5.1`), which Renovate follows without automerge; it is installed by tag, not by sha256 like the other CI lint tools.

**What it guarantees.** The runner re-reads the lock at job start and refuses a job whose action has no entry, a commit that left the upstream history, or a repository now owned by someone else under the same name. `--verify` fails when the lock no longer follows the `uses:` or a locked pin no longer checks upstream. It is a step of `CI lint` (so on every PR and on pushes to `main` touching `.github/**`, `contents: read`) and not a workflow of its own, because `CI lint` is a required check of the `main` ruleset and an automerged Renovate PR must wait for it.

**What it does not cover.**

- The 7 local `./.github/actions/*` uses (kept in `./`, `--ignore-local-actions`: actionlint 1.7.12 rejects the `$/` form that would lock them). The `actions/checkout` of `secrets-checkout` is in the lock only because each caller uses the same SHA directly, and `--verify` does not check that (upstream issue #281): bump a composite action's `uses:` and its callers together.
- Reusable workflows of another repository (none here).
- Container images (digest-pinned by hand, outside the lock).
- A floating ref moved back to an older commit.

Neither `sha_pinning_required` (`github_actions_repository_permissions` does not set it, live `false`) nor the org-level « Require lockfile » policy is needed (the tool left the workflows intact with the policy off, measured on v0.4.1).

**Regenerate by hand** after adding a workflow or changing a `uses:`. Renovate does it itself for its bumps, on the same branch, with its own pinned extension (the lock regenerated by the command it runs was checked on a simulated bump, Renovate itself was not run); a stale lock fails `CI lint`, so the automerge waits.

1. `gh extension install github/gh-actions-lock --pin v0.5.1` (the version of `GH_ACTIONS_LOCK_VERSION`).
2. `gh actions-lock --ignore-local-actions --no-narrow` from the repository root.
3. Read the diff of `actions.lock`: each entry must be `owner/repo@<sha of the uses:>`; a new action or a changed SHA is the only acceptable change.

`--no-narrow` is what keeps the lock keyed by the SHA of the workflows: a plain run leaves the workflows alone here too (measured on v0.4.1 with the SHA policy off) but writes entries keyed `@v7.0.1`, which the workflows do not say. The warning « pinned to a bare SHA without a tag ref » is expected and does not fail. `--verify` needs no `--no-narrow`: it writes nothing.

**When `--verify` fails**, read the category:

| Category | Meaning | Action |
|---|---|---|
| `not-pinned`, `ref-changed`, `stale` | the lock is behind the workflows | regenerate as above |
| `unreachable-pin`, `tag-commit-mismatch`, `repo-replaced` | an upstream tag was moved, a history rewritten or a repository replaced: the very thing the lock catches | read the upstream history first, never `--accept-moved` in automation, restore `actions.lock` from `origin/main` and keep the old SHA until the new commit is understood |
| `reachability-unknown` | GitHub did not answer | re-run |

Never delete the lock to silence an error (every ref would be resolved again to whatever it points to today), never edit it by hand. A job failing on `Missing pin for …`: the lock lacks the entry the runner expects (the SHA of a composite action's `uses:` not repeated in the calling workflow): add that action to the workflow's lock by regenerating, or key the entry by SHA. Troubleshooting of the tool: its `docs/troubleshooting.md`.

zizmor: SHA pins are kept, so `unpinned-uses` does not fire (checked with the lock present, at zizmor 1.30.1; the repository now runs 1.33.1). A newer zizmor only becomes needed if the workflows move to tags (mode B of ADR 0036, rejected).

## Deploy on merge (`deploy-docker-app.yaml`)

```mermaid
flowchart TD
    T["push to main on a deployed path<br/>schedule 06:00, 07:00, 09:00 UTC<br/>workflow_dispatch"] --> W{"job window<br/>automatic run,<br/>19:00 to 08:00 Paris?"}
    W -- "yes" --> C["run cancelled (gh run cancel)<br/>never a base: the next run<br/>deploys its commits"]
    W -- "no, or dispatch" --> F["files changed since the head of the<br/>last successful push or schedule run"]
    F --> R["resolve_docker_tags.py"]
    R --> N["nothing to deploy:<br/>README of a role, secrets bump,<br/>ansible.cfg, known_hosts, inventory,<br/>molecule, uv.lock, removed role entry"]
    R --> TG["tags of the changed role,<br/>or of the added or changed roles: entry"]
    R --> WH["whole playbook: host_vars of that host,<br/>pre_tasks, tasks, play keys,<br/>untagged entry, no readable base"]
    R --> AL["all four playbooks whole:<br/>group_vars/all, tasks/, requirements.yml"]
    TG --> D
    WH --> D
    AL --> D
    D["init tofu/pangolin_config, OLM tunnel"] --> H1["docker + pi at once"] --> H2["pangolin"] --> H3["flip"]
```

### What triggers it and what it deploys

Triggers: a push to `main` touching `ansible/roles/**`, a host playbook (`docker.yml`, `pi.yml`, `pangolin.yaml`, `flip.yml`), `ansible/host_vars/<host>/` of a CI-deployed host (docker, pi, pangolin, flip), `ansible/group_vars/all/**`, `ansible/tasks/**` or `ansible/requirements.yml`; or by hand (`workflow_dispatch` with forced `tags`). It opens the OLM tunnel and runs the playbooks with the tags `resolve_docker_tags.py` derives from the changed files.

| Changed file | Deploys |
|---|---|
| `ansible/roles/<role>/**` | the role's tags in each playbook that runs it |
| `ansible/roles/<role>/README.md` | nothing: documentation, never read by Ansible |
| a host playbook | compared as YAML with the diff base (`--base`): the `roles:` entries added or changed (their `vars:`, e.g. one `flip_planning` instance) deploy their own tags (not one other entries share, like `monitoring`, when they have another); a comment or a removed entry deploys nothing; anything else (pre_tasks, tasks, play keys, an untagged entry, no readable base) runs the whole playbook (`--tags all`, which still skips `never`) |
| `ansible/host_vars/<host>/` | that host's whole playbook (which role reads which variable is not derived; an idempotent run restarts nothing) |
| `ansible/group_vars/all/**`, `ansible/tasks/**` (the shared pre_tasks, `pangolin_config_outputs.yml`), `ansible/requirements.yml` (galaxy roles and collections) | all four playbooks, whole: heavy, but no change is lost |
| `docs/**`, `docs-site/**` | nothing: not a trigger, see [Docs site](#docs-site) |

Left out on purpose: a bump of the `secrets/` submodule (a rotation is applied by hand, in the runbook's order), and the files that change no host: `ansible.cfg`, `known_hosts`, `inventory/` (the CI writes its own `ci-inventory.ini`), `ansible/mise.toml`, `molecule/`, `uv.lock`. `nas.yml`, `pve.yml`, `lxc.yml`, `pc-support.yml`, `demo-planning.yml` and `00-setup.yaml` are never run by CI (`MANUAL_PLAYBOOKS` of `resolve_docker_tags.py`).

The YAML is compared net from the base: a revert of a half-applied playbook change deploys nothing, re-run it by hand.

### Which base the changed files are diffed from

Runs are serialized (`concurrency: deploy-docker-app`, `cancel-in-progress: false`: OLM refuses a second connection), and GitHub keeps one **pending** run per group, so a third push cancels the pending one. That is why the changed files are diffed from the head of the **last successful push or schedule run** (read through the API, `actions: read`), not from the push's own `before`:

- the next run catches up a cancelled or failed one; a run failing halfway is retried whole (idempotent);
- dispatch runs never count as a base;
- a re-run of a commit older than that base deploys nothing (it would roll back);
- an API error fails the run rather than deploy only the push;
- the files are those of every commit of the range plus the net diff (a revert of a half-applied commit nets to nothing).

### Order, bounds, steps

- **Order**: `docker` and `pi` run at once (a step `Start the pi deploy in the background` launches pi, its exit code and log go to `$RUNNER_TEMP`, then `Deploy docker` runs live and `Deploy pi` waits for pi, prints its buffered log and fails with its code), then `pangolin`, then `flip`, alone and in sequence. `pangolin` never runs alongside another play: it is the OLM server and flip's ProxyJump, and its handlers (sshd, ufw, fail2ban, nat-gateway, docker, the Pangolin stack) would cut the tunnel or the jump under a play still running; `flip` waits for it for the same reason.
- Each host's `Deploy <host>` step runs even when an earlier one failed (`!cancelled()`), or a host that stays down would block the others in every run. The step names are read by `ci_key_audit` (jobs API): keep them.
- One job and one OLM tunnel stay (a second client with the same credential is refused).
- **Bounds**: `timeout-minutes` 120 on `deploy` (58 min measured with the four hosts), 10 on `window`; `Deploy pi` stops waiting when the background process is gone without an exit code.
- The first step, `Harden runner` (StepSecurity, `egress-policy: audit`, `continue-on-error`), only logs outgoing connections, processes and files of each step; it blocks nothing outside StepSecurity's global blocklist. It also moves the host DNS to its proxy before OLM starts; `Cleanup` gives the systemd-resolved stub back.
- **Before any host is touched**: the playbooks read the outputs of `tofu/pangolin_config` with `tofu output -json`. When a host is deployed, the workflow installs the OpenTofu version of `mise.toml`, fetches the provider fork (`fetch_pangolin_provider.sh`) and runs `tofu -chdir=tofu/pangolin_config init -lockfile=readonly` with the S3 read-only keys and the state passphrase (`tofu_state_passphrase`, dedicated to this state, which `init` needs to validate the encryption block; both decrypted from `ansible.sops.yaml` and masked; step « Init tofu/pangolin_config to read its outputs », before the OLM tunnel). A failure there (registry, GitHub releases, S3) stops the run before any host is touched.

### Quiet window (ADR 0029)

An automatic run (push or `schedule`) that starts between 19:00 and 08:00 Europe/Paris, every day, weekend included, is cancelled by its first job `window` (`.github/scripts/deploy_window.py`, `gh run cancel`, `actions: write` on that job only).

- It must be a cancel, not a skipped `deploy` job: that run would end green, become the « last successful run » and lose its commits. A cancelled run is never a base, so the first run inside the window deploys everything since the last success.
- The `schedule` crons (`0 6,7,9 * * *` UTC, i.e. 08:00 Paris in summer and in winter, the 09:00 one a net if GitHub delays or drops one; a schedule is never guaranteed to the minute) run the same catch-up, which does nothing when main is already deployed. The crons are checked against the window every day of 2026-2031 by `test_deploy_window.py`.
- The window is judged when the run starts, not at the push: a run queued behind a long one and starting at 19:05 is cancelled, one started at 18:59 finishes.
- `workflow_dispatch` is always immediate: the exception for an urgent fix. Without `tags` it catches main up exactly like a `schedule` run (base = head of the last successful push or schedule run, nothing when main is already deployed; the `playbook` choice still narrows it); with `tags` it forces them and skips the detection.
- Renovate is unaffected: its PRs merge whenever, the deploy waits for the morning; the weekly digest counts failed runs only, a cancelled one is not.
- GitHub disables schedules of a public repository after 60 days without activity: the first push or a manual dispatch brings them back.

## Tests (`test.yaml` and `molecule-image.yaml`)

`test.yaml` discovers `ansible/molecule/*/molecule.yml` and `tofu/*/tests/` and runs one matrix job per tested Tofu module (one per test file for `pangolin_config`) and one per **shard** of Molecule scenarios (conventions in [tests.md](tests.md)).

- `discover` splits the selection into at most 12 shards of about the same length (`shards()` of `select_tests.py`, durations of the long scenarios in `SECONDS`); a shard installs its environment once then runs its scenarios one after the other; a failing scenario does not stop the others, the failed ones are listed in the job summary and the job fails at the end.
- A new push to a PR cancels its running Tests (`concurrency`). `Tests` stays the one required check, green when the matrices are empty.
- The Galaxy roles and collections (`ansible/galaxy_roles`, `ansible/collections`) are cached by `actions/cache` under the hash of `requirements.yml` (Tests and Lint's `Ansible lint`; the install step is skipped on a hit, main's weekly run seeds the cache for the PRs). `.venv` is not cached: `uv sync` takes 6 s.

### What a PR runs

Only the suites the changed files reach (`.github/scripts/select_tests.py`, read from the tree: a scenario's roles followed through meta dependencies and `include_role`/`import_role`, the paths its files reach (host_vars, another scenario, a playbook), a module's `file()`/`fileset()` reads):

| Changed file | Reruns |
|---|---|
| `ansible/molecule/_shared/vars/fake_secrets.yml`, `group_vars/**/*.yml` | compared key by key with the PR's base (`HEAD^1`): only the scenarios whose files (role, scenario, host_vars, shared tasks) mention an added or changed key, or a key whose value cites it |
| a removed or renamed key, an unreadable base, a file that is no mapping | every scenario |
| any other `_shared` file, `requirements.yml`, `uv.lock` | every scenario |
| `mise.toml` | every module |
| `.github/workflows/test.yaml` or the script, an unclassified file | everything |
| docs, a `secrets` submodule bump | nothing |

A `full-tests` label (`labeled` relaunches the PR with the full matrix), `workflow_dispatch` and the weekly run (Monday 03:30 UTC, `schedule`; no `push` trigger) run the full matrix. A dependency the script cannot read (a path built at runtime; a key read through a name built at runtime) is missed on the PR and caught by the weekly run: teach it to `select_tests.py`.

### The Molecule image

Published on GHCR (`ghcr.io/sylvainmetayer/homelab-molecule:<hash of the Dockerfile>`) by `.github/workflows/molecule-image.yaml`: push to `main` touching the Dockerfile, Monday 03:00 UTC from scratch (no cache, so the unpinned apt packages move), by hand. It is the only workflow with `packages: write`, never from a PR.

`discover` checks the tag exists and each Molecule shard pulls it and retags it `homelab-molecule:debian13`. Tag missing (a PR changing the Dockerfile, a fork PR with no read right on the package): the `Molecule image` job builds it once into the GitHub Actions cache (buildx, `type=gha`, scope = Dockerfile hash) and each shard loads it from there.

## CodeQL

`.github/workflows/codeql.yaml`: CodeQL in advanced setup (languages `actions` and `python`, build mode none, default query suite). It runs weekly (Monday 04:30 UTC), by hand, and on the PRs and pushes to `main` touching `.github/scripts/**` or the workflow itself, not on every push or PR. GitHub's CodeQL *default setup* must stay disabled (Settings → Code security): it refuses the results of an advanced workflow while it is on.

## Scheduled checks

| Workflow | Schedule | What it checks | Where it reports | Environment, credentials |
|---|---|---|---|---|
| `.github/workflows/restore-test.yaml` | the 1st and the 15th, 10:00 UTC | restores on a runner the latest archive of every borg repository of `.github/restore-test/apps.json` (`host`/`repo`/`role`, kept equal to the backup monitors by `pangolin_config`'s tests) | one `Restore test` Uptime Kuma monitor (20 days) | `restore-test` (main only, not `production`: no age key): the **read-only** `restore-test` Storage Box subaccount (home `backup/`, `tofu/pangolin/storage_box.tf`, key uploaded by `ansible/backup.yaml`, hence `borg --bypass-lock`) and `backup_passphrase` |
| `.github/workflows/storage-box-quota.yaml` | Monday 06:00 UTC | usage of the backup Storage Box and its snapshots | `Storage Box` monitor (8 days, `tofu/pangolin_config/storage_box_quota_monitor.tf`), up, or down with the reason (also on an API error) | `storage-box-quota` (main only, `tofu/github/environments.tf`): a **read-only** Hetzner project token (SOPS `hcloud_readonly_token` in `secrets/ansible.sops.yaml`, made by hand in the Console), never tofu/pangolin's read-write `HCLOUD_TOKEN`, and the monitor's push URL |
| `secrets-rotation.yaml` | Monday 06:30 UTC | rotation due dates | `Rotation des secrets` monitor (8 days, `tofu/pangolin_config/secrets_rotation_monitor.tf`), up, or down with the key names | `secrets-rotation` (main only, `tofu/github/environments.tf`): the push URL only, no age key (SOPS key names are plaintext) |
| `.github/workflows/trivy.yaml` | Monday 05:00 UTC | images and configuration | ntfy topic `github` | `ntfy-github` (job `notify`, main only) |
| `.github/workflows/renovate-digest.yaml` | Monday 13:00 UTC | Renovate activity over 7 days | ntfy topic `github` | `ntfy-github`: `NTFY_GITHUB_TOKEN` (`ntfy_github_token`: publisher `github` of the ntfy role, its own token, not the hosts' `scripts`) |

### Restore test

Fails on an archive older than 28 h (one missed night) or missing a dump/SQLite copy of a kind its `databases` lists (or holding one it does not). Otherwise it extracts a sample, replays SQL dumps in a throwaway container of the role's DB image and runs SQLite `integrity_check`; a last job pushes the overall result to the monitor. See `.github/restore-test/README.md`.

### Storage Box quota

`.github/scripts/storage_box_quota.py` reads the usage (`stats.size`, data and snapshots) against the plan size (`storage_box_type.size`) through the Hetzner API and fails at 80 % or more. It also lists the box's snapshots (`GET /v1/storage_boxes/{id}/snapshots`, same read-only token) and fails when the newest is older than 48 h or fewer than 7 exist (snapshot plan disabled or broken).

### Secrets rotation

`.github/scripts/check_secret_rotation.py --due` reads `secrets/secrets-rotation.yaml` (submodule of the private `homelab-secrets` repository, ADR 0018: one entry per key of both SOPS files, with its `kind`, `last_rotated` date and `how` link into `docs/runbooks/rotation-des-secrets.md`) and fails when a secret is due within 30 days or overdue: `provider` tokens yearly, `application` secrets every two years, `database` and `encryption` on incident only, `identifier` never.

- Without `--due`, the same script runs in Lint (see [its checks](#checks-of-the-ansible-lint-job)).
- Both modes also read `dernier_test` in the front matter of `docs/runbooks/test-cle-secours.md`: the quarterly decryption test of the offline `secours` age key, run by hand with `mise run test-cle-secours <keyfile>` (`.github/scripts/secours_key_check.py`, which sets the date when it passes). Lint fails on a missing, invalid or future date; `--due` pushes down past 100 days.
- sops adds `SOPS_AGE_KEY_FILE` to the other keys it finds (`~/.config/sops/age/keys.txt`…), so testing one key means an isolated `env -i HOME=<empty dir>` run, as the runbook does.

### Renovate digest

`.github/scripts/renovate_digest.py` lists over 7 days:

- the Renovate PRs merged (automerged, i.e. merged by Renovate itself, then by hand; repeated bumps of one package grouped as `xN`);
- the open Renovate PRs with their age (oldest first, auto-merge pending flagged);
- the failed `deploy-docker-app.yaml` runs (a failure followed by a successful push run is marked caught up and no longer raises the priority).

It reads them through the job's read-only `GITHUB_TOKEN` (GraphQL search + REST runs; `contents`, `pull-requests`, `actions: read`) and publishes to ntfy's `/` on topic `github`. Full text in the run summary; an API error still publishes a message and fails the run.

### Trivy

Scans every pinned image, except those only a paused app uses (`.github/scripts/trivy_images.py`, CRITICAL with a fix only, `--ignore-unfixed`: the fix of a third-party image comes with its author's next release, which Renovate follows, and the 3,300 HIGH alerts of December 2026 hid the critical ones; one JSON report per image, converted to SARIF for code scanning) and the configuration (HIGH/CRITICAL, minus the choices listed in `.trivyignore.yaml`, the public repositories named file by file). Build and startup tools whose Go stdlib alerts carry no real risk are skipped for every image (`--skip-files`, one pattern each): the `esbuild` binaries of `node_modules` (`**/node_modules/**/bin/esbuild`, never run in production), `usr/local/bin/gosu` (PostgreSQL images, only switches user at start), the native `tsc` of TypeScript (`**/node_modules/@typescript/typescript-*/lib/tsc`, Karakeep and Papra, build tool), and CrowdSec's `usr/local/bin/yq` (entrypoint tool) and `usr/local/lib/crowdsec/plugins/notification-*` (no notification plugin is configured). The `notify` job (main only, environment `ntfy-github`, shared with the Renovate digest: `tofu/github/environments.tf`, the `github` producer's ntfy token `ntfy_github_token`, like every CI publisher) publishes to the ntfy topic `github` (`.github/scripts/trivy_critical.py`):

- the fixable CRITICAL ones, per image with the fixed version;
- plus one information line per image whose distribution is end of life (`Metadata.OS.EOSL` of the report, which `--ignore-unfixed` leaves untouched, from the table built into the Trivy binary).

End of life alone goes out at low priority and does not fail the run (a failed publication does); neither, no message. There is no exception list: an accepted image stays listed, once a week.

## Docs site

The site docs.sylvain.cloud is `docs-site/` (Eleventy), built and served by Cloudflare Pages (`tofu/docs`), not by an Ansible role or by `deploy-docker-app`: a change under `docs/` or `docs-site/` deploys nothing to the hosts. Cloudflare Pages builds every push touching `docs/` or `docs-site/` (`main` to production, branches to a preview). Lint runs the same `npm run build` in `Ansible lint`, with the Node of the Pages build, read from `docs-site/wrangler.toml` `[vars] NODE_VERSION` and installed by `actions/setup-node` (Renovate follows both): a broken link or anchor, an absolute link or a link to a folder of `docs/` fails the PR before the merge. Detail: `docs-site/README.md`.

## Renovate

`renovate.json`. Rules, from the most to the least automatic.

### What automerges

Renovate automerges through GitHub auto-merge once the `main` ruleset's four checks pass (so the merge deploys):

- our own image `promptoramix`;
- `planning-equipes` patch/minor: **paused** (`automerge: false`); each release waits for a manual merge, which deploys it to production; Sylvain decides whether automerge comes back;
- the Monday PR « weekly stateless automerged updates »: digest and patch updates of an **allowlist** of stateless images (no DB of their own, no data migration: homepage, karakeep-chrome, nginx-unprivileged (`bentopdf`, `neonova`, `vitrine_asso`), and debian, the Molecule image's base), and patch updates of GitHub Actions `uses:` (depType `action`).

Never in the allowlist:

- rclone (`kdrive_sync` and `media_cold`, NAS): `nas.yml` is run by hand, the merge deploys nothing, the bump would arrive unread;
- anything in `ansible/roles/flip_planning/**`, whose restart takes the production planning and its Postgres along;
- the digest updates of GitHub Actions: a new digest under an unchanged tag is a moved tag, and an action runs next to the production secrets;
- an image of `path_bypass_images.json`: its bump needs a human re-read of the public paths before the merge (the last `packageRules` entry sets `automerge: false` on that file as a guard, plus the PR note listing what to re-read).

Renovate automerges a branch only if every update in it does: a group mixing both never automerges.

A merged image that crashes: Molecule pulls no image, so the deploy stays green and only its Uptime Kuma monitor tells. Revert **and** drop it from the allowlist, or Renovate re-merges it the next Monday.

### What stays manual

Everything else: DB images, apps migrating their data or with a DB of their own, Traefik, the socket proxy, vmauth, the role groups, mise tools, minors and majors.

- Our own image `ardoise` (the household's accounts in SQLite, schema migrated on start): each new `main` digest opens its PR at once, merged by hand.
- A paused app gets no PR at all: a « Paused apps » rule (`enabled: false` on the role's files and, if it has one, on its image in `path_bypass_images.json`, or the json alone would be bumped and fail `path_bypasses_follow_their_image`; none is needed today).
- Every third-party update waits `minimumReleaseAge: 3 days` (top level; images, GitHub Actions, mise tools, binaries). Our own images and the Karakeep Button git ref (no release timestamp) reset it to `null`. With the Monday window a release waits 3 to 10 days.
- Digest/patch updates go to the Monday PR « weekly digest and patch updates » (manual) unless the stateless allowlist takes them.
- Minor updates open on Monday only, one PR per package (manual, never automerged, not grouped: each app's data migration is read and deployed on its own).
- The `groupName` rules (beszel, vector, blocky, pangolin-role-dependencies, socket-proxy, borgmatic, immich-role-dependencies, enclosed) keep their own PR on that same schedule.
- Every major update gets no branch nor PR until its box is ticked in the Dependency Dashboard (issue #5, `dependencyDashboardApproval`).
- Our own images (`planning-equipes`, `promptoramix`, `ardoise`) are exempt from the delay, the window and the major approval (a planning-equipes major still opens its PR at once, merged by hand).
- `rebaseWhen: conflicted` is global: the `main` ruleset does not require an up-to-date branch (`strict_required_status_checks_policy = false`), so a PR is rebased only on a conflict (the default `auto` already did so for the manual PRs; the top-level setting extends it to every automerged one, our own images' included).

### Image security fixes

The fast path is not Renovate: GitHub vulnerability alerts, which Renovate would follow without delay nor schedule, are off on this repo and cover no image anyway. The Monday `trivy.yaml` ntfy alert lists each fixable CRITICAL with its fixed version, bumped by hand or forced from the Dependency Dashboard.

## Decisions behind the above

ADR 0024 (deploy on merge), ADR 0029 (quiet window), ADR 0036 (actions lock), ADR 0018 (secrets repository); `docs/adr/README.md` holds the index.
