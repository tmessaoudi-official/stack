# Installed vs pinned — sdkman race, PHP 8.6/edge extensions, `env-installed` checker

## Status

- State: Part 1 = `1c66214`, Part 2 = `41e3f40` (both live-verified, W1/W2 done); Part 3 = the commit that carries this
  line. Milestone panel: pending, on that frozen commit. All unpushed (spec mode: push on request).
- Part 3 evidence: `bin/tests/env-installed.test.sh` 53/53 (written first: 41 red before the checker existed; 5e/5g, 5h
  and 6g red before their fixes — 6g found a real leak: the env filter matched `_VERSION` as a SUBSTRING, so a key like
  X_VERSIONLESS_TOKEN reached the kept work dir; suffixes are now anchored); 16 sabotage mutants each red on the
  guarding assert, restores cmp-exact (5f and 5b have no mutant). Live:
  374 marker files = 374 rows, 370 OK, 0 BROKEN/FAILED/CONFLICT/MISSING/PENDING, slot rows = `*.pkg.*` file counts for
  all 13 runtimes; the state join covers 43/43 services; filtered inputs hold no secrets; shellcheck, shfmt,
  bash-pitfalls clean; makefile-posix 10/10, claude-rules-paths 84/84.
- Started: 2026-11-27
- Size: Large (3 parts, startup scripts + .env + a new bin/ script)
- Certification: advisor() at every 3C/6C gate + executable evidence; ONE three-lens panel at the end on a frozen commit

### Needs input

- [x] W1. DONE 2026-11-27 ~20:57 CET: `make restart-04android` → healthy, errors/android cleared; 05edge/05stable then
  started (the pending `make up` was still waiting) and are healthy. Live serialization: 05stable held sdkman.flock
  19:57:18.873→19.172Z, 05edge asked at 19.135Z and acquired at 19.174Z; no `ln … Already exists` anywhere.
- [x] W2. DONE 2026-11-27 21:31-21:33 CET: `make up` RECREATED exactly 03php8-6 + 03phpedge (config-hash: 2/43
  differ; env is create-time, a restart would not apply pins). 11/11 installs printed `built <ext>.so`, markers = pins,
  each .so loads via `php -n -d (zend_)extension=` (8.6: apcu 5.1.29-dev, imagick, inotify 3.0.1, memcached 3.4.1dev,
  redis 6.4.0RC1, ssh2 1.6.1, xdebug 3.6.0alpha1, yaml 2.3.0; edge: imagick, memcached, redis 6.4.0RC1), 0 H3 WARN,
  0 error tokens. Edge `php -v` warned again: the dead inotify.ini lived in the sticky `var/dist-db/` baseline
  (copy-dist-conf.sh) — removed there too (backup dir, 9 files), then a 03phpedge restart stayed clean and reinstalled
  nothing. Follow-up fix: a failed install now deletes the inis it enabled (§81g, S6/S7 red), so the rollback path
  (empty the pin) cannot re-capture one. Suite 1139/1139.

## Problem

Asked 2026-11-27: (1) a generic way to see which `.env` pins are actually installed after a `.env` update;
(2) fill the empty PHP 8.6/edge extension pins where a compatible version exists (xdebug 3.6 alpha);
(3) check all containers for issues. Investigation (read-only) found:

| # | Finding | Grade |
|---|---|---|
| H1 | 04android FAILED (`tools/errors/android`): `ln: failed to create symbolic link …/sdkman/candidates/quarkus/current: Already exists`. 04serverless-framework ran the same `sdk use quarkus` in the same millisecond (17:23:56.80x). Three containers run the SDKMAN `sdk use` loop WITHOUT `tools/locks/sdkman.flock`: android-start.sh:98, serverless-framework-start.sh:108, alltogether-start.sh:95. The `@changed stack` check in `conf/sdkman/src/sdkman-use.sh:54` tests `${HOME}/.sdkman/<c>/current` (never exists) so every `sdk use` rm+ln's the SHARED link on every boot. 05edge/05stable sit in `Created` (`depends_on 04android: service_healthy`). | Verified (logs, git grep, compose) |
| H2 | Lying markers: `php.edge.pkg.17_inotify`, `php.edge.pkg.26_swoole`, `php.8.6.pkg.26_swoole` exist, no `.so`. phpbrew exits 0 after a failed make; the non-tolerant package loop then writes the marker. php-master prints `Unable to load dynamic library 'inotify.so'` on every call (uncommented `var/db/inotify.ini`). | Verified (ext dir, 03phpedge log Error 1) |
| H3 | `WARN: phpbrew version changed (marker=2.2.0 expected=) — reinstalling` in all 4 03php*: `GLOBAL_STACK_PHPBREW_VERSION` only reaches 02phpbrew; `phpbrew-start.sh:124` gates in both modes. Nothing reinstalls (line 137 is install-mode only) — noise. | Verified (compose grep, read) |
| P | PHP extension build probe against 8.6.0 and master (= **8.7.0-dev**): `var/claude/php-ext-compat-2026-11-27.md`. The `.env` annotation `sha:` values are default-branch HEADs, and exactly those pass on 8.6. | Verified (probe); real `phpbrew ext install` path NOT exercised |

