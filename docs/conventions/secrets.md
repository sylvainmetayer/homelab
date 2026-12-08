# Secrets (SOPS + Age)

Moved from `AGENTS.md` (agent-facing notes, kept in English); the index there links here.

Rules first:

- Secrets live in the private `secrets/` submodule: `git submodule update --init` in every clone and worktree; a secret change is a commit pushed there, then the submodule bump here in a PR.
- A key of `secrets/ansible.sops.yaml` never bears the name of a variable a playbook or role sets: it would silently win ([precedence](#precedence-of-the-sops-keys)).
- Every SOPS key has an entry in `secrets/secrets-rotation.yaml`.

## Where the secrets live (ADR 0018)

The SOPS files and the rotation inventory live in the **private** repository `sylvainmetayer/homelab-secrets` (`tofu/github/repository_homelab_secrets.tf`), mounted as the `secrets/` submodule (`.gitmodules`); `.sops.yaml` stays here. ADR: `docs/adr/0018-secrets-depot-prive.md`.

- After a clone, and in every new worktree: `git submodule update --init` (without it, mise silently loads nothing, a Tofu `sops_file` and the playbooks fail on a missing file).
- Run sops from this repo (it finds `.sops.yaml` here; the private repo has none).
- A secret change is two commits: one in `secrets/`, pushed to `homelab-secrets`' `main` (no PR there: no CI, and no ruleset on a private repo of a Free account), then the submodule bump here (`git add secrets`) in a PR. CI reads only the commit this repo pins.
- Before editing: `git -C secrets switch main && git -C secrets pull --ff-only` (a freshly updated submodule is on a detached HEAD).

## The two SOPS files and their recipients

Two SOPS files hold the secrets: `secrets/secrets.sops.yaml` (OpenTofu/mise environment) and `secrets/ansible.sops.yaml` (what the playbooks load), both encrypted with Age.

| File | Age recipients (`.sops.yaml`) |
|---|---|
| `secrets/secrets.sops.yaml` | `perso`, `pro`, `secours` |
| `secrets/ansible.sops.yaml` | `perso`, `pro`, `secours`, `github-actions` (the CI's `SOPS_AGE_KEY`) |

- `github-actions` is **not** a recipient of `secrets.sops.yaml` on purpose: its private key is the CI's `SOPS_AGE_KEY`, so whoever reads it (a leaked secret, a compromised workflow) opens the Ansible secrets only, and the cloud tokens of the root file (Hetzner, OVH, Cloudflare, Proxmox, S3) stay closed to it (`.sops.yaml`, header comment).
- Post-quantum recipients only (`age1pq1…`, `age-keygen -pq`; age ≥ 1.3, sops ≥ 3.12): a single X25519 recipient would expose the data key, so `check_age_recipients.py` refuses one.
- The state of `tofu/pangolin_config` has a passphrase of its own, stored under two keys of one value: `TF_VAR_pangolin_config_state_passphrase` in `secrets.sops.yaml` (tofu, through mise) and `tofu_state_passphrase` in `ansible.sops.yaml` (Ansible and the CI, whose Age key must never read the common `TF_VAR_state_encryption_passphrase`). Rotate both together (`docs/runbooks/rotation-des-secrets.md`).
- `.sopsrc` (`ageKeyFile: /home/sylvain/.config/sops/age/keys.txt`, the path sops itself reads by default) is read only by the editor extension, not by sops: sops adds up `SOPS_AGE_KEY_FILE`, `SOPS_AGE_KEY`, `~/.config/sops/age/keys.txt` and `~/.ssh/id_ed25519` (see `docs/runbooks/test-cle-secours.md`).
- `mise.toml` auto-loads (and redacts) `secrets/secrets.sops.yaml` into task environments via `_.file`, through the sops binary (`sops.rops = false`: mise's built-in rops cannot read post-quantum `age1pq1…` recipients).

## Loading in Ansible

In Ansible playbooks, secrets are loaded with:

```yaml
community.sops.load_vars:
  file: "{{ playbook_dir }}/../secrets/ansible.sops.yaml"
  expressions: evaluate-on-load
  return_method: vars-only
```

`return_method: vars-only` needs ansible-core ≥ 2.21 (pinned in `uv.lock`, which the lint, test and deploy workflows install with `uv sync --locked`) and fails outright below it, instead of handing the secrets back as facts: those only reached the play through the deprecated fact injection, now off (`inject_facts_as_vars = False` in `ansible/ansible.cfg`, `ANSIBLE_INJECT_FACTS_AS_VARS=False` for Molecule; read facts as `ansible_facts[...]`).

## Precedence of the SOPS keys

The secrets land in the `include_vars` layer. They **beat** role defaults, `group_vars`/`host_vars`, play `vars:`, the `vars:` of a `roles:` entry, a role's `vars/main.yml` and block/task `vars:`. They lose only to `set_fact`/registered vars, role and include params (the `vars:` of an `include_role`) and extra vars (the play and role-entry `vars:` cases checked on 2.21.5).

```mermaid
flowchart BT
    A["role defaults"] --> B["group_vars, host_vars"]
    B --> C["play vars:, vars: of a roles: entry"]
    C --> D["role vars/main.yml"]
    D --> E["block and task vars:"]
    E --> S["SOPS keys<br/>(community.sops.load_vars, include_vars layer)"]
    S --> F["set_fact, registered vars"]
    F --> G["role and include params<br/>(vars: of an include_role)"]
    G --> H["extra vars (-e)"]
    style S fill:#fde68a,stroke:#b45309,color:#000
```

Arrows point toward the layer that wins. Consequence: a key of `secrets/ansible.sops.yaml` must never bear the name of a variable that a playbook or a role sets (hence `host_user_password_hash`, not a generic `password`). Prefix it per instance (`prod_planning_*`, `demo_planning_*`) and hand it over in the role entry's `vars:`. `.github/scripts/check_sops_shadowing.py` (Lint workflow; `python -I .github/scripts/check_sops_shadowing.py` from the repo root) fails on any such name.

## Rotation inventory

Every key of both SOPS files has an entry in `secrets/secrets-rotation.yaml` (kind, last rotation date, procedure), checked by `.github/scripts/check_secret_rotation.py` in the Lint workflow. Adding or removing a SOPS key means adding or removing its entry; after a rotation, set `last_rotated` to the day and `estimated: false` in the same commit (`docs/runbooks/rotation-des-secrets.md`). The due dates are checked weekly: [ci.md](ci.md#secrets-rotation).
