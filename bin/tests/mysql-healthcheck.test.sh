#!/usr/bin/env bash
# Tests that 01mysql26 is reported healthy only by the REAL server, and that
# 01mysql26 and 01mariadb13 keep the patient window a network check needs.
# Run: bash bin/tests/mysql-healthcheck.test.sh   (~30 s; needs docker + the built 01mysql26 image)
#
# The image's entrypoint runs the init scripts against a TEMPORARY server started
# with networking off (socket only). For the MySQL client `-h localhost` MEANS that
# socket, so `mysqladmin ping -h localhost` passed against the temp server and the
# container could read healthy before the real server existed — the false positive
# 01postgres19 had on 2026-09-28 (probed 2026-11-28: rc 0 during init).
# Fix: a TCP host (-h 127.0.0.1), plus the stack's patient window, because a TCP
# check fails for the WHOLE init and the old window (30 s + 5 x 10 s) would mark
# the container UNHEALTHY whenever init outlasts it. Init took 16 s on an idle host
# (2026-11-28); under cold-start load it is unmeasured for MySQL — Postgres needed
# about 4 min on 2026-09-28, which is the reason given for its own patient window.
# 01mariadb13's `healthcheck.sh --connect` already needs a network connection (it
# failed during init in the same probe); it had the same short window.
#
# SECRETS: the resolved healthcheck carries the database password (-p…). The full
# command is never printed: every message goes through hide_secret, and the init
# script that holds it lives in a temp dir removed on exit.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
MYSQL_SVC="01mysql26"
MARIADB_SVC="01mariadb13"

