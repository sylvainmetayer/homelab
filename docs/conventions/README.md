# Conventions

Rules the repository's code follows, one page per area. `AGENTS.md` links here; read the page of the area before changing it.

| Page | Read it when you |
|---|---|
| [ansible.md](ansible.md) | run or add a playbook, touch the inventory, `ansible.cfg` or the `pangolin_config` outputs a play reads |
| [ci.md](ci.md) | change a workflow, a `uses:`, the deploy logic (what a merge deploys, the quiet window), the scheduled checks or Renovate |
| [secrets.md](secrets.md) | add or rotate a SOPS key, load secrets in a playbook, or wonder why a variable is overridden |
| [tests.md](tests.md) | write a Molecule scenario or a `tofu test` |
| [opentofu.md](opentofu.md) | touch a backend, state encryption, the state lock or a passphrase |
| [resource-limits.md](resource-limits.md) | size `mem_limit`, `cpus`, `pids_limit` or investigate disk I/O on the Docker VM |
| [container-hardening.md](container-hardening.md) | write a compose service (`no-new-privileges`, `cap_drop`), add a risky privilege, or test a hardening change |
| [app-lifecycle.md](app-lifecycle.md) | run a second environment of an app, pause an app, or remove one |
