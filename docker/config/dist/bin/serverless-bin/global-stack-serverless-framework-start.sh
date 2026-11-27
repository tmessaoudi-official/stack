#!/bin/bash

set -xeE -o pipefail
shopt -s extdebug
IFS=$'\n\t'
source global-stack-base-prologue.sh
SECONDS=0

# This service declares GLOBAL_STACK_ERROR_TOKEN=serverless and a marker
# healthcheck, so a stale error file from a previous failed run would keep the
# container unhealthy forever even once the cause is fixed.
rm -f "${GLOBAL_STACK_DOCKER_TOOLS_PATH_ERRORS}/${GLOBAL_STACK_ERROR_TOKEN:-}"

sed -i '/# global-stack-setup-started/,/# global-stack-setup-finished/d' "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"

sleep 1

global-stack-base-wait-for.sh \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}/web-server" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}/node.${NODE_VERSION_AS}" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}/java.${JAVA_VERSION_AS}" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}/ruby.${RUBY_VERSION_AS}" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}/python.${PYTHON_VERSION_AS}" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}/php.${PHP_VERSION_AS}" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}/rust"

PATH="${RUSTUP_HOME}/bin:${RUSTUP_HOME}/toolchains/stable-x86_64-unknown-linux-gnu/bin:${CARGO_HOME}/bin:${COMPOSER_HOME}/vendor/bin:${COMPOSER_SOURCE}/bin:${SYMFONY_HOME}/bin:${PHPBREW_SRC}/bin:${PYENV_ROOT}/bin:${GLOBAL_STACK_DOCKER_TOOLS_PATH}/yarn/bin:${DENO_DIR}/bin:${BUN_INSTALL}/bin:${PNPM_HOME}:${RBENV_ROOT}/bin:${PATH}"
export PATH

echo "# global-stack-setup-started" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"

echo "PATH=${RUSTUP_HOME}/bin:${RUSTUP_HOME}/toolchains/stable-x86_64-unknown-linux-gnu/bin:${CARGO_HOME}/bin:${COMPOSER_HOME}/vendor/bin:${COMPOSER_SOURCE}/bin:${SYMFONY_HOME}/bin:${PHPBREW_SRC}/bin:${PYENV_ROOT}/bin:${GLOBAL_STACK_DOCKER_TOOLS_PATH}/yarn/bin:${DENO_DIR}/bin:${BUN_INSTALL}/bin:${PNPM_HOME}:${RBENV_ROOT}/bin:${PATH}" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "export PATH" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"

# Kill any previously running processes.
# || true: stale PID is expected on restart — the process is gone but the pidfile persists
# until the rm -rf block below clears var/run/. kill returns 1 for a missing process,
# which would abort the script under set -e without the || true guard.
if [ -f "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run/elasticmq.pid" ]; then
  sudo kill -9 "$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run/elasticmq.pid")" || true
fi
if [ -f "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run/serverless-framework.pid" ]; then
  sudo kill -9 "$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run/serverless-framework.pid")" || true
fi

source "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/nvm.shellrc"
source "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/rbenv.shellrc"
source "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/pyenv.shellrc"
source "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/phpbrew.shellrc"
source "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/sdkman.shellrc"
"${GLOBAL_STACK_DOCKER_TOOLS_PATH_BIN}"/sdkman.installer.sh
source "${SDKMAN_DIR}"/bin/sdkman-init.sh

PYENV_VERSION=$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/python.${PYTHON_VERSION_AS}")
export PYENV_VERSION
PHPBREW_PHP=$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/php.${PHP_VERSION_AS}")
export PHPBREW_PHP
PATH=${PHPBREW_ROOT}/php/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/php.${PHP_VERSION_AS}")/bin:${PHPBREW_ROOT}/php/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/php.${PHP_VERSION_AS}")/sbin:${PYENV_ROOT}/bin:${RBENV_ROOT}/bin:${RBENV_ROOT}/versions/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/ruby.${RUBY_VERSION_AS}")/bin:${NVM_DIR}/versions/node/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/node.${NODE_VERSION_AS}")/bin:${PNPM_HOME}/4/node_modules/.bin:${PNPM_HOME}/5/node_modules/.bin:${YARN_GLOBAL_FOLDER}/bin:${GLOBAL_STACK_DOCKER_TOOLS_PATH}/deno/bin:${PATH}
export PATH

