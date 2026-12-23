#!/usr/bin/env bash
# verify-gpu-packages.sh on stand-in packages with a real wheel proof; test-ort-package-proof.sh has the rules for one unpacked tree.
set -u
# shellcheck source=linux/scripts/tests/gpu-package-fixture.sh
source "$(dirname "${BASH_SOURCE[0]}")/gpu-package-fixture.sh"
t_skip_unless 'C compiler' command -v cc
t_skip_unless 'strip' command -v strip
t_private_tmpdir
gate="${_T_SCRIPTS}/06-packaging/verify-gpu-packages.sh"
packages="${GPU_FIXTURE}/packages" image="${GPU_FIXTURE}/image" app="${GPU_FIXTURE}/app"
# The tarball's top directory has the version in its name, so the options cannot name it.
GPU_FIXTURE_AT[tar]='app-1.0'
layout=(--at 'tar=*' --at deb=opt/app --at appimage=usr/lib/app --lib lib --notices licenses/onnxruntime --plugin-notices licenses/onnxruntime-ep-amdgpu)
models=(--models models --lock "${GPU_FIXTURE}/models.lock")
gpu_fixture_start
# The cases set these: options beside the layout, the packages to check, and for whom.
extra=() files=() vendor=nvidia arch=x64
check() { bash "${gate}" "${layout[@]}" "${models[@]}" "${extra[@]}" "${vendor}" "${arch}" "${files[@]}"; }
refusal() { check 2>&1; }

files=("${packages}/app.tar.gz" "${packages}/app.deb" "${packages}/app.AppImage")
t_case 'complete AMD packages pass, and every place of the layout counts'
vendor=amd GPU_FIXTURE_FORMATS=(deb)
gpu_fixture_places_count amd
t_case 'complete NVIDIA packages pass, and every place counts in every format'
vendor=nvidia GPU_FIXTURE_FORMATS=(tar deb appimage)
gpu_fixture_places_count nvidia
t_assert_contains "$(check)" 'PASS: 3 finished nvidia package(s) for amd64 match the image and the lock'
t_assert_eq '' "$(ls -A "${TMPDIR}")" 'nothing stays behind'

t_case 'one package can be checked alone, and a model only where the caller names one'
files=("${packages}/app.AppImage")
t_assert_contains "$(check)" 'PASS: 1 finished nvidia package(s)'
t_assert_ok bash "${gate}" "${layout[@]}" nvidia x86_64 "${files[@]}"

