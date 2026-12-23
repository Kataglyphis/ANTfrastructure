#!/usr/bin/env bash
# Checks the ORT package path and alias rules on synthetic trees; wheel byte matching belongs to test-verify-gpu-packages.sh.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless "real symlinks (Git Bash without winsymlinks copies them)" t_posix_symlinks
source "${_T_SCRIPTS}/06-packaging/ort-package-proof.sh"
source "${_T_SCRIPTS}/06-packaging/ort-runtime-bundle.sh"
work="$(realpath -e "$(mktemp -d)")"
trap 'rm -rf "$work"' EXIT
root="$work/root"
lib="$root/lib"
required=(libonnxruntime.so.1 libonnxruntime_providers_shared.so libonnxruntime_providers_cuda.so)

reset_tree() {
  rm -rf "$root"
  mkdir -p "$lib" "$root/notices" "$work/proof"
  local name
  for name in "${required[@]}"; do printf x > "$lib/$name"; done
  ln -s libonnxruntime.so.1 "$lib/libonnxruntime.so"
  printf license > "$root/notices/LICENSE"
  printf notices > "$root/notices/ThirdPartyNotices.txt"
  cp "$root/notices/LICENSE" "$root/notices/ThirdPartyNotices.txt" "$work/proof/"
}

collect() {
  collected=()
  ort_package_collect_libraries "$@" "$root" "$lib" collected "${required[@]}"
}

notices() { ort_package_verify_notices "$root" "$root/notices" "$work/proof"; }

t_case 'a clean tree yields every library and passes its notices'
reset_tree
t_assert_ok collect
t_assert_eq 8 "${#collected[@]}"
t_assert_contains "${collected[*]}" "--library $lib/libonnxruntime_providers_cuda.so"
t_assert_ok notices

t_case 'GenAI, its CUDA flavour and extensions share the prefix but are not collected as ORT'
printf genai > "$lib/libonnxruntime-genai.so"
printf genai-cuda > "$lib/libonnxruntime-genai-cuda.so"
printf extensions > "$lib/libonnxruntime_extensions.so"
t_assert_ok collect --reject-invalid
t_assert_eq 8 "${#collected[@]}"
rm "$lib/libonnxruntime-genai.so" "$lib/libonnxruntime-genai-cuda.so" "$lib/libonnxruntime_extensions.so"

t_case 'a dangling entry is skipped by default and refused when asked'
ln -s absent "$lib/libonnxruntime.so.9"
t_assert_ok collect
t_assert_fails collect --reject-invalid
reset_tree

t_case 'a linked core is accepted by default and refused when asked'
t_assert_fails collect --reject-links
rm "$lib/libonnxruntime.so"
t_assert_ok collect --reject-links

t_case 'a required library that is missing fails, even in a conditional caller'
reset_tree
rm "$lib/libonnxruntime_providers_cuda.so"
if collect --reject-invalid 2>/dev/null; then t_assert_eq 'refused' 'passed'; fi
t_assert_fails collect

t_case 'an escaping library, a linked provider and a core alias fail'
reset_tree
printf x > "$work/outside.so"
ln -s "$work/outside.so" "$lib/libonnxruntime_extra.so"
t_assert_fails collect
rm "$lib/libonnxruntime_extra.so"
rm "$lib/libonnxruntime_providers_cuda.so"
ln -s libonnxruntime_providers_shared.so "$lib/libonnxruntime_providers_cuda.so"
t_assert_fails collect
reset_tree
rm "$lib/libonnxruntime.so"
ln -s libonnxruntime_providers_shared.so "$lib/libonnxruntime.so"
t_assert_fails collect

t_case 'a changed, linked, missing or escaping notice fails'
reset_tree
printf changed > "$root/notices/LICENSE"
t_assert_fails notices
reset_tree
mv "$root/notices/LICENSE" "$root/notices/LICENSE.real"
t_assert_fails notices
ln -s LICENSE.real "$root/notices/LICENSE"
t_assert_fails notices
reset_tree
mv "$root/notices" "$work/notices-outside"
ln -s "$work/notices-outside" "$root/notices"
t_assert_fails notices
rm -rf "$work/notices-outside"

# The wheel stager is a stub: which files and options it gets is this suite's question, the byte match test-verify-gpu-packages.sh's.
mkdir "$work/bin"
cat > "$work/bin/python3" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STAGER_LOG"
[ -z "${STAGER_FAILS:-}" ] || exit 1
while [ "$1" != --destination ]; do shift; done
mkdir -p "$2/licenses/onnxruntime"
cp "$STAGER_TEXTS/"* "$2/licenses/onnxruntime/"
STUB
chmod +x "$work/bin/python3"
export STAGER_LOG="$work/stager.log" STAGER_TEXTS="$work/proof" TMPDIR="$work/tmp"
mkdir "$TMPDIR"
gpu_tree() {
  : > "$STAGER_LOG"
  PATH="$work/bin:$PATH" ort_package_verify_gpu_tree "$@"
}
cuda_tree() { gpu_tree "$@" cuda "$root" "$lib" "$root/notices" libonnxruntime.so.1; }
amd_tree() { gpu_tree "$@" migraphx "$root" "$lib" "$root/notices" libonnxruntime.so.1; }
export ORT_AMDGPU_EP_ROOT="$work/image"
mkdir -p "$work/image/lib" "$work/image/licenses/onnxruntime-ep-amdgpu"
printf 'original plugin' > "$work/image/lib/libmigraphx-ep.so"
printf 'original license' > "$work/image/licenses/onnxruntime-ep-amdgpu/LICENSE"
printf 'original plugin provenance\n' > "$work/image/provenance.txt"
amd_package() {
  reset_tree
  rm "$lib"/libonnxruntime_providers_*
  cp "$work/image/lib/libmigraphx-ep.so" "$lib/"
  mkdir "$root/licenses"
  stage_plugin_ep_notices "$(ort_amdgpu_ep_root)" "$root/licenses/texts"
}

