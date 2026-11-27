#!/usr/bin/env bash
# Tests for bin/env-installed.sh — pinned (.env.local, resolved like compose) vs installed
# (tools/versions markers + artifacts). Offline: every input is a fixture passed through the
# --compose-json / --dotenv / --states / --tools-dir seams; the gate-site coverage section reads
# the REAL start scripts (--code-root = the repo) so a new gs_version_gate site the checker does
# not understand reds here (docs/plans/installed-vs-pinned.plan.md, Part 3).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
SUT="${REPO_ROOT}/bin/env-installed.sh"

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
check() { # $1=name, rest = command
  local _n="$1"
  shift
  if "$@"; then ok "${_n}"; else ko "${_n}"; fi
}
section() { printf '\n%b── %s ──%b\n' "${C_BOLD}" "$1" "${C_RESET}"; }

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

# ── fixture builder ────────────────────────────────────────────────────────────
# One PHP 8.6 setup service (03php8-6, token php.8.6) with two slots, one node service,
# and a code root holding ONE tool gate site (go). Each case mutates a copy.
fx_new() { # $1 = case dir
  local d="$1"
  mkdir -p "${d}/tools/versions" "${d}/tools/errors" "${d}/tools/successes" \
    "${d}/tools/phpbrew/php/php-8.6.0/lib/php/extensions/no-debug-non-zts-20250926" \
    "${d}/tools/nvm/versions/node/v24.1.0" \
    "${d}/code/docker/config/dist/bin/base-bin" "${d}/code/docker/images"
  cat >"${d}/compose.json" <<'EOF'
{"name":"gs","services":{
 "03php8-6":{"environment":{"PHPBREW_MODE":"setup","PHP_VERSION_AS":"8.6","PHP_VERSION_NAME":"php-8.6.0",
   "GLOBAL_STACK_ERROR_TOKEN":"php.8.6",
   "PHP_CONFIG_PACKAGE_04_GD_NAME":"gd","PHP_INSTALL_PACKAGE_04_GD_VERSION":"latest",
   "PHP_CONFIG_PACKAGE_20_PECL_HTTP_NAME":"https://github.com/m6w6/ext-http","PHP_INSTALL_PACKAGE_20_PECL_HTTP_VERSION":"4.3.0",
   "PHP_CONFIG_PACKAGE_26_SWOOLE_NAME":"swoole","PHP_INSTALL_PACKAGE_26_SWOOLE_VERSION":"",
   "PHP_CONFIG_PACKAGE_27_DUMMY_NAME":"dummy","PHP_INSTALL_PACKAGE_27_DUMMY_VERSION":"1.0"}},
 "03node24":{"environment":{"NVM_MODE":"setup","NODE_VERSION_AS":"24","NODE_VERSION":"v24.1.0",
   "GLOBAL_STACK_ERROR_TOKEN":"node.24"}},
 "00base":{"environment":{"GLOBAL_STACK_GO_VERSION":"1.27.4","GLOBAL_STACK_ERROR_TOKEN":"base"}}
}}
EOF
  printf 'GLOBAL_STACK_GO_VERSION=1.27.4\n' >"${d}/dotenv"
  printf '03php8-6\th1\th1\trunning\n03node24\th2\th2\trunning\n00base\th3\th3\trunning\n' >"${d}/states"
  printf 'php-8.6.0\n' >"${d}/tools/versions/php.8.6"
  printf 'latest\n' >"${d}/tools/versions/php.8.6.pkg.04_gd"
  printf '4.3.0\n' >"${d}/tools/versions/php.8.6.pkg.20_pecl_http"
  printf 'v24.1.0\n' >"${d}/tools/versions/node.24"
  printf '1.27.4\n' >"${d}/tools/versions/base.go"
  : >"${d}/tools/phpbrew/php/php-8.6.0/lib/php/extensions/no-debug-non-zts-20250926/gd.so"
  : >"${d}/tools/phpbrew/php/php-8.6.0/lib/php/extensions/no-debug-non-zts-20250926/http.so"
  : >"${d}/tools/successes/php.8.6"
  : >"${d}/tools/successes/node.24"
  : >"${d}/tools/successes/base"
  # shellcheck disable=SC2016 # the gate line is code text, not expanded here
  printf '%s\n' '_go_gate="$(gs_version_gate "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/base.go" "${GLOBAL_STACK_GO_VERSION}" "base.go")"' \
    >"${d}/code/docker/config/dist/bin/base-bin/global-stack-base-install-go.sh"
}
fx_run() { # $1 = case dir, rest = extra flags; prints JSON rows, sets RC
  local d="$1"
  shift
  OUT="$(bash "${SUT}" --format=json --compose-json="${d}/compose.json" --dotenv="${d}/dotenv" \
    --states="${d}/states" --tools-dir="${d}/tools" --code-root="${d}/code" "$@" 2>"${d}/stderr")"
  RC=$?
}
status_of() { # $1 = marker → its status in $OUT
  jq -r --arg m "$1" '[.rows[] | select(.marker == $m) | .status] | join(",")' <<<"${OUT}" 2>/dev/null
}

