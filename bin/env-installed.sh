#!/usr/bin/env bash
# bin/env-installed.sh — which pins are actually INSTALLED (docs/plans/installed-vs-pinned.plan.md, Part 3).
#
# Compares what the containers are configured with (.env.local, resolved through make the way
# `make up` resolves it) against what the startup scripts recorded in tools/versions/ (the
# gs_version_gate markers) and, where the checker knows how, against the artifact itself.
# Nothing is tagged in .env: every row is DERIVED from the code that writes the marker —
#   runtime  <rt>.<AS>            for each service with <MGR>_MODE=setup (php/node/java/python/ruby/flutter)
#   slot     <rt>.<AS>.pkg.<slot> the rule of global-stack-base-setup-packages.sh (NAME set, not dummy, VERSION set)
#   tool     every gs_version_gate call site whose marker and expected value are plain (parsed at run time)
# Composite or computed gates (caddy, httpd, nginx, phpmyadmin, android.sdk) are listed as UNCHECKED.
# Image tags and Dockerfile ARG pins are `make check-image-versions`; frankenphp, awscli and the
# /opt tools are not gated and are out of scope.
#
# Statuses: OK | PENDING-RECREATE (pin moved, container config-hash differs: `make up`) |
#   PENDING-RESTART (pin moved, container already has it: restart) | PENDING-REBUILD (image ARG) |
#   INSTALLING | FAILED (error token) | BROKEN (marker == pin, artifact missing) | MISSING |
#   CONFLICT (two services expect different values for one marker) | ORPHAN | UNCLAIMED | UNCHECKED
# Exit: 0 clean or only pending/informational; 1 BROKEN, FAILED or CONFLICT; 2 bad input / no data.
set -eEuo pipefail

readonly _GS_EI_VERSION="1.0.0"
_GS_EI_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly _GS_EI_SCRIPT_DIR
readonly _GS_EI_REPO_ROOT="${_GS_EI_SCRIPT_DIR%/bin}"
readonly _GS_EI_JQ="${_GS_EI_SCRIPT_DIR}/lib/env-installed/rows.jq"

_gs_ei_fatal() {
  printf 'FATAL: env-installed: %s\n' "$*" >&2
  exit 2
}

_gs_ei_usage() {
  cat <<'EOF'
Usage: bin/env-installed.sh [--format=text|json] [--all]
       bin/env-installed.sh --list-gate-sites
  --format=text|json  output format (default text)
  --all               text: also list OK rows (default: only rows needing attention + summary)
  --list-gate-sites   print how every gs_version_gate call site is classified, then exit
Test seams (offline): --compose-json=F --dotenv=F --states=F --tools-dir=D --code-root=D
EOF
}

# ── gate-site classification ────────────────────────────────────────────────────
# The structural sites are the runtime and slot gates this checker models from compose env.
readonly _GS_EI_STRUCTURAL=" _php_marker _edge_sidecar _node_marker _java_marker _python_marker _ruby_marker _flutter_marker _pkg_marker "

_gs_ei_grep_sites() { # $1 = code root → "relpath:line:code" per call (comment lines dropped)
  local root="$1" bin="docker/config/dist/bin"
  [[ -d "${root}/${bin}" ]] || return 0
  if git -C "${root}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "${root}" grep -nE 'gs_version_gate "' -- "${bin}/**"
  else
    (cd "${root}" && grep -rnE 'gs_version_gate "' "${bin}")
  fi | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true
}

