# Role `git_mirror`

Agent-facing notes, kept in English. Part of `nas.yml` (by hand, never CI).

`git_mirror` (tag `git_mirror`, no dc@: `git-mirror.service` oneshot + `.timer` 01:30, one `docker compose run --rm` of `alpine/git` per repository through `files/git_mirror.py`): a nightly mirror of every GitHub repository the token owns, under `/volume1/docker/git_mirror/repos/<owner>/<repo>.git`, then a Borg repository `git_mirror` taken by the NAS's 02:30 run. Decision of 2026-12-10 (it reverses the « miroir GitHub » set aside on 2026-11-05: too many repositories to trust the workstation clones); a script rather than Forgejo/Gitea (no service to run, and a pull mirror follows a force-push, Borg's history does not).

- **What a mirror holds**: `git clone --mirror`, so every branch, tag and pull request head (`refs/pull/*`). Not issues, PR discussions, releases' files, wikis nor Git LFS objects. Repository settings are in `tofu/github`.
- **Nothing is ever deleted on the NAS**: `git remote update` without `--prune`, so a branch deleted on GitHub stays (one fallback: when git refuses the update and itself advises `git remote prune`, i.e. a branch `a` deleted then `a/b` created, it is retried with `--prune`, which drops that repository's deleted branches from the mirror; Borg still has them; any other failure, the network's first of all, is retried once without `--prune`), and a repository deleted or renamed on GitHub keeps its folder (a rename clones again under the new name). A force-push does move the branch in the mirror: the previous state is in the Borg archives, not in the mirror.
- **Each run**: the script lists `GET /user/repos?affiliation=owner` (forks and archived repositories included), mirrors each one, runs `git fsck --connectivity-only` (missing objects and broken links; a full fsck would also refuse old malformed commits of an otherwise complete mirror, and disk corruption is btrfs's job), and goes on after a failure. It pushes `up` with the count, or `down` with the failed names, to the monitor « Miroir GitHub » through `uptime-push`. An empty list is `down` (a token with no repository access answers `[]`, not an error).
- **Token**: SOPS key `github_mirror_token`, a fine-grained personal access token, « All repositories », `Contents` and `Metadata` read-only. It lives in `git_mirror.env` (`0600 root`, with the push URL), reaches git as an HTTP header through its environment (`GIT_CONFIG_*`), never in a URL nor in a mirror's `config`, which Borg takes. The role is skipped while the key is absent (`nas.yml`).
- **Leaving a repository out** (a fork of a huge repository): `git_mirror_exclude` in `host_vars/nas`, `owner/repo`.
- **Container**: `nobody` (65534), read-only root, `cap_drop: [ALL]`, the mirrors folder as its only mount. The image is not in Renovate's automerge list: its PR is merged when `nas.yml` is run.
- **Monitors** (`tofu/pangolin_config`): `cron_git_mirror.tf` (49 h: one missed night passes) and `backup_git_mirror.tf`; the restore test reads the Borg repository (`.github/restore-test/apps.json`).

## First run

1. Create the token on GitHub, add `github_mirror_token` to `secrets/ansible.sops.yaml` and its entry to `secrets/secrets-rotation.yaml`, bump the submodule.
2. Apply `tofu/pangolin_config` (the two monitors), then `ansible-playbook nas.yml --tags git_mirror`.
3. On the NAS: `systemctl start git-mirror.service` (the first run clones everything, bounded by `git_mirror_timeout`, 45 min; a run cut short keeps the repositories already cloned, but a clone cut midway starts over: if one repository is too big for the window, raise `git_mirror_timeout` for the first run or leave it out with `git_mirror_exclude`, since the repositories listed after it would wait behind it every night), `journalctl -u git-mirror` for the result, `du -sh /volume1/docker/git_mirror/repos` for the size.

## Restoring a repository

Extract its folder from the Borg repository `git_mirror` (or read it on the NAS), then `git clone /path/to/<repo>.git`, or push it back: `git -C <repo>.git push --mirror <new remote>`.

Removing it: by hand (`decommission_app` refuses it: no dc@ unit, a timer). Disable `git-mirror.timer`, remove the two unit files and the folder, the role entry, the two monitors, the `apps.json` entry and the SOPS key.

Molecule: scenario `git_mirror` (rendered compose and units, plus the script's unit tests, `files/test_git_mirror.py`).
