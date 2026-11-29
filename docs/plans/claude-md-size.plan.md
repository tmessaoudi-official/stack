# claude-md-size Plan

Bring the session's always-loaded instruction files (6 files, 155,112 chars on 2026-11-07) under the
150,000-char limit by shrinking `/stack/CLAUDE.md` only, with nothing lost: every line leaves CLAUDE.md
only to land verbatim in a path-scoped `.claude/rules/` file, or because the same fact is stated
elsewhere in CLAUDE.md (the surviving twin is named and checked).

## RESUME HERE — state at the end of the 2026-11-28 session (read this section first)

**Tranche 2 is applied, verified and COMMITTED** (the commit whose subject is
`docs: move seven CLAUDE.md blocks into path-scoped rules, hold it under a size ceiling`; this plan is in it).
`CLAUDE.md` went 66,743 → 61,625 chars; the six always-loaded instruction files total 144,968 (was 150,086,
86 over the 150,000 warning line). `bin/tests/claude-rules-paths.test.sh` § 4 now holds `CLAUDE.md` ≤ 62,000.
Nothing is pushed: local `master` is ahead of `origin/master`, behind 0; a plain `git push` works, on request only.

**The only step left in this plan is the developer's (step 7):** open a fresh interactive `/stack` session and
see that the startup banner no longer shows the "instruction files add up to …" line. Then set row 10 to
`done`, tick W2 with the date, and ask before closing the plan.

**Preflight — run it first; a mismatch means the tree moved: stop and ask, do not adapt.**

```bash
git -C /stack status --porcelain
# (no output: the tree is clean)
sha256sum /stack/CLAUDE.md
# 7b6ff4423ff2c4ff27432536ab712e6ac54b8683a2e162df73cf359ee8e6be13  /stack/CLAUDE.md
#          (a content anchor on purpose — commit ids here get rewritten by signing. Refreshed 2026-11-29:
#           the trimmed file plus ONE index line, added by `fix(mysql): TCP healthcheck and patient window; …`)
LC_ALL=C.UTF-8 wc -m < /stack/CLAUDE.md
# 61812
env -u NO_COLOR bash /stack/bin/tests/claude-rules-paths.test.sh | tail -2
#   ALL PASSED   ✓ 89 / 89
git -C /stack rev-list --left-right --count HEAD...origin/master
# <ahead>	0    (behind MUST be 0. Ahead was 10 when this block was refreshed on 2026-11-29 and grows by one
#               with every later local commit; it drops to 0 once the developer pushes)
```

**Traps that still apply**
- **Never raise the 62,000 ceiling to get green.** It had 375 chars of slack by design and has 188 since 2026-11-29. When § 4 reds, move
  text into the rules file whose `paths:` cover it; if no trigger-backed text is left, the choice is the developer's.
- `var/claude/claude-md-size/claude-md-conservation.py` compares against `HEAD:CLAUDE.md`. Since the commit it
  compares the file with itself and passes vacuously: it was run BEFORE the commit (`PASS`, 339 HEAD lines).
- The Bash firewall DENIES `git apply` on `/stack` to Claude; make a patch's changes with the Edit tool.
- `/stack/CLAUDE.md` is NOT classifier-blocked for a Bash-run script (it was written that way today); the Edit
  tool on it was not tried.
- Plain `git diff` is unusable here (difftastic): `git --no-pager -c core.pager=cat diff --no-ext-diff`.
- Gitignored working files of this plan: `var/claude/claude-md-size/` (`apply2.py`, the conservation script, the
  `check_size` patch, and `handoff/wip.patch` = the whole tranche-2 diff as it was before the commit).

**Other work done in the same session — each has its own note, none is in a plan yet**
- `var/claude/local-registry-diag/DIAGNOSIS.md` — `bin/tests/local-registry.test.sh` reds 6 / 126. Root cause
  bisected to the developer's commit `5e2dab3` (Makefile: `tools` → `./tools`, `hard-restart` body moved to a new
  `destroy` target). The tests are stale, the behaviour is intact; a test-side fix is proposed, NOT applied. Three
  points for the developer to rule on, the main one: `make hard-restart` now deletes every `.env.bak.*` /
  `.env.local.bak.*`, the documented rollback of a bad env update.
- `var/claude/suite-baseline/SUMMARY.md` — every `bin/tests/*.test.sh` run once: all green except the registry
  suite above. Finding: `env-update.test.sh` reds 6 colour tests when the caller exports `NO_COLOR`.