TMP_DIR="$(mktemp -d)"
PROBE_NAME="gs-mysql-healthcheck-test-$$"
# shellcheck disable=SC2329  # invoked by the EXIT trap below
cleanup() {
  docker rm -f -v "${PROBE_NAME}" >/dev/null 2>&1 || true
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

PASS=0
FAIL=0
FAILURES=()

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_GREEN=$'\033[32m' C_RED=$'\033[31m' C_BOLD=$'\033[1m' C_RESET=$'\033[0m'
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
# The password argument of a mysql client command line, in either spelling.
hide_secret() { sed -E 's/(^| )-p[^ ]*/\1-p<hidden>/g; s/--password=[^ ]*/--password=<hidden>/g' <<<"$1"; }

# ── Preflight: a missing tool or env file must ABORT, never pass vacuously. ──
for _tool in docker jq; do
  command -v "${_tool}" >/dev/null 2>&1 || {
    printf '\n  %s is not installed — every case below would be vacuous.\n\n' "${_tool}"
    exit 1
  }
done
[[ -f "${REPO_ROOT}/.env.local" ]] || {
  printf '\n  .env.local is missing — make up resolves from it, so this suite has nothing to check.\n\n'
  exit 1
}

# Resolved from a CLEAN environment: compose prefers the shell's variables over
# --env-file, and an interactive /stack shell carries its own copy of .env.local.
# Only the keys under test leave the pipe.
cfg_json="$(cd "${REPO_ROOT}" && env -i HOME="${HOME}" PATH="${PATH}" \
  docker compose --env-file .env.local config --format json 2>/dev/null \
  | jq -c --arg m "${MYSQL_SVC}" --arg d "${MARIADB_SVC}" '.name as $p | {
      mysql: (.services[$m] | if . == null then null else {
        healthcheck, image: (.image // ($p + "-" + $m))} end),
      mariadb: (.services[$d] | if . == null then null else {healthcheck} end)
    }')"
for _svc in mysql mariadb; do
  [[ -n "${cfg_json}" && "$(jq -r --arg k "${_svc}" '.[$k].healthcheck.test[1] // ""' <<<"${cfg_json}")" != "" ]] || {
    printf '\n  could not resolve the %s healthcheck from docker compose config — nothing to check.\n' "${_svc}"
    printf '  (is the service in COMPOSE_FILE of .env.local?)\n\n'
    exit 1
  }
done

# window_ok <key> — the stack's patient window: start_period 24h, retries >= 99999.
window_of() { jq -r --arg k "$1" '"start_period=\(.[$k].healthcheck.start_period // "") retries=\(.[$k].healthcheck.retries // 0)"' <<<"${cfg_json}"; }
window_ok() {
  local sp rt
  sp="$(jq -r --arg k "$1" '.[$k].healthcheck.start_period // ""' <<<"${cfg_json}")"
  rt="$(jq -r --arg k "$1" '.[$k].healthcheck.retries // 0' <<<"${cfg_json}")"
  [[ "${sp}" == "24h0m0s" && "${rt}" -ge 99999 ]]
}

printf '%b1. Resolved healthchecks%b\n' "${C_BOLD}" "${C_RESET}"

check_cmd="$(jq -r '.mysql.healthcheck.test[1] // ""' <<<"${cfg_json}")"
# The command after the elapsed wrapper's service argument: what docker really runs.
probe_cmd="${check_cmd#*" ${MYSQL_SVC} "}"
shown_cmd="$(hide_secret "${probe_cmd}")"
if [[ "${probe_cmd}" == "mysqladmin ping"* ]]; then
  ok "1a: ${MYSQL_SVC} healthcheck runs mysqladmin ping through the elapsed wrapper"
else
  ko "1a: ${MYSQL_SVC} healthcheck no longer ends in 'mysqladmin ping …' — got: ${shown_cmd}"
fi

# `-h localhost` is NOT a TCP host for the MySQL client: it selects the Unix socket.
# Any other -h value, or an explicit --protocol=tcp, forces a network connection.
host=""
[[ " ${probe_cmd} " =~ \ -h\ ([^ ]+)\  ]] && host="${BASH_REMATCH[1]}"
if [[ "${probe_cmd,,}" == *"--protocol=tcp"* || (-n "${host}" && "${host}" != "localhost") ]]; then
  ok "1b: mysqladmin connects over TCP (-h ${host:-<none>}), so the socket-only init server cannot pass it"
else
  ko "1b: mysqladmin uses the Unix socket (-h ${host:-<none>}; 'localhost' means the socket) — it passes against the init temp server: ${shown_cmd}"
fi

if window_ok mysql; then
  ok "1c: ${MYSQL_SVC} has the patient window (start_period 24h, retries >= 99999), the stack norm"
else
  ko "1c: ${MYSQL_SVC} window too short for a TCP check across init: $(window_of mysql)"
fi

# STATIC only: that this check fails during init was observed by hand on 2026-11-28
# (rc 1 during init, rc 0 after), not by a case in this suite.
mariadb_cmd="$(jq -r '.mariadb.healthcheck.test[1] // ""' <<<"${cfg_json}")"
mariadb_probe="${mariadb_cmd#*" ${MARIADB_SVC} "}"
if [[ "${mariadb_probe}" == "healthcheck.sh "* && " ${mariadb_probe} " == *" --connect "* ]]; then
  ok "1d: ${MARIADB_SVC} healthcheck keeps 'healthcheck.sh --connect' (a network connection, not the socket)"
else
  ko "1d: ${MARIADB_SVC} healthcheck lost 'healthcheck.sh … --connect' — got: $(hide_secret "${mariadb_probe}")"
fi

if window_ok mariadb; then
  ok "1e: ${MARIADB_SVC} has the patient window (start_period 24h, retries >= 99999), the stack norm"
else
  ko "1e: ${MARIADB_SVC} window too short for a network check across init: $(window_of mariadb)"
fi

# ── 2. Behaviour: run the SHIPPED check against a real init, in a throwaway
#    container with an anonymous volume — the stack's own volume is never used. ──
printf '\n%b2. The shipped check against a real init (throwaway container)%b\n' "${C_BOLD}" "${C_RESET}"

image="$(jq -r '.mysql.image // ""' <<<"${cfg_json}")"
if [[ -z "${image}" ]] || ! docker image inspect "${image}" >/dev/null 2>&1; then
  printf '\n  image %s is not built — the behavioural half cannot run.\n\n' "${image:-<none>}"
  exit 1
fi
[[ "${probe_cmd}" == "mysqladmin ping"* ]] || probe_cmd="mysqladmin ping -h localhost"

mkdir -p "${TMP_DIR}/initdb"
# Sourced by the entrypoint while the temp server is up: every status is captured,
# never left to abort. The second ping is the CONTROL: it goes through the socket,
# so rc 0 proves the temp server WAS up when the shipped check ran — without it a
# check that fails for any reason at all would read as the guarantee holding.
cat >"${TMP_DIR}/initdb/00-probe.sh" <<EOF
rc=0; ${probe_cmd} >/dev/null 2>&1 || rc=\$?
echo "PROBE shipped_during_init_rc=\${rc}"
rc=0; mysqladmin ping -h localhost >/dev/null 2>&1 || rc=\$?
echo "PROBE socket_during_init_rc=\${rc}"
EOF
chmod 644 "${TMP_DIR}/initdb/00-probe.sh"

docker run -d --name "${PROBE_NAME}" \
  -e MYSQL_ROOT_PASSWORD=probe -e MYSQL_USER=probe -e MYSQL_PASSWORD=probe -e MYSQL_DATABASE=probe \
  -v "${TMP_DIR}/initdb:/docker-entrypoint-initdb.d:ro" \
  "${image}" mysqld >/dev/null

init_done=0
deadline=$((SECONDS + 240))
while ((SECONDS < deadline)); do
  if docker logs "${PROBE_NAME}" 2>&1 | grep -q -e 'MySQL init process done'; then
    init_done=1
    break
  fi
  sleep 1
done

if ((init_done == 0)); then
  ko "2a: throwaway init never completed within 240 s — log tail: $(docker logs --tail 5 "${PROBE_NAME}" 2>&1 | tr '\n' ' ')"
else
  shipped="$(docker logs "${PROBE_NAME}" 2>&1 | sed -n 's/^PROBE shipped_during_init_rc=//p')"
  control="$(docker logs "${PROBE_NAME}" 2>&1 | sed -n 's/^PROBE socket_during_init_rc=//p')"
  if [[ -z "${shipped}" ]]; then
    ko "2a: the probe init script never ran (no PROBE line) — nothing was tested"
  elif [[ "${shipped}" != 0 ]]; then
    ok "2a: the shipped check FAILS against the init temp server (rc=${shipped})"
  else
    ko "2a: the shipped check PASSES against the init temp server — it would mark MySQL healthy too early"
  fi

  if [[ "${control}" == 0 ]]; then
    ok "2b: control — a socket ping passed in the same init script, so the temp server was up when 2a ran"
  else
    ko "2b: control — the socket ping did not pass during init (rc='${control}'): 2a proves nothing"
  fi

  real_ok=0
  deadline=$((SECONDS + 90))
  while ((SECONDS < deadline)); do
    # shellcheck disable=SC2086  # the shipped check is a command line: split on purpose
    if docker exec "${PROBE_NAME}" ${probe_cmd} >/dev/null 2>&1; then
      real_ok=1
      break
    fi
    sleep 1
  done
  if ((real_ok == 1)); then
    ok "2c: the shipped check PASSES once the real server is up"
  else
    ko "2c: the shipped check never passed against the real server within 90 s"
  fi
fi

printf '\n'
if ((FAIL == 0)); then
  printf '  %bALL PASSED%b   ✓ %d / %d\n' "${C_GREEN}" "${C_RESET}" "${PASS}" "$((PASS + FAIL))"
  exit 0
fi
printf '  %bFAILURES%b      ✓ %d passed   ✗ %d failed   (%d total)\n' "${C_RED}" "${C_RESET}" "${PASS}" "${FAIL}" "$((PASS + FAIL))"
for f in "${FAILURES[@]}"; do printf '    • %s\n' "${f}"; done
exit 1
