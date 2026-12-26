#!/usr/bin/env bash
# The OpenMP runtime stays mapped after dlclose, and the smoke's C++ program on DNNL is judged by how it ends; not covered: a real ONNX Runtime, which only the image has.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
PACKAGING="${TESTS_DIR}/../06-packaging"
MARK="${PACKAGING}/elf-nodelete.py"
WORK="$(t_mktemp -d)"

# The program that runs in the image, with a compiler whose "probe" does what FAKE_PROBE says.
mkdir -p "${WORK}/bin" "${WORK}/ort/lib" "${WORK}/bare/lib"
: > "${WORK}/ort/lib/libonnxruntime_providers_dnnl.so"
cat > "${WORK}/bin/g++" <<'STUB'
#!/usr/bin/env bash
[ "${FAKE_BUILD:-ok}" = ok ] || { echo "probe.cpp:1: error: fixture"; exit 1; }
printf '#!/usr/bin/env bash\n%s\n' "${FAKE_PROBE}" > probe
chmod +x probe
STUB
chmod +x "${WORK}/bin/g++"
# _in_image <what the program does> [VAR=value]...: the program's lines, then rc=<n>.
_in_image() {
  local behaviour="$1"; shift
  env PATH="${WORK}/bin:${PATH}" ORT_LIB_LOCATION="${WORK}/ort/lib" FAKE_PROBE="${behaviour}" "$@" \
    bash < "${PACKAGING}/ort-dnnl-probe.sh" 2>&1
  printf 'rc=%s\n' "$?"
}

t_case "a program that computes and ends cleanly passes"
t_assert_eq $'ORT-DNNL OK: a C++ program computed on DNNL and ended cleanly\nrc=0' "$(_in_image 'echo "value 256"')"

t_case "a program that computes and then crashes fails, whatever it printed"
_out="$(_in_image 'echo "value 256"; kill -SEGV $$')"
t_assert_contains "${_out}" "ORT-DNNL FAIL: the C++ program ended with 139: value 256"
t_assert_contains "${_out}" "rc=1"

t_case "a provider that does not load fails with ONNX Runtime's own words"
t_assert_contains "$(_in_image 'echo "Failed to load library /x/libonnxruntime_providers_shared.so"; exit 3')" \
  "ORT-DNNL FAIL: the C++ program ended with 3: Failed to load library /x/libonnxruntime_providers_shared.so"

t_case "a wrong product fails"
t_assert_contains "$(_in_image 'echo "value 255"')" "ORT-DNNL FAIL: the C++ program printed 'value 255'"

t_case "a program that does not build fails and shows the compiler's words"
_out="$(_in_image ':' FAKE_BUILD=broken)"
t_assert_contains "${_out}" "probe.cpp:1: error: fixture"
t_assert_contains "${_out}" "ORT-DNNL FAIL: the C++ program does not build"

t_case "an image without the provider fails, and only the CUDA build may lack it"
t_assert_contains "$(_in_image ':' ORT_LIB_LOCATION="${WORK}/bare/lib")" "ORT-DNNL FAIL: no DNNL provider in '${WORK}/bare/lib'"
t_assert_eq $'ORT-DNNL SKIP: the CUDA build has no DNNL provider\nrc=0' \
  "$(_in_image ':' ORT_LIB_LOCATION="${WORK}/bare/lib" ENABLE_NVIDIA=true)"

t_case "the threads spin while the library goes, or the crash is only likely"
t_assert_contains "$(_in_image 'echo "${OMP_WAIT_POLICY} ${OMP_NUM_THREADS}"')" "printed 'active 4'"

