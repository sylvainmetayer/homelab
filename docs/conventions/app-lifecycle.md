# App lifecycle: second environment, pause, removal

Moved from `AGENTS.md` (agent-facing notes, kept in English); the index there links here.

```mermaid
stateDiagram-v2
    [*] --> Running: new-app skill
    Running --> Paused: four switches, one PR
    Paused --> Running: same switches back
    Running --> Removed: remove-app skill, decommission_app role
    Removed --> [*]
```

| Stage | How | Detail |
|---|---|---|
| Add | the `new-app` skill (`.claude/skills/new-app/SKILL.md`), which holds the former « Adding a new app role » section | [skill](../../.claude/skills/new-app/SKILL.md) |
| Second environment of the same app | one role, instances told apart by two variables | [below](#running-a-second-environment-of-an-app) |
| Pause | four switches moved together, nothing destroyed | [below](#pausing-an-app), `docs/runbooks/app-en-pause.md` |
| Remove | the `remove-app` skill and the `decommission_app` role | [below](#removing-an-app-role) |

## Running a second environment of an app

`flip_planning` runs production (`flip-planning.sylvain.cloud`, `flip.yml`) and the public demo (`demo-planning.sylvain.dev`, on its own server, `demo-planning.yml`). There is one role, not two: duplicating a role per environment is what leaves the copy behind on the next change.

What makes a role instantiable is that everything two instances cannot share on one Docker host derives from two variables, set in `defaults/` and overridden as **role parameters** in the playbook:

| Variable | Case | What derives from it |
|---|---|---|
| `<service>_service` | snake_case | the compose project **directory** under `docker_base_path`, the systemd unit (`dc@<service>`) and the borgmatic config filename. Those are the same string by construction: `dc@.service` runs in `/opt/apps/%i`. Compose derives its project name from that directory, so volumes and internal networks are namespaced for free |
| `<service>_container_prefix` | kebab-case | every `container_name` and the private docker network, hence what the Pangolin targets resolve on `newt` |

### Four rules that silently cross the two environments if broken

1. **`vars:` on the `roles:` entry, not `host_vars`, and never a `set_fact` of the same name, nor a SOPS key of the same name.**
   - `vars:` on a `roles:` entry wins over the role defaults and `host_vars`, but it **loses to a `set_fact`, to `include_vars` and to the keys loaded from `secrets/ansible.sops.yaml`** (`load_vars` registers them in the `include_vars` layer since ansible-core 2.21): checked, not assumed ([secrets.md](secrets.md#precedence-of-the-sops-keys)).
   - Hence `prod_planning_*` / `demo_planning_*` in SOPS, each handed to its instance, and never a `flip_planning_*` key for a variable an instance overrides: the flip_planning Molecule converge fails on one.
   - An override placed in `host_vars` would apply to *both* instances; a play-level `set_fact` of a name the role reads silently beats every instance's override. That is how the demo's backups pushed to the production Uptime Kuma monitor until `flip.yml` stopped `set_fact`ing `flip_planning_backup_healthcheck_url` itself (it now sets `prod_planning_backup_healthcheck_url` and hands it to the production instance).
2. **One handler per instance, notified through a variable.** Handler names are matched literally and handlers run once, at the end of the play: a single shared handler notified by both applications restarts whichever unit happened to be in scope. Tasks do `notify: "Restart {{ <service>_service }}"` and `handlers/main.yml` carries one static handler per environment.
3. **`allow_duplicates: true` in `meta/main.yml`.** Ansible skips a repeat application of a role whose parameters are identical. Differing parameters make it run anyway, so this is belt and braces, but the belt is at the call site, and a future environment that overrode nothing would be skipped without a word.
4. **`set_fact` outlives the role application.** Anything a role `set_fact`s leaks into the next instance in the same play. In `flip_planning` that is `flip_planning_trusted_proxies`, and it is deliberately fine (same host, same newt bridge, same subnet): check that it is fine before adding another.

### On the Tofu side

Nothing is shared:

- a second `website_<instance>.tf` whose entry is listed in `local.websites` (`websites.tf`: its resource, access token and Uptime Kuma monitors come from there, and `rules.tf`'s `managed_resources` is derived from it);
- a second slug in `roles.tf`'s `apps`;
- for a standalone rule, an entry in `declared_extra_rules`;
- secrets per environment too (`demo_planning_*` in `secrets/ansible.sops.yaml`), so a leaked demo password cannot open the real planning.

## Pausing an app

An app kept but unused is paused, not removed: `docs/runbooks/app-en-pause.md`. Only Monica 3.7 (`monica_v4`, `crm.sylvain.dev`) is paused, since 2026-12-08: its contacts are in Monica 6 (`monica_crm`). Flip Planning's Keycloak demo and its public showcase were paused until their removal. Four switches move together:

| Switch | Where | Effect |
|---|---|---|
| `<service>_enabled: false` | the role's variable, in `host_vars` | unit stopped and disabled, restart handler skipped, borgmatic config removed so the nightly dump cannot fail; compose, data and borg repository kept |
| `enabled = false` | the app's `local.websites` entry | resource disabled, healthcheck **and** backup monitors paused, its targets' Pangolin probes off |
| the list of paused apps | `pangolin_config`'s invariants | written out in full: a pause is a decision |
| `"paused": true` | `.github/restore-test/apps.json` | skipped by the scheduled restore test; `tofu test` requires it exactly on the apps whose backup monitor is paused |

Renovate's « Paused apps » rules also disable the role's files and its `path_bypass_images.json` entry (`enabled: false`, no update PR) while it is paused.

- `flip_planning` and `openpost` have the switch so far; the Molecule `side_effect.yml` of `flip_planning` goes through both states.
- For a role applied more than once (`flip_planning`), the switch is a role parameter of the instance's `roles:` entry (`flip_planning_enabled: false`, as the former demo of `flip.yml` had), never `host_vars`. The restart is withheld at notify time (`flip_planning_restart_handlers`), not by a handler `when`: handlers run with the parameters of the role's last application in the play.

## Removing an app role

Use the **`remove-app`** project skill (`.claude/skills/remove-app/`) for the full checklist: it is the reverse of `new-app` and touches the same files. Summary:

1. Run the reusable `ansible/roles/decommission_app` role (registered in `docker.yml`/`pi.yml`/`flip.yml`/`nas.yml` under `tags: [decommission, never]`, so it only ever runs when invoked explicitly via `--tags decommission`) to stop/disable the `dc@<service>` unit and delete containers/volumes/data/borgmatic config.
2. Delete the role directory, deregister it from the playbook (role entry + healthcheck `set_fact` line), remove its `host_vars`/secrets entries.
3. Delete its `tofu/pangolin_config/website_<service>.tf`, its line in `websites.tf`'s `local.websites` and its slug from `roles.tf`'s `apps` list (then `tofu apply`).
4. Finally grep the whole repo for the service name to confirm nothing was missed. That last step matters: the `photoprism` removal (commit `7e848ed`) skipped it and left orphaned `host_vars`/SOPS entries behind for months.
