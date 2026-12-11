# Blast-Radius Reference

> Consulted at Phase 5 entry for any destructive or risky operation.
> Core insight: blast radius is **state-dependent** — the same command can be trivial
> in one context and unrecoverable in another. Run pre-flight checks first; they cost
> 3 seconds and the consequences of skipping them can be permanent.

> **/stack container note (2026-08-05):** none of the *machinery* named in this file exists here —
> no `~/.claude/state/`, no `~/.claude/hooks/`, no bash firewall, no bypass sentinels, and no
> `deny` permission tier (the settings are an **allow-list** by developer ruling, plus — since
> `95ccbb7` — three `ask` entries gating only `bin/env-update.sh --apply*`). Read the rest of
> this file for its **reasoning** — the pre-flight checks, the backup-and-rollback discipline, and the
> state-dependence insight all still apply, and apply *harder* precisely because nothing here will
> stop you. The real protections in this project are: everything lives in git on `master`,
> `git status` is the pre-write check, and `make down` / `tools/` state is reconstructible.
>
> **/stack-specific blast radii not in the generic list below**, all documented in the project
> `CLAUDE.md` § Gotchas — check them before running anything in this family:
>
> | Command | Actual blast radius |
> |---|---|
> | `make soft-restart` | **NOT a soft restart.** `sudo rm -rf`s `tools/` and restores from `var/tools`; a stale `var/tools` costs a multi-10-minute full reinstall. The documented soft restart is `make down-n-up`. Since 2026-11-07 it refuses an empty tools path, runs `ensure-local-registry` and `check-compose` before its `down` (a registry it cannot heal, or a compose project that does not parse, stops it with the stack still up), and stops only containers that mount the tools path. Before that it stopped every container on the host and left the local registry dead, so the next build failed with `connection refused`. |
> | `make hard-restart` | Wipes all images + volumes, rebuilds from scratch. Its teardown is the prerequisite `make destroy` (next row). It deletes every `.env.bak.*` / `.env.local.bak.*` — the rollback copies of a bad env update — and only then runs `bin/env-scan.sh --yes`, which makes one fresh backup before it writes (order pinned by `bin/tests/local-registry.test.sh` 3.10b; a real hard restart was not run to confirm it). |
> | `make destroy` | The teardown half of `make hard-restart`, and a target of its own: compose `down --rmi all --volumes`, stops EVERY container on the host, `docker system prune -a -f --volumes` (machine-wide), purges the env backups, runs env-scan and `global-unu.sh`, `sudo rm -rf`s `tools/`, `docker/registry/data` and `docker/registry/certs`, restores `tools/` from `var/tools`, and leaves the stack DOWN. The registry cert is gone afterwards and `ensure-local-registry` never creates one, so the next start should need `make start-local-registry create-buildx-builder` first [Inferred from `.claude/rules/host-tooling.md`; `make destroy` then `make up` was not executed]. |
> | `docker volume rm …` | DB state lives in **named volumes**, not `docker/data/` — removing one is the credential/data reset, and it is irreversible. |
> | `GLOBAL_STACK_RELOAD_*=true` | Forces a tier reinstall (30+ min). Reset to `false` after use. Not every one wipes: `_NODE*` / `_JAVA*` / `_FLUTTER3` (and `GLOBAL_STACK_LOCAL_RELOAD_FLUTTER3_41_9`, which feeds the same in-container switch) drop only the markers and the installer then no-ops on the version dir already on disk; `_ANDROID` wipes the SDK but keeps `GRADLE_USER_HOME` — CLAUDE.md § Gotchas. |
> | `bin/env-update.sh --apply` | Rewrites `.env`; cascades into `.env.local` + Dockerfile `ARG` lines via `env-scan`. Rollback: `git checkout -- .env` then restore the newest `.env.local.bak.*`. Always `--check --dry-run` first. |
> | `make save` | Exports **every** Docker image on the machine, not just stack images — slow and disk-hungry. |
> | `make create-buildx-builder` | **Bounces the host Docker daemon** (`systemctl stop docker` … `start docker`), killing every running container on the machine — including containers from unrelated projects. Also `sudo rm -rf`s the buildkit state volume. |
> | `make start-local-registry` | **Restarts the host Docker daemon** (`systemctl restart docker`) after installing a CA certificate system-wide, so it too kills every running container on the machine. It also **generates a new cert**, which the buildx builder only trusts once rebuilt, so always pair it: `make start-local-registry create-buildx-builder`. To start a stopped registry, use `make ensure-local-registry` instead: no root, no daemon restart, no new cert. |
> | `bin/git-strip-coauthored.sh --apply` | **Irreversible history rewrite.** Runs `git filter-repo --force`, which bypasses filter-repo's own fresh-clone guard, drops `refs/original`, expires the reflog and gc's — there is no `ORIG_HEAD` to return to, and every commit SHA changes. Other clones recover only with `git fetch && git reset --hard origin/master`. Reporting is the default; the rewrite needs `--apply`, and `--yes` on top when not on a TTY. |

