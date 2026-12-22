#!/usr/bin/env bash
# Both Python trees name only compiler tools the image runs and link libpython into nothing; see docs/consumer-image-contract.md#the-free-threaded-python
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless "a POSIX python3" t_posix_python
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
FIXER="${SCRIPTS}/06-packaging/free-threaded-sysconfig-tools.py"
TORCH="${SCRIPTS}/../Dockerfile.torch"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT
_tool() { mkdir -p "$(dirname "$1")"; printf '#!/bin/sh\n' > "$1"; chmod +x "$1"; }

# <prefix> <gcc-bin> [LIBPYTHON]: a cross-built 3.14t tree as the riscv64 image ships it, the toolchain stage's paths recorded.
_tree() {
  local lib="$1/lib/python3.14t" g="$2/riscv64-linux-gnu" libpython="${3:-}"
  mkdir -p "${lib}/config-3.14t-riscv64-linux-gnu" "$1/lib/pkgconfig" "$1/bin"
  cat > "${lib}/_sysconfigdata_t_linux_riscv64-linux-gnu.py" <<EOF
# system configuration generated and used by the sysconfig module
build_time_vars = {'AR': '${g}-ar',
 'CC': '${g}-gcc',
 'CXX': '${g}-g++',
 'GCC_AR': '${g}-gcc-ar',
 'LDSHARED': '${g}-gcc -shared -L/usr/lib/riscv64-linux-gnu',
 'LIBPYTHON': '${libpython}',
 'LINKCC': '${g}-gcc',
 'Py_GIL_DISABLED': 1}
EOF
  printf '{"AR": "%s-ar", "CC": "%s-gcc", "LIBPYTHON": "%s"}\n' "${g}" "${g}" "${libpython}" > "${lib}/_sysconfig_vars_t_linux_riscv64-linux-gnu.json"
  printf 'AR=\t\t%s-ar\nCC=\t\t%s-gcc\nLIBPYTHON=%s\nSTATIC_LIBPYTHON=\t0\n' "${g}" "${g}" "${libpython}" > "${lib}/config-3.14t-riscv64-linux-gnu/Makefile"
  printf 'Libs.private: -ldl \nLibs: -L${libdir} %s\nCflags: -I${includedir}/python3.14t\n' "${libpython}" > "$1/lib/pkgconfig/python-3.14t.pc"
  printf 'Libs.private: -ldl \nLibs: -L${libdir} -lpython3.14t\n' > "$1/lib/pkgconfig/python-3.14t-embed.pc"
  _tool "$1/bin/python3.14t-config"
  printf 'LIBS="%s -ldl  $SYSLIBS"\nLIBS_EMBED="-lpython3.14t -ldl  $SYSLIBS"\n' "${libpython}" >> "$1/bin/python3.14t-config"
}
# <prefix> [LIBPYTHON]: the image's cross-built 3.14: its sysconfig sits in lib-dynload, with no config Makefile and no config script, beside a distro folder.
_gil_tree() {
  local ft="$1.ft" lib="$1/lib/python3.14/lib-dynload" f
  _tree "${ft}" "${_work}/all/bin" "${2:-}"
  mkdir -p "${lib}" "$1/lib/pkgconfig" "$1/lib/python3.13/dist-packages"
  for f in _sysconfigdata_t_linux_riscv64-linux-gnu.py _sysconfig_vars_t_linux_riscv64-linux-gnu.json; do
    mv "${ft}/lib/python3.14t/${f}" "${lib}/${f/_t_/__}"
  done
  mv "${ft}/lib/pkgconfig/python-3.14t.pc" "$1/lib/pkgconfig/python-3.14.pc"
}
# <prefix>: each file's name, mode, write time and bytes, so a rewrite of the same text shows too.
_state() { (cd "$1" && find . -type f -printf '%p %m %T@ ' -exec sha256sum {} \; | sort); }
_fix() { PATH="${_work}/path:/usr/bin:/bin" python3 -I "${FIXER}" "$@"; }
_data() { cat "$1"/lib/python3.14t/_sysconfigdata_t_*.py; }

