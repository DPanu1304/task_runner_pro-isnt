# AGENTS.md

## Build & test
- `make -C src` builds `src/server` from every `src/*.cpp` (C++17, `-Wall -Wextra -Werror -D_POSIX_C_SOURCE=200809L`). Warnings are the only lint/typecheck gate.
- `make -C src test` rebuilds, then runs `verif/scripts/run_tests.sh`, which globs `verif/scripts/tc-*.sh`; expected result is `PASS=9 FAIL=0`. There is no filter flag.
- Run one case after building: `bash verif/scripts/tc-006.sh "$PWD"` (scripts take the repo root; the suite passes it automatically).
- Tests are stateful and destructive: they overwrite/restore repo-root `config.json`, create `data-test-$$`, use random ports 20000–29999, and `pkill -9 -x server`. Run them serially, never alongside a daemon you care about.
- Evidence lands in `verif/results/<run-id>/` and is gitignored; force-add only intentional runs (`git add -f verif/results/<run-id>/`).

## Runtime
- Run `./src/server daemon` from the repo root; `config.json` is resolved relative to CWD. Clients also read it (and auto-create it with defaults) unless both `JOBRUNNER_HOST` and `JOBRUNNER_PORT` are set.
- Config is parsed by a line-based hand-rolled parser (`src/config.cpp`), not real JSON. Keep one key per line, put `allowed_ips` on one line, and expect unknown keys to be ignored. `config/config.example.json` is misleading: its `queue_backend`/`log_level` keys do nothing.
- Defaults: bind `127.0.0.1:8080`, `data_dir=./data`, `log_file=jobrunner.log`, `max_workers=3`, `max_queue_size=100`, `max_timeout_sec=300` (0 disables the watchdog). Empty `allowed_ips` allows all; CIDR ranges are unsupported.
- `JOBRUNNER_SOCKET` and the Unix-socket helpers remain for legacy code only; the daemon uses TCP.
- CLI: `daemon`, `submit`, `status`, `list [STATE]`, `cancel`, `health`, `shutdown`, `help`. Any other first arg (e.g. `./src/server echo hi`) runs the legacy synchronous single-job mode used by TC-001/TC-006.
- TCP protocol is newline-delimited and tab-separated (`VERB\targ...`); verbs are `PING`, `SUBMIT`, `STATUS`, `LIST`, `CANCEL`, `HEALTH`, `SHUTDOWN`. The daemon handles one request per connection.
- State is atomically persisted to `data/jobs.json`; on restart orphaned `RUNNING` jobs become `FAILED` with note `interrupted by restart`.
- Do not commit generated artifacts: `src/server`, `*.o`, `config.json`, `data/`, `jobrunner.log`, or stray `*:Zone.Identifier` files.

## Layout & source of truth
- `src/server.cpp` dispatch; `daemon.cpp` TCP loop, request handling, IP whitelist; `client.cpp` CLI client; `job_runner.*` fork/exec/reaping/cancel escalation; `exec_job.*` legacy synchronous exec; `job_registry.*` FIFO queue; `persistence.*` JSON state; `config.*` config; `ipc.*` Unix+TCP; `log.cpp` logging.
- Docs are partly stale: root `README.md` still describes Hito 0 / Unix socket / `PASS=6`, and `project-management/milestones.md` still marks Hitos 3–5 pending, while the code, `RELEASE_NOTES.md`, and `docs/technical-guide/` describe v1.0.0 over TCP. Trust the code and technical guide when they conflict.
- Architecture decisions live in `docs/decisions/`; known limitations are in `docs/technical-guide/known-issues.md` (TIME_WAIT, ~500-job persistence scale, no CIDR, tabs break argument parsing, no auth).