t_case 'an NVIDIA tree is proved exactly against one wheel, with every ORT file it carries'
reset_tree
t_assert_ok cuda_tree
t_assert_contains "$(cat "$STAGER_LOG")" '--require-unstripped'
for name in libonnxruntime.so libonnxruntime.so.1 libonnxruntime_providers_shared.so libonnxruntime_providers_cuda.so; do
  t_assert_contains "$(cat "$STAGER_LOG")" "--library $lib/$name"
done
t_assert_eq '' "$(ls -A "$TMPDIR")" 'the staged texts are removed again'

t_case 'an NVIDIA tree without its core or provider, with other texts or with no matching wheel fails, in a conditional caller too'
for name in libonnxruntime.so.1 libonnxruntime_providers_shared.so libonnxruntime_providers_cuda.so; do
  reset_tree
  rm "$lib/$name"
  if cuda_tree 2>/dev/null; then t_assert_eq refused "passed without $name"; fi
done
reset_tree
printf changed > "$root/notices/LICENSE"
t_assert_fails cuda_tree
reset_tree
if STAGER_FAILS=1 cuda_tree 2>/dev/null; then t_assert_eq refused 'passed without a wheel'; fi
t_assert_eq '' "$(ls -A "$TMPDIR")" 'a failed proof leaves nothing behind'

t_case 'a host runtime, a library directory outside the package and an unknown kind fail'
printf sdk > "$root/libcudart.so.13"
t_assert_fails cuda_tree
reset_tree
mv "$lib" "$work/outside-lib"
ln -s "$work/outside-lib" "$lib"
t_assert_contains "$(cuda_tree --reject-links 2>&1)" 'ORT library directory escapes package'
rm -rf "$lib" "$work/outside-lib"
reset_tree
t_assert_fails gpu_tree tensorrt "$root" "$lib" "$root/notices" libonnxruntime.so.1

t_case 'the stricter library rules reach the collector'
ln -s absent "$lib/libonnxruntime.so.9"
t_assert_ok cuda_tree
t_assert_fails cuda_tree --reject-invalid
reset_tree
t_assert_fails cuda_tree --reject-links

t_case 'an AMD tree is proved by the plugin module, its texts and the stripped core'
t_assert_ok amd_package
t_assert_ok amd_tree --plugin-notices "$root/licenses/texts"
t_assert_no_grep "$STAGER_LOG" 'require-unstripped'
t_assert_no_grep "$STAGER_LOG" 'libmigraphx-ep'
printf changed > "$root/licenses/texts/provenance.txt"
t_assert_fails amd_tree --plugin-notices "$root/licenses/texts"
t_assert_ok amd_tree
t_assert_ok amd_package
mv "$root/licenses" "$work/outside-licenses"
ln -s "$work/outside-licenses" "$root/licenses"
t_assert_contains "$(amd_tree --plugin-notices "$root/licenses/texts" 2>&1)" 'Plugin notices escape package'
rm -r "$root/licenses" "$work/outside-licenses"
t_assert_ok amd_package
printf changed > "$lib/libmigraphx-ep.so"
t_assert_fails amd_tree
rm "$lib/libmigraphx-ep.so"
ln -s "$work/image/lib/libmigraphx-ep.so" "$lib/libmigraphx-ep.so"
t_assert_fails amd_tree

t_case 'an AMD tree with an in-tree provider fails, whatever its bytes or link'
t_assert_ok amd_package
printf x > "$lib/libonnxruntime_providers_shared.so"
t_assert_contains "$(amd_tree 2>&1)" 'in-tree ONNX Runtime provider: libonnxruntime_providers_shared.so'
rm "$lib/libonnxruntime_providers_shared.so"
ln -s absent "$lib/libonnxruntime_providers_migraphx.so"
t_assert_fails amd_tree
unset TMPDIR

t_case "the wheel proof is exact for NVIDIA with the caller's strip, and after the image's own strip for AMD"
t_assert_eq '--require-unstripped --strip llvm-strip' "$(STRIP=llvm-strip ort_wheel_proof_args cuda | paste -sd' ')"
t_assert_eq '--require-unstripped --strip strip' "$(STRIP='' ort_wheel_proof_args cuda | paste -sd' ')"
t_assert_eq '--strip strip' "$(STRIP=llvm-strip ort_wheel_proof_args migraphx | paste -sd' ')"

t_case 'packaged programs must be executable regular files inside their extraction root'
t_needs "chmod's mode bits (Git Bash decides -x from the file's content)" t_posix_modes
printf program > "$root/program"
chmod +x "$root/program"
t_assert_ok ort_package_require_program "$root" "$root/program"
chmod -x "$root/program"
t_assert_fails ort_package_require_program "$root" "$root/program"
chmod +x "$root/program"
ln -s program "$root/program-link"
t_assert_fails ort_package_require_program "$root" "$root/program-link"
mkdir "$work/outside-bin"
cp "$root/program" "$work/outside-bin/program"
ln -s "$work/outside-bin" "$root/escaped-bin"
t_assert_fails ort_package_require_program "$root" "$root/escaped-bin/program"
t_assert_fails ort_package_require_program "$root" "$root/absent-program"

t_summary
