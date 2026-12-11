# reserved-ports Plan

## Context

2026-12-11 18:45 and 18:47: `global-stack-up.sh` (`make down-n-up`) left 30 services `Created` after
`01caddy` failed with `failed to bind host port 0.0.0.0:41700/tcp: address already in use`. Nothing
LISTENed on 41700. An outbound IPv6 HTTPS socket of `npm exec @zereight/mcp-gitlab` (spawned by Devin)
had been handed 41700 as its EPHEMERAL source port, and the same pid held 41710
(`GLOBAL_STACK_LOCAL_EDGE_PORT_3000`) at 18:49.

Root cause: the kernel's ephemeral range is `32768-60999` and `ip_local_reserved_ports` is empty,
while all of the stack's host ports (41700-41899 LOCAL, 42700-42899 standard: 121 ports once
`42731-42780:` is expanded) sit inside it. A probe of 3000 loopback connects put 43 (v4) / 47 (v6)
kernel-chosen source ports inside the two ranges. Chrome held 42766 (LocalStack range) at 19:00.

## Decisions Log
- [2026-12-11 19:00] AGREED: keep the stack's port numbers and reserve both ranges from the kernel's ephemeral allocation (`net.ipv4.ip_local_reserved_ports = 41700-41899,42700-42899`), tracked in the repo and deployed by `global-unu.sh`, plus a non-fatal `up` preflight WARN — developer chose "Tracked reservation" over renumbering below 32768 after the challenge (renumbering = 70 `.env.local` values + 26 lines in 11 tracked files + every client config, and a widened `ip_local_port_range` would still bite).

- [2026-12-11 19:13] ASSUMED (review): certification for this plan follows the project's schedule (advisor() per 3C/6C gate, no panel) since the developer switched /stack to autonomous via `away` for 15h — because the schedule file says so. Alternatives: ask the tier per gate (spec mode only).

## Verified results (Slice A, 2026-12-11 19:05)

Developer ran `global-unu-reserved-ports.sh --apply`; live value `41700-41899,42700-42899`; probe 0/3000 (v4) and
0/3000 (v6), down from 43 and 47; no non-docker holder on any of the 121 configured ports; explicit bind+listen on
41700/41799/42899 still works; `global-stack-up.sh` re-run: `01caddy` healthy, zero new bind failures in the journal.

## Formal Plan

Slice A — unblock (machine fix, reproducible):
1. Failing tests first: `bin/tests/check-reserved-ports.test.sh` § apply — stub `sudo`/`sysctl`, temp sysctl dir; writes the conf, idempotent re-run writes nothing, reads back.
2. `templates/shell/global-unu-reserved-ports.sh` — writes `/etc/sysctl.d/60-global-stack-reserved-ports.conf` only when content differs, `sudo sysctl -p <file>`, reads `/proc/sys/net/ipv4/ip_local_reserved_ports` back; standalone-runnable.
3. Developer runs it once; probe `ephemeral-probe.py` must go 0/3000 on v4 and v6; developer reruns `global-stack-up.sh` → zero `Created`.

Slice B — keep it from regressing:
4. Failing tests first: § check — no reservation / full / partial / `80:` outside ephemeral / single-port list syntax / `A-B:` host range / zero-port vacuity / port outside both reserved ranges gets a different fix message.
5. `bin/check-reserved-ports.sh` — read-only, always exit 0, ports derived from the active env file (`.env.local`, else `.env`), `/proc` seams.
6. Makefile: `check-reserved-ports` prerequisite of `up`, `up-build`, `up-build-force-recreate`; `.PHONY`.
7. `global-unu.sh`: `# >>> gs-reserved-ports` block BEFORE `gs-unu-opt`, sibling resolved like `global-unu-opt.sh`.
8. Docs: `.claude/rules/host-tooling.md` entry, CLAUDE.md index line + Testing line, deployment note (three scripts hand-copied together).
9. Run: new suite, `makefile-posix`, `local-registry`, `wait-healthy`, `global-unu-opt`, `claude-rules-paths`; sabotage check.

## Status
<!-- progress-block v1 -->
| # | Step | Size | State | Evidence | Files |
|---|------|------|-------|----------|-------|
| A | apply script + tests, developer runs it, probe green, stack up | M | done | c6cba86 | templates/shell/global-unu-reserved-ports.sh, bin/tests/check-reserved-ports.test.sh |
| B | preflight check + Makefile + global-unu.sh + docs | M | done | - | bin/check-reserved-ports.sh, Makefile, templates/shell/global-unu.sh, CLAUDE.md, .claude/rules/host-tooling.md |
<!-- /progress-block -->
### Blocked
### Needs input
### Needs research
### Fragile
### Known issues
- c6cba86 committed both new scripts as 100644: with `core.fileMode=false`, `git commit -- <paths>` rebuilds entries from the working tree and drops a staged `--chmod=+x`. Fixed in the Slice B commit (committed from the index); A9/A9t/B13 now check HEAD's mode as well as the index's.
- CLAUDE.md has no Testing-list line for `check-reserved-ports.test.sh`: the 62,000-char ceiling (`claude-rules-paths.test.sh` § 4) left room for one index line only, so the suite is documented in `.claude/rules/host-tooling.md` (which now loads for the three new files).
- Whether Docker's own dynamic host-port allocation (`-P`, `"0:..."`) honours `ip_local_reserved_ports` is unverified; the stack publishes fixed ports only, so it does not affect this fix.