t_case "the riscv64 image: its GCC prefix has gcc and g++ but no ar, which binutils puts on PATH"
_tool "${_work}/gcc/bin/riscv64-linux-gnu-gcc"; _tool "${_work}/gcc/bin/riscv64-linux-gnu-g++"
_tool "${_work}/path/riscv64-linux-gnu-ar"
_tree "${_work}/t1" "${_work}/gcc/bin"
_out="$(t_out _fix check "${_work}/t1")"
t_assert_eq 1 "$(t_rc _fix check "${_work}/t1")"
t_assert_contains "${_out}" "names tools this image lacks: AR=${_work}/gcc/bin/riscv64-linux-gnu-ar"
t_assert_eq 0 "$(grep -c 'CC=' <<<"${_out}")" "an existing absolute tool is fine"

t_case "fix points the missing tool at its PATH twin in the data, its JSON twin and the Makefile, then checks"
_out="$(t_out _fix fix "${_work}/t1")"
t_assert_eq 0 "$(t_rc _fix check "${_work}/t1")" "${_out}"
t_assert_contains "${_out}" "every compiler tool _sysconfigdata_t_linux_riscv64-linux-gnu.py names runs here"
t_assert_contains "$(_data "${_work}/t1")" "'AR': 'riscv64-linux-gnu-ar',"
t_assert_contains "$(_data "${_work}/t1")" "'CC': '${_work}/gcc/bin/riscv64-linux-gnu-gcc',"
t_assert_contains "$(cat "${_work}"/t1/lib/python3.14t/_sysconfig_vars_t_*.json)" '"AR": "riscv64-linux-gnu-ar"'
t_assert_contains "$(cat "${_work}"/t1/lib/python3.14t/config-*/Makefile)" $'AR=\t\triscv64-linux-gnu-ar'
t_assert_eq 0 "$(t_rc _fix fix "${_work}/t1")" "a second fix finds nothing to do"

t_case "a swapped path is replaced whole, never inside a longer tool name"
_tool "${_work}/path/riscv64-linux-gnu-gcc"
_tree "${_work}/t2" "${_work}/gone/bin"
_out="$(t_out _fix fix "${_work}/t2")"
t_assert_contains "$(_data "${_work}/t2")" "'CC': 'riscv64-linux-gnu-gcc',"
t_assert_contains "$(_data "${_work}/t2")" "'GCC_AR': '${_work}/gone/bin/riscv64-linux-gnu-gcc-ar',"
t_assert_contains "$(_data "${_work}/t2")" "'LDSHARED': 'riscv64-linux-gnu-gcc -shared -L/usr/lib/riscv64-linux-gnu',"
t_assert_contains "${_out}" "names tools this image lacks: CXX=${_work}/gone/bin/riscv64-linux-gnu-g++"
t_assert_eq 1 "$(t_rc _fix fix "${_work}/t2")" "a tool with no twin on PATH stays missing, and fails"

t_case "a tree configured with ANDROID_API_LEVEL set is red, and each file that links libpython is named with its value"
for _t in ar gcc g++; do _tool "${_work}/all/bin/riscv64-linux-gnu-${_t}"; done
_tree "${_work}/t3" "${_work}/all/bin" -lpython3.14t
_out="$(t_out _fix check "${_work}/t3")"
t_assert_eq 1 "$(t_rc _fix check "${_work}/t3")"
t_assert_contains "${_out}" 'python-3.14t.pc links libpython: Libs: -L${libdir} -lpython3.14t'
t_assert_contains "${_out}" "_sysconfigdata_t_linux_riscv64-linux-gnu.py links libpython: 'LIBPYTHON': '-lpython3.14t"
t_assert_contains "${_out}" '_sysconfig_vars_t_linux_riscv64-linux-gnu.json links libpython: "LIBPYTHON": "-lpython3.14t'
t_assert_contains "${_out}" 'Makefile links libpython: LIBPYTHON=-lpython3.14t'
t_assert_contains "${_out}" 'python3.14t-config links libpython: LIBS="-lpython3.14t'
t_assert_eq 5 "$(grep -c ERROR <<<"${_out}")" "nothing else is a finding, the -embed file least of all"

t_case "fix empties each of them and touches nothing else in the tree, and the -embed file keeps its library"
_tree "${_work}/t4" "${_work}/all/bin"
_out="$(t_out _fix fix "${_work}/t3")"
t_assert_eq 0 "$(t_rc _fix check "${_work}/t3")" "${_out}"
t_assert_eq "" "$(diff -r "${_work}/t4" "${_work}/t3" 2>&1)"
t_assert_contains "$(cat "${_work}/t3/lib/pkgconfig/python-3.14t-embed.pc")" 'Libs: -L${libdir} -lpython3.14t'
t_assert_ok test -x "${_work}/t3/bin/python3.14t-config"

