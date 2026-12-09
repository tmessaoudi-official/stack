#!/usr/bin/env bash
# global-unu-opt.sh — keep the tools under /opt/$USER on their .env pin and own their
# desktop launchers. global-unu.sh runs it last with --apply; run alone it defaults
# to --check. Plan: /stack/docs/plans/opt-developer-updater.plan.md
#
#   global-unu-opt.sh [--check | --apply] [--only=<id>[,<id>...]]
#
# --check  report each tool as current / outdated / missing / unmanaged; writes and
#          fetches nothing (the default).
# --apply  install the pin of every tool whose installed version differs, then write
#          the launchers whose content changed.
#
# An install is: resolve the PIN's download (never "latest") → curl -f into
# <root>/.gs-staging/<id>/ (same filesystem as the install, so the swap is a rename;
# /tmp may be tmpfs) → sha256 check → extract → read the extracted tree's version
# WITHOUT running it and require it to equal the pin → swap. The old tree is deleted
# only after the new one is in place; any failure before that leaves it untouched.
# A tool whose binary is running is skipped, never swapped underneath itself.
#
# One row is not a tree under /opt: android_cli, the binary the `android` launcher execs from
# ${ANDROID_USER_HOME:-$HOME/.android}/bin/android-cli. Its kind installs through
# /stack/docker/config/dist/bin/android-bin/global-stack-android-cli-sync.sh — the same script the
# containers run — via an _opt_<kind>_install hook instead of the tree swap below.
#
# Test seams: GS_UNU_OPT_ROOT, GS_UNU_OPT_APPS_DIR, GS_UNU_OPT_ENV_FILE,
# GS_UNU_OPT_PROC_DIR, GS_UNU_OPT_STATE_DIR, GS_UNU_OPT_ANDROID_CLI_{SYNC,DEST,CACHE}.
# Tests: bin/tests/global-unu-opt.test.sh
set -euo pipefail

GS_UNU_OPT_ROOT="${GS_UNU_OPT_ROOT:-/opt/${USER:-$(id -un)}}"
GS_UNU_OPT_APPS_DIR="${GS_UNU_OPT_APPS_DIR:-${XDG_DATA_HOME:-${HOME}/.local/share}/applications}"
GS_UNU_OPT_ENV_FILE="${GS_UNU_OPT_ENV_FILE:-${GLOBAL_STACK_DOCKER_ROOT_PATH:-/stack}/.env.local}"
GS_UNU_OPT_PROC_DIR="${GS_UNU_OPT_PROC_DIR:-/proc}"
GS_UNU_OPT_SANDBOX_OWNER="${GS_UNU_OPT_SANDBOX_OWNER:-root}"
# Where an install records the sha256 of each Electron app's chrome-sandbox, taken from the
# checksummed archive. OUTSIDE the /opt tree on purpose: /opt/$USER is 777 with no sticky bit, so a
# record kept inside it could be rewritten by whatever planted the file it vouches for.
GS_UNU_OPT_STATE_DIR="${GS_UNU_OPT_STATE_DIR:-${XDG_STATE_HOME:-${HOME}/.local/state}/global-unu-opt}"
GS_UNU_OPT_ANDROID_CLI_SYNC="${GS_UNU_OPT_ANDROID_CLI_SYNC:-${GLOBAL_STACK_DOCKER_ROOT_PATH:-/stack}/docker/config/dist/bin/android-bin/global-stack-android-cli-sync.sh}"
GS_UNU_OPT_ANDROID_CLI_DEST="${GS_UNU_OPT_ANDROID_CLI_DEST:-${ANDROID_USER_HOME:-${HOME}/.android}/bin/android-cli}"
GS_UNU_OPT_ANDROID_CLI_CACHE="${GS_UNU_OPT_ANDROID_CLI_CACHE:-${GLOBAL_STACK_DOCKER_ROOT_PATH:-/stack}/tools/android-cli}"
_OPT_STAGING="${GS_UNU_OPT_ROOT}/.gs-staging"
_OPT_MACHINE="${GS_UNU_OPT_MACHINE:-$(uname -m)}"

# ── Tool table ────────────────────────────────────────────────────────────────
# id → install dir (relative to the root), .env pin var, kind, launcher file name.
# A kind supplies _opt_<kind>_installed / _resolve / _version / _launcher.
_OPT_IDS=(idea phpstorm webstorm android_studio code devin sublime_text megit balena_etcher task bat sonar_scanner_cli android_cli)
# android_cli has no tree under the root: its dir entry names a path nothing creates, so the
# per-tree steps in main (sandbox, launcher) never see one. It lives at GS_UNU_OPT_ANDROID_CLI_DEST.
declare -A _OPT_DIR=([idea]=jetbrains/idea [phpstorm]=jetbrains/phpstorm [webstorm]=jetbrains/webstorm
  [android_studio]=android-studio [code]=code [devin]=devin [sublime_text]=sublime_text
  [megit]=megit [balena_etcher]=balena-etcher [task]=task [bat]=bat [sonar_scanner_cli]=sonar-scanner-cli
  [android_cli]=.not-under-opt/android-cli)
declare -A _OPT_PIN=([idea]=GLOBAL_STACK_IDEA_VERSION [phpstorm]=GLOBAL_STACK_PHPSTORM_VERSION
  [webstorm]=GLOBAL_STACK_WEBSTORM_VERSION [android_studio]=GLOBAL_STACK_ANDROID_STUDIO_VERSION
  [code]=GLOBAL_STACK_VSCODE_VERSION [devin]=GLOBAL_STACK_DEVIN_VERSION
  [sublime_text]=GLOBAL_STACK_SUBLIME_TEXT_VERSION [megit]=GLOBAL_STACK_MEGIT_VERSION
  [balena_etcher]=GLOBAL_STACK_BALENA_ETCHER_VERSION [task]=GLOBAL_STACK_TASK_VERSION
  [bat]=GLOBAL_STACK_BAT_VERSION [sonar_scanner_cli]=GLOBAL_STACK_SONAR_SCANNER_CLI_VERSION
  [android_cli]=GLOBAL_STACK_ANDROID_CLI_VERSION)