- `var/claude/mysql-healthcheck-probe/RESULT.md` — `01mysql26`'s shipped healthcheck (`mysqladmin ping -h
  localhost`) returns 0 against the init-phase server (false positive, verified in a throwaway container);
  `-h 127.0.0.1` does not; `01mariadb13` is immune. Fix proposed, NOT applied.
- `var/claude/open-rows/2026-11-28-open-rows.md` and `2026-11-28-TRIAGE.md` — every open plan and row in
  `/stack` and `~/.claude` (36 plans, 20 open), sorted by who can move them.
- Memory: the index `MEMORY.md` was compacted to 16.8 KB (backup `var/claude/memory-compact/`); the
  CLAUDE.md-classifier memory was corrected.
- `installed-vs-pinned.plan.md` is still owed its milestone panel on a frozen commit (the developer chooses it).

### The steps as they were executed (history — steps 1 to 6 are DONE, only step 7 is open)

**Step 1 — DONE 2026-11-28: the `check_size` fix is in `bin/tests/claude-rules-paths.test.sh`.** Made with the
Edit tool (the firewall denied `git apply`); the file is byte-identical to the copy the patch was proven on
(`cmp`), `bash -n` / `shellcheck` / `shfmt -d -i 2 -ci -bn` clean, suite `FAILED ✗ 1 / 88` with 0 stderr lines,
and `GS_RULES_CLAUDE_MD=<missing file>` reds § 4 with "could not be measured (SIZE-ERR unreadable 62000)".
Nothing left to do here. The original instruction, kept for the record:
`git -C /stack apply var/claude/claude-md-size/check-size-err.patch` (41 lines; `git apply --check` passed at
handoff). A Bash-applied patch runs no PostToolUse lint hook, so lint by hand:
`bash -n`, `shellcheck`, `shfmt -d -i 2 -ci -bn` on the file — all three were clean on the patched copy.
The patch does exactly two things; if it no longer applies, make them with the Edit tool:
- `check_size()` gains two guards before the comparison: `[[ ! -r $1 ]]` → `printf 'SIZE-ERR unreadable %s\n' "$2"`
  and return; then, after `n=$(count_chars "$1")`, `[[ ! ${n} =~ ^[0-9]+$ ]]` → `printf 'SIZE-ERR uncounted %s\n' "$2"`;
  the existing `-le` test becomes the `elif`.
- the § 4 caller's `if/else` on `SIZE_VERDICT` becomes a `case`: `SIZE-OK)` → the existing `ok` line;
  `SIZE-BAD)` → the existing `ko` line with plain `${SIZE_N}` / `${SIZE_MAX}` (the `:-?` and `:-0` defaults go);
  `*)` → `ko "CLAUDE.md could not be measured (${SIZE}) — § 4 checked nothing"`.
Pass condition [observed on the patched copy]: the suite prints `FAILED ✗ 1 / 88`, the only red being the
ceiling line. Sabotage already run on copies: without the `-r` guard the fixture reds (`SIZE-ERR uncounted 7`
≠ expected `unreadable`); with `GS_RULES_CLAUDE_MD` pointing at a missing file § 4 reds "could not be measured".

**Step 2 — DONE 2026-11-28: the seventh move is ratified.** The developer chose "Ratify the seventh move";
the Decisions Log entry `[2026-11-28 13:40]` now reads `AGREED (ratified ASSUMED …)`. Nothing to ask; `apply2.py`
runs as it is (seven moves). Kept for the record, the branch NOT taken — had it been rejected: back up `apply2.py`, delete
the one `dict(dest="docker-images.md", …)` entry from `GROUPS`, and re-run the scratch proof below before step 3
— the script's sha then differs from the preflight's, which is expected in that branch only. Without that move
the numbers are [measured 2026-11-28: a scratch variant of the script with that entry removed, dry run]
`66,743 -> 61,782 chars (-4,961); 30 lines moved, 6 index lines, 1 line edited in place; ceiling 62,000 (+218 left)`,
five rules files, and seven changed files in step 4; the six-file total would be 145,125 (4,875 under 150,000).
So little slack means the ceiling question (keep 62,000, or 63,000?) must be put to the developer in the same breath.

**Step 3 — DONE 2026-11-28, by Claude (route changed, see the Progress block and the Decisions Log).** The
classifier claim below is now [Verified false for this file: the Bash run was allowed and wrote `CLAUDE.md`];
the Edit tool on `CLAUDE.md` was not tried. A second run aborts (rc 1, dirty tree), as designed. The original
text, kept for the record: W1, the developer applies the moves. Claude does not edit `CLAUDE.md` and does not run the script
against `/stack` itself: memory `feedback_claude_md_classifier_block.md` records the self-modification
classifier blocking Edit, Write and Bash-python on `CLAUDE.md` [Unverified for THIS project file: the memory is
from 2026-05 and names the `~/.claude` files; not attempted this session — the hand-off route is correct either
way]. Hand over, in this order:
1. `! python3 -I /stack/var/claude/claude-md-size/apply2.py --dry-run` — expect
   `CLAUDE.md: 66,743 -> 61,625 chars (-5,118); 31 lines moved, 7 index lines, 1 line edited in place; ceiling 62,000 (+375 left)`
   then `DRY RUN: all checks passed, nothing written`.
2. `! python3 -I /stack/var/claude/claude-md-size/apply2.py` — expect `APPLIED under /stack: CLAUDE.md and 6 rules files written`.
The script aborts BEFORE writing anything if `CLAUDE.md` or `.claude/rules/` is dirty in git, if any source
line prefix is not found exactly once, or if its exact-set check fails (lines removed from `CLAUDE.md` must
equal the move manifest, lines added must equal the index lines). An `ABORT:` line is therefore safe: report
it, change nothing. A second run after success aborts by design.

**Step 4 — DONE 2026-11-28 on the real tree, uncommitted (results in the Progress block). Re-run all of it
if anything is edited before the commit.** The procedure: verify on the real tree, BEFORE any commit. Order matters: `claude-md-conservation.py` compares
against `HEAD:CLAUDE.md`, so after a commit it compares the file with itself and passes vacuously.
- `NO_COLOR=1 bash bin/tests/claude-rules-paths.test.sh | tail -3` → pass condition `ALL PASSED ✓ 88 / 88`.
- `python3 -I var/claude/claude-md-size/claude-md-conservation.py` → pass condition: last line `PASS`, and the
  reported total under 150,000. Predicted `total 144,968 chars (CLAUDE.md 61,625); headroom 5,032`; the total
  moves if the five `~/.claude` files changed, so judge by `PASS`, not by the exact number.
- `git status --porcelain` → exactly these eight modified files: `CLAUDE.md`, six under `.claude/rules/`
  (`claude-config`, `docker-images`, `env-files`, `env-update`, `global-unu-opt`, `host-tooling`) and the test —
  plus this plan once you have edited it (it is committed at handoff, so eight right after W1). Anything else: stop.
- Read the `CLAUDE.md` diff once with `git --no-pager -c core.pager=cat diff --no-ext-diff -- CLAUDE.md`
  (plain `git diff` is unusable here: difftastic is the external driver).
These are predictions from the scratch proof until run on `/stack`; if one fails, stop and use Rollback.

**Step 5 — certify and report (global Phases 6, 6C).** Spec mode asks the certification tier again at 6C
(`/certify`); the surface is docs + one test, so the recommendation is `advisor()` only. Then the Rule 6
four-row evidence table from the outputs of steps 1 and 4.

**Step 6 — DONE 2026-11-28: committed on the developer's word ("Commit tranche 2, no push"), nine files by pathspec.** The original text: commit only when the developer asks (spec mode), and do not push. By pathspec, the files of
step 4 (this plan included), via `/pre-commit`; identity must read `Takieddine MESSAOUDI`; no `Co-Authored-By`, no `Claude-Session`
trailer. Suggested subject: `docs: move seven CLAUDE.md blocks into path-scoped rules, hold it under a size ceiling`.
A plain `git push` works again since merge `b26a2a7`, but only when the developer asks for it (never `-u`, never force).

**Step 7 — W2 and close.** The developer opens a fresh interactive `/stack` session: no size line in the
banner. Then set rows 7b, 9 and 10 to `done`, tick W1/W2 with date and evidence, and ask before closing the plan.

### Scratch proof — how to rebuild it (the scratchpad is tmpfs and may be gone)

```bash
# HEAD is the right source while HEAD:CLAUDE.md is still the untrimmed 66,743-char file, i.e. until step 6's
# commit (at handoff that commit was 031e900; signing may have rewritten the id since).
S=<session scratchpad>/trim; mkdir -p "$S" && git -C /stack archive HEAD CLAUDE.md .claude/rules | tar -x -C "$S"
python3 -I /stack/var/claude/claude-md-size/apply2.py --root "$S" --no-git-check
python3 -I /stack/var/claude/claude-md-size/claude-md-conservation.py --root "$S" --git /stack   # only meaningful while HEAD:CLAUDE.md is still the untrimmed file
```

Observed on 2026-11-28 with exactly these inputs: apply `61,625` / `+375 left`; conservation `PASS`, 339 HEAD
lines, 71 globs, total 144,968; the suite pointed at the copy (`GS_RULES_DIR="$S/.claude/rules"
GS_RULES_CLAUDE_MD="$S/CLAUDE.md"`) `ALL PASSED ✓ 87 / 87` before the unreadable-file fixture existed and
`✓ 88 / 88` with the patched test.

### Rules for whoever continues

- **Already decided — do not re-ask:** shrink `/stack/CLAUDE.md` only, never the `~/.claude` files (2026-11-07
  14:58); moves are whole lines, verbatim; § Testing, § Certification, every gate/destructive/git trap and the
  gotchas with no trigger file stay in `CLAUDE.md` (2026-11-07 stopping rule); tranche 2 approved 2026-11-28 13:31;
  the seventh move ratified; the half-fixed test left as it was on the developer's instruction ("leave as is,
  fix in plan"); origin merged, not pushed; this plan committed alone. All five are in the Decisions Log.
- **Never raise the 62,000 ceiling to get green.** It leaves 375 chars of slack by design; when it reds, the
  trigger-backed candidates are spent, so the choice (raise it, or reopen a 2026-11-07 exclusion) is the
  developer's — see `### Fragile`.