# ── §1 baseline: everything installed → all OK, exit 0 ──────────────────────────
section "§1 baseline"
D="${TMP}/c1"
fx_new "${D}"
fx_run "${D}"
check "1a: exit 0 when everything is installed" test "${RC}" = 0
for m in php.8.6 php.8.6.pkg.04_gd php.8.6.pkg.20_pecl_http node.24 base.go; do
  check "1b: ${m} OK" test "$(status_of "${m}")" = "OK"
done
check "1c: an emptied slot (26_swoole) and a dummy slot (27_dummy) produce no row" \
  test "$(jq '[.rows[] | select(.marker | test("swoole|dummy"))] | length' <<<"${OUT}")" = 0

check "1d: every marker file is exactly one row (none dropped, none doubled)" \
  test "$(jq '[.rows[] | select(.installed != null) | .marker] | (length == (unique | length)) and length == 5' <<<"${OUT}")" = true

# ── §2 BROKEN: marker == pin, artifact missing ───────────────────────────────────
section "§2 BROKEN"
D="${TMP}/c2"
fx_new "${D}"
rm "${D}/tools/phpbrew/php/php-8.6.0/lib/php/extensions/no-debug-non-zts-20250926/gd.so"
fx_run "${D}"
check "2a: slot marker == pin but no gd.so → BROKEN" test "$(status_of php.8.6.pkg.04_gd)" = "BROKEN"
check "2b: BROKEN exits 1" test "${RC}" = 1
D="${TMP}/c2b"
fx_new "${D}"
rm "${D}/tools/phpbrew/php/php-8.6.0/lib/php/extensions/no-debug-non-zts-20250926/http.so"
fx_run "${D}"
check "2c: pecl_http slot is checked against http.so" test "$(status_of php.8.6.pkg.20_pecl_http)" = "BROKEN"
D="${TMP}/c2c"
fx_new "${D}"
rm -rf "${D}/tools/nvm/versions/node/v24.1.0"
fx_run "${D}"
check "2d: runtime marker == pin but no node dir → BROKEN" test "$(status_of node.24)" = "BROKEN"

# ── §3 pending: pin moved; hash decides RECREATE vs RESTART ──────────────────────
section "§3 pending"
D="${TMP}/c3"
fx_new "${D}"
jq '.services["03php8-6"].environment.PHP_INSTALL_PACKAGE_04_GD_VERSION = "2.0"' "${D}/compose.json" >"${D}/c" && mv "${D}/c" "${D}/compose.json"
printf '03php8-6\tNEW\tOLD\trunning\n03node24\th2\th2\trunning\n00base\th3\th3\trunning\n' >"${D}/states"
fx_run "${D}"
check "3a: pin != marker and config-hash != container label → PENDING-RECREATE" \
  test "$(status_of php.8.6.pkg.04_gd)" = "PENDING-RECREATE"
check "3b: its action is make up" \
  test "$(jq -r '.rows[] | select(.marker=="php.8.6.pkg.04_gd") | .action' <<<"${OUT}")" = "make up"
check "3c: pending alone exits 0" test "${RC}" = 0
printf '03php8-6\th1\th1\trunning\n03node24\th2\th2\trunning\n00base\th3\th3\trunning\n' >"${D}/states"
fx_run "${D}"
check "3d: pin != marker, hash equal → PENDING-RESTART" test "$(status_of php.8.6.pkg.04_gd)" = "PENDING-RESTART"
rm "${D}/tools/successes/php.8.6"
fx_run "${D}"
check "3e: running without its success token → INSTALLING, not PENDING" \
  test "$(status_of php.8.6.pkg.04_gd)" = "INSTALLING"
: >"${D}/tools/errors/php.8.6"
fx_run "${D}"
check "3f: error token present → FAILED" test "$(status_of php.8.6.pkg.04_gd)" = "FAILED"
check "3g: FAILED exits 1" test "${RC}" = 1