declare -A _OPT_KIND=([idea]=jetbrains [phpstorm]=jetbrains [webstorm]=jetbrains [android_studio]=studio
  [code]=vscode [devin]=devin [sublime_text]=sublime [megit]=megit [balena_etcher]=etcher
  [task]=task [bat]=bat [sonar_scanner_cli]=sonar [android_cli]=androidcli)
# Machines a row has an archive for (uname -m); default x86_64. Anything else is
# reported unsupported and skipped — never fed an x86_64 archive. Linux only.
declare -A _OPT_ARCHES=([sonar_scanner_cli]="x86_64 aarch64" [megit]="x86_64 aarch64")
# The launcher keeps the name the hand-made one had, so no duplicate menu entry appears.
declare -A _OPT_DESKTOP=([android_studio]=android-studio [balena_etcher]=balena-etcher)
# JetBrains-built IDEs: product code in data.services.jetbrains.com, launcher
# binary under bin/ (its icon is bin/<binary>.png), name, comment.
declare -A _OPT_JB_CODE=([idea]=IIU [phpstorm]=PS [webstorm]=WS)
declare -A _OPT_JB_BIN=([idea]=idea [phpstorm]=phpstorm [webstorm]=webstorm [android_studio]=studio)
declare -A _OPT_JB_NAME=([idea]="IntelliJ IDEA" [phpstorm]=PhpStorm [webstorm]=WebStorm
  [android_studio]="Android Studio")
declare -A _OPT_JB_COMMENT=([idea]="Java and Kotlin IDE" [phpstorm]="PHP IDE"
  [webstorm]="JavaScript and TypeScript IDE" [android_studio]="Android IDE")

_opt_log() { printf '[%-9s] %s\n' "$1" "$2"; }
_opt_err() { printf '[%-9s] %s\n' "$1" "$2" >&2; }

# The pin, read literally from the env file: no eval, last assignment wins.
_opt_pin() {
  [[ -f "${GS_UNU_OPT_ENV_FILE}" ]] || return 0
  sed -n "s/^$1=//p" "${GS_UNU_OPT_ENV_FILE}" | tail -n 1
}

# rm -rf, but only strictly inside the staging dir: the one place this script
# creates. Refuses the staging dir itself, anything outside it, and any path
# with a .. component.
_opt_rm_staging() {
  local p="${1:-}"
  case "${p}" in
    "${_OPT_STAGING}"/?*) ;;
    *)
      _opt_err REFUSED "rm outside ${_OPT_STAGING}/: '${p}'"
      return 1
      ;;
  esac
  case "/${p}/" in
    */../*)
      _opt_err REFUSED "rm of a path with '..': '${p}'"
      return 1
      ;;
  esac
  rm -rf -- "${p}"
}

# 0 when any process's executable lives inside $1 (a dir). Reads <proc>/*/exe
# links, so it matches the process image itself, not a command line that merely
# mentions the path (the pgrep -f self-match trap).
_opt_running() {
  local dir="${1%/}" exe link
  for exe in "${GS_UNU_OPT_PROC_DIR}"/[0-9]*/exe; do
    # Another user's process (or one that just exited) has an unreadable link:
    # EACCES/ENOENT. Neither can be running from our own install dir.
    link="$(readlink "${exe}" 2>/dev/null)" || continue
    [[ "${link}" == "${dir}/"* ]] && return 0
  done
  return 1
}

# ── Kind: jetbrains ──────────────────────────────────────────────────────────
_opt_jetbrains_installed() { # $1 id → installed version or empty
  local f="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}/product-info.json"
  [[ -f "${f}" ]] && jq -r '.version // empty' "${f}"
  return 0
}
_opt_jetbrains_version() { # $1 id $2 extracted tree → version
  jq -r '.version // empty' "$2/product-info.json"
}
_opt_jetbrains_resolve() { # $1 id $2 pin → "url<TAB>sha256"
  local code="${_OPT_JB_CODE[$1]}" json link sum
  json="$(curl -fsSL --retry 2 "https://data.services.jetbrains.com/products/releases?code=${code}&type=release")" || return 1
  link="$(jq -r --arg c "${code}" --arg v "$2" '.[$c][] | select(.version == $v) | .downloads.linux.link' <<<"${json}" | head -n 1)"
  sum="$(jq -r --arg c "${code}" --arg v "$2" '.[$c][] | select(.version == $v) | .downloads.linux.checksumLink' <<<"${json}" | head -n 1)"
  [[ -n "${link}" && -n "${sum}" ]] || {
    _opt_err FAILED "$1: ${2} is not in the JetBrains release list"
    return 1
  }
  sum="$(curl -fsSL --retry 2 "${sum}")" || {
    _opt_err FAILED "$1: checksum file not downloadable"
    return 1
  }
  printf '%s\t%s\n' "${link}" "${sum%% *}"
}
_opt_jetbrains_launcher() { # $1 id $2 install dir → .desktop text
  local bin="${_OPT_JB_BIN[$1]}" wm
  wm="$(jq -r '[.launch[]?.startupWmClass // empty][0] // empty' "$2/product-info.json")"
  printf '[Desktop Entry]\nVersion=1.5\nType=Application\nName=%s\nComment=%s\n' "${_OPT_JB_NAME[$1]}" "${_OPT_JB_COMMENT[$1]}"
  printf 'Exec=%s/bin/%s\nTryExec=%s/bin/%s\nIcon=%s/bin/%s.png\n' "$2" "${bin}" "$2" "${bin}" "$2" "${bin}"
  printf 'Terminal=false\nCategories=Development;IDE;\nStartupNotify=true\n'
  [[ -n "${wm}" ]] && printf 'StartupWMClass=%s\n' "${wm}"
  return 0
}