echo '"${GLOBAL_STACK_DOCKER_TOOLS_PATH_BIN}"/sdkman.installer.sh' >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo 'source "${SDKMAN_DIR}"/bin/sdkman-init.sh' >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "source ${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/nvm.shellrc" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "source ${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/rbenv.shellrc" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "source ${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/pyenv.shellrc" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "source ${GLOBAL_STACK_DOCKER_TOOLS_PATH_SHELLRC}/phpbrew.shellrc" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "PYENV_VERSION=$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/python.${PYTHON_VERSION_AS}")" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "export PYENV_VERSION" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "PHPBREW_PHP=$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/php.${PHP_VERSION_AS}")" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "export PHPBREW_PHP" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "PATH=${PHPBREW_ROOT}/php/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/php.${PHP_VERSION_AS}")/bin:${PHPBREW_ROOT}/php/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/php.${PHP_VERSION_AS}")/sbin:${PYENV_ROOT}/bin:${RBENV_ROOT}/bin:${RBENV_ROOT}/versions/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/ruby.${RUBY_VERSION_AS}")/bin:${NVM_DIR}/versions/node/$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/node.${NODE_VERSION_AS}")/bin:${PNPM_HOME}/4/node_modules/.bin:${PNPM_HOME}/5/node_modules/.bin:${YARN_GLOBAL_FOLDER}/bin:${GLOBAL_STACK_DOCKER_TOOLS_PATH}/deno/bin:${PATH}" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo "export PATH" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"

eval "$(pyenv init -)"
eval "$(pyenv init --path)"
echo -e 'eval "$(pyenv init -)"' >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo -e 'eval "$(pyenv init --path)"' >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"
echo -e 'eval "$(pyenv init --path)"' >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/.profile"

echo -e "\n \033[0;31m Setting up java ${JAVA_VERSION}"

mkdir -p "${HOME}/.sdkman/etc/"
touch "${HOME}/.sdkman/etc/config"
echo "sdkman_healthcheck_enable=false" > "${HOME}/.sdkman/etc/config"

source "${HOME}/.sdkman/etc/config"

# `set +E`, NOT `set +e`. sdkman's `sdk use` returns 0 on success; the non-zero that
# reaches us comes from `__sdkman_path_contains` (src/sdkman-path-helpers.sh:23), which
# greps $PATH as a boolean two levels deep inside $(...). Errexit is auto-unset in a
# command substitution, so it is the inherited ERR trap -- not errexit -- that fires there.
# `set +e` leaves the trap armed and so never suppressed it: that is what killed this
# service. `set +E` disables trap INHERITANCE into the nested substitution while leaving
# the trap armed at THIS level, so a genuine `sdk use` failure (__sdk_use returns 1 on
# "Candidate version is not installed") is still reported. Do not "fix" this into an
# `if`/`||` condition context: that suppresses errexit too and swallows the real failures.
#
# Every `sdk use` here rewrites a SHARED tools/sdkman/candidates/<c>/current link, so this takes
# the same UNCONDITIONAL sdkman lock as 02sdkman/03java* (2026-11-27: unlocked, it raced 04android
# on quarkus/current in the same millisecond). Released right after the loop; the prologue's
# handler exits on failure, which closes fd 200. Pinned by startup-prologue.test.sh §34l-34n.
printf '\nAcquiring sdkman lock ...\n'
exec 200>"${GLOBAL_STACK_DOCKER_TOOLS_PATH_LOCKS}/sdkman.flock"
flock 200
printf 'Lock acquired\n'
set +E
sdk use java "${JAVA_VERSION}"
set -E
echo "sdk use java '${JAVA_VERSION}'" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"

