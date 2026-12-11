#!/usr/bin/env bash
# check-reserved-ports.sh — non-fatal host-side preflight of `make up`, `up-build` and
# `up-build-force-recreate` (docs/plans/reserved-ports.plan.md).
#
# Every host port the active env file publishes (GLOBAL_STACK_*PORT*=<n>[:] or
# <a>-<b>[:]) that lies inside the kernel's ephemeral range (ip_local_port_range) and
# is NOT in ip_local_reserved_ports can be handed to any program as an outbound SOURCE
# port. While that connection lives, docker cannot bind the port and `up` fails with
# "address already in use", leaving every later service `Created` (2026-12-11: an
# HTTPS socket of an MCP server held 41700, 01caddy failed, 30 services stayed down).
# The fix is templates/shell/global-unu-reserved-ports.sh --apply (global-unu.sh runs
# it); a port outside the ranges that script reserves gets a different fix, because
# running the script would not cover it.
#
# "Active" env file = .env.local when it exists, else .env — what `make up` reads.
# Defaults resolve from THIS script's location, never from $PWD: a relative default
# would make the check vacuous from any other cwd (the check-image-versions.sh defect).
# A run that examined nothing says so instead of passing for a clean one.
#
# Contract: READ-ONLY and ALWAYS exits 0. It must never block `make up` (the Makefile
# also calls it with `|| true` as a second guard).
#
# Test seams: _GS_CRP_ENV_FILE, _GS_CRP_PORT_RANGE_FILE, _GS_CRP_RESERVED_FILE,
# _GS_CRP_APPLY_SCRIPT. Tests: bin/tests/check-reserved-ports.test.sh § B.

set -eEuo pipefail

_GS_CRP_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_GS_CRP_REPO_ROOT="$(cd "${_GS_CRP_SCRIPT_DIR}/.." && pwd)"

if [[ -z "${_GS_CRP_ENV_FILE:-}" ]]; then
  if [[ -f "${_GS_CRP_REPO_ROOT}/.env.local" ]]; then
    _GS_CRP_ENV_FILE="${_GS_CRP_REPO_ROOT}/.env.local"
  else
    _GS_CRP_ENV_FILE="${_GS_CRP_REPO_ROOT}/.env"
  fi
fi
_GS_CRP_PORT_RANGE_FILE="${_GS_CRP_PORT_RANGE_FILE:-/proc/sys/net/ipv4/ip_local_port_range}"
_GS_CRP_RESERVED_FILE="${_GS_CRP_RESERVED_FILE:-/proc/sys/net/ipv4/ip_local_reserved_ports}"
_GS_CRP_APPLY_SCRIPT="${_GS_CRP_APPLY_SCRIPT:-${_GS_CRP_REPO_ROOT}/templates/shell/global-unu-reserved-ports.sh}"

# NO_COLOR (no-color.org); color only when stderr is a terminal.
if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
  _GS_CRP_YELLOW=$'\033[33m'
  _GS_CRP_RESET=$'\033[0m'
else
  _GS_CRP_YELLOW=''
  _GS_CRP_RESET=''
fi

_gs_crp_warn() {
  printf '%sWARN%s (check-reserved-ports): %s\n' "${_GS_CRP_YELLOW}" "${_GS_CRP_RESET}" "$1" >&2
}

if [[ ! -r "${_GS_CRP_ENV_FILE}" ]]; then
  _gs_crp_warn "cannot read ${_GS_CRP_ENV_FILE} — host-port reservation not checked."
  exit 0
fi
if ! read -r _gs_crp_lo _gs_crp_hi <"${_GS_CRP_PORT_RANGE_FILE}" 2>/dev/null || [[ ! "${_gs_crp_lo:-}" =~ ^[0-9]+$ || ! "${_gs_crp_hi:-}" =~ ^[0-9]+$ ]]; then
  _gs_crp_warn "cannot read the ephemeral port range from ${_GS_CRP_PORT_RANGE_FILE} — host-port reservation not checked."
  exit 0
fi
if [[ ! -r "${_GS_CRP_RESERVED_FILE}" ]]; then
  _gs_crp_warn "cannot read ${_GS_CRP_RESERVED_FILE} — host-port reservation not checked."
  exit 0
fi
_gs_crp_reserved="$(tr -d '[:space:]' <"${_GS_CRP_RESERVED_FILE}")"
# The ranges the apply script reserves (its _GS_RP_RANGES line). Unknown → every
# finding gets the --apply fix, which is the common case.
_gs_crp_apply_ranges="$(sed -n 's/^_GS_RP_RANGES="\([0-9,-]*\)"$/\1/p' "${_GS_CRP_APPLY_SCRIPT}" 2>/dev/null | head -n1 || true)"