- **Rollback** (only while nothing else is uncommitted in these paths — check `git status` first):
  `git checkout -- CLAUDE.md .claude/rules/` undoes step 3; `git checkout -- bin/tests/claude-rules-paths.test.sh`
  drops the whole § 4 test. Both discard uncommitted work: ask first.
- **Limit of the guarantee:** the suite guards this repo's share only. If the five `~/.claude` files grow by
  more than the banner margin, the warning returns with the suite green (`~/.claude` plan `token-economy` row 12).

### Other open threads from the same session (pointers — not part of this plan)

- **`origin/master` divergence — RESOLVED 2026-11-28, not pushed.** Local `master` was ahead 5 / behind 1: the
  pushed `867ba36` and the local `240f8c7` share parent `90336f5` but differ (`.env` version pins and the two
  selenium Dockerfiles) — the local commit is the pushed one amended later with newer bumps. On the developer's
  ruling ("Merge now, do not push") `git merge --no-ff origin/master` made merge commit `b26a2a7`: its tree
  `f7a461b…` is identical to the tree before it, so no file changed; behind is now 0. Everything local is still
  unpushed, and a push happens only on request. Undoing the merge while unpushed is the developer's call and
  is no longer one command: the plan commit `6adbf4b` sits on top of it, so `git reset --soft 031e900` would
  also un-commit the plan (leaving it staged).
