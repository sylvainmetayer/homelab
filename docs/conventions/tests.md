# Tests

Moved from `AGENTS.md` (agent-facing notes, kept in English); the index there links here.

Two kinds of tests: Molecule for the Ansible roles, `tofu test` for the modules. What CI runs on a PR, and how it picks it: [ci.md](ci.md#tests-testyaml-and-molecule-imageyaml).

## Molecule

One scenario per role, `ansible/molecule/<role>/` (scenario name = role name), run from `ansible/` (`molecule test -s <role>`). Every role has its scenario (68 roles). A new role gets a scenario: copy `ansible/molecule/trek/`; CI discovers it automatically.

### Scenario kinds

Scenarios named `<role>_<host>` replay a role with one host's real host_vars.

| Scenario | Replays |
|---|---|
| `<role>` | the role alone, with the real `host_vars/<host>` of the host running it |
| `beszel_agent_lxc`, `log_agent_lxc`, `security_lxc` | the role with newt-lxc's host_vars |
| `beszel_agent_pve` | `beszel_agent` with pve's host_vars |
| `blocky_pi` | pi's host_vars: `docker_service` then `blocky`, as `pi.yml` |
| `security_flip` | `security` with flip's host_vars (no SSH forwarding, private network never banned), sharing `security`'s prepare and verify tasks |
| `security_lan` | nothing: `test_sequence: [converge]`, localhost, no container; only asserts the `security_*` values the host_vars of the LAN hosts (docker VM, Pi) hand the role (SSH and fail2ban whitelist on `192.168.1.0/24`, `vfat`, reboot times, the Pi's `vm.mmap_rnd_bits`) |

### Shared setup

- Base config: `.config/molecule/config.yml` at the repo root (auto-loaded): docker driver, image `homelab-molecule:debian13` built from `ansible/molecule/_shared/Dockerfile` (in CI pulled from GHCR, published by `molecule-image.yaml`, [ci.md](ci.md#the-molecule-image)). Debian 13, systemd PID 1, Docker daemon, user `sylvain` with sudo (the playbooks' connection model); the connection is as `sylvain` with `XDG_RUNTIME_DIR` so `scope: user` tasks work.
- Prepare `ansible/molecule/_shared/prepare.yml`: linger, Docker + `newt` and `newt-public` networks, a `dc@.service` drop-in that runs `docker compose config --quiet` then sleeps (no image is ever pulled), a `/root/.local/bin/borgmatic` stub that validates each config with the real borgmatic baked into the image (version pinned in the Dockerfile, Renovate-tracked) and fakes `repo-create` exactly like borgmatic 2.x (exit 0, "Repository already exists. Skipping creation." on stdout at `--verbosity 1`). A scenario needing more imports it from its own `prepare.yml`.
- `converge.yml` loads `_shared/vars/fake_secrets.yml` through `_shared/tasks/load_fake_secrets.yml`, its first pre_task (`include_vars`: the same precedence layer as `community.sops.load_vars`, which a `vars_files` entry would not reproduce). `fake_secrets.yml` holds a dummy for every key of `secrets/ansible.sops.yaml` that a role reads: add new keys there (`host_user_password_hash`, read only by `00-setup.yaml`, is deliberately absent). Then come `group_vars/all` (followed by `_shared/vars/no_production.yml` when the scenario starts a Newt, or it calls the real Pangolin with fake credentials) and the **real** `host_vars/<host>` of the host running the role; `converge.yml` then reproduces the playbook (roles before it, role-entry `vars:`, healthcheck `set_fact`s).
- `verify.yml` uses `_shared/tasks/verify_app.yml` for `dc@` apps plus role-specific assertions. Idempotence must hold.

### Rules

- Never hardcode secret-looking literals in scenarios (GitGuardian fails the PR): compare against the fake-secret variables. Prefer 0700/0600 for files a prepare creates (SonarCloud).
- Read a secret through its literal name in the role, scenario or host_vars, never a name built at runtime (`lookup('vars', prefix ~ ...)`): on a PR, a change to `fake_secrets.yml` or `group_vars` reruns only the scenarios that mention the added or changed keys (`select_tests.py`, keyed files), so only the weekly full run would catch a break.

### Mitogen is tested elsewhere

Molecule runs on `linear` (it reads no `ansible.cfg`). The production `mitogen_linear` strategy is exercised by Lint's `Mitogen strategy` job instead: `.github/mitogen-test/playbook.yml`, played from `ansible/` with the repository's `ansible.cfg` against two hosts in local connection (`hosts.ini`), with no container and no destroy.

- It runs the mechanisms Mitogen reimplements (template with `--diff`, copy, command loops, handlers, async, `delegate_to`, `set_fact` + `no_log`, `include_role`/`include_tasks`, `become` on the runner's passwordless sudo) and **fails if Mitogen is not the strategy** (the parent of a command's shell must be the process Mitogen renames `(mitogen:user@host:pid)`, not an AnsiballZ Python).
- About 1 minute with the setup, `timeout-minutes: 8` on the job and 3 on the step.
- It does not prove the ssh connection (`mitogen_ssh`, the Storage Box quirk of `backup.yaml`), `community.sops.load_vars` or a real host: for an ansible-core or Mitogen bump (Renovate's note) the manual `--check` on a host stays.
- Locally: from `ansible/`, `MITOGEN_TEST_DIR=<tmp dir> ansible-playbook -i ../.github/mitogen-test/hosts.ini --diff ../.github/mitogen-test/playbook.yml` (without `-e mitogen_test_become=true`, the `become` task is skipped).
- Do not replay a Molecule scenario under Mitogen: it hangs on the docker driver's `async_status` wait in Molecule's destroy playbook (PR #1374, the shard killed after 45 minutes).

## OpenTofu

`tofu/<module>/tests/*.tftest.hcl`, run with `tofu init -backend=false && tofu test`.

- Every provider is `mock_provider`; `sops_file` / `terraform_remote_state` / `http` data sources are `override_data`. Tests pass a dummy passphrase in their `variables {}` block.
- Mostly `command = plan`; `apply` only where no `prevent_destroy` or provisioner exists.
- Some assertions read other repo files with `file()` (ansible inventory scripts, host_vars, playbooks) on purpose, to pin the Tofu ↔ Ansible contract.
- A module whose tests cannot run gets a `tests/.disabled` file stating why: CI discovery and `mise run tofu-test` skip it (CI prints the reason as a warning).
- CI uses the OpenTofu version pinned in `mise.toml`.

**No `import` block in a tested module.** OpenTofu refuses imports in a test context, mocked or not, and `tofu test` panics. `tofu/site` and `tofu/1y` only got their suites back once theirs, needed for the first apply only, was removed. Prefer the `tofu import` CLI command documented in the module's README, as `tofu/1y` already does for its DNS record.
