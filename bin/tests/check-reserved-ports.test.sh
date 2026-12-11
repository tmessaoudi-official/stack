#!/usr/bin/env bash
# Tests for the stack's host-port reservation (docs/plans/reserved-ports.plan.md):
#   § A  templates/shell/global-unu-reserved-ports.sh — writes the sysctl.d file that
#        reserves the stack's host-port ranges from the kernel's ephemeral allocation,
#        loads it, reads it back.
#   § B  bin/check-reserved-ports.sh — the non-fatal `up` preflight that WARNs when a
#        configured host port can be handed out as an ephemeral source port.
# Why: on 2026-12-11 an outbound HTTPS socket of an unrelated process was given
# 41700 as its source port, 01caddy could not bind it, and `up` left 30 services
# `Created`. Every seam below points at a temp dir: no case reads or writes /etc or /proc.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
APPLY="${REPO_ROOT}/templates/shell/global-unu-reserved-ports.sh"

PASS=0
FAIL=0
FAILURES=()

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_GREEN=$'\033[32m'
  C_RED=$'\033[31m'
  C_BOLD=$'\033[1m'
  C_RESET=$'\033[0m'
else
  C_GREEN='' C_RED='' C_BOLD='' C_RESET=''
fi

ok() {
  PASS=$((PASS + 1))
  printf '  %b✓%b  %s\n' "${C_GREEN}" "${C_RESET}" "$1"
}
ko() {
  FAIL=$((FAIL + 1))
  FAILURES+=("$1")
  printf '  %b✗%b  %s\n' "${C_RED}" "${C_RESET}" "$1"
}
section() { printf '\n%b── %s ──%b\n' "${C_BOLD}" "$1" "${C_RESET}"; }

