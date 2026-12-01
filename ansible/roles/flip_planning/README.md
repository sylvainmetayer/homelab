# Role `flip_planning`

Moved from `AGENTS.md` (agent-facing notes, kept in English); the index there links here.

Applied by `flip.yml` (production, service `flip_planning`) and by `demo-planning.yml` (the public demo, ADR 0038); the pattern that makes a role instantiable, and its four rules, are in `docs/conventions/app-lifecycle.md` (« Running a second environment of an app »). Pausing one instance: same file and `docs/runbooks/app-en-pause.md`.

- **Keycloak of production** (`flip_planning_keycloak_enabled`, under `/auth`, official image pinned in `templates/compose.yaml`): realm, bring-up order and memory budget in `tofu/keycloak_planning/README.md`. The application's OIDC switch (`flip_planning_oidc_enabled`) is separate: it closes the `admin` break-glass door.
- **Instance key** (`flip_planning_instance_secret_key` → `INSTANCE_SECRET_KEY`, rendered only when set): production gets it from the SOPS key `prod_planning_instance_secret_key` (`flip.yml` refuses to run without it), the demo has none. It encrypts the second factors and the webhook secrets kept in the database: once data exists the application refuses to start on another key, and a lost key means every second factor and webhook secret is redone. Keep a copy outside SOPS; it is not rotated like a session key (`docs/runbooks/rotation-des-secrets.md`).
- **Login lockout** (`flip_planning_login_max_failures` → `CONNEXION_MAX_ECHECS`, default 5): the demo raises it to 20 in `demo-planning.yml`, its visitors sharing public accounts.