# Prints "count\t<n>" (ports parsed), then one "apply|outside\tVAR=VALUE" per finding.
_gs_crp_scan() {
  awk -v lo="${_gs_crp_lo}" -v hi="${_gs_crp_hi}" -v res="${_gs_crp_reserved}" -v app="${_gs_crp_apply_ranges}" '
    function load(list, a_lo, a_hi,    n, i, parts, ab) {
      n = split(list, parts, ",")
      for (i = 1; i <= n; i++) {
        if (parts[i] == "") continue
        split(parts[i], ab, "-")
        a_lo[i] = ab[1] + 0
        a_hi[i] = (ab[2] == "" ? ab[1] : ab[2]) + 0
      }
      return n
    }
    function inlist(p, n, a_lo, a_hi,    i) {
      for (i = 1; i <= n; i++) if ((i in a_lo) && p >= a_lo[i] && p <= a_hi[i]) return 1
      return 0
    }
    BEGIN { nres = load(res, rlo, rhi); napp = load(app, alo, ahi) }
    /^GLOBAL_STACK_[A-Z0-9_]*PORT[A-Z0-9_]*=/ {
      key = substr($0, 1, index($0, "=") - 1)
      val = substr($0, index($0, "=") + 1)
      sub(/[ \t]+#.*$/, "", val)
      gsub(/^[ \t]+|[ \t]+$/, "", val)
      gsub(/^["\047]|["\047]$/, "", val)
      if (!(key in seen)) order[++nk] = key
      seen[key] = 1
      value[key] = val
    }
    END {
      count = 0
      for (k = 1; k <= nk; k++) {
        key = order[k]; val = value[key]
        if (val !~ /^[0-9]+(-[0-9]+)?:?$/) continue
        v = val; sub(/:$/, "", v)
        split(v, ab, "-"); plo = ab[1] + 0; phi = (ab[2] == "" ? ab[1] : ab[2]) + 0
        count++
        bad = 0; outside = 0
        for (p = plo; p <= phi; p++) {
          if (p < lo || p > hi || inlist(p, nres, rlo, rhi)) continue
          bad = 1
          if (napp > 0 && !inlist(p, napp, alo, ahi)) outside = 1
        }
        if (bad) out[++nout] = (outside ? "outside" : "apply") "\t" key "=" val
      }
      print "count\t" count
      for (i = 1; i <= nout; i++) print out[i]
    }
  ' "${_GS_CRP_ENV_FILE}"
}

_gs_crp_out="$(_gs_crp_scan)"
_gs_crp_count="$(sed -n 's/^count\t//p' <<<"${_gs_crp_out}")"
if [[ "${_gs_crp_count:-0}" -eq 0 ]]; then
  _gs_crp_warn "no host-port value (GLOBAL_STACK_*PORT*=<n>) found in ${_GS_CRP_ENV_FILE} — nothing checked."
  exit 0
fi
_gs_crp_apply="$(sed -n 's/^apply\t/  /p' <<<"${_gs_crp_out}")"
_gs_crp_outside="$(sed -n 's/^outside\t/  /p' <<<"${_gs_crp_out}")"

if [[ -n "${_gs_crp_apply}" ]]; then
  _gs_crp_warn "$(grep -c . <<<"${_gs_crp_apply}") host port value(s) in ${_GS_CRP_ENV_FILE} sit in the kernel's ephemeral range ${_gs_crp_lo}-${_gs_crp_hi} and are not in ip_local_reserved_ports (now: \"${_gs_crp_reserved:-none}\"). Any program's outbound connection can take one as its source port; docker then fails with \"address already in use\" and \`up\` leaves the rest of the stack Created:"
  printf '%s\n' "${_gs_crp_apply}" >&2
  printf '  Fix: bash %s --apply   (needs sudo; global-unu.sh runs it)\n' "${_GS_CRP_APPLY_SCRIPT}" >&2
fi
if [[ -n "${_gs_crp_outside}" ]]; then
  _gs_crp_warn "$(grep -c . <<<"${_gs_crp_outside}") host port value(s) in ${_GS_CRP_ENV_FILE} sit in the kernel's ephemeral range ${_gs_crp_lo}-${_gs_crp_hi}, are not reserved, and lie outside the ranges the reservation script covers (${_gs_crp_apply_ranges}):"
  printf '%s\n' "${_gs_crp_outside}" >&2
  printf '  Fix: move the port into %s, or add its range to _GS_RP_RANGES in %s and run that script again.\n' "${_gs_crp_apply_ranges}" "${_GS_CRP_APPLY_SCRIPT}" >&2
fi
exit 0