# ── §4 MISSING / ORPHAN / CONFLICT / resolved prefix ─────────────────────────────
section "§4 other statuses"
D="${TMP}/c4"
fx_new "${D}"
rm "${D}/tools/versions/php.8.6.pkg.20_pecl_http"
printf '6.0.0\n' >"${D}/tools/versions/php.8.6.pkg.26_swoole"
fx_run "${D}"
check "4a: expected slot marker absent → MISSING" test "$(status_of php.8.6.pkg.20_pecl_http)" = "MISSING"
check "4b: marker for an emptied slot → ORPHAN" test "$(status_of php.8.6.pkg.26_swoole)" = "ORPHAN"
check "4c: MISSING / ORPHAN alone exit 0" test "${RC}" = 0
D="${TMP}/c4b"
fx_new "${D}"
jq '.services["05x"] = {"environment":{"NVM_MODE":"setup","NODE_VERSION_AS":"24","NODE_VERSION":"v24.9.9","GLOBAL_STACK_ERROR_TOKEN":"x"}}' \
  "${D}/compose.json" >"${D}/c" && mv "${D}/c" "${D}/compose.json"
fx_run "${D}"
check "4d: two services expecting different values for one marker → CONFLICT" test "$(status_of node.24)" = "CONFLICT"
check "4e: CONFLICT exits 1" test "${RC}" = 1
D="${TMP}/c4c"
fx_new "${D}"
mkdir -p "${D}/tools/pyenv/versions/3.15.2"
printf '3.15.2\n' >"${D}/tools/versions/python.3"
jq '.services["03python3"] = {"environment":{"PYENV_MODE":"setup","PYTHON_VERSION_AS":"3","PYTHON_VERSION":"3","GLOBAL_STACK_ERROR_TOKEN":"python.3"}}' \
  "${D}/compose.json" >"${D}/c" && mv "${D}/c" "${D}/compose.json"
: >"${D}/tools/successes/python.3"
printf '03python3\th9\th9\trunning\n' >>"${D}/states"
fx_run "${D}"
check "4f: python pin '3' resolved to marker 3.15.2 → OK" test "$(status_of python.3)" = "OK"
printf '9.9.9\n' >"${D}/tools/versions/unknown.tool"
fx_run "${D}"
check "4g: a marker nothing claims → UNCLAIMED (reported, exit 0)" test "$(status_of unknown.tool)" = "UNCLAIMED"

# ── §5 tool rows from gate sites ─────────────────────────────────────────────────
section "§5 tool rows"
D="${TMP}/c5"
fx_new "${D}"
jq '.services["00base"].environment.GLOBAL_STACK_GO_VERSION = "1.28.0"' "${D}/compose.json" >"${D}/c" && mv "${D}/c" "${D}/compose.json"
fx_run "${D}"
check "5a: a moved tool pin is pending, read from the service env" test "$(status_of base.go)" = "PENDING-RESTART"
D="${TMP}/c5b"
fx_new "${D}"
mkdir -p "${D}/code/docker/images/00base"
printf 'ARG GLOBAL_STACK_HURL_VERSION\n' >"${D}/code/docker/images/00base/Dockerfile"
# shellcheck disable=SC2016
printf '%s\n' '_hurl_gate="$(gs_version_gate "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/base.hurl" "${GLOBAL_STACK_HURL_VERSION}" "base.hurl")"' \
  >"${D}/code/docker/config/dist/bin/base-bin/global-stack-base-install-hurl.sh"
printf 'GLOBAL_STACK_GO_VERSION=1.27.4\nGLOBAL_STACK_HURL_VERSION=8.2.0\n' >"${D}/dotenv"
printf '8.1.0\n' >"${D}/tools/versions/base.hurl"
fx_run "${D}"
check "5b: a pin only a Dockerfile ARG carries → PENDING-REBUILD" test "$(status_of base.hurl)" = "PENDING-REBUILD"
# shellcheck disable=SC2016
printf '%s\n' 'P="${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/http.mod_security"' \
  '_x="$(gs_version_gate "${P}" "${GLOBAL_STACK_HTTP_MODSECURITY_LIB_VERSION}" "x")"' \
  >"${D}/code/docker/config/dist/bin/base-bin/x.sh"
fx_run "${D}"
check "5c: a pin no active service and no ARG carries → no row (service not enabled)" \
  test "$(status_of http.mod_security)" = ""
check "5d: ...but it is listed as inactive" \
  test "$(jq -r '[.inactive[] | select(.marker=="http.mod_security")] | length' <<<"${OUT}")" = 1

printf 'v3.0\n' >"${D}/tools/versions/http.mod_security"
fx_run "${D}"
check "5h: a marker left by a disabled service still gets a row (ORPHAN), not silence" \
  test "$(status_of http.mod_security)" = "ORPHAN"
