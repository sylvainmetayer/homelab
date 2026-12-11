---
name: remove-app
description: Cleanly decommission an app previously deployed with the new-app skill — stop its containers/service, delete its data and backups, then remove every trace from its playbook (docker.yml, pi.yml, flip.yml or nas.yml), host_vars, backups list, secrets and Tofu/Pangolin. Use when the user asks to remove, decommission, uninstall or tear down a self-hosted app.
---

# Remove a deployed app cleanly

This is the reverse of the **new-app** skill: same ~7 touchpoints, but deleting
instead of adding. **The `photoprism` removal (commit `7e848ed`) got this
wrong** — it deleted the role directory but left `photoprism` behind in
`host_vars/backups/variables.yaml`, `host_vars/pi/variables.yaml`, and
the SOPS file for months, until a later clean-up. Don't repeat that: grep the whole
repo for the service name at the end (step 7) before calling this done.

Pick up the service's slug the same way `new-app` assigns it: `snake_case`
Ansible name, `kebab-case` Pangolin slug.

## 0. Confirm intent with the user before touching anything

This is destructive and not easily reversible (container data + local backup
config are deleted; the remote Borg repo only if you explicitly ask for it).
Before running anything, confirm with the user:
- Which service, exactly (there's no undo for a typo'd `decommission_app_service`).
- Whether they also want the **remote** Borg repository on the Storage Box
  destroyed, or just stopped/unbacked-up going forward (default: keep it —
  `decommission_app_destroy_remote_backup` defaults to `false`).

## 1. Stop containers and delete local data — `decommission_app` role

A reusable role already exists at `ansible/roles/decommission_app/` (added
alongside this skill, registered in `docker.yml`, `pi.yml`, `flip.yml` and `nas.yml` tagged
`[decommission, never]` — the `never` tag means it only runs when you pass
`--tags decommission` explicitly, so it can never fire during a normal
`docker.yml`/`pi.yml` apply). It:

1. Asserts `decommission_app_confirm: true` plus service/base_path are set,
   and that base_path is exactly `{{ docker_base_path }}/<service>` —
   refuses to run otherwise, before anything is stopped. It also refuses
   `kdrive_sync` / `kdrive` (no `dc@` unit, config named `kdrive.yaml`):
   remove it by hand, `kdrive.yaml` and `uptime-kuma/kdrive.curl` in
   `borgmatic_config_dir`.
   Same refusal for `git_mirror` (`git-mirror.timer`, no `dc@` unit): remove
   it by hand, `ansible/roles/git_mirror/README.md` lists the steps.
2. Announces the plan (containers and volumes, paths, borgmatic config,
   remote repository), with a warning when the config goes without the
   repository (`decommission_app_destroy_remote_backup: false`: `repo-delete`
   is then no longer possible). It then runs `docker compose config --quiet`:
   an invalid compose file stops the run before `repo-delete`, a missing one
   is tolerated.
3. Optionally (`decommission_app_destroy_remote_backup: true`) runs
   `borgmatic repo-delete --force` against the Storage Box repo — irreversible.
   A real failure (connection, authentication) stops the run with the app
   still running and nothing removed, so it can be run again. An absent
   repository is tolerated with a warning that shows the URL borg looked at:
   check it, borg cannot tell a wrong path from an absent repository.
4. Stops + disables the `dc@<service>` systemd unit.
5. Runs `docker compose down --volumes --remove-orphans` in the app's base
   path (removes containers, networks, and named volumes). If step 4 or 5
   really fails the run stops and no data is deleted; a missing unit, folder
   or compose file is tolerated. Without a compose file, containers (with
   their anonymous volumes) and volumes labelled
   `com.docker.compose.project=<service>` are removed instead, behind
   `decommission_app_remove_data`; a compose file with its own `name:` (or a
   folder name compose normalises) is not covered.
6. Removes the borgmatic config (`{{ borgmatic_config_dir }}/<service>.yaml`)
   and its Uptime Kuma push file (`uptime-kuma/<service>.curl`), behind
   `decommission_app_remove_borgmatic_config`. The `<service>.repo-created`
   marker goes when either the config is removed or the remote repository
   is destroyed (the next `repo-create` then runs again).
