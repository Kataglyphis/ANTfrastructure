#!/usr/bin/env bash
# check-packaged-ort.sh with a stand-in program: which ONNX Runtime the loader's record names, how a missing GPU is refused, and what the program gets.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless 'a POSIX Python' t_posix_python
work="$(realpath -e -- "$(t_mktemp -d)")"
t_private_tmpdir
gate="${_T_SCRIPTS}/06-packaging/check-packaged-ort.sh"
lib="${work}/app/lib"
mkdir -p "${lib}"
touch "${lib}/libonnxruntime.so.1" "${lib}/libonnxruntime_providers_cuda.so" "${lib}/libmigraphx-ep.so"

# The stub_ variables are a case's fault; a named device is written down with the first argument.
cat > "${work}/app/program" <<'STUB'
#!/usr/bin/env bash
set -u
[[ -z "${LD_LIBRARY_PATH+x}${ORT_DYLIB_PATH+x}${ONNX_ROOT+x}${ORT_AMDGPU_EP_ROOT+x}${KATAGLYPHIS_ONNX_MODEL+x}" ]] || exit 8
device="${KATAGLYPHIS_ORT_DEVICE:-none}" lib="${stub_lib:-$(cd "$(dirname "$0")" && pwd)/lib}" module=''
printf '%s ' "${device}${1:-}" >> "${stub_seen}"
kind="${device/none/${stub_default:-cpu}}"
case "${kind}" in
  cuda) module=libonnxruntime_providers_cuda.so missing=libcublasLt.so.13 ;;
  migraphx) module=libmigraphx-ep.so missing=libmigraphx_c.so.3 ;;
esac
if [[ -n "${module}" ]]; then
  path="${lib}/${module}" plugin="${lib}/${module}: "
  case "${stub_refusal:-}" in
    worked) exit 0 ;;
    silent) exit 1 ;;
    shipped) missing=libonnxruntime.so.1 ;;
    nameless) path="${module}" plugin="${module}: " ;;
    elsewhere) path="/host/lib/${module}" plugin="/host/lib/${module}: " ;;
    in-tree) plugin='' ;;
    lib*) missing="${stub_refusal}" ;;
  esac
  echo "ProviderUnavailable: failed to register: ${plugin}Failed to load library ${path} with error: ${missing}: cannot open shared object file: No such file" >&2
  exit 1
fi
[[ "${device}" != "${stub_fails:-}" ]] || exit 1
for core in ${stub_cores-"${lib}/libonnxruntime.so.1"}; do printf '%8s:\tcalling init: %s\n' "$$" "${core}"; done > "${LD_DEBUG_OUTPUT}.$$"
STUB
cat > "${work}/app.AppImage" <<STUB
#!/usr/bin/env bash
if [[ "\$1" == --appimage-extract ]]; then mkdir -p squashfs-root/usr/lib/app && cp -R '${lib}' squashfs-root/usr/lib/app/; exit; fi
[[ "\${APPIMAGE_EXTRACT_AND_RUN:-}" == 1 ]] || exit 7
export stub_lib="\${stub_lib:-\${TMPDIR}/appimage_extracted_0123456789abcdef0123456789abcdef/usr/lib/app/lib}"
exec '${work}/app/program' "\$@"
STUB
chmod +x "${work}/app/program" "${work}/app.AppImage"
export stub_seen="${work}/seen" LD_LIBRARY_PATH=/host ORT_DYLIB_PATH=/host/libonnxruntime.so ONNX_ROOT=/host ORT_AMDGPU_EP_ROOT=/host
export KATAGLYPHIS_ONNX_MODEL=/host KATAGLYPHIS_ORT_DEVICE=cuda

# check [stub_name=VALUE...]: the gate with the case's options, in a subshell that keeps the faults to itself.
check() {
  (
    for fault in "$@"; do export "${fault?}"; done
    : > "${stub_seen}"
    bash "${gate}" "${options[@]}" -- "${program[@]}" 2>&1
  )
}
asked() { cat "${stub_seen}"; }

t_case "a CPU package runs once, and the host's settings do not reach it"
options=(--lib "${lib}") program=("${work}/app/program" '-{device}')
t_assert_contains "$(check)" 'PASS: the package loads its own ONNX Runtime'
t_assert_eq 'cpu-cpu ' "$(asked)"