D="${TMP}/c5i"
fx_new "${D}"
mkdir -p "${D}/code/docker/config/dist/bin/pyenv-bin" "${D}/code/docker/config/dist/bin/phpbrew-bin"
# shellcheck disable=SC2016
printf '%s\n' 'gs_version_gate "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/pyenv" "${GLOBAL_STACK_PYENV_VERSION#v}" "pyenv" >/dev/null' \
  >"${D}/code/docker/config/dist/bin/pyenv-bin/global-stack-pyenv-start.sh"
# shellcheck disable=SC2016
printf '%s\n' 'COMPOSER_LATEST=${GLOBAL_STACK_COMPOSER_VERSION}' \
  '_c="$(gs_version_gate "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/phpbrew.composer" "${COMPOSER_LATEST}" "c")"' \
  >"${D}/code/docker/config/dist/bin/phpbrew-bin/global-stack-phpbrew-install-tools.sh"
jq '.services["02x"] = {"environment":{"GLOBAL_STACK_PYENV_VERSION":"v2.8.15","GLOBAL_STACK_COMPOSER_VERSION":"2.11.2","GLOBAL_STACK_ERROR_TOKEN":"x2"}}' \
  "${D}/compose.json" >"${D}/c" && mv "${D}/c" "${D}/compose.json"
printf '02x\th8\th8\trunning\n' >>"${D}/states"
: >"${D}/tools/successes/x2"
printf '2.8.15\n' >"${D}/tools/versions/pyenv"
printf '2.11.2\n' >"${D}/tools/versions/phpbrew.composer"
fx_run "${D}"
check "5i: \${VAR#v} strips the v before comparing (pin v2.8.15, marker 2.8.15 → OK)" test "$(status_of pyenv)" = "OK"
check "5j: an in-file alias (COMPOSER_LATEST=\${GLOBAL_STACK_COMPOSER_VERSION}) resolves to the pin → OK" \
  test "$(status_of phpbrew.composer)" = "OK"
printf '2.11.1\n' >"${D}/tools/versions/phpbrew.composer"
fx_run "${D}"
check "5k: ...and a moved aliased pin is pending (the alias is really compared)" \
  test "$(status_of phpbrew.composer)" = "PENDING-RESTART"

D="${TMP}/c5e"
fx_new "${D}"
# shellcheck disable=SC2016
printf '%s\n' 'GS_SDK_WANT="a=${GLOBAL_STACK_A};b=${GLOBAL_STACK_B}"' \
  '_g="$(gs_version_gate "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/sdk.composite" "${GS_SDK_WANT}" "sdk")"' \
  >"${D}/code/docker/config/dist/bin/base-bin/y.sh"
printf 'a=1;b=2\n' >"${D}/tools/versions/sdk.composite"
fx_run "${D}"
check "5e: an UPPERCASE expected value the script itself computes → UNCHECKED, not inactive" \
  test "$(status_of sdk.composite)" = "UNCHECKED"
rm "${D}/tools/versions/sdk.composite"
fx_run "${D}"
check "5f: an unchecked site with no marker on disk → no row (its service is not enabled)" \
  test "$(status_of sdk.composite)" = ""
check "5g: ...but it is listed under unchecked_sites" \
  test "$(jq -r '[.unchecked_sites[] | select(.marker=="sdk.composite")] | length' <<<"${OUT}")" = 1

# ── §6 refusals: no input must never read as green ──────────────────────────────
section "§6 refusals"
D="${TMP}/c6"
fx_new "${D}"
printf '{"name":"gs","services":{}}\n' >"${D}/compose.json"
fx_run "${D}"
check "6a: zero services → exit 2, not a green table" test "${RC}" = 2
fx_run "${D}" --format=text
check "6b: ...with a FATAL on stderr" grep -q '^FATAL' "${D}/stderr"
D="${TMP}/c6b"
fx_new "${D}"
printf 'not json\n' >"${D}/compose.json"
fx_run "${D}"
check "6c: unparsable compose JSON → exit 2" test "${RC}" = 2
fx_run "${D}" --bogus
check "6d: unknown flag → exit 2" test "${RC}" = 2

D="${TMP}/c6c"
fx_new "${D}"
jq '.services["03php8-6"].environment.GLOBAL_STACK_DB_PASSWORD = "s3cr3t-zq9" | .services["00base"].environment.SOME_TOKEN_VERSIONLESS = "s3cr3t-zq9"' \
  "${D}/compose.json" >"${D}/c" && mv "${D}/c" "${D}/compose.json"