# ── Kind: studio (Android Studio) ────────────────────────────────────────────
# JetBrains-built, so the tree reads like one; but its pin is the BUILD id
# (AI-261.…), the only version the installed tree carries (product-info.json,
# build.txt) — and its downloads come from Google, listed with sha256 in the
# release list JetBrains publishes.
_opt_studio_installed() { _opt_jetbrains_installed "$@"; }
_opt_studio_version() { _opt_jetbrains_version "$@"; }
_opt_studio_launcher() { _opt_jetbrains_launcher "$@"; }
_opt_studio_resolve() { # $1 id $2 pin (AI-…) → "url<TAB>sha256"
  local json row
  json="$(curl -fsSL --retry 2 'https://jb.gg/android-studio-releases-list.json')" || return 1
  row="$(jq -r --arg b "$2" '[.content.item[] | select(.build == $b) | .download[]
    | select(.link | endswith("-linux.tar.gz"))][0] // empty | .link + "\t" + .checksum' <<<"${json}")"
  [[ -n "${row}" && "${row}" != *$'\t' ]] || {
    _opt_err FAILED "$1: build $2 has no linux archive in the release list"
    return 1
  }
  printf '%s\n' "${row}"
}

# ── Plain launchers (VS Code, Devin, Sublime) ────────────────────────────────
# No StartupWMClass: none of these vendors publishes one (Sublime's own .desktop
# sets none) and none could be read from a live window, so it is left to the
# shell rather than guessed. Exec takes %F, as Sublime's own launcher does.
_opt_plain_launcher() { # $1 name $2 comment $3 exec $4 icon $5 categories
  printf '[Desktop Entry]\nVersion=1.5\nType=Application\nName=%s\nComment=%s\n' "$1" "$2"
  printf 'Exec=%s %%F\nTryExec=%s\nIcon=%s\n' "$3" "$3" "$4"
  printf 'Terminal=false\nCategories=%s\nStartupNotify=true\n' "$5"
}

# ── Kind: vscode ─────────────────────────────────────────────────────────────
# Tree VSCode-linux-x64/; version in resources/app/package.json. Every release
# stays downloadable by version, with its sha256, from the versions API.
_opt_vscode_version() { jq -r '.version // empty' "$2/resources/app/package.json"; }
_opt_vscode_installed() {
  local t="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"
  [[ -f "${t}/resources/app/package.json" ]] && _opt_vscode_version "$1" "${t}"
  return 0
}
_opt_vscode_resolve() { # $1 id $2 pin
  local json
  json="$(curl -fsSL --retry 2 "https://update.code.visualstudio.com/api/versions/$2/linux-x64/stable")" || {
    _opt_err FAILED "$1: VS Code $2 is not in the versions API"
    return 1
  }
  jq -r --arg v "$2" 'select(.productVersion == $v and (.url // "") != "" and (.sha256hash // "") != "")
    | .url + "\t" + .sha256hash' <<<"${json}" | grep . || {
    _opt_err FAILED "$1: the versions API answer for $2 lacks a url or sha256"
    return 1
  }
}
_opt_vscode_launcher() {
  _opt_plain_launcher "Visual Studio Code" "Code editor" "$2/code" "$2/resources/app/resources/linux/code.png" "Development;IDE;"
}

# ── Kind: devin (Cognition's Windsurf build) ─────────────────────────────────
# Tree Devin/; the pin is product.json .windsurfVersion (the archive's version;
# .version is the VS Code base). The feed serves ONLY its latest build, with no
# versioned URL: a pin it no longer serves fails loudly instead of installing
# something else — bump the pin to what env-update proposes.
_opt_devin_version() { jq -r '.windsurfVersion // empty' "$2/resources/app/product.json"; }
_opt_devin_installed() {
  local t="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"
  [[ -f "${t}/resources/app/product.json" ]] && _opt_devin_version "$1" "${t}"
  return 0
}
_opt_devin_resolve() { # $1 id $2 pin
  local json latest
  json="$(curl -fsSL --retry 2 'https://windsurf-stable.codeium.com/api/update/linux-x64/stable/latest')" || return 1
  latest="$(jq -r '.windsurfVersion // empty' <<<"${json}")"
  if [[ "${latest}" != "$2" ]]; then
    _opt_err FAILED "$1: pin $2 is no longer downloadable — the feed serves only its latest build (${latest:-none}); set GLOBAL_STACK_DEVIN_VERSION=${latest}"
    return 1
  fi
  jq -r 'select((.url // "") != "" and (.sha256hash // "") != "") | .url + "\t" + .sha256hash' <<<"${json}" | grep . || {
    _opt_err FAILED "$1: the feed answer lacks a url or sha256"
    return 1
  }
}
_opt_devin_launcher() {
  _opt_plain_launcher Devin "AI code editor" "$2/devin-desktop" "$2/resources/app/resources/linux/code.png" "Development;IDE;"
}

# ── Kind: sublime ────────────────────────────────────────────────────────────
# Tree sublime_text/; the pin is the build number. The version is the first
# "Build NNNN" of changelog.txt — read, never by running the staged binary, which
# is unverified: Sublime publishes no checksum, so the build number is the only
# check an install gets (logged NOCHECKSUM).
_opt_sublime_version() { grep -oE -m 1 'Build [0-9]+' "$2/changelog.txt" | head -n 1 | grep -oE '[0-9]+'; }
_opt_sublime_installed() {
  local t="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"
  [[ -f "${t}/changelog.txt" ]] && _opt_sublime_version "$1" "${t}"
  return 0
}
_opt_sublime_resolve() { # $1 id $2 pin
  [[ "$2" =~ ^[0-9]+$ ]] || {
    _opt_err FAILED "$1: pin '$2' is not a build number"
    return 1
  }
  printf 'https://download.sublimetext.com/sublime_text_build_%s_x64.tar.xz\tnone\n' "$2"
}
_opt_sublime_launcher() {
  _opt_plain_launcher "Sublime Text" "Text editor for code, markup and prose" "$2/sublime_text" "$2/Icon/256x256/sublime-text.png" "Utility;TextEditor;"
}

# ── GitHub API ───────────────────────────────────────────────────────────────
# $1 path under api.github.com → JSON. Authenticated with GLOBAL_STACK_GITHUB_TOKEN
# when the env file sets it (its own budget, not the 60/h anonymous one the stack
# containers share); the header reaches curl on stdin, never in its argv.
_opt_gh_api() {
  local tok
  tok="$(_opt_pin GLOBAL_STACK_GITHUB_TOKEN)"
  if [[ -n "${tok}" ]]; then
    printf 'Authorization: Bearer %s\n' "${tok}" | curl -fsSL --retry 2 -H @- "https://api.github.com/$1"
  else
    curl -fsSL --retry 2 "https://api.github.com/$1"
  fi
}

