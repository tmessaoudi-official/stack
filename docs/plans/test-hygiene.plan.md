# test-hygiene Plan

Small cleanups found by the suite baseline of 2026-11-28 (`var/claude/suite-baseline/SUMMARY.md`,
gitignored) and the open-rows triage (`var/claude/open-rows/2026-11-28-TRIAGE.md`, gitignored).
Chosen by the developer on 2026-11-29 ("Test hygiene batch"). Mode while it ran: autonomous with
confident picks, so every choice below that the developer did not rule is `ASSUMED (review)`.

## Decisions Log
- [2026-11-29 10:42] ASSUMED (review): env-update suite: ONE block near the top unsets NO_COLOR and replaces TERM=dumb (an unset TERM is left alone), instead of per-test edits — because it makes every run equal to a clean caller and also covers t94e (red under TERM=dumb). Basis: advisor() agreed at 3C, 2026-11-29. Alternatives: env -u NO_COLOR inside each of the six t111 tests; changing the tool (rejected: t111e pins NO_COLOR over the force flag).
- [2026-11-29 10:42] ASSUMED (review): cold-start-health-hardening Status row 4 (rejected 2026-09-28 16:23) is REMOVED from the Status table and recorded under Known issues with its number and text — because the State list has no rejected value, deferred reads as open work and done would score rejected work as done. Basis: advisor() agreed at 3C. Alternatives: keep deferred; mark done.
- [2026-11-29 10:42] ASSUMED (review): claude-md-size preflight block is refreshed to the measured values after the two commits of 2026-11-29, without asking — because the block exists to match the tree and both commits were the developer's own choices. Basis: advisor() agreed at 3C. Alternative: leave it stale and ask.
- [2026-11-29 10:42] ASSUMED (review): Tally format: both suites get the sibling summary (ALL PASSED / FAILED + list), exit codes unchanged; no kept test pins the format — because pinning it would mean running every suite. Basis: CLAUDE.md § Testing names that line as every suite's tally. Alternative: a static source check (unreliable: the format string differs per suite).
- [2026-11-29 10:42] ASSUMED (review): No push after the commit — because the developer answered 'Commit, no push' twice on 2026-11-29 and has not said otherwise; the mode's batch-push rule yields to that. Alternative: plain push of the local commits at the end of the task.

## Formal Plan

My understanding: make three test suites behave the same whatever shell runs them and print the
tally line `CLAUDE.md` § Testing promises, and close four plan entries that read open but are not.

1. This plan file.
2. `bin/tests/env-update.test.sh` must not depend on the caller's colour environment.
   Root cause [Verified 2026-11-29: read + reproduced]: env-update's colour gate
   (`bin/lib/env-update/reporting/color.sh:41-42`) and tally gate (`reporting/tally.sh:68-70`)
   return early on `NO_COLOR` or `TERM=dumb`, before the force seams the tests use. Reproduced, logs in
   `var/claude/test-hygiene/` (gitignored): caller `NO_COLOR=1`, `--section=111` → 6 red of 11
   (t111b, d, h, i, j, k); caller `TERM=dumb`, `--section=94,111` → 7 red of 21 (the same six and
   t94e); clean caller → `ALL PASSED ✓ 21 / 21`.
   Fix: one block near the top of the suite that unsets `NO_COLOR` and replaces a `dumb` `TERM`,
   with a comment saying why. The tests that need either variable already set it themselves
   (t94d, t111e, t111f, and the inline `NO_COLOR=1` calls), so they keep testing the gate.
   The tool is NOT changed: `NO_COLOR` overriding the force flag is intended and pinned by t111e.
3. `bin/tests/base-set-permissions.test.sh` and `bin/tests/env-update-coverage.test.sh` end with the
   same summary as their siblings (`ALL PASSED   ✓ N / N`, or `FAILED       ✗ F / N` plus the list),
   exit codes unchanged. Seen red first: a pattern match for the tally on each suite's output fails
   today. Failure path shown on scratch copies / through the coverage suite's `_GS_EUC_*` seams.
   No kept test pins the format (it would have to run every suite); said so in the report.
