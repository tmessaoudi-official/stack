#!/usr/bin/env bash
# global-unu-reserved-ports.sh — keep the stack's host ports out of the kernel's
# ephemeral (source-port) allocation. Plan: /stack/docs/plans/reserved-ports.plan.md
#
#   global-unu-reserved-ports.sh [--check | --apply]
#
# --check  (default) report whether the sysctl.d file is in place and the live value
#          matches; writes nothing, needs no sudo. Exit 0 = in place, 1 = not.
# --apply  write /etc/sysctl.d/60-global-stack-reserved-ports.conf when its content
#          differs, load ONLY that file (sysctl -p <file>, never --system), read the
#          live value back. global-unu.sh runs it with --apply.
#
# Why: Linux hands out outbound source ports from ip_local_port_range (32768-60999 by
# default), and every stack host port (41700-41899 LOCAL, 42700-42899 standard) sits
# inside it. On 2026-12-11 an unrelated process's HTTPS socket got 41700, 01caddy could
# not bind it ("address already in use"), and `up` left 30 services `Created`.
# ip_local_reserved_ports removes a port from automatic assignment only: an explicit
# bind (docker publishing the port) still works. The one sysctl covers IPv4 and IPv6.
#
# Rollback: sudo rm /etc/sysctl.d/60-global-stack-reserved-ports.conf &&
#           sudo sysctl -w net.ipv4.ip_local_reserved_ports=
#
# Test seams: GS_RP_CONF, GS_RP_PROC, GS_RP_SYSCTL_DIRS, GS_RP_SUDO, GS_RP_SYSCTL.
# Tests: bin/tests/check-reserved-ports.test.sh § A. The preflight that WARNs on a
# machine without it: bin/check-reserved-ports.sh (reads _GS_RP_RANGES below).
set -euo pipefail

# The ranges this script reserves. bin/check-reserved-ports.sh reads this line to tell
# "run this script" apart from "this port is outside what the script reserves".
_GS_RP_RANGES="41700-41899,42700-42899"

GS_RP_CONF="${GS_RP_CONF:-/etc/sysctl.d/60-global-stack-reserved-ports.conf}"
GS_RP_PROC="${GS_RP_PROC:-/proc/sys/net/ipv4/ip_local_reserved_ports}"
GS_RP_SYSCTL_DIRS="${GS_RP_SYSCTL_DIRS:-/etc/sysctl.conf /etc/sysctl.d /run/sysctl.d /usr/local/lib/sysctl.d /usr/lib/sysctl.d /lib/sysctl.d}"
GS_RP_SUDO="${GS_RP_SUDO:-sudo}"
GS_RP_SYSCTL="${GS_RP_SYSCTL:-sysctl}"

_gs_rp_usage() {
  sed -n '4,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

_gs_rp_desired() {
  printf '%s\n' \
    "# Written by /stack/templates/shell/global-unu-reserved-ports.sh — do not edit by hand." \
    "# Keeps the global stack's host ports out of the kernel's ephemeral source-port" \
    "# allocation (docs/plans/reserved-ports.plan.md). Remove this file to undo." \
    "net.ipv4.ip_local_reserved_ports = ${_GS_RP_RANGES}"
}

_gs_rp_live() {
  cat "${GS_RP_PROC}" 2>/dev/null | tr -d '[:space:]'
}

# Every other sysctl file that sets the same key: at boot the last one applied wins,
# so a competitor can silently undo this reservation.
_gs_rp_competitors() {
  local entry f
  for entry in ${GS_RP_SYSCTL_DIRS}; do
    if [[ -d "${entry}" ]]; then
      for f in "${entry}"/*.conf; do
        [[ -f "${f}" && "$(readlink -f "${f}")" != "$(readlink -f "${GS_RP_CONF}" 2>/dev/null || printf '%s' "${GS_RP_CONF}")" ]] || continue
        grep -qE '^[[:space:]]*net\.ipv4\.ip_local_reserved_ports[[:space:]]*=' "${f}" && printf '%s\n' "${f}"
      done
    elif [[ -f "${entry}" ]]; then
      grep -qE '^[[:space:]]*net\.ipv4\.ip_local_reserved_ports[[:space:]]*=' "${entry}" && printf '%s\n' "${entry}"
    fi
  done
  return 0
}

_gs_rp_warn_competitors() {
  local c
  while IFS= read -r c; do
    [[ -n "${c}" ]] || continue
    printf 'WARN: %s also sets net.ipv4.ip_local_reserved_ports — whichever loads last at boot wins; merge its ports into %s or remove it.\n' "${c}" "${GS_RP_CONF}" >&2
  done < <(_gs_rp_competitors)
}

_gs_rp_conf_current() {
  [[ -f "${GS_RP_CONF}" ]] && cmp -s "${GS_RP_CONF}" <(_gs_rp_desired)
}

_gs_rp_check() {
  local live
  live="$(_gs_rp_live)"
  _gs_rp_warn_competitors
  if _gs_rp_conf_current && [[ "${live}" == "${_GS_RP_RANGES}" ]]; then
    printf 'reserved ports in place: %s (live value %s)\n' "${GS_RP_CONF}" "${live}"
    return 0
  fi
  _gs_rp_conf_current || printf 'NOT in place: %s is missing or differs from the wanted content.\n' "${GS_RP_CONF}"
  [[ "${live}" == "${_GS_RP_RANGES}" ]] || printf 'NOT reserved: live value is "%s", want "%s".\n' "${live}" "${_GS_RP_RANGES}"
  printf 'Fix: %s --apply\n' "${BASH_SOURCE[0]}"
  return 1
}

_gs_rp_apply() {
  local tmp live
  if _gs_rp_conf_current; then
    printf '%s already has the wanted content — not rewritten.\n' "${GS_RP_CONF}"
  else
    tmp="$(mktemp)"
    # shellcheck disable=SC2064 # expand now: the path is fixed for this run
    trap "rm -f '${tmp}'" EXIT
    _gs_rp_desired >"${tmp}"
    if ! "${GS_RP_SUDO}" install -m 0644 "${tmp}" "${GS_RP_CONF}"; then
      printf 'FAILED: could not write %s (sudo refused or the directory is missing).\n' "${GS_RP_CONF}" >&2
      return 1
    fi
    printf 'wrote %s\n' "${GS_RP_CONF}"
  fi
  if ! "${GS_RP_SUDO}" "${GS_RP_SYSCTL}" -p "${GS_RP_CONF}"; then
    printf 'FAILED: sysctl -p %s\n' "${GS_RP_CONF}" >&2
    return 1
  fi
  _gs_rp_warn_competitors
  live="$(_gs_rp_live)"
  if [[ "${live}" != "${_GS_RP_RANGES}" ]]; then
    printf 'FAILED: read back the live value "%s" from %s, want "%s".\n' "${live}" "${GS_RP_PROC}" "${_GS_RP_RANGES}" >&2
    return 1
  fi
  printf 'reserved ports live: %s\n' "${live}"
}

case "${1:---check}" in
  --check) _gs_rp_check ;;
  --apply) _gs_rp_apply ;;
  -h | --help) _gs_rp_usage ;;
  *)
    printf 'unknown argument: %s\n\n' "$1" >&2
    _gs_rp_usage >&2
    exit 2
    ;;
esac