t_case "a second fix, and a fix of a tree without the defect, write no file at all"
for _t in t3 t4; do
  _before="$(_state "${_work}/${_t}")"
  t_assert_eq 0 "$(t_rc _fix fix "${_work}/${_t}")"
  t_assert_eq "${_before}" "$(_state "${_work}/${_t}")" "${_t}"
done

t_case "the GIL tree of a cross arch is cured in the three files it ships, and needs no fourth"
_gil_tree "${_work}/gil" -lpython3.14
_out="$(t_out _fix check "${_work}/gil")"
t_assert_eq 3 "$(grep -c 'links libpython' <<<"${_out}")" "${_out}"
t_assert_eq 3 "$(grep -c ERROR <<<"${_out}")" "a config Makefile and a config script this tree never had are no finding"
t_assert_eq 0 "$(t_rc _fix fix "${_work}/gil")"
t_assert_eq "" "$(grep -r -l -e -lpython3 "${_work}/gil")"
_gil_tree "${_work}/gil-with-script"
printf 'LIBS="-lpython3.14 -ldl"\n' > "${_work}/python3.14-config"
mkdir -p "${_work}/gil-with-script/bin" && mv "${_work}/python3.14-config" "${_work}/gil-with-script/bin/"
t_assert_contains "$(t_out _fix check "${_work}/gil-with-script")" 'python3.14-config links libpython: LIBS="-lpython3.14' "a script it does ship is read"

t_case "every prefix is worked on, and one bad tree fails the run"
_gil_tree "${_work}/gil2" -lpython3.14
_tree "${_work}/ft2" "${_work}/all/bin" -lpython3.14t
t_assert_eq 1 "$(t_rc _fix check "${_work}/t4" "${_work}/ft2")"
t_assert_eq 1 "$(t_rc _fix check "${_work}/ft2" "${_work}/t4")" "a clean last tree does not hide it"
t_assert_eq 0 "$(t_rc _fix fix "${_work}/gil2" "${_work}/ft2")"
t_assert_eq 0 "$(t_rc _fix check "${_work}/gil2" "${_work}/ft2")"

t_case "a file the check should read and cannot find is red: unread is not clean"
for _f in lib/pkgconfig/python-3.14t.pc lib/python3.14t/_sysconfig_vars_t_linux_riscv64-linux-gnu.json \
          lib/python3.14t/config-3.14t-riscv64-linux-gnu/Makefile bin/python3.14t-config; do
  _t="${_work}/without-${_f##*/}"
  _tree "${_t}" "${_work}/all/bin"
  mv "${_t}/${_f}" "${_t}/${_f}.moved"
  t_assert_eq 1 "$(t_rc _fix check "${_t}")" "${_f}"
  t_assert_eq 1 "$(t_rc _fix fix "${_t}")" "fix ends in the same check"
  t_assert_eq 1 "$(t_out _fix check "${_t}" | grep -c "ERROR: ${_t} has no .*, so its LIBPYTHON went unread")"
done

t_case "a prefix without exactly one sysconfigdata, a wrong verb, or no prefix is refused"
mkdir -p "${_work}/empty/lib/python3.14t"
t_assert_contains "$(t_out _fix check "${_work}/empty")" "holds 0 _sysconfigdata_*.py under lib/python3.*, want 1"
t_assert_eq 2 "$(t_rc _fix verify "${_work}/t1")"
t_assert_eq 2 "$(t_rc _fix check)"

t_case "the torch stage fixes both shipped trees before the uv cache seed builds on them"
_torch="$(cat "${TORCH}")"
t_assert_contains "${_torch}" "free-threaded-sysconfig-tools.py fix /usr/local /opt/python-freethreaded"
_fix_at="$(grep -n 'free-threaded-sysconfig-tools.py fix' "${TORCH}" | head -1 | cut -d: -f1)"
_seed_at="$(grep -n 'uv-cache-seed.sh build' "${TORCH}" | head -1 | cut -d: -f1)"
t_assert_eq 0 "$(t_rc test "${_fix_at:-0}" -gt 0 -a "${_fix_at:-0}" -lt "${_seed_at:-0}")" "fix at line ${_fix_at:-none}, seed at ${_seed_at:-none}"

t_summary