TMPS=()
cleanup() { [[ ${#TMPS[@]} -gt 0 ]] && rm -rf "${TMPS[@]}"; }
trap cleanup EXIT
newtmp() {
  local d
  d="$(mktemp -d)"
  TMPS+=("$d")
  printf '%s\n' "$d"
}

# A sandbox for the apply script: fake sysctl.d dir, fake /proc file, a `sudo` stub that
# records and runs its argv, a `sysctl` stub that loads `-p <file>` into the fake /proc
# file the way the kernel would (the value after `=`, spaces trimmed).
apply_sandbox() {
  local d
  d="$(newtmp)"
  mkdir -p "$d/etc/sysctl.d" "$d/proc" "$d/bin" "$d/other"
  : >"$d/proc/ip_local_reserved_ports"
  cat >"$d/bin/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"${GS_TEST_LOG}"
exec "$@"
EOF
  cat >"$d/bin/sysctl" <<'EOF'
#!/usr/bin/env bash
printf 'sysctl %s\n' "$*" >>"${GS_TEST_LOG}"
[[ "${1:-}" == "-p" && -f "${2:-}" ]] || exit 2
v="$(sed -n 's/^[[:space:]]*net\.ipv4\.ip_local_reserved_ports[[:space:]]*=[[:space:]]*//p' "$2" | tail -n1)"
printf '%s\n' "$v" >"${GS_TEST_PROC}"
echo "net.ipv4.ip_local_reserved_ports = $v"
EOF
  chmod +x "$d/bin/sudo" "$d/bin/sysctl"
  printf '%s\n' "$d"
}

run_apply() { # <sandbox> [args...]
  local d="$1"
  shift
  GS_TEST_LOG="$d/calls.log" GS_TEST_PROC="$d/proc/ip_local_reserved_ports" \
    GS_RP_CONF="$d/etc/sysctl.d/60-global-stack-reserved-ports.conf" \
    GS_RP_PROC="$d/proc/ip_local_reserved_ports" \
    GS_RP_SYSCTL_DIRS="$d/etc/sysctl.d $d/other" \
    GS_RP_SUDO="$d/bin/sudo" GS_RP_SYSCTL="$d/bin/sysctl" \
    bash "${APPLY}" "$@" 2>&1
}

section "A. global-unu-reserved-ports.sh"

if [[ -f "${APPLY}" ]]; then ok "A0: script exists"; else ko "A0: ${APPLY} missing — every A case below is red for that reason"; fi

# A1: fresh machine — writes the conf, loads it, reads back, exit 0.
D="$(apply_sandbox)"
OUT="$(run_apply "$D" --apply)"
RC=$?
CONF="$D/etc/sysctl.d/60-global-stack-reserved-ports.conf"
[[ $RC -eq 0 ]] && ok "A1a: --apply on a fresh machine exits 0" || ko "A1a: rc=$RC: $OUT"
if grep -qxE 'net\.ipv4\.ip_local_reserved_ports = 41700-41899,42700-42899' "$CONF" 2>/dev/null; then
  ok "A1b: conf reserves 41700-41899,42700-42899"
else ko "A1b: conf content wrong: $(cat "$CONF" 2>&1)"; fi
grep -qx "sysctl -p ${CONF}" "$D/calls.log" 2>/dev/null && ok "A1c: loads ONLY its own file (sysctl -p <conf>)" || ko "A1c: calls: $(cat "$D/calls.log" 2>&1)"
grep -q -- '--system' "$D/calls.log" 2>/dev/null && ko "A1d: ran sysctl --system (reloads every file on the machine)" || ok "A1d: never runs sysctl --system"
[[ "$(cat "$D/proc/ip_local_reserved_ports")" == "41700-41899,42700-42899" ]] && ok "A1e: live value read back" || ko "A1e: live value: $(cat "$D/proc/ip_local_reserved_ports")"
grep -q '41700-41899,42700-42899' <<<"$OUT" && ok "A1f: output names the live value" || ko "A1f: output: $OUT"

# A2: idempotent — a second --apply writes nothing (no sudo install/tee), still loads, exit 0.
: >"$D/calls.log"
MT1="$(stat -c %Y.%i "$CONF")"
OUT="$(run_apply "$D" --apply)"
RC=$?
[[ $RC -eq 0 ]] && ok "A2a: re-run exits 0" || ko "A2a: rc=$RC: $OUT"
[[ "$(stat -c %Y.%i "$CONF")" == "$MT1" ]] && ok "A2b: re-run leaves the conf untouched (same inode+mtime)" || ko "A2b: conf rewritten on a no-op run"
grep -qE '^sudo (install|tee|cp|mv)' "$D/calls.log" && ko "A2c: re-run wrote via sudo: $(cat "$D/calls.log")" || ok "A2c: re-run made no sudo write"

# A3: default mode is --check: writes nothing, calls no sudo, reports it is NOT in place.
D="$(apply_sandbox)"
OUT="$(run_apply "$D")"
RC=$?
[[ ! -e "$D/etc/sysctl.d/60-global-stack-reserved-ports.conf" ]] && ok "A3a: --check (default) writes nothing" || ko "A3a: --check wrote the conf"
[[ ! -s "$D/calls.log" ]] && ok "A3b: --check calls neither sudo nor sysctl" || ko "A3b: calls: $(cat "$D/calls.log")"
grep -qi 'not reserved\|not in place\|missing' <<<"$OUT" && ok "A3c: --check reports the missing reservation" || ko "A3c: output: $OUT"
[[ $RC -ne 0 ]] && ok "A3d: --check exits non-zero when not in place (rc=$RC)" || ko "A3d: --check exit 0 on a machine without the reservation"

# A4: a stale conf with other content is replaced.
D="$(apply_sandbox)"
printf 'net.ipv4.ip_local_reserved_ports = 41700-41799\n' >"$D/etc/sysctl.d/60-global-stack-reserved-ports.conf"
OUT="$(run_apply "$D" --apply)"
grep -qx 'net.ipv4.ip_local_reserved_ports = 41700-41899,42700-42899' "$D/etc/sysctl.d/60-global-stack-reserved-ports.conf" && ok "A4: stale conf replaced" || ko "A4: $(cat "$D/etc/sysctl.d/60-global-stack-reserved-ports.conf"): $OUT"

# A5: another sysctl file setting the same key is named (it decides the value at boot).
D="$(apply_sandbox)"
printf 'net.ipv4.ip_local_reserved_ports = 9000\n' >"$D/other/99-foreign.conf"
OUT="$(run_apply "$D" --apply)"
grep -q '99-foreign.conf' <<<"$OUT" && ok "A5: a competing file setting the key is named" || ko "A5: output: $OUT"

# A6: the read-back disagrees (sysctl stub that loads nothing) → fail loudly, non-zero.
D="$(apply_sandbox)"
printf '#!/usr/bin/env bash\nprintf "sysctl %%s\\n" "$*" >>"${GS_TEST_LOG}"\nexit 0\n' >"$D/bin/sysctl"
OUT="$(run_apply "$D" --apply)"
RC=$?
[[ $RC -ne 0 ]] && ok "A6a: read-back mismatch exits non-zero (rc=$RC)" || ko "A6a: exit 0 although the live value is empty: $OUT"
grep -qi 'read back\|live value' <<<"$OUT" && ok "A6b: says the live value does not match" || ko "A6b: output: $OUT"

# A7: sudo refuses → non-zero, conf absent, no partial file.
D="$(apply_sandbox)"
printf '#!/usr/bin/env bash\nexit 1\n' >"$D/bin/sudo"
OUT="$(run_apply "$D" --apply)"
RC=$?
[[ $RC -ne 0 ]] && ok "A7a: sudo failure exits non-zero" || ko "A7a: exit 0 when sudo failed: $OUT"
[[ ! -e "$D/etc/sysctl.d/60-global-stack-reserved-ports.conf" ]] && ok "A7b: no conf left behind" || ko "A7b: conf exists after sudo failure"

# A8: unknown argument → usage, exit 2, nothing written.
D="$(apply_sandbox)"
OUT="$(run_apply "$D" --aply)"
RC=$?
[[ $RC -eq 2 ]] && ok "A8: unknown argument exits 2" || ko "A8: rc=$RC: $OUT"

# A9: committed executable (core.fileMode=false would let the mode rot silently).
# Index AND HEAD: with core.fileMode=false, `git commit -- <path>` rebuilds the entry from the
# working tree and records 100644 even when the index says 100755 (it happened in c6cba86).
mode_ok() { # <id> <path>
  local idx head
  idx="$(git -C "${REPO_ROOT}" ls-files -s -- "$2" | cut -d' ' -f1)"
  head="$(git -C "${REPO_ROOT}" ls-tree HEAD -- "$2" | cut -d' ' -f1)"
  if [[ "$idx" == "100755" && ( -z "$head" || "$head" == "100755" ) ]]; then ok "$1: mode 100755 (index, and HEAD when committed)"; else ko "$1: index '${idx:-untracked}' HEAD '${head:-none}' (want 100755: git update-index --chmod=+x, commit the index)"; fi
}
mode_ok A9 templates/shell/global-unu-reserved-ports.sh
mode_ok A9t bin/tests/check-reserved-ports.test.sh

section "B. check-reserved-ports.sh (the up preflight)"

CHECK="${REPO_ROOT}/bin/check-reserved-ports.sh"
if [[ -f "${CHECK}" ]]; then ok "B0: script exists"; else ko "B0: ${CHECK} missing — every B case below is red for that reason"; fi

# A fixture: env file, ephemeral-range file, reserved-ports file, and a fake apply
# script carrying the _GS_RP_RANGES line the checker reads.
check_fixture() { # <reserved value>
  local d
  d="$(newtmp)"
  printf '32768\t60999\n' >"$d/port_range"
  printf '%s\n' "$1" >"$d/reserved"
  printf '#!/usr/bin/env bash\n_GS_RP_RANGES="41700-41899,42700-42899"\n' >"$d/global-unu-reserved-ports.sh"
  printf '%s\n' "$d"
}
run_check() { # <fixture> [env file]
  _GS_CRP_ENV_FILE="${2:-$1/env}" _GS_CRP_PORT_RANGE_FILE="$1/port_range" \
    _GS_CRP_RESERVED_FILE="$1/reserved" _GS_CRP_APPLY_SCRIPT="$1/global-unu-reserved-ports.sh" \
    bash "${CHECK}" 2>&1
}

# B1: every configured port reserved → silent, exit 0.
D="$(check_fixture "41700-41899,42700-42899")"
printf 'GLOBAL_STACK_LOCAL_HTTP_PORT_11700=41700:\nGLOBAL_STACK_MYSQL26_PORT_3306=42708:\n' >"$D/env"
OUT="$(run_check "$D")"
RC=$?
[[ $RC -eq 0 ]] && ok "B1a: fully reserved → exit 0" || ko "B1a: rc=$RC"
[[ -z "$OUT" ]] && ok "B1b: fully reserved → silent" || ko "B1b: output: $OUT"

# B2: nothing reserved → WARN naming each var and port, the fix, exit 0 (never blocks up).
D="$(check_fixture "")"
printf 'GLOBAL_STACK_LOCAL_HTTP_PORT_11700=41700:\nGLOBAL_STACK_MYSQL26_PORT_3306=42708:\n' >"$D/env"
OUT="$(run_check "$D")"
RC=$?
[[ $RC -eq 0 ]] && ok "B2a: unreserved → still exit 0 (non-fatal preflight)" || ko "B2a: rc=$RC"
grep -q 'GLOBAL_STACK_LOCAL_HTTP_PORT_11700=41700' <<<"$OUT" && grep -q 'GLOBAL_STACK_MYSQL26_PORT_3306=42708' <<<"$OUT" \
  && ok "B2b: WARN names every unreserved var=port" || ko "B2b: output: $OUT"
grep -q 'global-unu-reserved-ports.sh --apply' <<<"$OUT" && ok "B2c: WARN gives the fix command" || ko "B2c: output: $OUT"
grep -q "$D/env" <<<"$OUT" && ok "B2d: WARN names the env file it read" || ko "B2d: output: $OUT"
grep -q 'address already in use' <<<"$OUT" && ok "B2e: WARN says what it costs" || ko "B2e: output: $OUT"

# B3: partial reservation → only the uncovered port is named.
D="$(check_fixture "41700-41799")"
printf 'GLOBAL_STACK_A_PORT_1=41750:\nGLOBAL_STACK_B_PORT_2=41850:\n' >"$D/env"
OUT="$(run_check "$D")"
grep -q 'GLOBAL_STACK_B_PORT_2=41850' <<<"$OUT" && ! grep -q 'GLOBAL_STACK_A_PORT_1' <<<"$OUT" \
  && ok "B3: partial reservation → only the uncovered port" || ko "B3: output: $OUT"

# B4: ports outside the ephemeral range (80, 443, a bare 5000) are never named.
D="$(check_fixture "")"
printf 'GLOBAL_STACK_HTTP_PORT_8080=80:\nGLOBAL_STACK_HTTPS_PORT_8443=443:\nGLOBAL_STACK_REG_PORT_5000=5000\n' >"$D/env"
OUT="$(run_check "$D")"
[[ -z "$OUT" ]] && ok "B4: ports below the ephemeral range → silent" || ko "B4: output: $OUT"

# B5: the kernel's list syntax: singles and ranges, comma-separated.
D="$(check_fixture "41700,41702-41703")"
printf 'GLOBAL_STACK_A_PORT_1=41700:\nGLOBAL_STACK_B_PORT_2=41701:\nGLOBAL_STACK_C_PORT_3=41703:\n' >"$D/env"
OUT="$(run_check "$D")"
grep -q 'GLOBAL_STACK_B_PORT_2=41701' <<<"$OUT" && ! grep -qE 'GLOBAL_STACK_(A_PORT_1|C_PORT_3)' <<<"$OUT" \
  && ok "B5: single-port and range entries both honoured" || ko "B5: output: $OUT"

# B6: a HOST RANGE value (A-B:) is expanded — one uncovered port in it names the var.
D="$(check_fixture "42700-42760")"
printf 'GLOBAL_STACK_LOCALSTACK_LOCALSTACK_PORT_4510_4559=42731-42780:\n' >"$D/env"
OUT="$(run_check "$D")"
grep -q 'GLOBAL_STACK_LOCALSTACK_LOCALSTACK_PORT_4510_4559=42731-42780' <<<"$OUT" \
  && ok "B6a: host range partly unreserved → named" || ko "B6a: output: $OUT"
D="$(check_fixture "42700-42899")"
printf 'GLOBAL_STACK_LOCALSTACK_LOCALSTACK_PORT_4510_4559=42731-42780:\n' >"$D/env"
OUT="$(run_check "$D")"
[[ -z "$OUT" ]] && ok "B6b: host range fully reserved → silent" || ko "B6b: output: $OUT"

# B7: vacuity — an env file with no host-port value is reported, not passed as clean.
D="$(check_fixture "")"
printf 'GLOBAL_STACK_VERSION=2_0_0_local\nGLOBAL_STACK_EMPTY_PORT_1=\n' >"$D/env"
OUT="$(run_check "$D")"
RC=$?
grep -qi 'no host-port value' <<<"$OUT" && ok "B7a: zero ports found → said so" || ko "B7a: output: $OUT"
[[ $RC -eq 0 ]] && ok "B7b: zero ports → exit 0" || ko "B7b: rc=$RC"

# B8: unreadable kernel files → said so, exit 0.
D="$(check_fixture "")"
printf 'GLOBAL_STACK_A_PORT_1=41700:\n' >"$D/env"
OUT="$(_GS_CRP_ENV_FILE="$D/env" _GS_CRP_PORT_RANGE_FILE="$D/nope" _GS_CRP_RESERVED_FILE="$D/nope2" \
  _GS_CRP_APPLY_SCRIPT="$D/global-unu-reserved-ports.sh" bash "${CHECK}" 2>&1)"
RC=$?
grep -qi 'cannot read' <<<"$OUT" && [[ $RC -eq 0 ]] && ok "B8: unreadable /proc files → said so, exit 0" || ko "B8: rc=$RC: $OUT"

# B9: a port outside the ranges the apply script reserves gets a DIFFERENT fix:
# running the script would not cover it.
D="$(check_fixture "41700-41899,42700-42899")"
printf 'GLOBAL_STACK_ODD_PORT_1=50000:\n' >"$D/env"
OUT="$(run_check "$D")"
grep -q 'GLOBAL_STACK_ODD_PORT_1=50000' <<<"$OUT" && grep -qi 'outside the ranges' <<<"$OUT" \
  && ok "B9a: port outside the script's ranges → named with the extend-or-renumber fix" || ko "B9a: output: $OUT"
grep -q 'global-unu-reserved-ports.sh --apply' <<<"$OUT" && ko "B9b: told to run --apply, which would not cover it: $OUT" || ok "B9b: no misleading --apply for it"

# B10: comments, quotes and spaces around values; last definition wins.
D="$(check_fixture "41701")"
printf 'GLOBAL_STACK_A_PORT_1=41700:  # a note\nGLOBAL_STACK_B_PORT_2="41702:"\nGLOBAL_STACK_C_PORT_3=41709:\nGLOBAL_STACK_C_PORT_3=41701:\n' >"$D/env"
OUT="$(run_check "$D")"
grep -q 'GLOBAL_STACK_A_PORT_1=41700' <<<"$OUT" && grep -q 'GLOBAL_STACK_B_PORT_2=41702' <<<"$OUT" \
  && ok "B10a: commented and quoted values parsed" || ko "B10a: output: $OUT"
grep -q 'GLOBAL_STACK_C_PORT_3' <<<"$OUT" && ko "B10b: an overridden earlier definition was checked: $OUT" || ok "B10b: last definition wins"

# B11: the default env file resolves from the SCRIPT's location, not the cwd (a relative
# default would make the check vacuous from any other directory).
D="$(check_fixture "")"
if [[ -f "${REPO_ROOT}/.env.local" ]]; then WANT_ENV="${REPO_ROOT}/.env.local"; else WANT_ENV="${REPO_ROOT}/.env"; fi
OUT="$(cd / && _GS_CRP_PORT_RANGE_FILE="$D/port_range" _GS_CRP_RESERVED_FILE="$D/reserved" bash "${CHECK}" 2>&1)"
grep -qF -e "${WANT_ENV}" <<<"$OUT" && ok "B11: from cwd=/ it reads ${WANT_ENV}" || ko "B11: output: $OUT"

# B12: the real apply script's ranges are what the checker reads by default.
D="$(check_fixture "")"
printf 'GLOBAL_STACK_A_PORT_1=41700:\n' >"$D/env"
OUT="$(_GS_CRP_ENV_FILE="$D/env" _GS_CRP_PORT_RANGE_FILE="$D/port_range" _GS_CRP_RESERVED_FILE="$D/reserved" bash "${CHECK}" 2>&1)"
grep -q 'global-unu-reserved-ports.sh --apply' <<<"$OUT" && ok "B12: default apply script found, 41700 inside its ranges" || ko "B12: output: $OUT"

mode_ok B13 bin/check-reserved-ports.sh

section "C. wiring: Makefile and global-unu.sh"

MK="${REPO_ROOT}/Makefile"
for t in up up-build up-build-force-recreate; do
  if grep -qE "^${t}:.*[[:space:]]check-reserved-ports([[:space:]]|$)" "${MK}"; then ok "C1-${t}: '${t}' runs check-reserved-ports first"; else ko "C1-${t}: '${t}' lacks the check-reserved-ports prerequisite"; fi
done
grep -qE '^\.PHONY:.*check-reserved-ports' "${MK}" && ok "C2: check-reserved-ports is .PHONY" || ko "C2: not in the first .PHONY line"
grep -qE '^check-reserved-ports:' "${MK}" && grep -q 'bin/check-reserved-ports.sh' <<<"$(grep -A1 -E '^check-reserved-ports:' "${MK}")" \
  && ok "C3: target runs bin/check-reserved-ports.sh" || ko "C3: no check-reserved-ports target running the script"

# C4: the shipped global-unu.sh block, extracted by anchor (never by line number), run
# next to a stub sibling: it calls --apply, fails global-unu.sh on failure or absence.
UNU="${REPO_ROOT}/templates/shell/global-unu.sh"
HOOK="$(sed -n '/^# >>> gs-reserved-ports/,/^# <<< gs-reserved-ports/p' "${UNU}")"
if [[ "$(grep -c . <<<"${HOOK}")" -ge 4 ]]; then ok "C4-: block extracted"; else ko "C4-: no '# >>> gs-reserved-ports' block in global-unu.sh — every C4x is vacuous"; fi
D="$(newtmp)"
printf '%s\n' "${HOOK}" >"$D/global-unu.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >"%s/args"\nexit 0\n' "$D" >"$D/global-unu-reserved-ports.sh"
OUT="$(cd / && env -i PATH=/usr/bin:/bin bash "$D/global-unu.sh" 2>&1)"
RC=$?
[[ $RC -eq 0 && "$(cat "$D/args" 2>/dev/null)" == "--apply" ]] && ok "C4a: runs the sibling with --apply" || ko "C4a: rc=$RC args='$(cat "$D/args" 2>&1)': $OUT"
printf '#!/usr/bin/env bash\nexit 1\n' >"$D/global-unu-reserved-ports.sh"
OUT="$(cd / && env -i PATH=/usr/bin:/bin bash "$D/global-unu.sh" 2>&1)"
RC=$?
[[ $RC -ne 0 ]] && grep -q 'global-unu-reserved-ports.sh' <<<"$OUT" && ok "C4b: a failing sibling fails global-unu.sh, named" || ko "C4b: rc=$RC: $OUT"
rm -f "$D/global-unu-reserved-ports.sh"
OUT="$(cd / && env -i PATH=/usr/bin:/bin bash "$D/global-unu.sh" 2>&1)"
RC=$?
[[ $RC -ne 0 ]] && grep -q 'not found' <<<"$OUT" && ! grep -q 'reported a failure' <<<"$OUT" \
  && ok "C4c: a missing sibling fails global-unu.sh at its own check, named" || ko "C4c: rc=$RC: $OUT"
# C5: it runs BEFORE gs-unu-opt, so a failed multi-GB IDE download cannot skip it.
RP_LINE="$(grep -n '^# >>> gs-reserved-ports' "${UNU}" | cut -d: -f1)"
OPT_LINE="$(grep -n '^# >>> gs-unu-opt' "${UNU}" | cut -d: -f1)"
[[ -n "$RP_LINE" && -n "$OPT_LINE" && "$RP_LINE" -lt "$OPT_LINE" ]] && ok "C5: gs-reserved-ports runs before gs-unu-opt" || ko "C5: order rp=${RP_LINE:-none} opt=${OPT_LINE:-none}"

printf '\n'
if [[ $FAIL -eq 0 ]]; then
  printf '%bALL PASSED ✓ %d / %d%b\n' "${C_GREEN}" "$PASS" "$((PASS + FAIL))" "${C_RESET}"
  exit 0
fi
printf '%bFAILED ✗ %d / %d%b\n' "${C_RED}" "$FAIL" "$((PASS + FAIL))" "${C_RESET}"
for f in "${FAILURES[@]}"; do printf '  - %s\n' "$f"; done
exit 1