source /usr/local/bin/global-stack-base-setup-packages.sh
# Same mechanism as the `sdk use java` above -- see that comment. `set +E` keeps errexit
# armed, so a genuinely failed slot command still aborts the loop loudly, before the
# marker write.
set +E
global_stack_base_setup_packages \
  --prefix='SDKMAN' \
  --command='echo -e "**** Using ${PACKAGE_NAME} ${PACKAGE_VERSION}"' \
  --command='sdk use ${PACKAGE_NAME} "${PACKAGE_VERSION}"' \
  --command='echo "sdk use ${PACKAGE_NAME} \"${PACKAGE_VERSION}\"" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"'
set -E
printf '\nReleasing sdkman lock\n'
flock -u 200

global-stack-base-init-mkcert.sh
global-stack-nvm-eval-yarnrc.sh

# @todo put versions in .env
# @todo refactor all serverless files

sudo chmod -R a+rwx "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework"
sudo chown -R "${GLOBAL_STACK_DOCKER_USER_ID}:${GLOBAL_STACK_DOCKER_GROUP_ID}" "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework"

rm -rf \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/build" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/dist" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/serverless.js"* \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/.serverless" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/conf" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/src" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/ready"

if [ -d "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides" ]; then
  find "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides" -mindepth 1 -maxdepth 1 ! -name "overriden" -exec rm -rf {} +
fi

mkdir -p \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/storage/s3-buckets" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/storage/sqs-queues" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/storage/sqs-messages" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/log" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/ready"

rsync -raz --ignore-times \
  "${GLOBAL_STACK_DOCKER_ROOT_DIST_PATH}/conf/serverless/" \
  "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework"


if [[ ! -d "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/bin" ]]; then
  mkdir -p "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/bin"
fi