# ── Kind: megit ──────────────────────────────────────────────────────────────
# Tree MeGit/; the pin is the tag (vX.Y.Z), read back from the name of
# plugins/com.eclipsesource.megit.plugin_<X.Y.Z>.<qualifier>.jar. MeGit publishes
# no checksum file: the sha256 is the asset digest GitHub serves via its API.
_opt_megit_version() {
  local jar
  for jar in "$2"/plugins/com.eclipsesource.megit.plugin_*.jar; do
    [[ -f "${jar}" ]] || continue
    jar="${jar##*/com.eclipsesource.megit.plugin_}"
    [[ "${jar}" =~ ^([0-9]+\.[0-9]+\.[0-9]+) ]] && printf 'v%s\n' "${BASH_REMATCH[1]}"
    return 0
  done
  return 0
}
_opt_megit_installed() { _opt_megit_version "$1" "${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"; }
_opt_megit_resolve() { # $1 id $2 pin (vX.Y.Z)
  local asset="megit-${2#v}-linux.gtk.${_OPT_MACHINE}.tar.gz" json row
  json="$(_opt_gh_api "repos/eclipsesource/megit/releases/tags/$2")" || {
    _opt_err FAILED "$1: release $2 not found on api.github.com"
    return 1
  }
  row="$(jq -r --arg a "${asset}" '.assets[]? | select(.name == $a and ((.digest // "") | startswith("sha256:")))
    | .browser_download_url + "\t" + (.digest | ltrimstr("sha256:"))' <<<"${json}" | head -n 1)"
  [[ -n "${row}" ]] || {
    _opt_err FAILED "$1: release $2 has no ${asset} with a sha256 digest"
    return 1
  }
  printf '%s\n' "${row}"
}
# MeGit ships no icon of its own; its window shows the Eclipse platform's. The
# StartupWMClass is the one the hand-made launcher carried.
_opt_megit_launcher() {
  local icon
  for icon in "$2"/plugins/org.eclipse.platform_*/eclipse512.png; do
    [[ -f "${icon}" ]] && break
    icon=""
  done
  printf '[Desktop Entry]\nVersion=1.5\nType=Application\nName=MeGit\nComment=Git client\n'
  printf 'Exec=%s/megit\nTryExec=%s/megit\n' "$2" "$2"
  [[ -n "${icon}" ]] && printf 'Icon=%s\n' "${icon}"
  printf 'Terminal=false\nCategories=Development;RevisionControl;\nStartupNotify=true\nStartupWMClass=megit\n'
}