t_case 'a pattern without a match, a second package of a format and another file are refused'
files=("${packages}"/*.rpm)
t_assert_contains "$(refusal)" 'neither a .deb, a .tar.gz nor an .AppImage'
files=("${packages}"/*.missing.deb)
t_assert_contains "$(refusal)" '*.missing.deb: no such package'
cp "${packages}/app.tar.gz" "${packages}/second.tar.gz"
files=("${packages}"/*.tar.gz)
t_assert_contains "$(refusal)" 'Expected one tar package, got '
t_assert_fails check
rm "${packages}/second.tar.gz"

t_case 'the DEB is for the architecture and has the fields the caller names'
files=("${packages}/app.deb")
extra=(--deb-field Package=app --deb-field 'Version=*+gpu-nvidia')
gpu_fixture_pack deb Version=1.0+gpu-nvidia
t_assert_ok check
gpu_fixture_pack deb Version=1.0+gpu-amd
t_assert_contains "$(refusal)" 'DEB Version is "1.0+gpu-amd", not *+gpu-nvidia'
gpu_fixture_pack deb Version=1.0+gpu-nvidia Package=other
t_assert_contains "$(refusal)" 'DEB Package is "other", not app'
extra=()
gpu_fixture_pack deb Architecture=arm64
t_assert_contains "$(refusal)" 'DEB Architecture is "arm64", not amd64'
arch=aarch64
t_assert_ok check
arch=x64
gpu_fixture_pack deb

t_case 'the programs are executable files and the same in every package'
extra=(--program bin/app)
files=("${packages}/app.tar.gz" "${packages}/app.deb" "${packages}/app.AppImage")
t_assert_contains "$(refusal)" 'nonexecutable packaged program'
GPU_FIXTURE_PROGRAMS=(bin/app)
gpu_fixture_places_count nvidia
GPU_FIXTURE_FORMATS=(deb appimage)
gpu_fixture_refused 'The programs are not those of the first package' gpu_fixture_changed bin/app
extra=() files=("${packages}/app.tar.gz") GPU_FIXTURE_FORMATS=(tar)

t_case 'a host runtime in any folder, a dangling library and an escaping place are refused'
gpu_fixture_refused 'host GPU runtime library was bundled' touch "${app}/bin/libcudart.so.13"
gpu_fixture_refused 'Invalid ORT library' ln -s absent "${app}/lib/libonnxruntime.so.9"
layout+=(--lib ../../../image/onnxruntime/capi)
t_assert_contains "$(refusal)" 'check failed'
layout+=(--lib lib)
t_assert_ok check

t_case 'a link inside the package counts only when the caller refuses links'
link_core() {
  mv "${app}/lib/libonnxruntime.so.1" "${app}/lib/libonnxruntime.so.1.2.3"
  ln -s libonnxruntime.so.1.2.3 "${app}/lib/libonnxruntime.so.1"
}
extra=(--reject-links)
gpu_fixture_refused 'Linked GPU ORT library' link_core
extra=()
cp -a "${app}" "${GPU_FIXTURE}/whole"
link_core
gpu_fixture_pack tar
t_assert_ok check

t_case 'the core is the one the program loads, and the plugin of an AMD package needs its own as well'
bare_core() { mv "${app}/lib/libonnxruntime.so.1" "${app}/lib/libonnxruntime.so"; }
rm -rf -- "${app}"
mv "${GPU_FIXTURE}/whole" "${app}"
gpu_fixture_refused 'Missing GPU ORT library: libonnxruntime.so.1' bare_core
extra=(--core libonnxruntime.so)
gpu_fixture_refused 'Missing GPU ORT library: libonnxruntime.so' true
bare_core
gpu_fixture_pack tar
t_assert_ok check
vendor=amd
gpu_fixture_app amd
gpu_fixture_refused 'Missing GPU ORT library: libonnxruntime.so.1' bare_core
extra=()

t_case "a core that the image stripped is AMD's, never NVIDIA's"
printf 'int fixture(void) { return 17; }\n' > "${GPU_FIXTURE}/core.c"
cc -shared -fPIC -g "${GPU_FIXTURE}/core.c" -o "${image}/onnxruntime/capi/libonnxruntime.so.1"
gpu_fixture_wheel
gpu_fixture_app amd
strip --strip-all "${app}/lib/libonnxruntime.so.1"
gpu_fixture_pack tar
t_assert_ok check
vendor=nvidia
gpu_fixture_app nvidia
gpu_fixture_refused 'expected one wheel' strip --strip-all "${app}/lib/libonnxruntime.so.1"

t_case 'a tarball needs one top directory where the caller asks for it'
mkdir -p "${GPU_FIXTURE}/two/first" "${GPU_FIXTURE}/two/second"
tar -czf "${packages}/app.tar.gz" -C "${GPU_FIXTURE}/two" first second
t_assert_contains "$(refusal)" 'The package must have one top directory'

t_case "a repository's own script gets the fixture's lock and this hub, whatever the caller exports"
mkdir -p "${GPU_FIXTURE}/product/scripts/linux"
cat > "${GPU_FIXTURE}/product/scripts/linux/verify.sh" <<'SCRIPT'
repo="$(cd "$(dirname "$0")/../.." && pwd)"
cmp "${KATAGLYPHIS_REPO_ROOT:-${repo}}/data/models.lock" "$1" &&
  test -x "${ANTFRASTRUCTURE_DIR:-${repo}/third_party/ANTfrastructure}/linux/scripts/06-packaging/verify-gpu-packages.sh"
SCRIPT
export ANTFRASTRUCTURE_DIR="${GPU_FIXTURE}/product" KATAGLYPHIS_REPO_ROOT="${GPU_FIXTURE}/product"
gpu_fixture_repo "${GPU_FIXTURE}/product" data/models.lock
t_assert_ok bash "${GPU_FIXTURE}/repo/scripts/linux/verify.sh" "${GPU_FIXTURE}/models.lock"

t_case 'a wrong call is a usage error'
usage_of() { t_assert_rc 2 bash "${gate}" "$@"; }
usage_of
usage_of "${layout[@]}" nvidia x64
usage_of --lib lib nvidia x64 "${files[@]}"
usage_of "${layout[@]}" --models models nvidia x64 "${files[@]}"
usage_of "${layout[@]}" --core libonnxruntime_providers_cuda.so nvidia x64 "${files[@]}"
usage_of "${layout[@]}" --at zip=app nvidia x64 "${files[@]}"
usage_of "${layout[@]}" --deb-field Package nvidia x64 "${files[@]}"
usage_of "${layout[@]}" --unknown value nvidia x64 "${files[@]}"
usage_of "${layout[@]}" amd arm64 "${files[@]}"
usage_of "${layout[@]}" intel x64 "${files[@]}"
usage_of --lib lib --notices licenses/onnxruntime amd x64 "${files[@]}"
t_summary