# The host side, over recorded output.
SANDBOX="$(t_rt_sandbox)"
# _verdict <arch> <recorded output> <status>: the check's lines, then FAILURES=<n>.
_verdict() {
  OUTPUT="$2" STATUS="$3" bash -c "source '${SANDBOX}/rt.sh' >/dev/null 2>&1
    _SCRIPT_DIR='${PACKAGING}'
    _rt_run() { case \"\$*\" in *'ORT_DNNL_SH='*product_of_two_matrices*) echo HANDED-IN ;; esac; printf '%s\n' \"\${OUTPUT}\"; return \"\${STATUS}\"; }
    check_ort_dnnl_from_cpp img $1; echo \"FAILURES=\${FAILURES}\"" 2>&1
}

t_case "amd64: an OK passes, and the program reached the container"
t_assert_contains "$(_verdict amd64 'ORT-DNNL OK: fixture' 0)" "FAILURES=0"
t_assert_contains "$(_verdict amd64 'other' 0)" "HANDED-IN"

t_case "amd64: a FAIL, an OK with a bad status and silence are failures"
t_assert_contains "$(_verdict amd64 'ORT-DNNL FAIL: the C++ program ended with 139: ' 1)" "FAILURES=1"
t_assert_contains "$(_verdict amd64 'ORT-DNNL OK: fixture' 1)" "FAILURES=1"
t_assert_contains "$(_verdict amd64 'ORT-DNNL FAIL: fixture' 0)" "FAILURES=1"
t_assert_contains "$(_verdict amd64 'ORT-DNNL-EMPTY' 4)" "no verdict: HANDED-IN"

t_case "amd64: the CUDA build's SKIP is no failure and no pass"
_out="$(_verdict amd64 'ORT-DNNL SKIP: fixture' 0)"
t_assert_contains "${_out}" "SKIP: fixture (amd64)"
t_assert_contains "${_out}" "FAILURES=0"

t_case "arm64 and riscv64 build no DNNL provider, so nothing runs"
for _arch in arm64 riscv64; do t_assert_eq "FAILURES=0" "$(_verdict "${_arch}" 'unused' 1)"; done

t_case "the runtime smoke runs the check"
t_assert_contains "$(t_fn_src "${PACKAGING}/smoke-runtime-image.sh" main)" 'check_ort_dnnl_from_cpp "${image_tag}" "${target_arch}"'

# The package stage's step.
_KEEP="$(t_fn_src "${PACKAGING}/package-image-wiring.sh" keep_openmp_loaded)" || exit 1
_keep() { GCC_PREFIX="${WORK}/gcc" bash -c "set -euo pipefail; ${_KEEP}"$'\n'"keep_openmp_loaded '${MARK}'" 2>&1; }

t_case "a GCC without libgomp is left alone"
mkdir -p "${WORK}/gcc/lib64"
t_assert_eq "KEEP: ${WORK}/gcc ships no libgomp" "$(_keep)"

t_case "the package stage marks the library of the GCC it keeps"
_main="$(t_fn_src "${PACKAGING}/setup-package-image.sh" main)"
t_assert_contains "${_main}" $'    preserve_custom_gcc "${GCC_VERSION}"\n    keep_openmp_loaded\n'
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.package")" "linux/scripts/06-packaging/elf-nodelete.py /opt/scripts/06-packaging/"

t_skip_unless "a cc that builds ELF" t_cc_builds_elf
t_skip_unless "readelf" command -v readelf
printf 'int fixture(void) { return 0; }\n' > "${WORK}/fixture.c"
# _flags <file>: what readelf prints for DT_FLAGS_1.
_flags() { LC_ALL=C readelf -dW "$1" | sed -n 's/^.*(FLAGS_1) *Flags: *//p'; }
# _mapped_after_dlclose <library>: yes when the loader kept it.
_mapped_after_dlclose() {
  python3 -I - "$1" <<'PY'
import _ctypes
import ctypes
import pathlib
import sys

_ctypes.dlclose(ctypes.CDLL(sys.argv[1])._handle)
print("yes" if sys.argv[1] in pathlib.Path("/proc/self/maps").read_text() else "no")
PY
}

t_case "a marked library stays mapped after its last dlclose"
_so="${WORK}/gcc/lib64/libgomp.so.1.0.0"
cc -shared -fPIC -o "${_so}" "${WORK}/fixture.c"
ln -s libgomp.so.1.0.0 "${WORK}/gcc/lib64/libgomp.so.1"
t_assert_eq "no" "$(_mapped_after_dlclose "${_so}")" "or the case proves nothing"
t_assert_eq "OK: ${WORK}/gcc/lib64/libgomp.so.1 stays loaded after dlclose" "$(_keep)"
t_assert_eq "NODELETE" "$(_flags "${_so}")"
t_assert_eq "yes" "$(_mapped_after_dlclose "${_so}")"
t_assert_ok test -L "${WORK}/gcc/lib64/libgomp.so.1"

t_case "a second pass changes no byte"
cp "${_so}" "${WORK}/once"
_keep > /dev/null
t_assert_ok cmp "${WORK}/once" "${_so}"

t_case "flags the linker set stay beside the new one"
cc -shared -fPIC -Wl,-z,now -o "${WORK}/now.so" "${WORK}/fixture.c"
python3 -I "${MARK}" "${WORK}/now.so" > /dev/null
t_assert_eq "NOW NODELETE" "$(_flags "${WORK}/now.so")"

t_case "a library without a spare dynamic entry is refused and keeps its bytes"
cc -shared -fPIC -Wl,--spare-dynamic-tags=1 -o "${WORK}/full.so" "${WORK}/fixture.c"
cp "${WORK}/full.so" "${WORK}/full.before"
t_assert_contains "$(python3 -I "${MARK}" "${WORK}/full.so" 2>&1)" "no spare dynamic entry: ${WORK}/full.so"
t_assert_fails python3 -I "${MARK}" "${WORK}/full.so"
t_assert_ok cmp "${WORK}/full.before" "${WORK}/full.so"

t_case "a file that is no library is refused"
t_assert_fails python3 -I "${MARK}" "${WORK}/fixture.c"

t_summary