# Prints one line per site: "<file:line> tool marker=<m> var=<v> transform=<t>",
# "<file:line> structural marker-var=<x>" or "<file:line> unchecked reason=<r> [marker=<m>]".
_gs_ei_classify_sites() { # $1 = code root
  local root="$1" line loc file code a1 a2 marker var transform dir alias
  local re='gs_version_gate "([^"]*)" "([^"]*)"'
  while IFS= read -r line; do
    file="${line%%:*}"
    loc="${line#*:}"
    code="${loc#*:}"
    loc="${file}:${loc%%:*}"
    [[ "${code}" =~ ${re} ]] || {
      printf '%s unchecked reason=unparsed\n' "${loc}"
      continue
    }
    a1="${BASH_REMATCH[1]}"
    a2="${BASH_REMATCH[2]}"
    dir="${root}/$(dirname "${file}")"
    marker=""
    if [[ "${a1}" =~ ^\$\{GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS\}/([A-Za-z0-9._-]+)$ ]]; then
      marker="${BASH_REMATCH[1]}"
    elif [[ "${a1}" =~ ^\$\{(_[a-z0-9_]+)\}$ ]]; then
      if [[ "${_GS_EI_STRUCTURAL}" == *" ${BASH_REMATCH[1]} "* ]]; then
        printf '%s structural marker-var=%s\n' "${loc}" "${BASH_REMATCH[1]}"
      else
        printf '%s unchecked reason=local-marker-path\n' "${loc}"
      fi
      continue
    elif [[ "${a1}" =~ ^\$\{([A-Z][A-Z0-9_]*)\}$ ]]; then
      # A path variable: resolve its literal assignment in the same directory.
      marker="$(grep -hoE "^[[:space:]]*${BASH_REMATCH[1]}=\"\\\$\\{GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS\\}/[A-Za-z0-9._-]+\"" \
        "${dir}"/*.sh 2>/dev/null | sed -E 's|.*/([A-Za-z0-9._-]+)"$|\1|' | sort -u || true)"
      if [[ -z "${marker}" || "${marker}" == *$'\n'* ]]; then
        printf '%s unchecked reason=path-var-unresolved\n' "${loc}"
        continue
      fi
    else
      printf '%s unchecked reason=marker-path-shape\n' "${loc}"
      continue
    fi
    if [[ "${a2}" =~ ^\$\{([A-Z][A-Z0-9_]*)(:-|#v)?\}$ ]]; then
      var="${BASH_REMATCH[1]}"
      transform="${BASH_REMATCH[2]:-none}"
      [[ "${transform}" == ":-" ]] && transform="none"
      if [[ "${var}" != GLOBAL_STACK_* ]]; then
        # An in-file alias such as COMPOSER_LATEST=${GLOBAL_STACK_COMPOSER_VERSION}.
        alias="$(grep -hoE "^${var}=\\\$\\{GLOBAL_STACK_[A-Z0-9_]+\\}$" "${root}/${file}" 2>/dev/null \
          | sed -E 's/.*\{(GLOBAL_STACK_[A-Z0-9_]+)\}$/\1/' | sort -u || true)"
        if [[ -n "${alias}" && "${alias}" != *$'\n'* ]]; then
          var="${alias}"
        elif grep -qE "^[[:space:]]*(export[[:space:]]+)?${var}=" "${root}/${file}"; then
          # Computed in the script itself (android's GS_ANDROID_SDK_WANT composite): no pin to compare.
          printf '%s unchecked reason=computed-expected-value marker=%s\n' "${loc}" "${marker}"
          continue
        fi
      fi
      printf '%s tool marker=%s var=%s transform=%s\n' "${loc}" "${marker}" "${var}" "${transform}"
    else
      printf '%s unchecked reason=composite-expected-value marker=%s\n' "${loc}" "${marker}"
    fi
  done < <(_gs_ei_grep_sites "${root}")
}

# ── input collection ────────────────────────────────────────────────────────────
_gs_ei_make_compose() { # $1 = exec, $2 = exec flags → stdout of `docker compose <exec> <flags>` via make
  (cd "${_GS_EI_REPO_ROOT}" && env -i HOME="${HOME}" PATH="${PATH}" make \
    GLOBAL_STACK_DOCKER_CLI_EXEC="$1" GLOBAL_STACK_DOCKER_CLI_EXEC_FLAGS="$2" \
    GLOBAL_STACK_DOCKER_CLI='docker compose' GLOBAL_STACK_DOCKER_CLI_FLAGS='--env-file .env.local' \
    docker-cli --silent)
}

# Keep ONLY the keys the checker reads: the raw config holds every password. Suffixes are anchored -
# a `_VERSION` substring match would keep a key like X_VERSIONLESS_TOKEN (env-installed.test.sh 6g).
readonly _GS_EI_ENV_FILTER='{name: (.name // ""), services: ((.services // {}) | map_values({env: ((.environment // {})
  | with_entries(select(.key | test("_VERSION$|_VERSION_AS$|_VERSION_NAME$|_MODE$|^[A-Z0-9]+_CONFIG_PACKAGE_.*_NAME$|^GLOBAL_STACK_ERROR_TOKEN$")))
  | map_values(. // ""))}))}'

_gs_ei_artifact() { # $1 = tools dir, $2 = marker name, $3 = marker content → yes|no|-
  local t="$1" m="$2" c="$3" rt slot so ext
  case "${m}" in
    php.edge.build) printf -- '-' ;;
    php.*.pkg.*)
      rt="${m%%.pkg.*}"
      slot="${m##*.pkg.}"
      so="${slot#[0-9][0-9]_}"
      [[ "${so}" == "pecl_http" ]] && so="http"
      [[ -f "${t}/versions/${rt}" ]] || {
        printf 'no'
        return
      }
      for ext in "${t}/phpbrew/php/$(head -n1 "${t}/versions/${rt}")"/lib/php/extensions/*/; do
        [[ -f "${ext}${so}.so" ]] && {
          printf 'yes'
          return
        }
      done
      printf 'no'
      ;;
    *.pkg.*) printf -- '-' ;;
    php.*) [[ -d "${t}/phpbrew/php/${c}" ]] && printf 'yes' || printf 'no' ;;
    node.*) [[ -d "${t}/nvm/versions/node/${c}" ]] && printf 'yes' || printf 'no' ;;
    java.*) [[ -d "${t}/sdkman/candidates/java/${c}" ]] && printf 'yes' || printf 'no' ;;
    python.*) [[ -d "${t}/pyenv/versions/${c}" ]] && printf 'yes' || printf 'no' ;;
    ruby.*) [[ -d "${t}/rbenv/versions/${c}" ]] && printf 'yes' || printf 'no' ;;
    flutter.*) [[ -d "${t}/fvm/cache/versions/${c}" ]] && printf 'yes' || printf 'no' ;;
    *) printf -- '-' ;;
  esac
}

_gs_ei_lines_to_json() { # stdin "k<TAB>v" → JSON object
  jq -Rn '[inputs | select(length > 0) | split("\t") | {(.[0]): (.[1:] | join("\t"))}] | add // {}'
}

# ── main ────────────────────────────────────────────────────────────────────────
main() {
  local format="text" all=0 list_sites=0 compose_json="" dotenv="" states="" tools_dir="" code_root=""
  local arg
  for arg in "$@"; do
    case "${arg}" in
      --format=text | --format=json) format="${arg#--format=}" ;;
      --all) all=1 ;;
      --list-gate-sites) list_sites=1 ;;
      --compose-json=*) compose_json="${arg#*=}" ;;
      --dotenv=*) dotenv="${arg#*=}" ;;
      --states=*) states="${arg#*=}" ;;
      --tools-dir=*) tools_dir="${arg#*=}" ;;
      --code-root=*) code_root="${arg#*=}" ;;
      --version) printf 'env-installed %s\n' "${_GS_EI_VERSION}" && return 0 ;;
      -h | --help) _gs_ei_usage && return 0 ;;
      *)
        _gs_ei_usage >&2
        _gs_ei_fatal "unknown argument: ${arg}"
        ;;
    esac
  done
  command -v jq >/dev/null || _gs_ei_fatal "jq is required"
  code_root="${code_root:-${_GS_EI_REPO_ROOT}}"
  tools_dir="${tools_dir:-${_GS_EI_REPO_ROOT}/tools}"

  if ((list_sites)); then
    _gs_ei_classify_sites "${code_root}"
    return 0
  fi

  local work
  work="$(mktemp -d)"
  if [[ -n "${GS_EI_KEEP_WORK:-}" ]]; then
    printf 'env-installed: inputs kept in %s\n' "${work}" >&2 # debugging seam: the filtered inputs, no secrets
  else
    # shellcheck disable=SC2064 # expand now: work is local
    trap "rm -rf '${work}'" EXIT
  fi
  umask 077

  # 1. services (filtered env only) ------------------------------------------------
  local live=0
  if [[ -z "${compose_json}" ]]; then
    live=1
    _gs_ei_make_compose config "--format json" 2>"${work}/make.err" | jq "${_GS_EI_ENV_FILTER}" >"${work}/services.json" \
      || _gs_ei_fatal "resolving the compose config through make failed: $(tail -n 3 "${work}/make.err")"
  else
    jq "${_GS_EI_ENV_FILTER}" "${compose_json}" >"${work}/services.json" 2>/dev/null \
      || _gs_ei_fatal "not a compose config JSON: ${compose_json}"
  fi
  [[ "$(jq '.services | length' "${work}/services.json")" -gt 0 ]] \
    || _gs_ei_fatal "the resolved compose config has no services (COMPOSE_FILE empty or make failed)"

  # 2. version vars as compose interpolates them (for image-ARG-only pins) ------------
  if [[ -n "${dotenv}" ]]; then
    cat "${dotenv}"
  elif ((live)); then
    _gs_ei_make_compose config "--environment" 2>/dev/null
  fi | { grep -E '^[A-Z][A-Z0-9_]*_VERSION=' || true; } | sed 's/=/\t/' | _gs_ei_lines_to_json >"${work}/dotenv.json"

  # 3. container states: service, expected config-hash, container label, state -------
  # grep exits 1 when no line matches; an env without version vars is valid, not an error.
  local have_states=1
  if [[ -z "${states}" ]] && ! { ((live)) && command -v docker >/dev/null && docker info >/dev/null 2>&1; }; then
    have_states=0
    printf 'WARN: env-installed: no docker - PENDING-RECREATE / RESTART and INSTALLING are not distinguished\n' >&2
  fi
  if [[ -n "${states}" ]]; then
    cat "${states}"
  elif ((have_states)); then
    local project
    project="$(jq -r '.name' "${work}/services.json")"
    _gs_ei_make_compose config "--hash '*'" 2>/dev/null | awk '{print $1 "\t" $2}' | LC_ALL=C sort >"${work}/hash"
    docker ps -a --format '{{.Label "com.docker.compose.project"}}\t{{.Label "com.docker.compose.service"}}\t{{.Label "com.docker.compose.config-hash"}}\t{{.State}}' \
      | _GS_EI_PROJECT="${project}" awk -F'\t' '$1 == ENVIRON["_GS_EI_PROJECT"] {print $2 "\t" $3 "\t" $4}' | LC_ALL=C sort >"${work}/labels"
    LC_ALL=C join -t $'\t' -a 1 -e '-' -o '0,1.2,2.2,2.3' "${work}/hash" "${work}/labels"
  fi | awk -F'\t' 'NF >= 4 {print $1 "\t" $2 "\t" $3 "\t" $4}' \
    | jq -Rn '[inputs | split("\t") | {(.[0]): {expected: .[1], label: .[2], state: .[3]}}] | add // {}' >"${work}/states.json"

  if ((live && have_states)) && [[ "$(jq 'length' "${work}/states.json")" -eq 0 ]]; then
    # docker answered but the hash/label join is empty: every moved pin would read PENDING-RECREATE.
    printf 'WARN: env-installed: no container state could be read - PENDING-RECREATE below may be RESTART\n' >&2
  fi

  # 4. markers + artifacts, tokens --------------------------------------------------
  local f name content
  : >"${work}/markers"
  for f in "${tools_dir}/versions"/*; do
    [[ -f "${f}" ]] || continue
    name="${f##*/}"
    content="$(head -n1 "${f}")"
    printf '%s\t%s\t%s\n' "${name}" "${content}" "$(_gs_ei_artifact "${tools_dir}" "${name}" "${content}")" >>"${work}/markers"
  done
  jq -Rn '[inputs | split("\t") | {(.[0]): {content: .[1], artifact: .[2]}}] | add // {}' <"${work}/markers" >"${work}/markers.json"
  _gs_ei_tokens() { find "$1" -maxdepth 1 -type f -printf '%f\n' 2>/dev/null | jq -Rn '[inputs]'; }
  _gs_ei_tokens "${tools_dir}/errors" >"${work}/errors.json"
  _gs_ei_tokens "${tools_dir}/successes" >"${work}/successes.json"

  # 5. gate sites + the Dockerfile ARGs of their vars ----------------------------------
  _gs_ei_classify_sites "${code_root}" >"${work}/sites"
  awk '$2 == "tool" {
         m = $3; v = $4; t = $5; sub(/^marker=/, "", m); sub(/^var=/, "", v); sub(/^transform=/, "", t)
         print $1 "\t" m "\t" v "\t" t }' "${work}/sites" \
    | jq -Rn '[inputs | split("\t") | {loc: .[0], marker: .[1], var: .[2], transform: .[3]}]' >"${work}/tools.json"
  awk '$2 == "unchecked" { m = ""; r = $3; sub(/^reason=/, "", r)
         if ($4 ~ /^marker=/) { m = $4; sub(/^marker=/, "", m) }
         print $1 "\t" r "\t" m }' "${work}/sites" \
    | jq -Rn '[inputs | split("\t") | {loc: .[0], reason: .[1], marker: .[2]}]' >"${work}/unchecked.json"
  local var
  for var in $(jq -r '.[].var' "${work}/tools.json" | sort -u); do
    grep -lE "^ARG ${var}(=|[[:space:]]|$)" "${code_root}"/docker/images/*/Dockerfile* 2>/dev/null \
      | sed -E 's|.*/docker/images/([^/]+)/[^/]+$|\1|' | sort -u | sed "s/^/${var}\t/" || true
  done | jq -Rn '[inputs | split("\t")] | group_by(.[0]) | map({(.[0][0]): map(.[1])}) | add // {}' >"${work}/args.json"

  # 6. rows ---------------------------------------------------------------------------
  jq -n \
    --slurpfile services "${work}/services.json" --slurpfile dotenv "${work}/dotenv.json" \
    --slurpfile states "${work}/states.json" --slurpfile markers "${work}/markers.json" \
    --slurpfile errors "${work}/errors.json" --slurpfile successes "${work}/successes.json" \
    --slurpfile tools "${work}/tools.json" --slurpfile unchecked "${work}/unchecked.json" \
    --slurpfile args "${work}/args.json" --argjson have_states "${have_states}" \
    -f "${_GS_EI_JQ}" >"${work}/report.json"

  [[ "$(jq '.rows | length' "${work}/report.json")" -gt 0 ]] \
    || _gs_ei_fatal "no rows: nothing in the config maps to a version marker"

  if ((live)) && [[ "${_GS_EI_REPO_ROOT}/.env" -nt "${_GS_EI_REPO_ROOT}/.env.local" ]]; then
    printf 'WARN: env-installed: .env is newer than .env.local - run bin/env-scan.sh first, or these pins are stale\n' >&2
  fi

  if [[ "${format}" == "json" ]]; then
    cat "${work}/report.json"
  else
    _gs_ei_text "${work}/report.json" "${all}"
  fi
  jq -e '[.rows[].status] | any(. == "BROKEN" or . == "FAILED" or . == "CONFLICT") | not' "${work}/report.json" >/dev/null \
    || return 1
}

_gs_ei_text() { # $1 = report.json, $2 = all(0|1)
  printf '# pinned = .env.local resolved through make (what make up gives the containers); installed = tools/versions\n'
  jq -r --argjson all "$2" '
    .rows[] | select($all == 1 or .status != "OK")
    | [.status, .marker, (.pinned // "-"), (.installed // "-"), (.service // "-"), (.action // "")] | @tsv' "$1" \
    | awk -F'\t' '{ printf "%-16s %-44s %-28s %-28s %-24s %s\n", $1, $2, substr($3, 1, 28), substr($4, 1, 28), $5, $6 }'
  jq -r '.inactive | length as $n | if $n > 0 then "# inactive (no enabled service carries the pin): \(map(.marker) | unique | join(" "))" else empty end' "$1"
  jq -r '"Summary: " + ([.summary | to_entries[] | "\(.key) \(.value)"] | join(" · "))' "$1"
}

main "$@"