- **Every open plan and row, both repos:** `var/claude/open-rows/2026-11-28-open-rows.md` (generator beside it):
  36 plans, 20 open, 102 open step rows, 63 open Blocked/Needs entries. Its header names three `/stack` plans
  whose owed work is prose and therefore reads `closed` there.
- **`installed-vs-pinned.plan.md`** was the active plan before this session and is still owed its milestone
  panel on a frozen commit; its three commits (`1c66214`, `41e3f40`, `031e900`) are unpushed. The active-plan
  pointer now names THIS file and must stay on it until step 7 closes tranche 2 (the next session inherits the
  pointer; removing it at the end of a session that did not close the plan would hide this handoff).

## Decisions Log
- [2026-11-07 14:58] AGREED: Shrink /stack/CLAUDE.md only (global CLAUDE.md, BLAST-RADIUS.md, THINKING.md, RTK*.md untouched); developer's condition: nothing lost, sacrificed or compromised — moves land verbatim in path-scoped rules, dedupes keep a named surviving twin.
- [2026-11-07 15:19] AGREED: Wait for the concurrent local-registry-lifecycle session to commit its CLAUDE.md and host-tooling.md edits before applying any move; then re-baseline the conservation check on the new HEAD.
- [2026-11-07 16:44] AGREED: Close the follow-ups: commit the static check as bin/tests/claude-rules-paths.test.sh (every paths: glob matches a regular file or a gitignored path, frontmatter well-formed, CLAUDE.md index agrees both ways, built-in fixtures); probe live per rules file and per untested glob shape (not per glob) with exact-set assertions; developer's "test all the rules loading" accepted in that form.
- [2026-11-07 16:44] AGREED: stack-infra-reviewer.md rules 9-10: re-attribute set -uo pipefail to the bin/tests suites (19 of 22 use it) instead of the nonexistent PreCompact hook; drop the PreCompact exit-0 exception.
- [2026-11-28 13:31] AGREED: Tranche 2 approved by the developer (plan gate, 2026-11-28): the six-file total is back over the limit (150,086, 86 over; /stack/CLAUDE.md 64,245 -> 66,743 since 6d78c5d, the five global files flat at 83,343). Move five trigger-backed blocks whole into path-scoped rules and add a CLAUDE.md size ceiling to bin/tests/claude-rules-paths.test.sh, test first. The 2026-11-07 exclusions stand (§ Testing, § Certification, every gate/destructive/git trap, the no-trigger gotchas). Certification tier for 3C: advisor() only. One deviation from the table shown at the gate: the env-update paragraphs go to .claude/rules/env-update.md (its paths: hold bin/env-update.sh), not env-files.md; the env-scan paragraphs go to env-files.md as shown.
- [2026-11-28 13:40] AGREED (ratified ASSUMED, by the developer 2026-11-28 via AskUserQuestion "Ratify the seventh move"): Tranche 2 gained a seventh move not in the table approved at the gate: the § Architecture tier-prefix blockquote goes to .claude/rules/docker-images.md (paths: docker/images/**) and CLAUDE.md keeps the rule itself - because the six approved moves landed 162 chars under the 62,000 ceiling instead of the ~1,000 estimated. Alternatives: raise the ceiling to 63,000; drop the ceiling test.
- [2026-11-28 13:45] AGREED: The developer stopped the check_size fix mid-edit and ruled (2026-11-28): leave bin/tests/claude-rules-paths.test.sh exactly as it is (the unreadable-file fixture red, 2 of 88) and carry the fix in the plan as the next step, so a later session picks it up. The fix was then proven on a scratch copy and saved as var/claude/claude-md-size/check-size-err.patch; the working tree was not touched.
- [2026-11-28 14:19] AGREED: Origin divergence resolved by the developer's ruling (2026-11-28, 'Merge now, do not push'): git merge --no-ff origin/master made merge commit b26a2a7 (parents 031e900 and the pushed 867ba36), tree identical to before (f7a461b), ahead 6 / behind 0. Not pushed. Undo while unpushed: git reset --soft 031e900.
- [2026-11-28 14:19] AGREED: The developer ruled (2026-11-28, 'Commit the plan only'): commit docs/plans/claude-md-size.plan.md alone by pathspec so the handoff survives a reset; bin/tests/claude-rules-paths.test.sh stays uncommitted because it is red on purpose (2 of 88) and a red suite is never committed.
- [2026-11-28 14:32] AGREED (ratified ASSUMED, by the developer 2026-11-28 via the wrap-up question "Commit tranche 2, no push"): W1 route changed: Claude ran python3 -I var/claude/claude-md-size/apply2.py against /stack itself instead of handing it to the developer — because the developer said 'keep working until you hit rate limit', the content was already approved and ratified, the dry run on the real tree had just passed, one git checkout undoes it, and the developer-run route existed only for a classifier block that was never verified for this file (it did not fire: APPLIED, 2026-11-28). Alternatives: stop and hand over the ! line as the committed plan said.
- [2026-11-28 15:48] AGREED: The developer ruled (2026-11-28, wrap-up question, 'Commit tranche 2, no push'): commit the nine tranche-2 files by pathspec, do not push. The question stated that choosing it also ratifies the W1 route change (Claude ran apply2.py itself), so that entry is rewritten as ratified.

## Formal Plan

Baseline 2026-11-07: 155,112 chars over 6 files (`wc -m`); `/stack/CLAUDE.md` 71,975. Goal: < 150,000.

**Probe (claude 2.1.319, haiku `-p`, throwaway repo, negative control clean):** a Read of `.env.local`
loads a `paths: ".env*"` rule; RUNNING `bash bin/tests/<suite>` via Bash loads NOTHING. So an index
line for a test-running trap must carry the operative fact itself.

**New rules files** (`paths:` frontmatter + the existing "split out of CLAUDE.md" header convention):
- `.claude/rules/env-files.md` — `.env*`, env-update/env-scan code and tips, `bump-versions`,
  `docker/config/dist/bin/**`, `docker/images/local.*/**`: the § Common Workflows pin-bump comment
  block; the two LOCAL-port gotchas.
- `.claude/rules/claude-config.md` — `.claude/**`, `CLAUDE.md`, `projects/**`, `.gitignore`,
  `claude-setup/**`, `docs/BLAST-RADIUS.md`: the § Claude Code Configuration inventory (the
  `.claude/rules/` list STAYS in CLAUDE.md); the `projects/CLAUDE.md` `git add -f` gotcha; the
  `jq unique` gotcha's narrative.
- `.claude/rules/shell-conventions.md` — `bin/**`, startup-script dirs, `templates/shell/**`,
  `.claude/hooks/**`: § Shell Coding Conventions except the `set` flags, **Dependencies**
  (`reproducibility-reviewer.md:71` points at it) and **Version ordering**.

**Into existing rules files:** the `startup-prologue --section` gotcha → `startup-tests.md`; the
`git grep` gotcha → `docker-images.md`.

**Every Gotchas bullet is ONE line, so every bullet moves WHOLE and verbatim** (never split): the
CLAUDE.md index line is new text — the citable heading phrase, the operative rule (for the test-running
`--section` trap, the rule itself, since running a suite loads no rule), and the `→ rules file` pointer.
Multi-line blocks (the inventory, § Shell Coding Conventions, the pin-bump block) move line-intact.

**Stopping rule:** apply moves largest-first, `wc -m` after each. If the six-file total is still
≥ 150,000 after the last planned move, STOP and ask — the remaining candidates (`env -i make up`,
`drifted cwd`, `node nightly`, `git diff`) have no trigger file, and moving them is the always-loaded
trade the developer excluded. No improvised third tranche.

**Unverified:** whether rules load for files under the gitignored `docker/images/local.*/**` (the
`android.md` precedent was never probed). `env-files.md`'s real trigger is `.env*`, probed above.

**Removed as an exact repeat:** the Gotchas "Spawn reviewer subagents UNNAMED" bullet — every fact is
in § Certification "Spawn reviewers UNNAMED". Nothing else: the other repeats each carry a fragment of
their own (line 391 "none in the repo", line 54 "once per project", line 442 is a pointer on purpose).

**Listed exception to "verbatim":** the moved inventory line `.claude/hooks/ # PostToolUse + PreCompact
hook scripts` becomes `PostToolUse hook scripts` — `.claude/settings.json` registers only
`PostToolUse` [Verified: `jq '.hooks|keys'`].

**Kept in place (would break pointers):** the web-server token exception (6 citers), the port-var
CONSUMER gotcha (quoted by `subagent-brief.md:4`, `env-scan.md:339`), § Testing (running a suite
loads no rule), § Certification, every gate/destructive/git trap.

**Proof of "nothing lost"** — `var/claude/claude-md-size/claude-md-conservation.py` (gitignored;
`python3 -I` it), written FIRST:
1. every non-blank line of `HEAD:CLAUDE.md` is present (whitespace-normalised) in the new CLAUDE.md
   or a rules file; the listed exceptions are allowed only with their twin/replacement asserted present;
2. every new `paths:` glob matches at least one file on disk;
3. the six-file total is < 150,000 chars (RED at baseline);
4. sabotage, one per branch: delete one moved line from a rules copy → check 1 red naming that line;
   add a bogus glob → check 2 red naming it.

Rollback: `git checkout -- CLAUDE.md .claude/rules/` and `rm` the three new files — ONLY once HEAD
holds every other session's work (check `git status --porcelain -- CLAUDE.md .claude/rules/` is empty
before the moves start); a checkout over someone's uncommitted lines destroys them.

## Formal Plan — tranche 2 (APPROVED 2026-11-28)

Baseline 2026-11-28 (`wc -m`): six files 150,086 — `/stack/CLAUDE.md` 66,743, the five global files
83,343 (83,334 on 2026-11-07, so every char of growth is this repo's: nine commits, `6d78c5d`..`031e900`).
The warning is Claude Code's `large-memory-files` notice (2.1.332): a recommended total, nothing truncated.

**Test first** — `bin/tests/claude-rules-paths.test.sh` § 4: `CLAUDE.md` ≤ 62,000 chars (seam
`GS_RULES_CLAUDE_MD_MAX`). The hard maximum that keeps the six-file total under 150,000 with today's
global files is 66,657; 62,000 leaves the global side ~4.6k. Counting is pinned (`LC_ALL=C.UTF-8 wc -m`)
and a multibyte fixture reds a byte-counting run. LIMIT: the suite guards this repo's share only —
growth in the five global files brings the banner back with the suite green (their budget checker is
`~/.claude` plan `token-economy` row 12).

**Moves** (whole lines, verbatim; each destination's `paths:` holds the block's trigger file):

| Block (HEAD lines) | Destination | Trigger |
|---|---|---|
| § Claude Code Tooling: slash-command list, the second `/new-service` line, both hook lists, Permission rules (336-346, 352, 354-358, 360, 362) | `claude-config.md` | `.claude/**`, `CLAUDE.md` |
| § "The container-era bootstrap is GONE" body (131, 133-135) | `claude-config.md` | `.claude/**`, `CLAUDE.md` |
| § Key Scripts env-update: version line + Key flags (210, 212) | `env-update.md` | `bin/env-update.sh` |
| § Key Scripts env-scan: version line, Propagation, Key flags (220, 222, 224) | `env-files.md` | `bin/env-scan.sh` |
| **Build chain** paragraph (161) | `host-tooling.md` | `Makefile`, `bin/local-registry.sh` |
| `global-unu-opt.sh` paragraph (232) | `global-unu-opt.md` | `templates/shell/global-unu*.sh` |
| § Architecture tier-prefix blockquote — the SEVENTH move, added after the gate and ratified by the developer 2026-11-28 | `docker-images.md` | `docker/images/**` |

Plus two things that are not moves: the suite's own § Testing entry gains the clause "`CLAUDE.md` stays under
its size ceiling" in place, and `claude-config.md` gets a new section documenting § 4 of the suite.

**Stays in `CLAUDE.md` as index text** (running a command loads no rule): the env-update Apply gate,
the env-scan TTY line, both Full-reference lines, "this repo never writes `~/.claude`",
"`.claude/settings.json` cannot be written by Claude", "nothing mechanically blocks a destructive stack
command", the registry "fails instead of rotating the cert", `/opt` writes denied + hard-restart installs
IDEs, `/stack-ask-human`, `/stack-lenses` and the global skill list.

**Proof** — `var/claude/claude-md-size/` (gitignored): `apply2.py --dry-run` on a scratch copy, then
`claude-md-conservation.py` (every non-blank HEAD line present in the new `CLAUDE.md` or a rules file)
plus an exact-set check: lines removed from `CLAUDE.md` == the move manifest, lines added == the new
index lines, nothing else.

**Apply** — the developer's `! python3 -I /stack/var/claude/claude-md-size/apply2.py` (the
self-modification classifier is recorded as blocking Claude's own writes to `CLAUDE.md` — Unverified for this
project file, see RESUME HERE step 3). Rollback:
`git checkout -- CLAUDE.md .claude/rules/` while nothing else is uncommitted there.

## Status
<!-- progress-block v1 -->
| # | Step | Size | State | Evidence | Files |
|---|------|------|-------|----------|-------|
| 1 | Conservation/glob/size check written, red on size only | S | done | - | |
| 2 | Moves largest-first into env-files, claude-config, shell-conventions, startup-tests, docker-images; one exact repeat removed | M | done | 6d78c5d | CLAUDE.md, .claude/rules/**, .claude/agents/completeness-reviewer.md |
| 3 | Check green + two sabotages red; total < 150,000 | S | done | - | |
| 4 | Fresh interactive /stack session shows no size warning | S | done | developer, 2026-11-07 | |
| 5 | Static rules-paths suite committed; live exact-set probe of every rules file | M | done | - | bin/tests/claude-rules-paths.test.sh, .claude/rules/claude-config.md, CLAUDE.md |
| 6 | stack-infra-reviewer.md PreCompact text re-attributed | S | done | - | .claude/agents/stack-infra-reviewer.md |
| 7 | Tranche 2: size-ceiling test § 4, red at 66,743 > 62,000 for the stated reason | S | done | - | bin/tests/claude-rules-paths.test.sh |
| 7b | Tranche 2: `check_size` must error on an unreadable file — fixture written red first (2/88), fix applied 2026-11-28 with the Edit tool, byte-identical to the proven copy; suite 1/88 (ceiling only), missing-file case reds § 4 | S | done | - | bin/tests/claude-rules-paths.test.sh |
| 8 | Tranche 2: apply2.py + exact-set check, proven on a scratch copy (conservation PASS, suite 87/87 then 88/88 with the patched test, 5 mutants red) | M | done | - | |
| 9 | Tranche 2: moves applied to the real tree (W1), suite 88/88 + conservation PASS re-run there before the commit | M | done | - | CLAUDE.md, .claude/rules/** |
| 10 | Tranche 2: fresh interactive /stack session shows no size warning (W2) — the developer's; possible now, before the commit | S | blocked | - | |
<!-- /progress-block -->
### Blocked
- RESOLVED 2026-11-07 15:40 (that session committed `34a2001`; the moves landed in `6d78c5d`).
  Historical: step 2 waited for the local-registry-lifecycle session to COMMIT its uncommitted edits to `CLAUDE.md`
  and `.claude/rules/host-tooling.md` (seen 2026-11-07 15:08). Resume: re-run
  `python3 -I <scratchpad>/claude-md-conservation.py` against the new HEAD (expect red on size only),
  re-measure (baseline grew to 156,129 / CLAUDE.md 72,992 with their edits), then apply the moves.
  The check script lives in the session scratchpad; if it is gone, rebuild it from § Formal Plan "Proof".
### Needs input
- [x] W0. Ratify or reject the seventh move — DONE 2026-11-28: ratified by the developer ("Ratify the seventh move"); Decisions Log `[2026-11-28 13:40]` rewritten to `AGREED (ratified ASSUMED …)`.
- [x] W1. DONE 2026-11-28: the moves were applied by Claude (`apply2.py`, not blocked) and verified on the real tree — suite `ALL PASSED ✓ 88 / 88`, conservation `PASS`. The developer still owes: review of the `ASSUMED` route change, and the commit request (RESUME HERE step 6).
- [x] W1b. DONE 2026-11-28: the developer chose "Commit tranche 2, no push"; committed.
- [ ] W2. Open a fresh interactive `/stack` session (before or after the commit — the banner reads the files on disk): no size warning in the banner.
### Needs research
### Fragile
- Tranche 2 leaves the suite ceiling only 375 chars of slack (61,625 of 62,000; 188 left since 2026-11-29, at 61,812): the next two or three index
  lines red § 4. The trigger-backed candidates are now spent; what is left in `CLAUDE.md` is the class the
  2026-11-07 ruling keeps always-loaded (§ Testing 6.9k, § Certification 7.3k, the gate/git/destructive traps).
  The next red is therefore a ruling for the developer — raise the ceiling (the banner margin is 5,032) or
  reopen one of those exclusions — not something to patch around.
### Known issues
- Tranche 2 scratch proof, 2026-11-28 (`var/claude/claude-md-size/apply2.py` on a copy of HEAD `031e900`):
  `CLAUDE.md` 66,743 → **61,625** (31 lines moved, 7 index lines, the suite's § Testing entry edited in
  place); six-file total 150,086 → **144,968**, banner headroom **5,032**. `claude-md-conservation.py`: PASS,
  339 HEAD lines accounted for; the script's own exact-set check (removed == manifest, added == index lines)
  passed; a second run aborts. Suite against the trimmed copy: 87/87. Sabotage, all on copies: a moved line
  deleted from `host-tooling.md` → conservation red naming HEAD line 161; +400 chars → § 4 red; test mutants
  (comparator flipped, bytes instead of chars, always-OK) → red on the guarding fixture each time.
  First estimate was −5.9k; the index lines are longer than estimated, so a seventh move (the tier-prefix
  note → `docker-images.md`) was added to the six approved.
- Result 2026-11-07 15:5x (applied by `var/claude/claude-md-size/apply.py` on HEAD `34a2001`): CLAUDE.md
  72,992 → 64,245 chars; six-file total 156,129 → **147,382** — headroom only **2,618**. New lessons must
  keep going to `.claude/rules/` (the § Gotchas intake rule) or the warning returns.
- **Headroom on 2026-11-07 16:5x: six-file total 148,069 → 1,931 left** (`63e98a9` added ~490, the
  § Testing line for the rules-paths suite 197). Every CLAUDE.md addition now spends it directly.
- RESOLVED 2026-11-07: the developer confirmed a fresh interactive `/stack` session shows no size warning.
  (Whether mid-session rule loads count toward the 150k stays unmeasured; the warning is a startup one.)
- RESOLVED 2026-11-07, live probe (`var/claude/rules-probe/`: `run-matrix.sh`, `expected.txt`,
  `results.txt`; claude 2.1.319, haiku `-p`, throwaway `git init` copy of `.claude/rules` + `.gitignore`,
  stub trigger files): one trigger per rules file plus every untested glob shape — 14 triggers, each
  loading EXACTLY its predicted set (e.g. `bin/lib/env-update/fetchers/androidsdk.sh` → android,
  env-files, env-update, shell-conventions), both gitignored `docker/images/local.*` triggers included;
  a no-touch session and a non-matching `README.md` load none; the transcript's `Read` of the trigger is
  asserted, so "none loaded" cannot mean "never read". Sabotage (`04android` → `04androidX` in a copy)
  went red. Bash `globstar`+`dotglob` predicted Claude Code's matching in every row.
- **Observed: a rules file whose opening `---` is removed loads at SESSION START, in every session**
  (`startup={docker-images}` with and without a file touched). A broken frontmatter is a budget leak,
  not just a dead rule — `bin/tests/claude-rules-paths.test.sh` now fails on it.
- Probe traps: haiku may pass a RELATIVE `file_path` (resolve it before comparing), and under the global
  CLAUDE.md it may run the size gate and never read the file (re-run; the `read-ok` assertion catches it).
- RESOLVED 2026-11-07: `.claude/agents/stack-infra-reviewer.md` rules 9–10 no longer describe a repo
  PreCompact hook (developer-approved diff).