# Row 21. Was exist-only, and the jar is written to a FIXED filename (unlike
# frankenphp, whose artifact path embeds its version and is therefore already
# version-sensitive), so a GLOBAL_STACK_SERVERLESS_FRAMEWORK_ELASTICMQ_VERSION bump
# left the old jar in place forever. The -f check is kept as a floor.
# gs_version_gate comes from the prologue this script already sources.
# Row 28 (step 27 panel P2; startup-prologue.test.sh §78): the jar was `curl -o` straight over
# the live one, so a cut download left a truncated jar and the old one gone. Now it lands in a
# temp dir and is checked against the SHA-256 GitHub serves as the release asset's `digest`
# (upstream publishes no checksum file) [measured v1.7.1: `sha256:a40dfd03…` = sha256sum of the
# jar], it must hold the server's Main class, and its manifest must report the pin (the
# manifest lines end in CRLF [measured]). Only then does it replace the old jar; the marker is
# written last. Every failure is a named FATAL that leaves the old jar and marker as they were.
# The API call is unauthenticated (60 an hour per IP, shared with env-update's github: fetcher)
# and made only on a version change; a refusal FATALs and keeps the old jar.
_elasticmq_jar="${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/bin/elasticmq-server-all.jar"
_emq_fatal() {
  printf 'FATAL: %s\n' "$1" >&2
  [[ -z "${_emq_dl:-}" ]] || rm -rf "${_emq_dl}"
  exit 1
}
_elasticmq_gate="$(gs_version_gate "${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/serverless.elasticmq" "${GLOBAL_STACK_SERVERLESS_FRAMEWORK_ELASTICMQ_VERSION}" "serverless.elasticmq")"
if [ "${_elasticmq_gate}" != "skip" ] || [[ ! -f "${_elasticmq_jar}" ]]; then
  _emq_v="${GLOBAL_STACK_SERVERLESS_FRAMEWORK_ELASTICMQ_VERSION}"
  _emq_asset="elasticmq-server-all-${_emq_v#v}.jar"
  _emq_dl="$(mktemp -d)"
  if ! curl --connect-timeout 30 --max-time 60 -fsSL -o "${_emq_dl}/release.json" \
    "https://api.github.com/repos/softwaremill/elasticmq/releases/tags/${_emq_v}"; then
    _emq_fatal "elasticmq ${_emq_v}: cannot fetch its release from api.github.com (unreachable or rate-limited) - elasticmq left as it was"
  fi
  # `// empty`: a release older than GitHub's digests has none, and "null" must not become the sum.
  if ! _emq_sum="$(jq -r --arg n "${_emq_asset}" '.assets[] | select(.name == $n) | .digest // empty' "${_emq_dl}/release.json" \
    | sed -n 's/^sha256:\([0-9a-f]\{64\}\)$/\1/p')" \
    || [[ "$(grep -c . <<<"${_emq_sum}")" != 1 ]]; then
    _emq_fatal "elasticmq ${_emq_v}: its release lists no single sha256 digest for ${_emq_asset} - elasticmq left as it was"
  fi
  if ! curl --connect-timeout 30 --max-time 300 -fsSL -o "${_emq_dl}/${_emq_asset}" \
    "https://github.com/softwaremill/elasticmq/releases/download/${_emq_v}/${_emq_asset}"; then
    _emq_fatal "elasticmq ${_emq_v}: ${_emq_asset} could not be downloaded - elasticmq left as it was"
  fi
  if ! printf '%s  %s\n' "${_emq_sum}" "${_emq_dl}/${_emq_asset}" | sha256sum -c --quiet - >/dev/null 2>&1; then
    _emq_fatal "elasticmq ${_emq_v}: ${_emq_asset} does not match its published SHA-256 - elasticmq left as it was"
  fi
  # grep reads the whole listing (no -q): an early exit would SIGPIPE unzip under pipefail.
  if ! unzip -Z1 "${_emq_dl}/${_emq_asset}" 2>/dev/null | grep -xF org/elasticmq/server/Main.class >/dev/null; then
    _emq_fatal "elasticmq ${_emq_v}: ${_emq_asset} is not a jar holding org/elasticmq/server/Main.class - elasticmq left as it was"
  fi
  _emq_says="$(unzip -p "${_emq_dl}/${_emq_asset}" META-INF/MANIFEST.MF 2>/dev/null | sed -n 's/^Implementation-Version: *//p' | tr -d '\r' || true)"
  if [[ "${_emq_says}" != "${_emq_v#v}" ]]; then
    _emq_fatal "elasticmq ${_emq_v}: the downloaded jar reports \"${_emq_says}\" - elasticmq left as it was"
  fi
  install -m 0755 "${_emq_dl}/${_emq_asset}" "${_elasticmq_jar}"
  rm -rf "${_emq_dl}"
  # Marker last: every check above has passed and the jar is in place.
  printf '%s\n' "${_emq_v}" >"${GLOBAL_STACK_DOCKER_TOOLS_PATH_VERSIONS}/serverless.elasticmq"
fi

chmod a+x "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/bin/elasticmq-server-all.jar"

cd "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework"

if [[ -f "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/serverless.local.ts" ]]; then
  mv \
    "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/serverless.local.ts" \
    "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/serverless.ts"
fi

rm -rf "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp/finder-result.txt" "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp/finder.sh"

npm install

for overriden_package in "s3rver"; do
  if [[ ! -d "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/original/${overriden_package}/" ]]; then
    mkdir -p "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/original/${overriden_package}/"
    cp -R "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/node_modules/${overriden_package}/"* "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/original/${overriden_package}/"
  fi

  original_dist_package="$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/original/${overriden_package}/package.json" | grep '"version": ' | sed 's/.*"version": "//; s/",//')"
  node_modules_package="$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/node_modules/${overriden_package}/package.json" | grep '"version": ' | sed 's/.*"version": "//; s/",//')"

  overriden_dist_package=$(cat "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/overriden/${overriden_package}/.version")

  if [[ "${original_dist_package}" != "${node_modules_package}" || "${overriden_dist_package}" != "${original_dist_package}" ]]; then
    echo -e "You need to upgrade ${overriden_package} from ${overriden_dist_package} to ${node_modules_package}"
    exit 1
  fi

  rm -rf "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/node_modules/${overriden_package}/" "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/ready/${overriden_package}/"
  mkdir -p "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/node_modules/${overriden_package}/" "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/ready/${overriden_package}/"

  cp -R "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/original/${overriden_package}/"* "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/ready/${overriden_package}/"
  cp -R "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/overriden/${overriden_package}/"* "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/ready/${overriden_package}/"
