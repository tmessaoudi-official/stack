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
MODE="$(git -C "${REPO_ROOT}" ls-files -s -- templates/shell/global-unu-reserved-ports.sh | cut -d' ' -f1)"
[[ "$MODE" == "100755" ]] && ok "A9: index mode 100755" || ko "A9: index mode '${MODE:-untracked}' (want 100755: git update-index --chmod=+x)"

printf '\n'
if [[ $FAIL -eq 0 ]]; then
  printf '%bALL PASSED ✓ %d / %d%b\n' "${C_GREEN}" "$PASS" "$((PASS + FAIL))" "${C_RESET}"
  exit 0
fi
printf '%bFAILED ✗ %d / %d%b\n' "${C_RED}" "$FAIL" "$((PASS + FAIL))" "${C_RESET}"
for f in "${FAILURES[@]}"; do printf '  - %s\n' "$f"; done
exit 1