7. Removes, behind `decommission_app_remove_data`, the app's data directory
   (`<service>_base_path`) plus every path in `decommission_app_extra_paths`;
   then its `dc@<service>.service.d` drop-ins, and reloads systemd.

**App with its data on the NAS** (role depends on `nas_storage`): its data
lives in `<service>_data_path` (`/mnt/nas/apps/<service>`), outside
`base_path`. Pass it in `decommission_app_extra_paths`, or the files and the
database cluster stay orphaned on the NAS — and a later re-add of the app
would silently reuse that old cluster:
`-e '{"decommission_app_extra_paths": ["/mnt/nas/apps/<service>"]}'`.

Run it with the playbook of the host the app actually lives on (`docker.yml`, `pi.yml`, `flip.yml` or `nas.yml`):

```bash
cd ansible
ansible-playbook docker.yml --tags decommission --limit docker \
  -e decommission_app_confirm=true \
  -e decommission_app_service=<service> \
  -e decommission_app_base_path="{{ docker_base_path }}/<service>" \
  -e decommission_app_destroy_remote_backup=false
```

If this role doesn't exist yet in a given checkout (e.g. this skill was
copied to another repo), scaffold it from the description above before
proceeding — don't hand-roll a one-off teardown per app; the whole point is
one generic role reused for every future removal.

## 2. Delete the Ansible role directory

```bash
rm -rf ansible/roles/<service>
```

## 2b. Delete the Molecule scenario

`rm -r ansible/molecule/<service>/` (CI would otherwise keep testing a role
that no longer exists), and remove the app's keys from
`ansible/molecule/_shared/vars/fake_secrets.yml` along with its secrets.

## 3. Deregister from the playbook(s)

In `ansible/docker.yml` (or `pi.yml`, `flip.yml`, `nas.yml`, whichever the app was on):
- Remove the `- role: <service>` / `tags: <service>,app` entry from `roles:`.
- Remove its `<service>_backup_healthcheck_url: ...` line from `pre_tasks` →
  `Load healthcheck URLs from Terraform state outputs`.

(This is exactly the mirror image of `new-app` step 2 — and exactly the step
the `photoprism` removal got half-right: it commented out the role in
`pi.yml` instead of deleting the block, and never touched the `set_fact`.
Delete, don't comment out.)

## 4. Remove host_vars

- Delete any `<service>_*` entry from
  `ansible/host_vars/<host>/variables.yaml` (`<service>_backup_enabled`,
  domain, overrides; the backup target and passphrase normally live in
  the role defaults and go away with the role).
- Remove its entry from `.github/restore-test/apps.json` (the restore
  test; `pangolin_config`'s `tofu test` fails while it outlives the app's
  backup monitor).
- Nothing to remove from `ansible/host_vars/backups/variables.yaml`: it
  lists hosts, not apps. The repository itself stays on the Storage Box
  unless step 1 ran with `decommission_app_destroy_remote_backup: true`.

## 5. Remove secrets

If the service had entries in `secrets/ansible.sops.yaml` (DB password, admin
password, API keys), remove them via `sops secrets/ansible.sops.yaml` — never
hand-edit the encrypted blob — and remove each key's entry from
`secrets/secrets-rotation.yaml` in the same commit of the `secrets/` submodule
(pushed to `homelab-secrets`, then bumped here; the Lint workflow fails on an
entry whose key is gone). Do the same for a key of `secrets/secrets.sops.yaml`
that only its Tofu side read (`immich_pin`, `ntfy_uptime_kuma_token` are such
keys today).

## 6. Remove Pangolin/Tofu routing

Everything the `pangolin-route` skill creates for a service (its
`local.<service>_website` entry, from which `websites.tf` generates the
`pangolin_resource`, `pangolin_resource_role`, `pangolin_target`(s),
`pangolin_resource_access_token`, `uptimekuma_monitor_http_keyword` and
`uptimekuma_monitor_push`, plus its path rules and the two Terraform outputs)
lives in one file and one line, so removal is a few edits + an apply:

- Delete `tofu/pangolin_config/website_<service>.tf` in full.
- Remove its `<service> = local.<service>_website` line from `local.websites`
  in `tofu/pangolin_config/websites.tf`, and its entry from
  `local.path_bypasses` in `rules.tf` if it had path rules, and its entry from
  `tofu/pangolin_config/path_bypass_images.json`.
- Remove it from the inventories `tests/invariants.tftest.hcl` pins on
  purpose (the list is in the `pangolin-route` skill): its `override_resource`
  blocks, its `uptime_backup_<service>_url` line in the output map, its
  `.github/restore-test/apps.json` entry, its path keys and,
  for an image of ours, its name in the exempt list of
  `path_bypasses_follow_their_image`.
- If `website_<service>.tf` declared client access tokens of its own
  (`pangolin_resource_access_token.<service>_clients`, as Karakeep and Papra
  do for their mobile apps), remove its line from
  `local.declared_access_token_ids` in `access_inventory.tf` (left there, it
  is a reference to an undeclared resource), its `override_resource` blocks
  and simulated token in both test files, its family in
  `access_token_outputs_follow_their_reader`, and add each token to the
  targeted apply below (`-target='pangolin_resource_access_token.<service>_clients'`).
- Remove the service's kebab-case slug from the `apps` list in
  `tofu/pangolin_config/roles.tf`'s `locals` block (this destroys its
  `pangolin_role`, which also revokes any SSO/user access to it — nothing
  else to clean up there, Pangolin doesn't track per-user role grants in Tofu).
- Disable the resource in the Pangolin dashboard first (Resources → the
  app → toggle it off). `rules.tf`'s `geo_rule_coverage` precondition fails
  the plan on any *enabled* live resource that `local.websites` no longer
  declares — which is exactly the state of a resource being removed — and
  it accepts a disabled one. The apply below then deletes it.
- Apply so Tofu actually destroys what's provisioned (deleting the `.tf` file
  alone only drops it from the *next* plan, it doesn't tear down existing
  resources):

  A full plan fails first: the inventory audits (`access_inventory`,
  `access_inventory.tf`) read Pangolin's org-wide token and role lists at
  plan time, where the app's healthcheck token and role are still live but
  no longer declared. Destroy those two (and the role's binding, and its
  client tokens if any) with a targeted apply, which leaves the audits out of
  the graph, then run the normal plan:

