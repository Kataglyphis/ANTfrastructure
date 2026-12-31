# shellcheck shell=bash
# What the browser engine suites share, WEB being the build's folder: its shared functions, a work folder, stand-ins for Emscripten's pins, the compiler cache and the media helpers.
t_source_functions "${WEB}/../web/emscripten-env.sh" web_fetch_source web_fetch_emsdk web_fetch_emdawn web_clear_native_env web_emscripten_env web_build_wanted \
  web_build_install web_install_version web_install_files web_install_licences || exit 1
t_private_tmpdir
WORK="$(t_mktemp -d)"
export CALLS="${WORK}/calls"
OUT="${WORK}/out"

# The one step a case makes fail.
BROKEN=
_breaks() { case "${BROKEN}" in "$1") return 0 ;; esac; return 1; }
uname() { if [ "$1" = -m ]; then printf '%s\n' "${MACHINE:-x86_64}"; else command uname "$@"; fi; }
ort_emsdk_load_pins() { if _breaks pins; then return 1; fi; export ORT_EMSDK_COMMIT=emsdk-pin; }
ort_emsdk_install() { printf 'emsdk %s\n' "${1##*/}" >> "${CALLS}"; }
compiler_cache_launcher_env() { :; }
compiler_cache_launcher() { if _breaks launcher; then return 1; fi; printf '/cache/launcher'; }
media_jobs() { printf 3; }
# The build's name is the last argument of either check.
node() { local name="${!#}"; printf 'check %s\n' "${name##*/}" >> "${CALLS}"; if _breaks "check ${name##*/}"; then return 1; fi; }
git() { printf 'git %s\n' "${*:3}" >> "${CALLS}"; if _breaks submodules; then return 1; fi; }
download_verified_file() { printf 'fetch %s %s\n' "${1##*/}" "$2" >> "${CALLS}"; printf 'x' > "$3"; if _breaks "fetch ${1##*/}"; then return 1; fi; }
retry() { shift 3; "$@"; }
info() { echo "$1"; }
err() { info "ERROR $1"; exit 1; }

# <text> <command>...: the command exits 1 and says the text.
_refuses() { local text="$1" out rc=0; shift; out="$("$@" 2>&1)" || rc=$?; t_assert_eq 1 "${rc}" "$*"; t_assert_contains "${out}" "${text}"; }

# <file under OUT>...: a run of the suite's _run passes, ships exactly these and leaves no work folder.
_ships() {
  _run BROKEN= > "${WORK}/log"; t_assert_eq 0 "$?" "$(cat "${WORK}/log")"
  t_assert_eq "$*" "$(cd "${OUT}" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | xargs)"
  t_assert_fails test -e "${OUT}.work"
}

# <repo> <dir> <pin> <file>...: what clone_or_update_repo leaves: these texts, and Emscripten's.
_stub_clone() {
  local file repo="${1##*/}"
  printf 'clone %s %s\n' "${repo%.git}" "$3" >> "${CALLS}"
  if _breaks "clone ${repo%.git}"; then return 1; fi
  for file in "${@:4}" upstream/emscripten/LICENSE upstream/emscripten/system/lib/libc/musl/COPYRIGHT; do
    mkdir -p "$2/$(dirname "${file}")"
    printf 'licence of %s' "$1" > "$2/${file}"
  done
  printf ':\n' > "$2/emsdk_env.sh"
}

# <build dir> <file>...: a build that leaves these files, each holding its own suffix.
_stub_build() {
  local file
  mkdir -p "$1"
  for file in "${@:2}"; do printf '%s' "${file##*.}" > "$1/${file}"; done
  if _breaks "build ${1##*/}"; then return 7; fi
}

# <dir>: Dawn's bindings, unpacked.
_stub_emdawn() { mkdir -p "$1/emdawnwebgpu_pkg/webgpu_cpp"; printf 'dawn' > "$1/emdawnwebgpu_pkg/webgpu_cpp/LICENSE"; }

# <prefix> <VAR=value>...: what _run exports beside the engine's two folders.
_engine() { SETTINGS=("$1_WEB_OUTPUT_DIR=${OUT}" "$1_WEB_WORK_DIR=${OUT}.work" "${@:2}"); }

# <VAR=value>...: main in a fresh output folder, its calls in CALLS.
_run() {
  local setting
  : > "${CALLS}"
  rm -rf "${OUT}" "${OUT}.work"
  ( export BROKEN SCRIPT_DIR="${WEB}"
    for setting in "${SETTINGS[@]}" "$@"; do export "${setting?}"; done
    set -e; main ) 2>&1
}
