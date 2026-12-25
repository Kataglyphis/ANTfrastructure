#!/usr/bin/env bash
# bundle-loader.sh with a stand-in readelf and loader: which of glibc's libraries travel; not covered: a real glibc, which test-linux-closure-install.sh runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/06-packaging/glibc-sonames.txt
LOADER="${TESTS_DIR}/../06-packaging/bundle-loader.sh"
source "${TESTS_DIR}/../06-packaging/glibc-sonames.sh"
_names=()
glibc_sonames _names
_work="$(t_mktemp -d)"

# The image's glibc folder: a loader, every listed library and two that are not glibc's.
export STUB_LOADER="${_work}/host/ld-linux-x86-64.so.2"
mkdir -p "${_work}/host" "${_work}/tools"
cat > "${STUB_LOADER}" <<'STUB'
#!/bin/bash
case "$1:${3:-}" in
  --version:) echo 'ld.so (Stand-in GLIBC) stable release version 2.43.' ;;
  --library-path:--argv0) STUB_LIBRARY_PATH="$2" exec "${@:5}" ;;
  *) exit 9 ;;
esac
STUB
# readelf -l names that loader; no file has a run path.
cat > "${_work}/tools/readelf" <<'STUB'
#!/usr/bin/env bash
[ "$1" != -l ] || printf '      [Requesting program interpreter: %s]\n' "${STUB_LOADER:?}"
STUB
chmod +x "${_work}/tools/readelf" "${STUB_LOADER}"
for _name in "${_names[@]}" libm-2.43.so libsystemd.so.0; do
  case "${_name}" in *'*'*) ;; *) printf '%s' "${_name}" > "${_work}/host/${_name}" ;; esac
done

# _bundle <name>: a fresh bundle whose program prints what the launcher handed it.
_bundle() {
  mkdir -p "${_work}/$1/lib"
  cat > "${_work}/$1/app" <<'APP'
#!/bin/bash
printf 'device=%s gst=%s registry=%s kept=%s ld=%s loader=%s args=%s\n' "${DEMO_DEVICE-unset}" "${GST_PLUGIN_PATH-unset}" \
  "${GST_REGISTRY-unset}" "${OTHER-unset}" "${LD_LIBRARY_PATH-unset}" "${STUB_LIBRARY_PATH-host}" "$*"
APP
  chmod +x "${_work}/$1/app"
  printf '%s' "${_work}/$1"
}
# _load <bundle> [options]: puts the launcher in the program's place.
_load() { local bundle="$1"; shift; PATH="${_work}/tools:${PATH}" bash "${LOADER}" --beside "$@" "${bundle}" "${bundle}/lib" app; }
# _run <bundle> [VAR=value...]: the launcher's program under a clean environment.
_run() { local bundle="$1"; shift; env -i PATH="${PATH}" STUB_LOADER="${STUB_LOADER}" "$@" "${bundle}/app" one two; }

t_case "every library of the list travels, and nothing else that sits beside the loader"
b="$(_bundle plain)"
t_assert_ok _load "${b}"
for _name in "${_names[@]}"; do
  case "${_name}" in *'*'*) ;; *) t_assert_eq "${_name}" "$(cat "${b}/lib/glibc/${_name}" 2>/dev/null)" "the image's ${_name}" ;; esac
done
t_assert_fails test -e "${b}/lib/glibc/libsystemd.so.0"
t_assert_fails test -e "${b}/lib/glibc/libm-2.43.so"
t_assert_ok test -x "${b}/ld-linux-x86-64.so.2"

t_summary