# ── Kind: etcher (balenaEtcher) ──────────────────────────────────────────────
# Tree balenaEtcher-linux-x64/ (Etcher-linux-x64/ from v2.1.12; the extractor takes
# either) (Electron, Linux x64 only); the pin is the tag,
# read back from package.json inside resources/app.asar via the asar header —
# never by running it. sha256 from the release's SHA256SUMS.Linux.x64.txt
# (releases/download, not the API). The zip carries no icon (it is compiled into
# the binary), so the launcher has none.
_opt_etcher_version() {
  python3 - "$2/resources/app.asar" <<'PY'
import json, struct, sys
with open(sys.argv[1], "rb") as f:
    _, size, _, jlen = struct.unpack("<IIII", f.read(16))
    entry = json.loads(f.read(jlen))["files"]["package.json"]
    f.seek(8 + size + int(entry["offset"]))
    print("v" + json.loads(f.read(entry["size"]))["version"])
PY
}
_opt_etcher_installed() {
  local t="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"
  [[ -f "${t}/resources/app.asar" ]] && _opt_etcher_version "$1" "${t}"
  return 0
}
# v2.1.12 renamed the asset balenaEtcher-linux-x64-<v>.zip → Etcher-linux-x64-<v>.zip
# (v2.1.10 still has the old name): take whichever of the two the release's SHA256SUMS lists.
_opt_etcher_resolve() { # $1 id $2 pin (vX.Y.Z)
  local base="https://github.com/balena-io/etcher/releases/download/$2" v="${2#v}" sums hit
  sums="$(curl -fsSL --retry 2 "${base}/SHA256SUMS.Linux.x64.txt")" || {
    _opt_err FAILED "$1: SHA256SUMS.Linux.x64.txt for $2 not downloadable"
    return 1
  }
  hit="$(awk -v a="balenaEtcher-linux-x64-${v}.zip" -v b="Etcher-linux-x64-${v}.zip" \
    '$2 == a || $2 == b { print $1 "\t" $2; exit }' <<<"${sums}")"
  [[ -n "${hit}" ]] || {
    _opt_err FAILED "$1: SHA256SUMS.Linux.x64.txt for $2 lists neither balenaEtcher-linux-x64-${v}.zip nor Etcher-linux-x64-${v}.zip"
    return 1
  }
  printf '%s/%s\t%s\n' "${base}" "${hit#*$'\t'}" "${hit%%$'\t'*}"
}
# Electron refuses to start unless <tree>/chrome-sandbox is root-owned setuid: its main
# binary aborts with "The SUID sandbox helper binary was found, but is not configured
# correctly" (measured on Devin, 2026-09-29, after an upgrade left developer:developer
# 755). A plain install leaves exactly that, so for the three Electron apps the sandbox
# is fixed on the STAGED tree — without sudo nothing changes: the install fails and says
# how — and repaired in place when the tool is already current (see main).
# The JetBrains IDEs ship a jcef helper with a chrome-sandbox too, but the IDE itself is
# a JVM app: they are deliberately not in the set.
_OPT_ELECTRON=(code devin balena_etcher)
_opt_is_electron() { [[ " ${_OPT_ELECTRON[*]} " == *" $1 "* ]]; }
# "<owner>:<mode>" of <tree>/chrome-sandbox. The expected owner is root; a test runs as
# a user and points GS_UNU_OPT_SANDBOX_OWNER at itself.
_opt_sandbox_state() { stat -c '%U:%a' "$1/chrome-sandbox"; }
_opt_sandbox_ok() { [[ "$(_opt_sandbox_state "$1")" == "${GS_UNU_OPT_SANDBOX_OWNER}:4755" ]]; }
# sudo -n; with no cached credentials AND a tty, ask once (sudo -v) and retry. Never
# prompts without a tty — `yes y | global-unu.sh` and cron must not block on a
# password — so the caller reports the command to run instead.
_opt_sudo() {
  sudo -n "$@" && return 0
  [[ -t 0 ]] || return 1
  sudo -v && sudo -n "$@"
}
# chown first: chown(2) clears setuid, so a chmod placed before it is undone.
_opt_sandbox_fix() { _opt_sudo chown root:root "$1" && _opt_sudo chmod 4755 "$1"; }
_opt_electron_prepare() { # $1 id $2 staged tree
  local sb="$2/chrome-sandbox"
  [[ -f "${sb}" ]] || {
    _opt_err FAILED "$1: the archive has no chrome-sandbox — $1 could not start from it"
    return 1
  }
  if ! _opt_sandbox_fix "${sb}"; then
    _opt_err FAILED "$1: chrome-sandbox must be root-owned setuid (4755) and sudo has no cached credentials — run 'sudo -v', then re-run; installed copy untouched"
    return 1
  fi
}
# v2.1.12 ships balena-etcher and balenaEtcher as ABSOLUTE links into balena's CI runner
# (/home/runner/work/etcher/…/etcher), dangling on any other machine; the binary is etcher.
# The launcher and the shell aliases exec <tree>/balena-etcher, so a dangling one is pointed
# at etcher, relatively. Staged tree, after the sha256 and version checks; a link that
# resolves (older releases ship balena-etcher as the binary itself) is left alone.
_opt_etcher_prepare() { # $1 id $2 staged tree
  local l
  for l in balena-etcher balenaEtcher; do
    [[ -L "$2/${l}" && ! -e "$2/${l}" && -f "$2/etcher" && ! -L "$2/etcher" ]] || continue
    if ! ln -sfn etcher "$2/${l}"; then
      _opt_err FAILED "$1: cannot point the dangling ${l} at etcher — installed copy untouched"
      return 1
    fi
  done
  _opt_electron_prepare "$@"
}
_opt_vscode_prepare() { _opt_electron_prepare "$@"; }
_opt_devin_prepare() { _opt_electron_prepare "$@"; }
# The repair below hands a file in a user-writable tree to `sudo chmod 4755`, so it must only ever
# do that to the bytes a verified install put there (audit 2026-10-06 F3: it used to setuid-root
# whatever sat at that path). An install records their sha256 here; nothing else writes it.
_opt_sandbox_record() { printf '%s/%s.chrome-sandbox.sha256' "${GS_UNU_OPT_STATE_DIR}" "$1"; }
_opt_sha256() { sha256sum <"$1" | cut -d' ' -f1; }
# $1 id $2 INSTALLED tree → 0 the sandbox holds the recorded bytes; else 1 with the reason on stdout.
_opt_sandbox_trusted() {
  local rec want
  rec="$(_opt_sandbox_record "$1")"
  if [[ ! -s "${rec}" ]]; then
    printf 'no sha256 was recorded for it by a verified install'
    return 1
  fi
  want="$(head -n 1 "${rec}")"
  if [[ "$(_opt_sha256 "$2/chrome-sandbox")" != "${want}" ]]; then
    printf 'it does not match the sha256 recorded when it was installed from its checksummed archive'
    return 1
  fi
}
# There is no reinstall verb (an install runs only when the version differs): moving the tree
# aside makes the tool read as missing, so --apply installs the pin and records its digest again.
_opt_reinstall_hint() { printf "mv '%s' '%s.untrusted' && global-unu-opt.sh --apply --only=%s" "$2" "$2" "$1"; }
# $1 id $2 INSTALLED tree → 0 fine or repaired, 1 wrong and refused (untrusted bytes) or sudo unavailable.
_opt_electron_repair() {
  local sb="$2/chrome-sandbox" was why
  [[ -f "${sb}" ]] || return 0
  _opt_sandbox_ok "$2" && return 0
  was="$(_opt_sandbox_state "$2")"
  if ! why="$(_opt_sandbox_trusted "$1" "$2")"; then
    _opt_err REFUSED "$1: chrome-sandbox is ${was} but ${why} — NOT made setuid root. Reinstall it: $(_opt_reinstall_hint "$1" "$2")"
    return 1
  fi
  if _opt_sandbox_fix "${sb}"; then
    _opt_log REPAIRED "$1: chrome-sandbox ${was} → root:root 4755"
    return 0
  fi
  _opt_err FAILED "$1: chrome-sandbox is ${was}, so $1 cannot start (Electron aborts) and sudo has no cached credentials — run: sudo chown root:root '${sb}' && sudo chmod 4755 '${sb}'"
  return 1
}
_opt_etcher_launcher() {
  printf '[Desktop Entry]\nVersion=1.5\nType=Application\nName=balenaEtcher\nComment=Flash OS images to SD cards and USB drives\n'
  printf 'Exec=%s/balena-etcher\nTryExec=%s/balena-etcher\n' "$2" "$2"
  printf 'Terminal=false\nCategories=Utility;\nStartupNotify=true\n'
}

# ── CLI tools moved from global-unu.sh (on PATH via .profile, no launcher) ──
# task: a FLAT archive (no top dir), sha256 from the release's task_checksums.txt
# (github.com/…/releases/download, not the rate-limited API). Its version can only
# be read by running it — the installed copy, or a staged one that passed that sha256.
_opt_task_root() { printf '%s' "$1"; }
_opt_task_version() { # "Task version: v3.x (…)" (old) or "3.53.1"
  "$2/task" --version 2>/dev/null | head -n 1 | sed -E 's/^Task version: //; s/ .*//; s/^v?/v/'
}
_opt_task_installed() {
  local t="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"
  [[ -x "${t}/task" ]] && _opt_task_version "$1" "${t}"
  return 0
}
_opt_task_resolve() { # $1 id $2 pin (vX.Y.Z)
  local base="https://github.com/go-task/task/releases/download/$2" sums sum
  sums="$(curl -fsSL --retry 2 "${base}/task_checksums.txt")" || {
    _opt_err FAILED "$1: task_checksums.txt for $2 not downloadable"
    return 1
  }
  sum="$(awk '$2 == "task_linux_amd64.tar.gz" { print $1; exit }' <<<"${sums}")"
  [[ -n "${sum}" ]] || {
    _opt_err FAILED "$1: task_checksums.txt for $2 does not list task_linux_amd64.tar.gz"
    return 1
  }
  printf '%s\t%s\n' "${base}/task_linux_amd64.tar.gz" "${sum}"
}

