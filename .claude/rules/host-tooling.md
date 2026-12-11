---
paths:
  - "Makefile"
  - "bin/git-strip-coauthored.sh"
  - "bin/check-bake-targets.sh"
  - "bin/check-image-versions.sh"
  - "bin/check-reserved-ports.sh"
  - "bin/tests/check-reserved-ports.test.sh"
  - "templates/shell/global-unu-reserved-ports.sh"
  - "bin/local-registry.sh"
  - "bin/tests/local-registry.test.sh"
  - "templates/shell/global-stack-make-exec.sh"
  - "bin/open-all-envs.sh"
  - "templates/tips/open-many-links.md"
  - ".claude/hooks/env-guard-on-write.sh"
  - "templates/shell/profile.sh"
  - "templates/shell/shell.shellrc"
  - "bin/tests/git-strip-coauthored.test.sh"
  - "bin/tests/makefile-posix.test.sh"
  - "bin/tests/check-bake-targets.test.sh"
  - "bin/tests/check-image-versions.test.sh"
  - "bin/tests/wait-healthy.test.sh"
  - "bin/tests/open-all-envs.test.sh"
  - "bin/tests/env-guard.test.sh"
  - "bin/tests/profile-shell.test.sh"
  - "bin/tests/claude-fullauto-shell.test.sh"
  - "bin/env-installed.sh"
  - "bin/lib/env-installed/**"
  - "bin/tests/env-installed.test.sh"
---

# Host-side tooling — small test suites and the scripts they cover

Split out of `CLAUDE.md` by `/rules-split` on 2026-10-09: the text below is unchanged except for cross-references and line citations, and each entry keeps a one-line index entry in `CLAUDE.md`. A new lesson about these files belongs HERE, not in `CLAUDE.md`.

## From CLAUDE.md § Testing & Verification

