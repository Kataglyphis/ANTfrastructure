#!/usr/bin/env bash
# bundle-loader.sh with a stand-in readelf and loader: which of glibc's libraries travel and what a launcher's environment options do; not covered: a real glibc, which test-linux-closure-install.sh runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: cmake/CPackCommon.cmake linux/scripts/06-packaging/glibc-sonames.txt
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

t_case "a launcher without environment options has no line for them"
t_assert_eq "# Not read" "$(sed -n 4p "${b}/app" | cut -c1-10)"
t_assert_eq "device=mine gst=/host registry=/host/r kept=yes ld=unset loader=host args=one two" \
  "$(_run "${b}" DEMO_DEVICE=mine GST_PLUGIN_PATH=/host GST_REGISTRY=/host/r OTHER=yes)"

_flags=(--default-env DEMO_DEVICE=cuda --unset-env GST_PLUGIN_PATH --unset-env GST_REGISTRY)
b="$(_bundle env)"
t_case "--default-env and --unset-env hold on both glibc paths"
t_assert_ok _load "${b}" "${_flags[@]}"
for _path in "" 1; do
  _loader=host
  [ -z "${_path}" ] || _loader="${b}/lib/glibc:${b}/lib"
  t_assert_eq "device=cuda gst=unset registry=unset kept=yes ld=/sdk loader=${_loader} args=one two" \
    "$(_run "${b}" KATAGLYPHIS_BUNDLED_GLIBC="${_path}" GST_PLUGIN_PATH=/host GST_REGISTRY=/host/r OTHER=yes LD_LIBRARY_PATH=/sdk)"
done

t_case "--default-env: the user's value wins, an empty one does not count"
t_assert_contains "$(_run "${b}" DEMO_DEVICE=cpu)" "device=cpu "
t_assert_contains "$(_run "${b}" DEMO_DEVICE=)" "device=cuda "

t_case "--unset-env LD_LIBRARY_PATH drops the host's directories and keeps the bundle's"
b="$(_bundle order)"
mkdir -p "${b}/extra"
t_assert_ok _load "${b}" --library-path extra --unset-env LD_LIBRARY_PATH
t_assert_contains "$(_run "${b}" LD_LIBRARY_PATH=/sdk)" "ld=${b}/extra loader=host "
b="${_work}/env"

t_case "a rerun keeps a launcher with the same environment lines and refuses any other set"
t_assert_contains "$(_load "${b}" "${_flags[@]}" 2>&1)" "already a launcher"
t_assert_contains "$(_load "${b}" 2>&1)" "different environment lines"
t_assert_fails _load "${b}" --default-env DEMO_DEVICE=cuda --unset-env GST_PLUGIN_PATH
t_assert_fails _load "${b}" --default-env DEMO_DEVICE=cpu --unset-env GST_PLUGIN_PATH --unset-env GST_REGISTRY
t_assert_fails _load "${_work}/plain" --unset-env GST_REGISTRY

t_case "what Bash would expand, or no variable name, is refused before the bundle is touched"
b="$(_bundle refused)"
for _bad in 'A=$(id)' 'A=`id`' 'A=x y' 'A=x"y' 'A=x}y' 'A=x\y' 'A=' 'A' '1A=x' 'A B=x' '=x'; do
  t_assert_fails _load "${b}" --default-env "${_bad}"
done
for _bad in '' 'A B' 'A;id' '1A' 'A=x'; do t_assert_fails _load "${b}" --unset-env "${_bad}"; done
t_assert_contains "$(_load "${b}" --unset-env DEMO_DEVICE --default-env DEMO_DEVICE=cuda 2>&1)" "both unset and given a default"
t_assert_contains "$(_load "${b}" --default-env DEMO_DEVICE=cuda --default-env OTHER=x --default-env DEMO_DEVICE=cpu 2>&1)" "DEMO_DEVICE is given two defaults"
# Every variable that the launcher sets or reads into, taken from one that has them all.
_own="$(_bundle own)"
t_assert_ok _load "${_own}" --external-library-path
_names_set="$(grep -oE '^ *[a-z_]+=|for [a-z_]+ in|read -r .* <<<' "${_own}/app" | sed -E 's/read|-r|-a|for | in|<<<|=//g' | tr -s ' ' '\n' | sort -u)"
t_assert_contains "${_names_set}" "external_library_dirs"
for _name in ${_names_set} PATH UID EUID PPID SHELLOPTS BASHOPTS BASH_VERSINFO; do
  t_assert_contains "$(_load "${b}" --unset-env OTHER --unset-env "${_name}" 2>&1)" "the launcher needs ${_name} itself"
  t_assert_contains "$(_load "${b}" --unset-env OTHER --default-env "${_name}=/x" 2>&1)" "the launcher needs ${_name} itself"
done
t_assert_fails test -e "${b}/app.bin"

t_case "kataglyphis_install_linux_closure hands UNSET_ENV to the loader, and refuses it without LOADER"
t_needs "cmake" command -v cmake
t_needs "ninja" command -v ninja
mkdir -p "${_work}/project"
cat > "${_work}/project/CMakeLists.txt" <<'CMAKE'
cmake_minimum_required(VERSION 3.25)
project(fixture LANGUAGES NONE)
include("${HUB}/cmake/CPackCommon.cmake")
add_executable(app IMPORTED)
set_property(TARGET app PROPERTY IMPORTED_LOCATION /opt/app)
kataglyphis_install_linux_closure(PRIVATE_DIR fixture TARGETS app ${OPTIONS})
CMAKE
# _configure <build dir> <options>: only writes the install code, runs none of it.
_configure() {
  cmake -G Ninja -S "${_work}/project" -B "${_work}/$1" -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_INSTALL_LIBDIR=lib \
    -DHUB="${TESTS_DIR}/../../.." "-DOPTIONS=$2" 2>&1
}
t_assert_ok _configure unset "LOADER;UNSET_ENV;GST_PLUGIN_PATH;GST_REGISTRY"
t_assert_contains "$(grep -F bundle-loader.sh "${_work}/unset/cmake_install.cmake")" ' --unset-env "GST_PLUGIN_PATH" --unset-env "GST_REGISTRY" "'
t_assert_contains "$(_configure no-loader "UNSET_ENV;GST_PLUGIN_PATH")" "UNSET_ENV requires LOADER"

t_summary