---

## Pre-Flight State Checks

Run the applicable checks **before** executing, not after.

### Git state gate
```bash
git status --porcelain                  # uncommitted / untracked changes?
ls .git/MERGE_HEAD 2>/dev/null          # merge in progress?
ls .git/REBASE_HEAD 2>/dev/null         # rebase in progress?
ls .git/CHERRY_PICK_HEAD 2>/dev/null    # cherry-pick in progress?
```
If **any** of those files exist: `git reset`, `git checkout`, `git stash`, `git clean`
all have doubled blast radius — they can abort the in-progress operation silently.

### Docker state gate
```bash
# Before docker compose down: does it carry -v (volumes) or --rmi (images)?
# Before docker volume rm / docker system prune: list what would be removed.
docker volume ls
docker ps -a
```

### Scope / glob gate
Before any glob (`*.sh`, `-r dir/`, `pkill -f pattern`):
```bash
echo rm *.sh          # verify expansion before rm *.sh
pgrep -a pattern      # verify matches before pkill -f pattern
```

### Protected paths — never auto-delete / never bundle
`~/.claude/state/` and `~/.claude/projects/<slug>/state/` hold **persistent safety sentinels**: the
bypass toggles (`ask-human-gate-bypass`, `ask-bash-firewall-bypass`, `ask-human-question-guard-bypass`)
and the persistent `autonomous-3c-bypass`. They are removed ONLY by deliberate user action — each
create/delete is `ask`-gated in `settings.json` AND matched by the firewall `danger_patterns`
substring. No cleanup/sweep may delete them (`claude-cleanup.sh` enforces a `*/state/*` guard in
`_cc_act`/`_cc_act_dir`) and no bundle may ship them (the export pipeline never copies `state/` and
asserts against leakage at build time).

---

## Category Reference

### Git — Context-Dependent

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `git reset HEAD` / `git reset` | Removes `MERGE_HEAD`/`REBASE_HEAD`/`CHERRY_PICK_HEAD` → silently aborts in-progress op | Any in-progress merge / rebase / cherry-pick |
| `git checkout <branch>` | Silently discards uncommitted changes if conflicting | Dirty working tree |
| `git clean -fd` | Removes untracked source files, not just build artifacts | Any untracked WIP |
| `git commit --amend` | Rewrites commit hash — breaks anyone who already pulled | After `git push` |
| `git add -A` | Stages accidental deletions alongside intentional changes | Dirty tree with inadvertent deletes |
| `git fetch --prune` | Removes remote-tracking refs without warning | Shared branches deleted upstream |
| `git stash drop` | Permanent — no recycle bin | Stash contains unsaved context |

### Docker — Data Destruction

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `docker compose down -v` | Destroys **all** named volumes (DBs, uploads, persistent data) — `-v` is the killer flag | Any persistent data present |
| `docker system prune` | Removes **all** unused resources across **all** projects on the host | Other projects share the daemon |
| `docker volume rm` | Permanent, instant, no confirmation | Volume holds database data |
| `docker network rm` | Disconnects **all** containers on that network simultaneously | Running containers depend on it |
| `docker rmi` | Can break containers that aren't running but reference the image | Derived or stopped containers exist |
| `docker compose down` (no `-v`) | Removes containers only — volumes preserved | Safe — kept here for contrast |

### Shell / Filesystem

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `rm -rf symlink/` | Trailing `/` → deletes contents of symlink **target**, not the symlink | Target is a shared directory |
| `chmod -R 777 .` | Makes `.git/`, `.env`, SSH keys world-writable | Any secrets or git history in tree |
| `sed -i 's/x/y/g' *.sh` | Glob expands to unexpected files; `-i` has no undo | Pattern matches broadly |
| `mv src dst` | Silently overwrites `dst` — no prompt by default | `dst` already exists |
| `cat > file` | Truncates `file` **immediately** before any data arrives | `file` has content you need |
| `find . -exec rm {} \;` | Executes on every matched file | Condition or path too broad |
| `cp -r src/ dst/` | Behavior differs if `dst/` already exists vs doesn't | Destination state unknown |