## Design

### Part 1 — sdkman lock for every SDKMAN-loop writer (H1)
Take `tools/locks/sdkman.flock` (fd 200, unconditional, as `sdkman-start.sh:46-56`) around the `sdk use java` + SDKMAN package loop in
android-start.sh, serverless-framework-start.sh and alltogether-start.sh; release with `flock -u 200` right after. Test: extend
`startup-prologue.test.sh` §34 to DISCOVER every `--prefix='SDKMAN'` caller (not a list — §19 lesson) and require a preceding
`flock` on `sdkman.flock`. Sabotage: drop the lock from one caller → §34 red. The per-container `current` overlay (@todo) is NOT touched.

### Part 2 — PHP 8.6/edge extensions (P, H2, H3)
`.env` (tags first, HEAD sha only where no tag passes):

| ext | 8.6 | edge (8.7-dev) |
|---|---|---|
| xdebug | `3.6.0alpha1`, NAME override → `https://github.com/xdebug/xdebug` (not on PECL: newest there is 3.5.3) | stays empty (configure: < 8.7) |
| redis | `6.4.0RC1` (PECL beta, `(channel:unstable)` + `sha:`) | `${…PHP8_6…REDIS…}` |
| inotify | inherit default `3.0.1` | **empty** (fails) |
| gd | inherit `latest` — gd.so is built but NOT enabled (no ini, `php -m` lacks it); the slot enables it as on 8.4 | stays empty (not probed) |
| apcu, ssh2 | inherit default sha (passes) | stay empty (fail) |
| imagick, memcached, yaml | NAME override → github URL + annotated HEAD sha | imagick, memcached same; yaml stays empty |
| swoole | **empty** override (fails, even master) | **empty** override |
| amqp, raphf, pecl_http, phalcon | stay empty | stay empty (mongodb also fails on edge) |

Compose: 03php8-6 / 03phpedge must reference per-slot vars for swoole (today they read the shared var). Each new literal per-slot pin
gets an `@todo env-update` annotation so env-update tracks it.
Marker honesty: after `phpbrew ext install`, require that the install produced a `.so` newer than a pre-install stamp in
`php-config --extension-dir`; otherwise fail (set -e → error token, no marker). Test first (fake ext dir), sabotage after.
One-time cleanup (backup first): the 3 lying markers + php-master `var/db/{inotify,swoole}.ini`.
H3: gate the phpbrew version WARN to install mode.

### Part 3 — `bin/env-installed.sh` (+ `make check-installed`)
Step 0 (before any code): inventory, both directions — every marker shape in `tools/versions/` vs every `gs_version_gate` call site and
what each writes (resolved vs raw pin: `php-8.4.28`, `php-master`+sidecar, pyenv/rbenv/nvm resolved, android composite, `;type=commit`).
Then: expected = `.env.local` resolved through `make … docker-cli config` (`env -i`, never print values — filter in-pipe);
derive slot markers from compose env (`<PREFIX>_INSTALL_PACKAGE_<slot>_VERSION` → `<rt>.<AS>.pkg.<slot>`); `(marker:…)` tag only for
irregular tool markers; per-manager artifact check (php `.so`, sdkman candidate dir, npm `node_modules/<pkg>`, …).
Output per row: OK / PENDING-RECREATE (pin != marker and the service's compose config-hash differs from its container's
`com.docker.compose.config-hash` label → action `make up`; W2 proved a restart does NOT deliver a compose-env pin) /
PENDING-RESTART (pin != marker, hash equal: the container already has the pin, its next boot installs it) /
PENDING-REBUILD / BROKEN (marker, no artifact) / MISSING / ORPHAN, `--format=text|json`.
Explicit coverage list: image tags + Dockerfile ARG pins → delegate to `check-image-versions`; frankenphp, awscli, /opt tools → listed as
out of scope. First failing test: a FIXTURE (temp versions dir + ext dir) with a slot marker and no `.so` must report BROKEN —
the live swoole/inotify lying markers were removed by the 2026-11-27 cleanup. Suite `bin/tests/env-installed.test.sh`.

