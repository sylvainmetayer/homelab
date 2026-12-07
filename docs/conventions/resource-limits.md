# Resource limits doctrine

Moved from `AGENTS.md` (agent-facing notes, kept in English); the index there links here.

Applies to every service of every compose (Docker VM first; the other hosts follow the same rules).

Rules first: a `mem_limit` of ~2× the measured peak on every service, `mem_reservation` on DBs, no `cpus:` except on batch workers, no blanket `pids_limit`.

## Doctrine

Context: the Docker VM has 3 cores / 12 GiB on the host's entry-level M.2 SATA SSD, a virtio-blk disk the guest reports as rotational (`ssd` emulation does not exist for virtio-blk; TRIM works through `discard = "on"` + `fstrim.timer`). Aggregate CPU use is a few percent, so quotas only add latency.

- **Every service gets a `mem_limit`** (hard cap), sized at ~2× the measured peak (`memory.peak` in the container's cgroup), never below. A container pinned at its cap is not OOM-killed, it has its page cache evicted and thrashes the disk.
- **Databases** (and anything measured at its cap) also get `mem_reservation` ≈ the peak: on cgroup v2 it becomes `memory.low` and protects their page cache.
- **No `cpus:` on DBs, redis/valkey or interactive services.** A CFS quota below 1 core throttles any single-threaded burst even on an idle host.
- **Batch-capable containers only** (OCR, document conversion, Celery workers) get `cpus: 2.00` + `cpu_shares: 512`. Each cap leaves one of the Docker VM's 3 cores to the rest, but per container only (nothing caps them together): two of them busy at once can use all 3, and then only the weight protects the others. On the NAS (4 cores; borgmatic, rclone of `kdrive_sync`, qBittorrent) each cap leaves two, per container too: two of them busy at once can use all 4. The weight makes them lose under contention and costs nothing when idle.
- **A declared `mem_limit` is not proof of a limit**: a container created without the memory controller (the Pi until #846) keeps none, and Compose does not see it. `mem_report` compares each running container's `memory.max` with its compose every week: `ansible/roles/mem_report/README.md`.
- **Check images' default worker counts** (`GUNICORN_NUM_WORKERS`, `pm.max_children`…) against the cap: gramps defaulted to 8 gunicorn workers of 170 MiB under a 1 GiB cap and OOM-looped.

## Process limit (`pids_limit`)

Decision of 2026-11-05 (Docker Bench): **no blanket `pids_limit`, none set today, an opt-in for a few risky services once measured.**

- What it protects against: a fork bomb or a leak of threads in one container exhausting the host's PID space (Docker sets no limit; `TasksMax` of `docker.service` is infinity). On this homelab the realistic cases are a headless browser leaking processes (`karakeep` chrome), a crawler spawning workers, never the batch workers (Celery, OCR, `borgmatic`, `rclone`, qBittorrent) nor the databases (PostgreSQL forks one process per connection, MariaDB and Meilisearch run many threads: a threads count is a pid in cgroups).
- **Not measured, so no value is imposed.** The counter exists: `pids.peak` and `pids.current` in the container's `docker-<id>.scope` (`/sys/fs/cgroup/system.slice/` unless a `cgroup_parent` slice is set, as on the NAS; cgroup v2, kernel 6.1 or later; check it exists on the Pi's kernel before relying on it). Read it after a week with the app's heaviest job (a crawl, an OCR batch), like `memory.peak`.
- Rule once measured: `pids_limit` ≈ 4× the peak (a thread leak must hit it long before the host's `kernel.pid_max`, which is 4194304 under systemd 243+ on 64-bit, not the kernel's 32768: read it with `sysctl kernel.pid_max`; a spike must not), never below 128, only on the browsers and crawlers above, one PR per app (it recreates that app's container only). An app killed by it shows `Resource temporarily unavailable` or `fork: retry` in its logs: revert, raise, note it here.
- Not in the doctrine's default list (unlike `mem_limit`): a limit nobody measured breaks an app at its busiest moment and a restart of every app at once would be needed to roll it out, for a gain on a single-user homelab where the isolation already comes from `cap_drop`, `no-new-privileges` and the network.
- Follow-up, not done: `mem_report` could report `pids.peak` next to `memory.peak` (`ansible/roles/mem_report/README.md`), which would give the numbers without a manual read.

## Disk I/O (Docker VM)

The disk, not CPU or RAM, is the bottleneck. Measure it with cgroup counters, never by reading the journal over weeks.

### How to measure

- Per container: `io.stat` of `/sys/fs/cgroup/system.slice/docker-<id>.scope` (device `254:0`, `vda`; `253:0` is zram), read twice ~10 min apart for a rate, outside borgmatic's 00:30-03:00 window. `/proc/pressure/io` for the stall, `/proc/fs/jbd2/vda1-8/info` for the ext4 journal (a commit « requested » is an `fsync`).

### Measurements

- Measured 2026-11-01 23:55-00:06 (PR #1095): reads ~10 MB/s, 93 % from `dawarich-db`, but that window fell right on its nightly peak: ~6 GB read around 00:00 (apparently mostly `Cache::UserPreheatingJob`, next point), ~70 KB/s on average over 24 h (~35 KB/s at the 2.9 GB of the next point), so not a continuous load and left as is; writes ~1.1 MB/s, first FreshRSS (`rss`: SQLite in rollback-journal mode, `synchronous=FULL`, 846 feeds, ~100 KB/s on average over 68 h; since then WAL, 3 h TTL, hourly cron: `ansible/roles/rss/README.md`), then journald (~50 KB/s for ~250 B/s of text: under `dc@` every container line was also copied into the user journal, filtered out since, `ansible/roles/docker_service/README.md`), dockerd's json-file logs (~35 KB/s for ~400 B/s of text), dawarich's Redis snapshots. jbd2: ~3.6 fsync-driven commits/s.
- Dawarich's midnight peak, sampled again on 2026-11-03: 2.9 GB read, about one read of the 2.8 GB heap, for four full passes over `points`, the later ones mostly from the page cache. Two are the `COUNT(*)` of `Cache::UserPreheatingJob` (`reverse_geocoded_at IS NOT NULL` has no usable index and `user_id = 1` is nearly every row); the other two remain unattributed, and so does the difference with the 6 GB of 2026-11-01. Candidates in Dawarich 1.19.0, not checked against the database: `Cache::PreheatInsightsDigests`, in the same job, recomputes a year's digest over `points` only when it is missing or stale, so not every night; `Users::PointsCounterCorrectionJob` (`user.points.count`) runs at 00:00 and every 6 h.

### Rule of thumb

- Small appends cost a 4 KiB page plus an ext4 journal commit each: a log line or a healthcheck request is cheap in bytes, not in I/Os. Silence per-request INFO logs of healthchecks, space out snapshots (`redis --save`).