```bash
cd tofu/pangolin_config
tofu fmt -recursive
tofu apply \
  -target='pangolin_resource_access_token.healthcheck["<service>"]' \
  -target='pangolin_resource_role.website["<service>"]' \
  -target='pangolin_role.apps["<slug>"]'
tofu plan    # must show a *destroy* for every <service>-named resource, not just a diff
tofu apply
tofu state list | grep <service>   # should print nothing once applied
```

Then `cd ../../ansible && ansible-playbook docker.yml --tags homepage`: the
Homepage role only reads the `homepage_links` output when it runs, so until
then the page still links to the removed app.

Two things you don't need to touch, for context: `rules.tf`'s country rules
are generated with `for_each` over `local.managed_resources`, itself derived
from `local.websites`, so they disappear automatically once the resource is
destroyed; and
`tofu/dns/pangolin.tf` is a single wildcard (`subdomain = "*"`) record, not
per-app, so there's no DNS record to remove either.

## 7. Repo-wide leftover check (don't skip — this is what went wrong last time)

```bash
grep -rln "<service>" --include="*.yml" --include="*.yaml" --include="*.tf" --include="*.py" . \
  | grep -v -E "^\./(tofu/pangolin_config/\.terraform|ansible/collections|ansible/\.ansible|ansible/galaxy_roles)"
```

Anything left should only be incidental (e.g. a changelog, an unrelated
comment). If `host_vars`, a `secrets/*.sops.yaml` key, or a
commented-out (not deleted) playbook role entry show up, go back and finish
steps 3–5. An `EXCEPTIONS` entry of `.github/scripts/check_container_hardening.py`
goes too, with its row in `docs/conventions/container-hardening.md`: Lint fails on
a stale one.

## 8. Verify

```bash
systemctl --user status dc@<service>          # should be "not found" / inactive
docker ps -a | grep <service>                   # should be empty
curl -I https://<old_subdomain>.sylvain.cloud   # should no longer resolve/route
ansible-lint
```

Also check Uptime Kuma / Pangolin for the removed HTTP and backup-push
monitors — `tofu apply` in step 6 should have deleted them; if they're still
listed, the `tofu plan` in step 6 didn't actually target them (check the
resource names matched `<service>` exactly).
