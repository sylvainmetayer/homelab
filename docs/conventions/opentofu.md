# OpenTofu: backends and state encryption

Moved from `AGENTS.md` (agent-facing notes, kept in English); the index there links here.

Per-module notes live in each `tofu/<module>/README.md`; tests in [tests.md](tests.md).

Rules first:

- Every state is encrypted, with no `unencrypted` fallback: a state in clear, or encrypted with another passphrase, is refused.
- Every S3 backend takes a lock (`use_lockfile = true`): one apply at a time per module.
- A `tofu/pangolin_config` state is read with its own dedicated passphrase, never the common one.

## Backends

All backends are S3-compatible object storage (`homelab-tf-state-sylvain` bucket at `https://s3.eu-west-par.io.cloud.ovh.net`), not native AWS: `backend "s3" { endpoints = { s3 = ... } }`. The state keys in the bucket are `homelab/<module>.tfstate` for thirteen modules; `tofu/dns` alone is under `dns/terraform.tfstate`, left as it is (it would matter only if a per-prefix S3 policy were ever introduced).

**State and KeePass buckets**: `tofu/s3_state`'s bucket holds every state, its own included, and `tofu/keepass_backup`'s bucket the KeePass backups; both carry `lifecycle { prevent_destroy = true }`, and so does `tofu/guestroll_storage`'s (Guestroll's files, their only copy).

## State encryption

Every state is encrypted by OpenTofu (`encryption.tf`: AES-GCM, PBKDF2 key from `var.state_encryption_passphrase`, i.e. `TF_VAR_state_encryption_passphrase` from the root `secrets/secrets.sops.yaml` that mise loads). The modules: `pangolin`, `github`, `s3_state`, `keepass_backup`, `guestroll_storage`, `docs`, `proxmox`, `site`, `ref`, `1y`, `planning`, `dns`, `keycloak_planning` (renamed from `keycloak_demo_planning_kc` on 2026-11-25, new state key) and `pangolin_config`.

```mermaid
flowchart LR
    P1["TF_VAR_state_encryption_passphrase<br/>secrets.sops.yaml, loaded by mise"]
    P2["TF_VAR_pangolin_config_state_passphrase (secrets.sops.yaml)<br/>= tofu_state_passphrase (ansible.sops.yaml)"]
    P1 --> M["state of every module<br/>except pangolin_config"]
    P1 --> D["tofu/dns and tofu/github reading the state of tofu/pangolin<br/>(remote_state_data_sources)"]
    P1 --> INV["inventory scripts: tofu show in<br/>tofu/pangolin and tofu/proxmox"]
    P2 --> PC["state of tofu/pangolin_config"]
    P2 --> RD["tofu/site, tofu/github and tofu/keycloak_planning reading it<br/>(key_provider named pangolin_config)"]
    P2 --> AN["Ansible and the CI: tofu output -json<br/>in the initialised module"]
```

- `tofu/dns` and `tofu/github` decrypt `tofu/pangolin`'s state for their `terraform_remote_state.pangolin` (`remote_state_data_sources`), with the same passphrase as their own state.
- `ansible/inventory/hetzner.py` runs `tofu show` in `tofu/pangolin` and `ansible/inventory/proxmox.py` in `tofu/proxmox`: both need `TF_VAR_state_encryption_passphrase` in the environment (run Ansible through `mise exec --`). Apart from `tofu/dns` and `tofu/github` (for `tofu/pangolin`'s state), nothing else reads these states.
- Tests pass a dummy passphrase in their `variables {}` block.

### `tofu/pangolin_config`: its own passphrase

Audit finding sc1: the state has a **dedicated** passphrase (`var.pangolin_config_state_passphrase`, i.e. `TF_VAR_pangolin_config_state_passphrase` of `secrets/secrets.sops.yaml`, same value as `tofu_state_passphrase` of `secrets/ansible.sops.yaml`, which Ansible and the CI read: the CI's Age key must not read the common passphrase).

- Ansible reads its outputs with `tofu output -json` in the initialised module (`ansible/tasks/pangolin_config_outputs.yml`).
- `tofu/site`, `tofu/github` and `tofu/keycloak_planning` decrypt it for their `terraform_remote_state.pangolin_config` (`remote_state_data_sources`, same passphrase). The salt of the key lives in the state under the name of the `key_provider`, so the reader modules name theirs `pangolin_config` like this module does (`state_readers_share_the_key_provider_name` test), else « decryption failed for all provided methods ».
- The module reads **no** `data "sops_file"` and no `terraform_remote_state`: a data source is written whole into the state, so its secrets come in as `TF_VAR_*` variables that `mise.toml` maps from the SOPS keys, and only the values a resource stores reach the state (`tofu/pangolin_config/README.md`, « Secrets and state »).

## State lock

Every S3 backend sets `use_lockfile = true`: a native lock, an object `<key>.tflock` written with a conditional write (`If-None-Match`), which OVH Object Storage supports.

- A second run on the same module is refused with `Error acquiring the state lock`; `plan` takes the lock too. Still one apply at a time per module, whoever runs it (Sylvain or an agent).
- The option changes the backend configuration: run `tofu init -reconfigure` once per checkout after pulling it (the state does not move), in every initialised module including `tofu/pangolin` and `tofu/proxmox`. Until then `tofu init` stops on « Backend configuration changed », `plan` and `show` on « Backend initialization required », and so do the `hetzner.py` and `proxmox.py` inventories.
- A lock left by a killed run (`homelab/<module>.tfstate.tflock`, `dns/terraform.tfstate.tflock` for `tofu/dns`) blocks the next ones until `tofu force-unlock <ID>` (ID in the error), only once nobody else is running.

## History

- 2026-10-23: the first four modules migrated to encrypted state.
- 2026-11-11: `proxmox`, `site`, `ref`, `1y`, `planning`, `dns` and `keycloak_planning` encrypted. Six of them were rewritten encrypted by an `apply -refresh-only`, the fallback removed after. `tofu/keycloak_demo_planning_kc` (its demo Keycloak stopped, so no refresh was possible) was rewritten encrypted by a `tofu taint` then `tofu untaint` of one resource: two state writes with no provider call, fallback removed after.
- 2026-11-12: `pangolin_config` and its two readers encrypted by an `apply -refresh-only`, fallback removed after; the `state_encryption_has_no_fallback` test keeps it so.
- 2026-11-11: `use_lockfile` tried on `tofu/1y` (plan and apply passed), then generalised.
