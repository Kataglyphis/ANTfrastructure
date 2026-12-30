# shellcheck shell=bash
# What test-opencv-web.sh and test-iree-web.sh share: stand-ins for Emscripten's pins, the compiler cache and the media helpers. Set WORK first.
export CALLS="${WORK:?set WORK before sourcing web-build-fixture.sh}/calls"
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
retry() { shift 3; "$@"; }
info() { echo "$1"; }
err() { info "ERROR $1"; exit 1; }

# <text> <command>...: the command exits 1 and says the text.
_refuses() { local text="$1" out rc=0; shift; out="$("$@" 2>&1)" || rc=$?; t_assert_eq 1 "${rc}" "$*"; t_assert_contains "${out}" "${text}"; }

# <file under OUT>...: a run of the suite's _run passes, ships exactly these and leaves no work folder.
_ships() {
  _run > "${WORK}/log"; t_assert_eq 0 "$?" "$(cat "${WORK}/log")"
  t_assert_eq "$*" "$(cd "${OUT}" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | xargs)"
  t_assert_fails test -e "${OUT}.work"
}