fx_run "${D}"
check "6e: a password in the compose config never reaches the JSON output" test "$(grep -c 's3cr3t-zq9' <<<"${OUT}")" = 0
TXT6="$(bash "${SUT}" --format=text --all --compose-json="${D}/compose.json" --dotenv="${D}/dotenv" \
  --states="${D}/states" --tools-dir="${D}/tools" --code-root="${D}/code" 2>/dev/null)"
check "6f: ...nor the text output" test "$(grep -c 's3cr3t-zq9' <<<"${TXT6}")" = 0
KEPT="$(GS_EI_KEEP_WORK=1 bash "${SUT}" --format=json --compose-json="${D}/compose.json" --dotenv="${D}/dotenv" \
  --states="${D}/states" --tools-dir="${D}/tools" --code-root="${D}/code" 2>&1 >/dev/null | sed -n 's/.*inputs kept in //p')"
check "6g: ...nor the kept work dir (the filter runs before anything is written)" \
  test -d "${KEPT}" -a "$(grep -rl 's3cr3t-zq9' "${KEPT}" 2>/dev/null | wc -l)" = 0
[[ -n "${KEPT}" && "${KEPT}" == /tmp/* ]] && rm -rf "${KEPT}"

# ── §7 text format ───────────────────────────────────────────────────────────────
section "§7 text format"
D="${TMP}/c7"
fx_new "${D}"
rm "${D}/tools/phpbrew/php/php-8.6.0/lib/php/extensions/no-debug-non-zts-20250926/gd.so"
TXT="$(bash "${SUT}" --format=text --compose-json="${D}/compose.json" --dotenv="${D}/dotenv" \
  --states="${D}/states" --tools-dir="${D}/tools" --code-root="${D}/code" 2>/dev/null)"
check "7a: text names the BROKEN row" grep -qE '^BROKEN +php\.8\.6\.pkg\.04_gd' <<<"${TXT}"
check "7b: text ends with a summary tally" grep -qE '^Summary: .*OK [0-9]+.*BROKEN 1' <<<"${TXT}"

# ── §8 coverage of the REAL gate sites (both directions) ─────────────────────────
section "§8 real gate-site coverage"
SITES="$(bash "${SUT}" --list-gate-sites --code-root="${REPO_ROOT}" 2>&1)"
RC=$?
check "8a: --list-gate-sites exits 0 on the repo" test "${RC}" = 0
# every non-comment gs_version_gate call in the repo (git grep, the inventory's own method) ...
mapfile -t _calls < <(git -C "${REPO_ROOT}" grep -nE 'gs_version_gate "' -- 'docker/config/dist/bin/**' \
  | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -v 'base-bin/global-stack-base-version-gate.sh' | cut -d: -f1,2)
check "8b: the repo has gate sites to cover (vacuity guard, >= 40)" test "${#_calls[@]}" -ge 40
_missed=0
for c in "${_calls[@]}"; do
  grep -qF -e "${c} " <<<"${SITES}" || {
    _missed=$((_missed + 1))
    printf '      not classified: %s\n' "${c}"
  }
done
check "8c: every gate call site is classified (tool / structural / unchecked)" test "${_missed}" = 0
_extra="$(awk '{print $1}' <<<"${SITES}" | while read -r s; do printf '%s\n' "${_calls[@]}" | grep -qxF -e "${s}" || echo "${s}"; done)"
check "8d: nothing is classified that is not a real gate call site" test -z "${_extra}"
check "8e: the structural sites are exactly the runtime + slot gates the checker models" \
  test "$(grep -c ' structural ' <<<"${SITES}")" = 8
check "8g: the unchecked markers are exactly the composite gates (android.sdk caddy httpd nginx phpmyadmin)" \
  test "$(grep ' unchecked ' <<<"${SITES}" | grep -oE 'marker=[^ ]+' | sort -u | tr '\n' ' ')" \
  = "marker=android.sdk marker=caddy marker=httpd marker=nginx marker=phpmyadmin "
check "8f: unchecked sites carry a reason" \
  test "$(grep ' unchecked ' <<<"${SITES}" | grep -vc ' reason=')" = 0

printf '\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\n'
if ((PASS + FAIL == 0)); then
  printf '  %bNO TESTS RAN%b\n' "${C_RED}" "${C_RESET}"
  exit 1
fi
if ((FAIL == 0)); then
  printf '  %bALL PASSED%b   ✓ %d / %d\n' "${C_GREEN}" "${C_RESET}" "${PASS}" "$((PASS + FAIL))"
  exit 0
fi
printf '  %bFAILED%b        ✗ %d failures / %d total\n' "${C_RED}" "${C_RESET}" "${FAIL}" "$((PASS + FAIL))"
for f in "${FAILURES[@]}"; do printf '    - %s\n' "${f}"; done
exit 1