- **local registry lifecycle tests**: `bash bin/tests/local-registry.test.sh` (`docs/plans/local-registry-lifecycle.plan.md`). The incident on 2026-11-07 went like this:
  - `make soft-restart`'s host-wide `docker ps -q | xargs -r docker stop` stopped the registry. That line was borrowed from hard-restart, where it exists for the prune (664b215).
  - `--restart=always` does not revive an explicitly stopped container while the daemon stays up, so nothing started it again.
  - The stack came up on its local images, so the registry looked fine until the next `global-stack-start.sh` failed in buildkit with `connection refused`.
  - The wrapper's `--ignore-errors --keep-going` swallowed `make build`'s FATAL registry gate and exited 0.

  What the suite covers:
  - `bin/local-registry.sh ensure` for every container state. It never generates a cert: the buildx builder image COPYs it, so a rotation without `create-buildx-builder` breaks trust.
  - The `create` `docker run` contract.
  - The `container ls` query itself: the stub answers like real docker (no `--all` hides a stopped container; another `--format` gives Status text). Panel round 1 found a stub that ignored its arguments, where dropping `--all` stayed green.
  - curl's exit code: 6 (the alias does not resolve, i.e. no `/etc/hosts` entry) must yield an `/etc/hosts` hint, never a rotation, since a rotation restarts the daemon and fixes nothing.
  - The Makefile wiring. `up` has the ensure prerequisite; every down-n-* composite runs ensure FIRST (before `down`); soft-restart's order is guard on an empty tools path → ensure → `check-compose` → `down` → scoped stop → `rm` → `up`; `start-local-registry` checks the alias resolves (`getent hosts`) before any cert, root or daemon step; both curl probes are bounded.
  - `hard-restart` and `destroy` (2026-11-29, `docs/plans/local-registry-tests-destroy.plan.md`). Since `5e2dab3` the teardown half of `hard-restart` is its prerequisite `destroy`, a public target that leaves the stack down when run alone. Pinned: `destroy` keeps the host-wide stop (3.10); `hard-restart` has `destroy` as a prerequisite (3.10, its own check, because `recipe_of` reads recipe lines only); `destroy` purges `.env.bak.*` / `.env.local.bak.*` BEFORE `bin/env-scan.sh --yes`, so the backup env-scan makes before it writes survives (3.10b, developer ruling); `destroy` is `.PHONY` (3.10c). Trap: `recipe_of` stops at the first line without a leading tab, so a comment at column 0 INSIDE a recipe hides the rest of it from every check (sabotage m7 reds 3.10b). Seven mutants red, log in `var/claude/local-registry-diag/sabotage-2026-11-29.log`. Never run `make -n hard-restart` or `make -n destroy` to inspect them: `$(MAKE)` lines execute under `-n`.
  - Panel round 3 added three executed cases: a failing `buildx bake --print` must not strand `down-n-up` (`up` has no `generate-buildx` prerequisite: its first line deletes the bake file); under `MAKEFLAGS=-j4` no `down` runs when ensure fails (the Makefile is `.NOTPARALLEL`, since prerequisite order holds only for serial make and `.WAIT` errors before GNU make 4.4); an EMPTY alias stops `start-local-registry` (since round 4 at its own `test -n`, which names the missing `.env.local`; the quoted `getent` operand is the second line of defence). That last case needs the stub `getent` to answer like glibc: no key enumerates the database and exits 0, while an empty key exits 2. An unquoted operand turns the empty alias into the no-key form.
  - Panel round 4 added further cases:
    - **An unparseable compose project** (stub `compose-fails`) must stop `make up`, the down-n-* composites and soft-restart BEFORE any `down`, with "does not parse". That is the job of `check-compose`, a strict `config -q` through make.
    - **The dead and silent-registry hints** must offer `docker rm -f <name> && make ensure-local-registry` before the rotation. The probe is `curl -k`, so trust cannot silence the registry, and only a cert/key mismatch needs a rotation.
    - **An empty alias** must name the missing `.env.local`, not tell you to add `127.0.0.1 ` to `/etc/hosts`.
  - Panel round 5 added:
    - **`config -q` is pinned**: the stub `compose` prints a sentinel for a `config` without `-q`/`--quiet`/`--output`, and 5.20 asserts the exact `compose --env-file .env.local config -q` call and no sentinel. Dropping `-q` stayed green before, and would print every resolved password on every bring-up.
    - **`check-compose` calls compose itself, not `docker-cli`**: `docker-cli` depends on `create-paths`, whose strict `touch`/`chmod` of `tools/elapsed` fails when a root container re-created that file. 5.21 replays it with `tools/elapsed` symlinked to a root-owned file: `down-n-up` and `down-n-rebuild-force-recreate` must still go down and up, with no "does not parse".
    - **No `.env.local`**: `check-compose` names the missing file (5.22) before calling compose.
    - **`down-n-rebuild`** joins the compose-fails case 5.19.
    - **A registry ensure just created that stays silent** (1.9c): the hint must not offer the re-create, which cannot help a container made a moment ago from the same cert; it names `docker logs` and the rotation.
    - **Known gap — `make -k`**: under `-k` (keep-going), make still runs `down` after a failed sibling prerequisite (ensure or check-compose). The wrapper and every `global-stack-*.sh` script run without `-k`; do not add it.
  - The wrapper stopping on the first failure.
  - End to end, the wrapper drives a sandbox copy of the real Makefile against a stub `docker`: the incident replay, `down-n-up` healing a stopped registry, an EXECUTED `soft-restart` (the stub `sudo` allows exactly `rm -rf ./tools` inside the sandbox — the recipe's own text, so a reworded `rm` reds 3.8 and 5.9 until the stub follows it), the no-teardown guarantees (a dead registry: no `compose … down`, no stop, no `rm`), and `start-local-registry` with an unresolved alias (a stub `getent`): no openssl, root or `docker rm` call. Panel round 2 found that grep-only checks let a `-` recipe prefix or `-i` through; only the executed cases catch those.

  The stubs for `sudo`/`systemctl`/`openssl req` FAIL the case if called. Every run is under `env -i`, because an interactive `/stack` shell exports `.env.local`. The e2e `.env.local` keeps the registry ALIAS **nested**, so the case proves that make resolves it for the script.

- **git-strip-coauthored tests**: `bash bin/tests/git-strip-coauthored.test.sh` — 27 tests. Argument handling is a safety surface here: the script's only job is an irreversible `git filter-repo --force`, so every path reaching the rewrite must be one the caller asked for. Runs against a throwaway repo with a stub `git-filter-repo` on PATH — it can never touch real history
- **Makefile portability tests**: `bash bin/tests/makefile-posix.test.sh`. Recipes run under `/bin/sh` (dash) because the Makefile never sets `SHELL`, so `source` (exit 127, and the rest of an `&&` line never runs) and `&>` (backgrounds instead of silencing) are fatal in recipes. Also asserts every `make <target>` named in a recipe message actually exists, reading the target list from make's own database so `$(eval $(call ...))` targets count
- **bake-target gate tests**: `bash bin/tests/check-bake-targets.test.sh` — 12 tests for `bin/check-bake-targets.sh`, the fatal preflight that stops `make build` printing "Build complete" when the bake file yields zero targets. Unlike `check-image-versions.sh` it is NOT called with `|| true`
- **image-version preflight tests**: `bash bin/tests/check-image-versions.test.sh` — 30 tests. The script compares the ACTIVE env file (`.env.local` when present, else `.env` — `make up` builds from `.env.local`, so comparing canonical `.env` reports drift the build never sees) against each Dockerfile `ARG`. Its characteristic failure is vacuity: a service that cannot be compared is now named rather than skipped, and an aggregate fires when candidates existed and none could be compared. That aggregate is gated on *candidates*, not Dockerfile count — a tree of purely internal `FROM ${GLOBAL_STACK_VERSION}` services legitimately compares nothing. Case 14 asserts the committed mode is `100755`, which `core.fileMode=false` would otherwise let rot
- **reserved-ports tests**: `bash bin/tests/check-reserved-ports.test.sh` — 55 checks (`docs/plans/reserved-ports.plan.md`). **The incident (2026-12-11)**: `global-stack-up.sh` left 30 services `Created` because `01caddy` failed with `failed to bind host port 0.0.0.0:41700/tcp: address already in use` while NOTHING listened on 41700 — `ss -tanp` showed an ESTABLISHED IPv6 socket of `npm exec @zereight/mcp-gitlab` (spawned by Devin) using 41700 as its SOURCE port. Linux hands outbound source ports out of `ip_local_port_range` (32768-60999 here), every stack host port sits inside it, and `ip_local_reserved_ports` was empty: 3000 loopback connects put 43 (v4) / 47 (v6) source ports in the two ranges. **Tell**: `ss -ltn` (listeners only) shows nothing on the port; look at `ss -tanu` (every state) instead. **Fix**: `templates/shell/global-unu-reserved-ports.sh --apply` writes `/etc/sysctl.d/60-global-stack-reserved-ports.conf` (`net.ipv4.ip_local_reserved_ports = 41700-41899,42700-42899`; the ranges live in its `_GS_RP_RANGES` line), loads only that file (`sysctl -p`, never `--system`), reads the live value back and names any other sysctl file setting the key; `--check` (default) writes nothing. After it ran: 0/3000 in both families, and an explicit bind (what docker's publish does) still works — the reservation only removes a port from AUTOMATIC assignment. It survives reboots (sysctl.d) but NOT an OS reinstall: `global-unu.sh` runs it (the `# >>> gs-reserved-ports` block, before `gs-unu-opt`, fails loudly when the sibling is not deployed next to it), and `bin/check-reserved-ports.sh` — a prerequisite of `up`, `up-build` and `up-build-force-recreate`, read-only, always exit 0, `|| true` as the second guard — WARNs on every configured host port (`GLOBAL_STACK_*PORT*=<n>[:]` or `<a>-<b>[:]`, expanded) in the ephemeral range and not reserved, with a different fix for one outside `_GS_RP_RANGES` (running the script would not cover it). Suite: § A the apply script against stub `sudo`/`sysctl` and temp dirs (idempotent, never `--system`, read-back mismatch, sudo refusal, competing file); § B the checker (list syntax `a,b-c`, host ranges, comments/quotes, last definition wins, env file resolved from the script's location, vacuity); § C the Makefile prerequisites and the shipped `global-unu.sh` block run next to a stub sibling. Twelve mutants red their checks; one (the missing-sibling `exit` removed) first stayed green because the next guard also stops the run — C4c now requires the stop at the FIRST guard. Not covered: whether docker's DYNAMIC host-port allocation (`-P`, `0:`) honours the reservation (the stack publishes fixed ports only)
- **wait-healthy tests**: `bash bin/tests/wait-healthy.test.sh` — 9 checks on the `wait-healthy` Makefile target, in a copy-to-tempdir sandbox with a stub `docker` (so `tools/errors/` resolves inside the sandbox, not the real tree). With the stack down the target used to print "Stack settled: 0 healthy, 0 failed" and exit 0; it now counts containers first. Three of the nine guard the other direction — one drives `starting` → `healthy` and asserts the ~10s settle cycle really happened, so the run takes ~15s
- **open-all-envs tests**: `bash bin/tests/open-all-envs.test.sh` — 22 checks (row 46). Its `android` stub rejects a `--sdk` placed after the subcommand, as the real CLI does, and an `androidsdk:` annotation must open no URL. Runs the script under `env -i` with a stub browser and a temp `HOME`, so no case can touch the real `~/.sdkman`. Covers `.env` resolution from a foreign cwd, the zero-link failure, byte-identical survival of `~/.sdkman/etc/config` (including after a Ctrl-C), and the byte-identical pairing with `templates/tips/open-many-links.md` (script line N → doc line N+7). The interrupt case must raise `kill -INT 0` under `setsid -w`: a SIGINT from inside a pipeline is swallowed
- **env-guard hook tests**: `bash bin/tests/env-guard.test.sh` — 12 checks on `.claude/hooks/env-guard-on-write.sh`. The port check is **consumer-keyed**: it warns only when some `docker/images/*/docker-compose.yaml` writes `${VAR:-}` immediately followed by a digit. Requires `jq` (the hook exits 0 without it and every case would be vacuous)
- **Host shell template tests**: `bash bin/tests/profile-shell.test.sh` — 13 checks that `templates/shell/profile.sh` keeps every chatty tool init wrapped in `_gs_quiet` (runs the extracted `# >>> gs-quiet` bytes) and carries no login-time `chown`/`chmod` of a `chrome-sandbox` (1b, audit 2026-10-06 F3); `bash bin/tests/claude-fullauto-shell.test.sh` — 20 checks that the `# >>> gs-claude-fullauto` block (interactive-only `claude()` wrapper adding `--allow-dangerously-skip-permissions`; `command claude` escape; non-interactive shells untouched) is present, byte-identical across `profile.sh` / `.shellrc` / `shell.shellrc`, and behaves, against a fake `claude` on PATH. Run with `< /dev/null` (they spawn `bash -i`).

## From CLAUDE.md § Makefile Patterns (moved by `/rules-split`, 2026-11-07)

- **DRY macros** for per-service targets — five families: `login-service-shell`, `login-service-sh`, `log-service`, `log-follow-service`, `restart-service`
  ```makefile
  $(eval $(call login-service-shell,03node24))
  ```
- **`docker-cli` target**: central dispatcher — assembles `${GLOBAL_STACK_DOCKER_CLI} ${FLAGS} ${EXEC} ${EXEC_FLAGS} ${SERVICE} ${CONTAINER_COMMAND}`
- `local.Makefile` extends via `-include local.Makefile`; uses `create-paths::` double-colon for additive extension

## `bin/env-installed.sh` / `make check-installed` — pinned vs installed (2026-11-27)

`docs/plans/installed-vs-pinned.plan.md` Part 3. Answers "after a `.env` update, which pins are actually installed?" by DERIVING every row from the code that writes the marker — no tag in `.env`:
- **runtime** `<rt>.<AS>` for each service with `<MGR>_MODE=setup` (php → `PHP_VERSION_NAME`, edge also `php.edge.build`; python/ruby pins are resolved at boot, so `3` matches `3.15.2`); **slot** `<rt>.<AS>.pkg.<slot>` by the exact rule of `global-stack-base-setup-packages.sh` (NAME set and not `dummy`, VERSION set); **tool** every `gs_version_gate` call site whose marker path and expected value are plain `${VAR}` (`#v` and in-file `X_LATEST=${GLOBAL_STACK_…}` aliases resolved), parsed at run time. caddy, phpmyadmin and android.sdk compute their expected value → `UNCHECKED`; a site whose pin no enabled service carries (httpd/nginx modsecurity today) is listed `inactive`.
- **Pins are read as `make up` gives them**: `config --format json` through `env -i … make … docker-cli`, filtered IN the pipe to version/mode/package keys (the raw config holds every password; the kept inputs, `GS_EI_KEEP_WORK=1`, contain none). A pin only a Dockerfile `ARG` carries (hurl) comes from `config --environment` and reads `PENDING-REBUILD`. It WARNs when `.env` is newer than `.env.local` (run env-scan first).
- **Moved pin → which action**: the service's `config --hash '*'` vs its container's `com.docker.compose.config-hash` label decides `PENDING-RECREATE` (`make up` — W2 proved a restart does not deliver a compose-env pin) vs `PENDING-RESTART`; an error token reads `FAILED`, running without its success token `INSTALLING`.
- **Artifacts** (v1): the runtime dir (phpbrew/php, nvm, sdkman java, pyenv, rbenv, `fvm/cache/versions`) and each PHP slot's `.so` (`pecl_http` → `http.so`); marker == pin with no artifact is `BROKEN`, the lying-marker shape of 2026-11-27. node/java/python/ruby slots have no artifact check (`-`).
- Exit 1 on BROKEN / FAILED / CONFLICT, 2 on no data (zero services, bad JSON, unknown flag) — never a green table from a failed make. Live 2026-11-27: 374 marker files = 374 rows, 370 OK, slot rows = `*.pkg.*` files for all 13 runtimes, ~8 s.
- `bin/tests/env-installed.test.sh` (offline fixtures through `--compose-json/--dotenv/--states/--tools-dir/--code-root`) also classifies the REAL gate sites both ways: a new `gs_version_gate` call the checker cannot classify reds 8c, the structural count (8 runtime/slot sites) reds 8e, and 8g pins the exact unchecked set. 6e-6g put a password in the fixture config and assert it reaches neither output nor the kept work dir (it caught a substring filter). 16 sabotage mutants red.

## From CLAUDE.md § Architecture — the build chain (moved 2026-11-28)

(Moved whole from `CLAUDE.md` on 2026-11-28, `docs/plans/claude-md-size.plan.md` tranche 2: the text is
unchanged, and `CLAUDE.md` keeps a **Build chain** summary. A "§" reference in it names a `CLAUDE.md` section.)

**Build chain**: images build `FROM` the local registry (`local-global-stack-registry.local:5000`). Run `make start-local-registry create-buildx-builder` before the first build, once the alias resolves (`127.0.0.1 local-global-stack-registry.local` in `/etc/hosts`, `templates/tips/docker-local-registry.md`; `start-local-registry` refuses before touching anything otherwise). Both are needed: the builder image COPYs the registry cert, so a new cert is only trusted after the builder is rebuilt. After that, every target that builds or brings the stack up (`make up` included) runs `ensure-local-registry` (`bin/local-registry.sh`); `make up`, soft-restart and every `down-n-*` composite also run `check-compose` (a strict `config -q`), the composites both BEFORE their `down` (the build targets parse the project through `generate-buildx` instead). It starts a stopped registry, creates a missing one from the existing cert, and fails instead of rotating the cert, so a registry it cannot heal stops `make up` / `global-stack-up.sh` with the stack untouched. `COMPOSE_BAKE=true` uses BuildX bake; `make generate-buildx` produces the intermediate `docker-bake.local.json`.