# bat: publishes no checksum (neither a .sha256 nor a sums file); its version is
# the first "# vX.Y.Z" heading of CHANGELOG.md — read, never by running the binary.
_opt_bat_version() { grep -m 1 -oE '^# v[0-9][0-9.]*' "$2/CHANGELOG.md" | sed 's/^# //'; }
_opt_bat_installed() {
  local t="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"
  [[ -f "${t}/CHANGELOG.md" ]] && _opt_bat_version "$1" "${t}"
  return 0
}
_opt_bat_resolve() {
  printf 'https://github.com/sharkdp/bat/releases/download/%s/bat-%s-x86_64-unknown-linux-gnu.tar.gz\tnone\n' "$2" "$2"
}

# sonar-scanner-cli: a zip per arch with a bare-hash .sha256 beside it; version =
# lib/sonar-scanner-cli-<v>.jar. Its pin is shared with 00base (container install).
_opt_sonar_version() {
  local jar
  for jar in "$2"/lib/sonar-scanner-cli-*.jar; do
    [[ -f "${jar}" ]] || continue
    jar="${jar##*/sonar-scanner-cli-}"
    printf '%s\n' "${jar%.jar}"
    return 0
  done
}
_opt_sonar_installed() { _opt_sonar_version "$1" "${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}"; }
_opt_sonar_resolve() { # $1 id $2 pin
  local arch url sum
  case "${_OPT_MACHINE}" in
    x86_64) arch=x64 ;;
    aarch64) arch=aarch64 ;;
  esac
  url="https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-$2-linux-${arch}.zip"
  sum="$(curl -fsSL --retry 2 "${url}.sha256")" || {
    _opt_err FAILED "$1: ${url##*/}.sha256 not downloadable"
    return 1
  }
  printf '%s\t%s\n' "${url}" "${sum%% *}"
}

# ── Kind: androidcli (the Android CLI binary, not a tree) ────────────────────
# The `android` launcher (tools/android/cmdline-tools/…/bin/android, on the host PATH) execs
# ${ANDROID_USER_HOME:-$HOME/.android}/bin/android-cli and downloads `latest` there when it is
# absent; nothing else installs it, so the host copy drifted (1.0.15985488 on 2026-11-24 while the
# containers had 1.1.16919734). The sync script owns the whole install — versioned URL, published
# .sha256, the shared tools/ cache, an atomic swap — so this kind only delegates. Installed version
# = what a verified install recorded, and only while the bytes are unchanged: an `android update`
# reads as missing, and --apply puts the pin back. Nothing is ever executed to read it.
_opt_androidcli_installed() {
  [[ -f "${GS_UNU_OPT_ANDROID_CLI_SYNC}" ]] || return 0
  # `--installed` exits 0 by contract; a non-zero (bad --dest, a broken script) reads as missing so
  # one row cannot abort --check for every tool, and its stderr is left visible to say why (16k).
  bash "${GS_UNU_OPT_ANDROID_CLI_SYNC}" --installed --dest="${GS_UNU_OPT_ANDROID_CLI_DEST}" || true
}
_opt_androidcli_install() { # $1 id $2 pin → 0 installed, 1 failed
  if [[ ! -f "${GS_UNU_OPT_ANDROID_CLI_SYNC}" ]]; then
    _opt_err FAILED "$1: ${GS_UNU_OPT_ANDROID_CLI_SYNC} not found — is /stack checked out there?"
    return 1
  fi
  bash "${GS_UNU_OPT_ANDROID_CLI_SYNC}" --apply --pin="$2" --dest="${GS_UNU_OPT_ANDROID_CLI_DEST}" \
    --cache="${GS_UNU_OPT_ANDROID_CLI_CACHE}" || {
    _opt_err FAILED "$1: the sync script failed (above) — installed copy untouched"
    return 1
  }
}