t_case "every ONNX Runtime in the loader's record must be the package's"
t_assert_contains "$(check stub_cores=/host/lib/libonnxruntime.so.1)" "cpu did not load the ONNX Runtime in ${lib}"
t_assert_contains "$(check stub_cores="${lib}/libonnxruntime.so.1 /host/lib/libonnxruntime.so.1")" 'cpu did not load the ONNX Runtime'
t_assert_contains "$(check stub_cores=)" 'cpu did not load the ONNX Runtime'
t_assert_contains "$(check stub_fails=cpu)" 'the inference with the device cpu failed'

t_case 'a library that links out of the package is refused'
t_needs 'real symlinks' t_posix_symlinks
mkdir "${work}/linked" "${work}/host"
touch "${work}/host/libonnxruntime.so.1"
ln -s "${work}/host/libonnxruntime.so.1" "${work}/linked/libonnxruntime.so.1"
options=(--lib "${work}/linked")
t_assert_contains "$(check stub_lib="${work}/linked")" 'cpu did not load the ONNX Runtime'

t_case 'a GPU package is asked for the CPU, for its GPU and for either'
program=("${work}/app/program")
for provider in cuda migraphx; do
  options=(--gpu "${provider}" --lib "${lib}")
  t_assert_contains "$(check)" "PASS: the package loads its own ONNX Runtime, refuses ${provider}"
  t_assert_eq "cpu ${provider} auto " "$(asked)"
done
options=(--gpu cuda --gpu-by-default --lib "${lib}")
t_assert_contains "$(check stub_default=cuda)" 'PASS:'
t_assert_eq 'cpu cuda none auto ' "$(asked)"
t_assert_contains "$(check)" 'the default device worked where no GPU runtime was expected'

t_case "a refusal counts at the package's own module, for a library of the host"
options=(--gpu cuda --lib "${lib}")
t_assert_contains "$(check stub_refusal=worked)" 'cuda worked where no GPU runtime was expected'
t_assert_contains "$(check stub_refusal=silent)" 'cuda was refused without the name of a missing host library'
t_assert_contains "$(check stub_refusal=shipped)" 'cuda did not find libonnxruntime.so.1, which the package has'
t_assert_contains "$(check stub_refusal=nameless)" 'cuda was refused before libonnxruntime_providers_cuda.so'
t_assert_contains "$(check stub_refusal=in-tree)" 'before libonnxruntime_providers_cuda.so was registered as a plugin'
t_assert_contains "$(check stub_refusal=elsewhere)" "cuda was refused at /host/lib/libonnxruntime_providers_cuda.so, which is not the package's"
t_assert_contains "$(check stub_fails=auto)" 'the inference with the device auto failed'

t_case "only a library of the vendor's runtime may be missing"
for one in cuda:libgomp.so.1 cuda:libprotobuf.so.32 cuda:libonnxruntime_providers_shared.so cuda:libmigraphx_c.so.3 \
  migraphx:libzstd.so.1 migraphx:libcublas.so.13 migraphx:libonnxruntime.so.2; do
  options=(--gpu "${one%%:*}" --lib "${lib}")
  t_assert_contains "$(check stub_refusal="${one#*:}")" "did not find ${one#*:}, which is no library of the ${one%%:*} runtime"
done
for one in cuda:libcudart.so.13 cuda:libcudnn.so.9 migraphx:libamdhip64.so.7; do
  options=(--gpu "${one%%:*}" --lib "${lib}")
  t_assert_contains "$(check stub_refusal="${one#*:}")" 'PASS:'
done

t_case 'an AppImage is checked in the directory that it unpacks'
options=(--gpu migraphx --appimage "${work}/app.AppImage" --lib usr/lib/app/lib) program=("${work}/app.AppImage")
t_assert_contains "$(check)" 'PASS:'
t_assert_eq 'cpu migraphx auto ' "$(asked)"
t_assert_contains "$(check stub_lib="${lib}")" 'cpu did not load the ONNX Runtime in usr/lib/app/lib'
t_assert_contains "$(check stub_refusal=elsewhere)" "which is not the package's"
t_assert_contains "$(check stub_refusal=shipped)" 'which the package has'

t_case 'a package without its module, and a wrong call'
mv "${lib}/libmigraphx-ep.so" "${work}/"
t_assert_contains "$(check)" 'the package has no libmigraphx-ep.so'
t_assert_rc 2 bash "${gate}" --gpu rocm --lib "${lib}" -- true
t_assert_rc 2 bash "${gate}" --gpu-by-default --lib "${lib}" -- true
t_assert_rc 2 bash "${gate}" --lib "${lib}" --
t_assert_rc 2 bash "${gate}" -- true
t_assert_eq '' "$(ls -A "${TMPDIR}")" 'nothing stays behind'
t_summary