4. Plan entries that read open but are closed, reworded so the collector stops counting them
   (closing forms: `~/.claude/docs/SPEC.md` §2.13 item 14):
   - `docs/plans/opt-developer-updater.plan.md` § Needs input, "RESUME 2026-09-29 …": its own last
     words are "nothing in this resume list is open".
   - `docs/plans/php86-rc.plan.md` § Blocked, "[2026-10-23 10:56] Step 1 unblocked: …".
   - `docs/plans/cold-start-health-hardening.plan.md` Status row 4, State `deferred`, text
     "REJECTED 2026-09-28 16:23". The State list has no `rejected`; see the Decisions Log for the
     form chosen.
   - `docs/plans/claude-md-size.plan.md` preflight block: four of its five expected values moved
     with the two commits of 2026-11-29 (`CLAUDE.md` hash and size, the rules suite count, the
     ahead count). Refreshed, and the ahead count reworded so the next commit does not stale it.
   Check: the collector's open counts before and after differ by exactly these entries.
5. Docs: the lesson of step 2 goes into `.claude/rules/env-update.md`. `CLAUDE.md` is NOT edited
   (188 chars under its ceiling).
6. Full run of the env-update suite, once, last, in the background, with `NO_COLOR=1` and
   `TERM=dumb` exported: the run that shows the WHOLE suite ignores the caller. No suite file is
   touched while it runs.
7. Commit by pathspec (autonomous mode authorises it). No push: the developer answered
   "Commit, no push" twice on 2026-11-29 and has not said otherwise.

Verify: `NO_COLOR=1 TERM=dumb bash bin/tests/env-update.test.sh --section=94,111`,
`bash bin/tests/base-set-permissions.test.sh | tail -2`, `bash bin/tests/env-update-coverage.test.sh | tail -2`,
`bash bin/tests/claude-rules-paths.test.sh`.

Rollback: one commit; `git revert` of it restores every file.

## Result (2026-11-29)

All seven steps are done. The work landed in the commit with subject
`test: suites ignore the caller's colour env and end on the tally line` (nine files, not pushed);
this section and rows 6 and 7 followed in a second, plan-only commit.

- Full run: `NO_COLOR=1 TERM=dumb bash bin/tests/env-update.test.sh` → `ALL PASSED ✓ 937 / 937`,
  exit 0 (log `var/claude/test-hygiene/env-update-full-no-color-term-dumb.log`, gitignored). The
  baseline of 2026-11-28 had the same 937 with 6 false reds, so no section was skipped. The test
  commit landed BEFORE this run finished (the session was being cut short); the run confirmed it.
- Tests run: sections 94 and 111 → 21 / 21 under `NO_COLOR=1`, `TERM=dumb`, both, and a clean
  caller (7 and 6 red before the fix); both tally suites end on `ALL PASSED ✓ N / N` (8 / 8, 38 / 38)
  and show `FAILED ✗ F / N` with exit 1 on a forced failure; 20 offline suites pass under
  `NO_COLOR=1 TERM=dumb`, so no other suite has the defect.
- Docs: `.claude/rules/env-update.md` carries the lesson. Config: `CLAUDE.md` untouched (61,812).
- Parser sweep: nothing outside `bin/tests/` reads either suite's old last line (`git grep`,
  and `~/.claude/bin`).
- Collector: `opt-developer-updater`, `php86-rc` and `cold-start-health-hardening` went from
  `needs-user` to `done`; `claude-md-size` stays `needs-user` (W2 is the developer's).
- Not done: no kept test pins the tally format; the five `ASSUMED (review)` picks above wait for
  the developer.

## Status
<!-- progress-block v1 -->
| # | Step | Size | State | Evidence | Files |
|---|------|------|-------|----------|-------|
| 1 | Plan file | S | done | - | docs/plans/test-hygiene.plan.md |
| 2 | env-update suite ignores the caller's NO_COLOR / TERM=dumb | S | done | - | bin/tests/env-update.test.sh |
| 3 | Tally line in base-set-permissions and env-update-coverage | S | done | - | bin/tests/base-set-permissions.test.sh, bin/tests/env-update-coverage.test.sh |
| 4 | Four stale plan entries reworded | S | done | - | docs/plans/** |
| 5 | Lesson in the env-update rules file | S | done | - | .claude/rules/env-update.md |
| 6 | Full env-update suite run under NO_COLOR=1 TERM=dumb | S | done | - | bin/tests/env-update.test.sh |
| 7 | Commit, no push | S | done | - | |
<!-- /progress-block -->
### Blocked
### Needs input
### Needs research
### Fragile
### Known issues