## Verify / acceptance
- Part 1: §34 green, sabotage red; 04android healthy after W1, 05* healthy.
- Part 2: `env-update --check --dry-run --filter=PHP8_6|PHPEDGE` no DRIFT; after W2, every 8.6/edge pkg marker has its `.so`, no
  `Unable to load dynamic library` on `php -v`; marker-honesty test + sabotage.
- Part 3: suite green; live run: OK rows for 8.4/8.5/8.6/edge slots, no BROKEN (cleanup done), fixture-proven BROKEN.

## Known issues
- UNCERTIFIED-BY-EXECUTION: a COLD start with the sdkman lock (W1 proved a warm paired start); the ext-built failure
  path against a real failed phpbrew build (stub only; W2 was 12/12 successes).
- Part 3 limits (by design, v1): no artifact check for node/java/python/ruby slots; caddy, phpmyadmin, android.sdk are
  UNCHECKED (computed expected value); android.cli is UNCLAIMED (written by the sync script, no gate site). The
  PENDING-RESTART and INSTALLING were also proven on LIVE compose + container state through a shadow tools dir (one
  marker altered, one success token removed); PENDING-RECREATE, PENDING-REBUILD and FAILED on fixtures only. OK means
  INSTALLED (marker == pin, artifact present), not healthy. INSTALLING reads `successes/<GLOBAL_STACK_ERROR_TOKEN>`, which
  the three web servers do not write (they share `successes/web-server`); none of them owns a row today.
- [2026-11-27] Follow-up, NOT from this plan: `bin/tests/local-registry.test.sh` reds 6/126 (3.8, 3.10, 5.7, 5.9 x3 —
  soft/hard-restart wrapper checks) with the HEAD Makefile too, so not caused by the Part 3 Makefile edit; not bisected.
- Lock wait: on a WARM boot the new callers wait seconds; on a COLD start 03java* hold sdkman.flock for their whole
  install, so android/serverless/05* queue behind them (minutes). Accepted: correctness over speed (2026-09-10 ruling).
- [2026-11-27] Residual unlocked `sdk use` writers, human-triggered, NOT boot-time: (a) an INTERACTIVE shell in
  android/serverless/05* replays the `sdk use <c> <v>` lines the loop appends to ~/.bashrc (a non-interactive `source`
  returns at the bashrc's `case $- in … return` guard, lines 6-8 — Verified in 04serverless-framework); (b) the HOST's
  templates/shell/profile.sh:249-255 runs `sdk use` on the shared /stack/tools/sdkman at every host terminal. Both
  relink shared `current` links through the half-finished `@changed stack` overlay in conf/sdkman/src/sdkman-use.sh —
  the origin. Out of scope by ruling (lock-only, 2026-11-27 20:30); a follow-up should finish or revert the overlay.

## Decisions Log
- [2026-11-27 20:30] AGREED: Comparison feature = design A: derived checker bin/env-installed.sh (+ make check-installed), pin -> marker -> artifact, no per-var probe-command tag
- [2026-11-27 20:30] AGREED: PHP 8.6/edge ext policy: released/pre-release tags first, annotated HEAD sha only where no tag passes the build probe
- [2026-11-27 20:30] AGREED: sdkman race fix: android, serverless-framework and alltogether take tools/locks/sdkman.flock around their SDKMAN loop; the per-container current overlay is not touched
- [2026-11-27 20:30] AGREED: Certification: advisor() per 3C/6C gate + executable evidence; one three-lens panel at the end on a frozen commit
- [2026-11-27 23:32] AGREED: Close-out = commit Part 3 (bare commit from a prepared index, exec bits checked) + ONE three-lens panel on the frozen commit, DEFERRED by the user to a later session (rate limit); nothing committed until then
