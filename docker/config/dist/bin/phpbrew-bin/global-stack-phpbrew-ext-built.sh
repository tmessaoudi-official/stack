#!/bin/bash
# global-stack-phpbrew-ext-built.sh <stamp-file> <package-name>
#
# Success test for one `phpbrew ext install`, run by the PHP package loop in
# global-stack-phpbrew-start.sh right after it. phpbrew's exit status cannot be the
# test: under --debug it runs `make` and `make install` through passthru() and
# discards their status (src/PhpBrew/Extension/ExtensionInstaller.php), so a failed
# build exits 0, the loop wrote the slot marker, and php then warned
# `Unable to load dynamic library` on every call (2026-11-27: php.edge.pkg.17_inotify,
# php.edge.pkg.26_swoole, php.8.6.pkg.26_swoole). Every successful install ends in
# `make install`, which copies the built .so into the extension dir with a fresh
# mtime, so: success <=> some .so there is newer than the stamp taken just before.
# A stale .so from an older build does not count. Installs run one at a time per
# php version, so no other install can touch that dir in between.
set -eEuo pipefail
shopt -s extdebug
IFS=$'\n\t'
source global-stack-base-prologue.sh

_gs_stamp="${1:?stamp file}"
_gs_name="${2:?package name}"
_gs_php_config="${PHPBREW_PHP_PATH:+${PHPBREW_PHP_PATH}/bin/}php-config"
_gs_dir="$("${_gs_php_config}" --extension-dir)"

_gs_built="$(find "${_gs_dir}" -maxdepth 1 -name '*.so' -newer "${_gs_stamp}" -print -quit)"
if [[ -n "${_gs_built}" ]]; then
  rm -f "${_gs_stamp}"
  printf 'phpbrew ext install %s: built %s\n' "${_gs_name}" "${_gs_built##*/}"
  exit 0
fi
# phpbrew enabled the extension anyway (var/db/<ext>.ini and the cli/ fpm/ copies).
# Remove what THIS install wrote: left in place, copy-dist-conf.sh's --ignore-existing
# capture moves it into the sticky var/dist-db baseline on the next boot that gets past
# the package loop (e.g. after the pin is emptied), and php warns on every call.
if [[ -n "${PHPBREW_PHP_PATH:-}" && -d "${PHPBREW_PHP_PATH}/var/db" ]]; then
  find "${PHPBREW_PHP_PATH}/var/db" -name '*.ini' -newer "${_gs_stamp}" -print -delete \
    | sed 's/^/removed ini enabled by the failed install: /' >&2
fi
rm -f "${_gs_stamp}"
printf 'FATAL: phpbrew ext install %s exited 0 but installed no new .so in %s - read its build.log\n' \
  "${_gs_name}" "${_gs_dir}" >&2
exit 1