### Environment / Shell State

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `source script.sh` | Permanently mutates current shell (PATH, functions, traps) — cannot be undone | Script has side effects |
| `ssh-add -D` | Removes **all** keys from agent, not just the intended one | Multiple keys loaded |
| `git config --global` | Affects **all** repos on the machine | Intended change is repo-scoped |
| `export VAR=` | Sets empty string — different from `unset VAR` in many tools | Tool checks `[[ -n "$VAR" ]]` |
| `eval "$(cmd)"` | Code injection if `cmd` output contains shell metacharacters | `cmd` reads external input |

### Process / Signals

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `kill -9 PID` | No SIGTERM cleanup — can corrupt files mid-write | Process has open file handles or locks |
| `pkill -f pattern` | Matches full **command line**, not just process name — far broader | Pattern is a common substring |
| `killall name` | Kills **all** processes with that name, all users | Multi-process or multi-user system |
| `nohup cmd &` | Persists after logout with no monitoring or signal handling | One-off commands meant to be temporary |

### Make

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `make clean` | `CLEANFILES` may include generated files that are slow to recreate | Generated files aren't in version control |
| `make hard-restart` (/path/to/your/project) | Wipes **all** images + volumes, full rebuild from scratch; runs `docker system prune -a -f --volumes`, which is MACHINE-WIDE (every other project's stopped containers, unused images and volumes); replaces `tools/` with `var/tools` (a skeleton unless you snapshotted a healthy tree, so a full cold reinstall, 2h+); runs `global-unu.sh`, which (re)writes `/etc/sysctl.d/60-global-stack-reserved-ports.conf` with sudo (reserves 41700-41899,42700-42899 from the kernel's ephemeral range; harmless to re-run) and whose last step (`global-unu-opt.sh --apply`) replaces any `/opt/$USER` tool whose `.env` pin moved — multi-GB IDE downloads, and a running IDE is skipped — and puts `~/.android/bin/android-cli` back on its pin (~80 MB, undoing any `android update`); a new balenaEtcher is made runnable with `sudo -n chown root:root` + `chmod 4755` on its checksummed `chrome-sandbox` (a privilege action; without cached sudo that one install fails and the old copy stays); deletes every `.env.bak.*` / `.env.local.bak.*` before its env-scan run, so only the one backup that run makes is left | Any persistent data or long build cache; an IDE pin bumped but not wanted yet; env backups you still need |
| `make destroy` (/path/to/your/project) | The teardown half of `make hard-restart`, runnable alone: everything above except the cert, build and `up` steps — the stack stays DOWN and the local registry's data and certs are gone | Run in place of `make hard-restart` by mistake; any persistent data |

### Databases

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `TRUNCATE table` | No `WHERE` possible; resets sequences; faster than `DELETE` but equally unrecoverable | Any data you might want back |
| `UPDATE SET col=val` without `WHERE` | Updates **all** rows — parser never warns | Forgetting the WHERE clause |
| `DELETE FROM table` without `WHERE` | Deletes all rows; transaction-safe only if not yet committed | Same |
| `VACUUM FULL` (Postgres) | Exclusive table lock — blocks **all** reads and writes for duration | Actively queried table |
| `DROP TABLE CASCADE` | Also drops dependent views, foreign keys, sequences | Dependent objects exist |

### Package Managers

| Command | Hidden side effect | Dangerous context |
|---------|--------------------|-------------------|
| `npm install` (no args) | Modifies `package-lock.json` — lock drift in CI | CI expects a pinned lockfile |
| `pip install --upgrade pkg` | Can break pinned transitive deps elsewhere in the env | Complex dependency graph |
| `apt-get upgrade` | Can upgrade kernel, restart services, break running programs | Any non-throwaway system |

### Config Artifact Updates — Manual Registries

These registries are **not auto-synced** — adding a file or plugin does not update them. Missing entries cause silent omissions at bundle/install time. Check after every new command or plugin.

| Trigger | Registry to update | File |
|---------|--------------------|------|
| New `~/.claude/skills/*/SKILL.md` created | `_CE_GENERIC_SKILLS` — add the entry | `~/.claude/bin/lib/claude-export/config/defaults.sh` |
| New local plugin or skill created under `plugins/marketplaces/local/` | Review `_CE_EXCLUDES` scope — `"plugins/"` blocks the whole tree | Same file |
| New `~/.claude/bin/` script created that should travel with a bundle | `_CE_GENERIC_SKILLS` or `_CE_ORIGIN_ONLY_FILES` depending on portability | Same file |

**Automated backstop**: `/audit` Agent I surfaces drift between `defaults.sh` and `~/.claude/skills/`. Run after any sprint that creates skills or plugins — it is the canary that catches what manual review misses.