# ── Engine ───────────────────────────────────────────────────────────────────
# $1 extract dir → the single top-level entry (the app tree), or fail.
_opt_single_root() {
  local entries=("$1"/*)
  [[ ${#entries[@]} -eq 1 && -d "${entries[0]}" ]] || {
    _opt_err FAILED "archive does not hold exactly one top-level dir"
    return 1
  }
  printf '%s' "${entries[0]}"
}

_opt_extract() { # $1 archive $2 url (for the format) $3 dest
  case "$2" in
    *.tar.gz | *.tgz) tar -xzf "$1" -C "$3" ;;
    *.tar.xz) tar -xJf "$1" -C "$3" ;;
    *.zip) unzip -q "$1" -d "$3" ;;
    *)
      _opt_err FAILED "unknown archive format: $2"
      return 1
      ;;
  esac
}

# $1 id $2 pin → 0 installed, 1 failed, 3 skipped (running)
#
# set -e is INERT in here: main calls `_opt_install … || rc=$?`, and bash ignores -e
# in anything on the left of ||. Every command whose failure matters is checked
# explicitly — an unchecked failed `mv` of the old tree once let the next `mv` move
# the new tree INSIDE it and report INSTALLED (bin/tests/global-unu-opt.test.sh 8a).
_opt_install() {
  local id="$1" pin="$2" kind="${_OPT_KIND[$1]}"
  local final="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}" stage="${_OPT_STAGING}/$1"
  local res url sum tree got

  if [[ -d "${final}" ]] && _opt_running "${final}"; then
    _opt_log SKIPPED "${id}: running from ${final} — close it and re-run to install ${pin}"
    return 3
  fi
  # Two failure paths below park the previous tree at ${stage}/old and say so; never
  # wipe staging over it — that would delete the only copy with nothing installed.
  if [[ -e "${stage}/old" && -e "${final}" ]]; then
    _opt_err FAILED "${id}: a previous run parked a tree at ${stage}/old AND ${final} exists — compare them, keep one, remove ${stage}/old, then re-run"
    return 1
  elif [[ -e "${stage}/old" ]]; then
    _opt_err FAILED "${id}: a previous run left the installed tree at ${stage}/old — put it back with: mv '${stage}/old' '${final}'"
    return 1
  fi
  if [[ -e "${stage}" ]] && ! _opt_rm_staging "${stage}"; then return 1; fi
  if ! mkdir -p "${stage}/x"; then
    _opt_err FAILED "${id}: cannot create ${stage}"
    return 1
  fi

  if ! res="$("_opt_${kind}_resolve" "${id}" "${pin}")"; then
    _opt_rm_staging "${stage}"
    return 1
  fi
  url="${res%%$'\t'*}" sum="${res#*$'\t'}"
  _opt_log DOWNLOAD "${id} ${pin}: ${url}"
  if ! curl -fsSL --retry 2 -o "${stage}/archive" "${url}"; then
    _opt_err FAILED "${id}: download failed — installed copy untouched"
    _opt_rm_staging "${stage}"
    return 1
  fi
  if [[ "${sum}" == none ]]; then
    _opt_log NOCHECKSUM "${id}: the vendor publishes no checksum — verified by version only"
  elif ! printf '%s  %s\n' "${sum}" "${stage}/archive" | sha256sum -c --status; then
    _opt_err FAILED "${id}: sha256 mismatch — installed copy untouched"
    _opt_rm_staging "${stage}"
    return 1
  fi
  local root_fn=_opt_single_root
  declare -F "_opt_${kind}_root" >/dev/null && root_fn="_opt_${kind}_root"
  if ! _opt_extract "${stage}/archive" "${url}" "${stage}/x" || ! tree="$("${root_fn}" "${stage}/x")"; then
    _opt_rm_staging "${stage}"
    return 1
  fi
  got="$("_opt_${kind}_version" "${id}" "${tree}" 2>/dev/null || true)"
  if [[ "${got}" != "${pin}" ]]; then
    _opt_err FAILED "${id}: the archive holds '${got}', not the pin ${pin} — installed copy untouched"
    _opt_rm_staging "${stage}"
    return 1
  fi

  # A kind may need one more step on the verified tree before it goes live (the Electron
  # apps: a root setuid chrome-sandbox). It runs in staging, so a failure changes nothing.
  if declare -F "_opt_${kind}_prepare" >/dev/null && ! "_opt_${kind}_prepare" "${id}" "${tree}"; then
    _opt_rm_staging "${stage}"
    return 1
  fi
  # The digest a later repair may setuid, taken HERE: these bytes come from an archive that passed
  # its sha256, and the staged tree is not yet in the user-writable install dir. Written only once
  # the swap has succeeded. A kind without a published checksum (none of the Electron ones today)
  # records nothing, so its repair refuses.
  local sandbox_sum=""
  if _opt_is_electron "${id}" && [[ "${sum}" != none ]]; then
    sandbox_sum="$(_opt_sha256 "${tree}/chrome-sandbox")"
  fi

  # The download can take minutes: the app may have been started meanwhile.
  if [[ -d "${final}" ]] && _opt_running "${final}"; then
    _opt_log SKIPPED "${id}: running (started during the download) — close it and re-run to install ${pin}"
    _opt_rm_staging "${stage}"
    return 3
  fi
  if ! mkdir -p "$(dirname "${final}")"; then
    _opt_err FAILED "${id}: cannot create $(dirname "${final}") — nothing changed"
    _opt_rm_staging "${stage}"
    return 1
  fi
  if [[ -e "${final}" ]] && ! mv "${final}" "${stage}/old"; then
    _opt_err FAILED "${id}: cannot move the installed tree aside — installed copy untouched"
    _opt_rm_staging "${stage}"
    return 1
  fi
  # A target that exists now would swallow the new tree as a subdirectory.
  if [[ -e "${final}" ]]; then
    if [[ -e "${stage}/old" ]]; then
      _opt_err FAILED "${id}: ${final} reappeared during the swap — previous tree kept at ${stage}/old"
    else
      _opt_err FAILED "${id}: ${final} appeared during the swap — nothing changed"
      _opt_rm_staging "${stage}"
    fi
    return 1
  fi
  if ! mv "${tree}" "${final}"; then
    if [[ -e "${stage}/old" ]] && ! mv "${stage}/old" "${final}"; then
      _opt_err FAILED "${id}: swap failed AND the restore failed — previous tree is at ${stage}/old"
      return 1
    fi
    _opt_err FAILED "${id}: could not move the new tree into place — old copy restored"
    _opt_rm_staging "${stage}"
    return 1
  fi
  # The new tree is in place: what sat at old/ is now superseded, not parked, so a
  # leftover must never trip the parked-tree guard above. The next run wipes it.
  if [[ -e "${stage}/old" ]] && ! mv "${stage}/old" "${stage}/superseded"; then
    _opt_err WARN "${id}: could not rename ${stage}/old to superseded — remove it by hand"
  fi
  _opt_rm_staging "${stage}" || _opt_err WARN "${id}: installed, but ${stage} could not be removed"
  if [[ -n "${sandbox_sum}" ]] && ! { mkdir -p "${GS_UNU_OPT_STATE_DIR}" \
    && printf '%s\n' "${sandbox_sum}" >"$(_opt_sandbox_record "${id}").gs-tmp" \
    && mv "$(_opt_sandbox_record "${id}").gs-tmp" "$(_opt_sandbox_record "${id}")"; }; then
    _opt_err WARN "${id}: installed, but its chrome-sandbox digest could not be recorded in ${GS_UNU_OPT_STATE_DIR} — a later repair will refuse it"
  fi
  _opt_log INSTALLED "${id} ${pin}"
}

# $1 id → 0 unchanged/written, 1 invalid or unwritable. Sets _OPT_LAUNCHERS_CHANGED.
# Generated from whatever tree is installed — also after a SKIPPED or FAILED
# install, and for an unmanaged (empty pin) tool: all 9 launchers are managed.
_opt_launcher() {
  local id="$1" final="${GS_UNU_OPT_ROOT}/${_OPT_DIR[$1]}" name="${_OPT_DESKTOP[$1]:-$1}"
  local dest="${GS_UNU_OPT_APPS_DIR}/${name}.desktop" tmp rc=0
  tmp="$(mktemp -d)"
  if ! "_opt_${_OPT_KIND[$1]}_launcher" "${id}" "${final}" >"${tmp}/${name}.desktop"; then
    _opt_err FAILED "${id}: could not generate its launcher — ${dest} left as it was"
    rc=1
  elif [[ -f "${dest}" ]] && cmp -s "${tmp}/${name}.desktop" "${dest}"; then
    :
  elif ! desktop-file-validate "${tmp}/${name}.desktop" >&2; then
    _opt_err FAILED "${id}: generated launcher is invalid — ${dest} left as it was"
    rc=1
  elif ! { mkdir -p "${GS_UNU_OPT_APPS_DIR}" && cp "${tmp}/${name}.desktop" "${dest}.gs-tmp" && mv "${dest}.gs-tmp" "${dest}"; }; then
    _opt_err FAILED "${id}: could not write ${dest}"
    rc=1
  else
    _opt_log LAUNCHER "${id}: wrote ${dest}"
    _OPT_LAUNCHERS_CHANGED=1
  fi
  rm -rf "${tmp}"
  return "${rc}"
}

_opt_usage() {
  sed -n '2,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

main() {
  local mode=check only="" arg id
  for arg in "$@"; do
    case "${arg}" in
      --check) mode=check ;;
      --apply) mode=apply ;;
      --only=*) only="${arg#--only=}" ;;
      -h | --help)
        _opt_usage
        return 0
        ;;
      *)
        _opt_err USAGE "unknown argument: ${arg}"
        return 2
        ;;
    esac
  done
  local ids=("${_OPT_IDS[@]}")
  if [[ -n "${only}" ]]; then
    IFS=',' read -r -a ids <<<"${only}"
    for id in "${ids[@]}"; do
      [[ -n "${_OPT_KIND[${id}]:-}" ]] || {
        _opt_err USAGE "unknown tool '${id}' (known: ${_OPT_IDS[*]})"
        return 2
      }
    done
  fi

  local failed=0 pin cur rc tree
  _OPT_LAUNCHERS_CHANGED=0
  for id in "${ids[@]}"; do
    if [[ " ${_OPT_ARCHES[${id}]:-x86_64} " != *" ${_OPT_MACHINE} "* ]]; then
      _opt_log unsupported "${id}: no ${_OPT_MACHINE} build is published — skipped"
      continue
    fi
    pin="$(_opt_pin "${_OPT_PIN[${id}]}")"
    tree="${GS_UNU_OPT_ROOT}/${_OPT_DIR[${id}]}"
    cur="$("_opt_${_OPT_KIND[${id}]}_installed" "${id}")"
    if [[ -z "${pin}" ]]; then
      _opt_log unmanaged "${id}: ${_OPT_PIN[${id}]} is empty or absent${cur:+ (installed ${cur})}"
    elif [[ "${cur}" == "${pin}" ]]; then
      _opt_log current "${id} ${cur}"
      # An install leaves developer 755 and a current tool never re-enters _opt_install,
      # so this is the only place a wrong sandbox is ever put right.
      if [[ "${mode}" == apply ]] && _opt_is_electron "${id}" && [[ -d "${tree}" ]]; then
        _opt_electron_repair "${id}" "${tree}" || failed=1
      fi
    elif [[ "${mode}" == check ]]; then
      _opt_log "$([[ -n "${cur}" ]] && echo outdated || echo missing)" "${id} ${cur:-—} → ${pin}"
    else
      rc=0
      # A kind that is not an archive-to-tree swap brings its own installer (androidcli).
      if declare -F "_opt_${_OPT_KIND[${id}]}_install" >/dev/null; then
        "_opt_${_OPT_KIND[${id}]}_install" "${id}" "${pin}" || rc=$?
      else
        _opt_install "${id}" "${pin}" || rc=$?
      fi
      ((rc == 1)) && failed=1
    fi
    # --check stays read-only and sudo-free: it only reports what --apply would repair.
    if [[ "${mode}" == check ]] && _opt_is_electron "${id}" && [[ -f "${tree}/chrome-sandbox" ]] && ! _opt_sandbox_ok "${tree}"; then
      local why
      if why="$(_opt_sandbox_trusted "${id}" "${tree}")"; then
        _opt_log sandbox "${id}: chrome-sandbox is $(_opt_sandbox_state "${tree}"), must be ${GS_UNU_OPT_SANDBOX_OWNER}:4755 — Electron will not start; --apply repairs it"
      else
        _opt_log sandbox "${id}: chrome-sandbox is $(_opt_sandbox_state "${tree}"), must be ${GS_UNU_OPT_SANDBOX_OWNER}:4755 — Electron will not start, and --apply will refuse to repair it: ${why}. Reinstall it: $(_opt_reinstall_hint "${id}" "${tree}")"
      fi
    fi
    if [[ "${mode}" == apply && -d "${GS_UNU_OPT_ROOT}/${_OPT_DIR[${id}]}" ]] \
      && declare -F "_opt_${_OPT_KIND[${id}]}_launcher" >/dev/null; then
      _opt_launcher "${id}" || failed=1
    fi
  done
  # The menu cache is an optimisation over the files just written; a failed refresh
  # is reported, not fatal — the launchers themselves are already in place.
  if ((_OPT_LAUNCHERS_CHANGED)) && command -v update-desktop-database >/dev/null; then
    update-desktop-database "${GS_UNU_OPT_APPS_DIR}" || _opt_err WARN "update-desktop-database failed on ${GS_UNU_OPT_APPS_DIR}"
  fi
  return "${failed}"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
