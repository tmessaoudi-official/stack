# local-registry-tests-destroy Plan

Fix the six stale checks of `bin/tests/local-registry.test.sh` after the developer's `Makefile`
commit `5e2dab3` (`sudo rm -rf tools` → `./tools`; the body of `hard-restart` moved into a new
`destroy` target), and apply the developer's three rulings on that commit. Diagnosis:
`var/claude/local-registry-diag/DIAGNOSIS.md` (gitignored; its content is summarised here).

## Decisions Log
- [2026-11-29 09:50] AGREED: Ruling 1 (developer, question 'Env backups'): in the destroy recipe the line 'rm -rf ./.env.bak.* ./.env.local.bak.*' moves ABOVE 'bin/env-scan.sh --yes', so old backups are purged and the one env-scan makes before it writes survives a hard restart. Rejected: keep as is and document; remove the purge line.
- [2026-11-29 09:50] AGREED: Rulings 2 and 3 (developer, question 'destroy'): fix all three — destroy joins .PHONY, its guard message names destroy / hard-restart, and docs/BLAST-RADIUS.md gets a 'make destroy' row. Rejected: document only; leave all three.
- [2026-11-29 09:50] AGREED: Plan gate and tier (developer): proceed with the seven-step plan, no commit until asked; 3C tier advisor() only.
- [2026-11-29 09:57] AGREED: 6C tier advisor() only; if clean, ONE commit by pathspec of the six files, no push (developer, question 'Commit'); the MySQL healthcheck fix follows as a separate task.

## Formal Plan

My understanding: make the registry suite green again by teaching it the `Makefile` shape of
`5e2dab3`, without weakening what it guards, and settle the three open points of that commit.

1. This plan file, with the rulings in the Decisions Log.
2. Suite, stale checks: the stub `sudo` accepts exactly `rm -rf ./tools` (the working-directory
   check stays, no pattern); check 3.8 greps `sudo rm -rf ./tools`; check 3.10 looks for the
   host-wide stop in `recipe_of destroy` and a new check asserts `has_prereq hard-restart destroy`
   (`recipe_of` reads recipe lines only, so a dropped prerequisite would stay green otherwise).
3. `Makefile`, ruling 1: the line `rm -rf ./.env.bak.* ./.env.local.bak.*` moves ABOVE
   `bin/env-scan.sh --yes` in `destroy`. New check, written first and seen red: both lines exist and
   the purge line number is lower.
4. `Makefile`, rulings 2 and 3: `destroy` joins `.PHONY`; its guard says
   "cannot proceed with destroy / hard-restart". New check for `.PHONY`, written first and seen red.
   No comment goes INSIDE the `destroy` recipe: `recipe_of` stops at the first line without a
   leading tab, so a column-0 comment would hide the rest of the recipe from the checks.
5. Sabotage, on a scratch copy of the tree (never the real `Makefile`). Seven mutants, each must
   apply exactly once and redden the named check: m1 drop the `destroy` prerequisite (3.10
   prerequisite); m2 swap the stop and the `rm` in `soft-restart` (3.8); m3 move the purge back
   below env-scan (3.10b); m4 remove `destroy` from `.PHONY` (3.10c); m5 delete the host-wide stop
   (3.10); m6 put the old `rm -rf tools` text back (3.8 and the executed 5.9 / 5.7 — the stub is
   exact); m7 a column-0 comment inside the recipe (3.10b). Script and log, gitignored:
   `var/claude/local-registry-diag/registry-sabotage.sh`, `sabotage-2026-11-29.log`.
6. Docs: `.claude/rules/host-tooling.md` (the stub text, the `destroy` split),
   `docs/BLAST-RADIUS.md` (both `make hard-restart` rows, a new `make destroy` row). `CLAUDE.md`
   is not edited: it sits 375 chars under its ceiling.
7. Commit only when the developer asks (spec mode); no push.

Verify: `env -u NO_COLOR bash bin/tests/local-registry.test.sh`, `bash bin/tests/makefile-posix.test.sh`,
`bash bin/tests/claude-rules-paths.test.sh`.

Never run by Claude: `make hard-restart`, `make destroy`, or `make -n` on either (`make -n` still
executes `$(MAKE)` lines). The recipe TEXT is what the suite pins; a real hard restart is
`UNCERTIFIED-BY-EXECUTION`.

Known alternative, not taken: `bin/env-scan.sh --yes --backup-purge=true` instead of the `rm -rf`
line. It purges only env-scan's destination files, not `.env.bak.*`, so it would narrow what the
developer's line deletes.

Side effect on another plan: while this work is uncommitted, the preflight of
`docs/plans/claude-md-size.plan.md` (which expects a clean tree) reports these files.

## Result (2026-11-29)

All seven steps are done and landed in ONE commit, subject
`fix(make): purge env backups before env-scan in destroy; registry tests follow 5e2dab3`
(find it with `git log --oneline --grep='registry tests follow 5e2dab3'`; commit ids get rewritten
when the developer re-signs, so none is written here). Not pushed.

- Registry suite: `FAILED 6 / 126` before, `FAILED 2 / 129` red-first (3.10b, 3.10c, for their
  stated reasons), `ALL PASSED 129 / 129` after. Sabotage: control green, m1-m7 all caught.
- Also green after the `Makefile` change: makefile-posix 10 / 10, claude-rules-paths 88 / 88,
  check-image-versions 30 / 30, env-guard 12 / 12, wait-healthy 9 / 9, startup-prologue 1139 / 1139.
- `UNCERTIFIED-BY-EXECUTION`: (1) that a real `make hard-restart` leaves one fresh `.env.local`
  backup — it rests on the pinned line order plus a reading of env-scan (`core/args.sh:239` default
  destination `.env.local`, `main.sh:163-173` unconditional backup before any write); (2) that the
  stack recovers after `make destroy` followed by a start. Neither target was run.

## Status
<!-- progress-block v1 -->
| # | Step | Size | State | Evidence | Files |
|---|------|------|-------|----------|-------|
| 1 | Plan file and rulings logged | S | done | - | docs/plans/local-registry-tests-destroy.plan.md |
| 2 | Suite: stale checks fixed (stub sudo, 3.8, 3.10, prerequisite) | M | done | - | bin/tests/local-registry.test.sh |
| 3 | Makefile: env-backup purge above env-scan, with its order check | S | done | - | Makefile, bin/tests/local-registry.test.sh |
| 4 | Makefile: destroy in .PHONY and guard message, with its check | S | done | - | Makefile, bin/tests/local-registry.test.sh |
| 5 | Sabotage series on a scratch copy | S | done | - | - |
| 6 | Docs: host-tooling rules, BLAST-RADIUS rows | S | done | - | .claude/rules/host-tooling.md, docs/BLAST-RADIUS.md, .claude/skills/stack-ask-human/SKILL.md |
| 7 | Commit, on the developer's request | S | done | - | - |
<!-- /progress-block -->
### Blocked
### Needs input
### Needs research
- Why no `.env.bak.*` / `.env.local.bak.*` file exists on disk on 2026-11-29, a day after the `.env`
  bumps reached `.env.local`. A past `make hard-restart` would explain it; not established.
### Fragile
- `recipe_of` (suite line 441) reads a recipe up to the first line without a leading tab: a comment
  at column 0 inside a recipe silently shortens what every `recipe_of` check sees.
### Known issues
- `make destroy` followed by `make up` (without `start-local-registry create-buildx-builder`) was
  not checked: `destroy` removes `docker/registry/certs` and `ensure-local-registry` refuses to
  create a cert by design. [Inferred from `.claude/rules/host-tooling.md`; not executed.]