done

base_dir="${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework"

mkdir -p "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp"
echo -e "#!/bin/bash\n\nfind \"${base_dir}\" \\( -path \"${base_dir}/node_modules\" -o -path \"${base_dir}/build\" -o -path \"${base_dir}/dist\" -o -path \"${base_dir}/bin\" -o -path \"${base_dir}/overrides/original\" -o -path \"${base_dir}/overrides/overriden\" -o -path \"${base_dir}/overrides/packages\" -o -path \"${base_dir}/.serverless\" -o -path \"${base_dir}/.serverless-offline\" -o -path \"${base_dir}/var\" \\) -prune -o -type f -print" > "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp/finder.sh"
chmod a+x "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp/finder.sh"

"${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp/finder.sh" > "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp/finder-result.txt"
while IFS= read -r file || [[ -n "$file" ]]; do
  temp_file="${file}.tmp"
  > "${temp_file}"

  first_line=true
  while IFS= read -r line || [[ -n "${line:-}" ]]; do
      while [[ ${line} =~ \$\{global_stack_process\.customEnv\.([^ \}]+)\} ]]; do
          var_name="${BASH_REMATCH[1]}"
          var_value="${!var_name:-}"
          line="${line/\$\{global_stack_process.customEnv.$var_name\}/$var_value}"
      done
      if [[ "${first_line}" = "true" ]]; then
        echo -n "${line}" >> "${temp_file}"
        first_line=false
      else
        echo -n "
${line}" >> "${temp_file}"
      fi
  done < "${file}"

  echo "" >> "${temp_file}"

  mv "${temp_file}" "${file}"
done < "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/tmp/finder-result.txt"

for overriden_package in "s3rver"; do
  cp -R "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/overrides/ready/${overriden_package}/"* "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/node_modules/${overriden_package}/"
done

npm run build

touch "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/log/elasticmq-$(date '+%d-%m-%Y').log" "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/log/serverless-framework-$(date '+%d-%m-%Y').log"

[ "${GLOBAL_STACK_DOCKER_IN_DOCKER}" = "true" ] && global-stack-base-start-docker.sh || echo -e "\n Docker In Docker will not be started"

java -Dconfig.file="${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/conf/elasticmq/custom.conf" -Dlogback.configurationFile="${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/conf/elasticmq/logback.xml" -jar "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/bin/elasticmq-server-all.jar" >> "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/log/elasticmq-$(date '+%d-%m-%Y').log" 2>&1 &
elasticmq_pid=$!
serverless offline start >> "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/log/serverless-framework-$(date '+%d-%m-%Y').log" 2>&1 &
serverless_framework_pid=$!

echo "${elasticmq_pid}" > "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run/elasticmq.pid"
echo "${serverless_framework_pid}" > "${GLOBAL_STACK_DOCKER_TOOLS_PATH}/serverless-framework/var/run/serverless-framework.pid"

global-stack-base-prepare-shell.sh
echo "# global-stack-setup-finished" >> "/home/${GLOBAL_STACK_DOCKER_USER_ID}/${GLOBAL_STACK_SHELL_RC_TARGET}"

DURATION=${SECONDS}
global-stack-base-print-success.sh "${DURATION}" "serverless (framework)"

echo "framework" > "${GLOBAL_STACK_DOCKER_TOOLS_PATH_SUCCESSES}"/serverless

sleep infinity
