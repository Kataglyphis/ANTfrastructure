#!/usr/bin/env bash
# The GPU checks' environment and package opening on fake packages; no GPU, driver or real AppImage runs here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${_T_SCRIPTS}/lib/gpu-profile-env.sh"
work="$(realpath -e "$(mktemp -d)")"
trap 'rm -rf -- "$work"' EXIT

seen() { "$@" env | sed -n 's/=.*//p' | sort | paste -sd' '; }

t_case 'the MIGraphX overrides go, everything else and the exit status stay'
t_assert_ok gpu_without_migraphx_overrides true
export MIGRAPHX_SKIP_BENCHMARKING=1 ORT_MIGRAPHX_MODEL_CACHE_PATH='/tmp/cache with spaces' GPU_PROFILE_FIXTURE_KEEP='value with spaces'
# shellcheck disable=SC2016
t_assert_ok gpu_without_migraphx_overrides bash -c '
  [[ -z ${MIGRAPHX_SKIP_BENCHMARKING+x} && -z ${ORT_MIGRAPHX_MODEL_CACHE_PATH+x} ]] &&
  [[ $GPU_PROFILE_FIXTURE_KEEP == "value with spaces" && $1 == "argument with spaces" ]]
' _ 'argument with spaces'
t_assert_rc 7 gpu_without_migraphx_overrides bash -c 'exit 7'
t_assert_eq '1 /tmp/cache with spaces' "$MIGRAPHX_SKIP_BENCHMARKING $ORT_MIGRAPHX_MODEL_CACHE_PATH" 'the caller keeps its own'

t_case 'the library works from a copy with only its logging companion beside it'
mkdir "$work/copy"
cp "${_T_SCRIPTS}/lib/gpu-profile-env.sh" "${_T_SCRIPTS}/lib/log-bootstrap.sh" "$work/copy/"
# shellcheck disable=SC2016
t_assert_ok bash -eu -c 'cd / && source "$1/gpu-profile-env.sh"; declare -F info warn err >/dev/null; gpu_without_migraphx_overrides true; gpu_package_env true' _ "$work/copy"

t_case 'a packaged program sees no host setting that names another runtime, model, plugin or loader option'
host=(KATAGLYPHIS_ONNX_MODEL KATAGLYPHIS_ORT_DEVICE KATAGLYPHIS_A_LATER_SETTING ORT_DYLIB_PATH ORT_LIB_LOCATION ORT_AMDGPU_EP_ROOT
  MIGRAPHX_TRACE GST_PLUGIN_PATH GST_REGISTRY_1_0 LD_AUDIT LD_DEBUG_OUTPUT ONNX_ROOT PYTHONHOME PYTHONPATH)
package_env() (
  for name in "${host[@]}"; do export "$name="; done
  export LD_LIBRARY_PATH="$work/sdk" HIP_VISIBLE_DEVICES=0 CUDA_VISIBLE_DEVICES=0
  gpu_package_env "$@"
)
visible="$(seen package_env)"
for name in "${host[@]}"; do t_assert_eq 0 "$(tr ' ' '\n' <<< "$visible" | grep -cx "$name")" "$name"; done

t_case 'the GPU runtime path, the choice of card and the rest stay'
for name in LD_LIBRARY_PATH HIP_VISIBLE_DEVICES CUDA_VISIBLE_DEVICES PATH GPU_PROFILE_FIXTURE_KEEP; do t_assert_contains " $visible " " $name "; done

t_case 'the caller sets its own values and drops more, and the exit status comes through'
# shellcheck disable=SC2016
t_assert_eq 'cuda unset' "$(package_env -u LD_LIBRARY_PATH KATAGLYPHIS_ORT_DEVICE=cuda sh -c 'echo "$KATAGLYPHIS_ORT_DEVICE ${LD_LIBRARY_PATH-unset}"')"
t_assert_rc 7 package_env bash -c 'exit 7'

t_case 'a glob counts only when it found one file'
mkdir "$work/none" "$work/one" "$work/two"
: > "$work/one/a.deb"
: > "$work/two/a.deb"
: > "$work/two/b.deb"
t_assert_eq "$work/one/a.deb" "$(gpu_package_only DEB "$work/one"/*.deb)"
t_assert_contains "$(gpu_package_only 'candidate DEB' "$work/two"/*.deb 2>&1)" 'Expected exactly one candidate DEB'
t_assert_fails gpu_package_only DEB "$work/two"/*.deb
t_assert_fails gpu_package_only DEB "$work/none"/*.deb
t_assert_fails gpu_package_only DEB

mkdir -p "$work/tree/opt/app" "$work/open"
printf payload > "$work/tree/opt/app/file"
tar -czf "$work/app.tar.gz" -C "$work/tree" opt
cat > "$work/app.AppImage" <<'IMAGE'
#!/usr/bin/env bash
[ "$*" = --appimage-extract ] && [ -z "${APPIMAGE_EXTRACT_AND_RUN+x}${LD_AUDIT+x}" ] || exit 9
mkdir -p squashfs-root/usr && printf payload > squashfs-root/usr/file
IMAGE

t_case 'a tarball opens under its format, needs no launch setting and has no image'
GPU_PACKAGE_IMAGE=stale GPU_PACKAGE_ENV=(STALE=1)
t_assert_ok gpu_package_open tar "$work/app.tar.gz" "$work/open"
t_assert_eq "$work/open/tar||0" "$GPU_PACKAGE_ROOT|$GPU_PACKAGE_IMAGE|${#GPU_PACKAGE_ENV[@]}"
t_assert_eq payload "$(cat "$GPU_PACKAGE_ROOT/opt/app/file")"

t_case 'an AppImage without its executable bit opens from a private copy and names its launch settings'
t_needs "chmod's mode bits (Git Bash decides -x from the file's content)" t_posix_modes
APPIMAGE_EXTRACT_AND_RUN=1 LD_AUDIT='' t_assert_ok gpu_package_open appimage "$work/app.AppImage" "$work/open"
t_assert_eq "$work/open/appimage/squashfs-root $work/open/candidate.AppImage" "$GPU_PACKAGE_ROOT $GPU_PACKAGE_IMAGE"
t_assert_eq payload "$(cat "$GPU_PACKAGE_ROOT/usr/file")"
t_assert_eq "APPIMAGE_EXTRACT_AND_RUN=1 TMPDIR=$work/open/appimage-tmp" "${GPU_PACKAGE_ENV[*]}"
t_assert_ok test -d "$work/open/appimage-tmp"
t_assert_fails test -x "$work/app.AppImage"

t_case 'an executable AppImage is used where it is, and an image alone gets its settings without being unpacked'
chmod u+x "$work/app.AppImage"
rm -rf "$work/open"/*
GPU_PACKAGE_ENV=()
t_assert_ok gpu_package_image "$work/app.AppImage" "$work/open"
t_assert_eq "$work/app.AppImage APPIMAGE_EXTRACT_AND_RUN=1 TMPDIR=$work/open/appimage-tmp" "$GPU_PACKAGE_IMAGE ${GPU_PACKAGE_ENV[*]}"
t_assert_eq appimage-tmp "$(ls "$work/open")"
t_assert_fails gpu_package_image "$work/absent.AppImage" "$work/open"

t_case 'a broken package, a second opening and an unknown format fail, in a conditional caller too'
printf broken > "$work/broken"
if gpu_package_open tar "$work/broken" "$work/open" 2>/dev/null; then t_assert_eq refused passed; fi
t_assert_fails gpu_package_open tar "$work/app.tar.gz" "$work/open"
if gpu_package_open appimage "$work/absent.AppImage" "$work/open" 2>/dev/null; then t_assert_eq refused passed; fi
t_assert_rc 2 gpu_package_open zip "$work/app.tar.gz" "$work/open"
t_assert_fails test -e "$work/open/zip"

t_case 'a DEB opens under its format'
t_needs 'dpkg-deb, which builds the fixture' command -v dpkg-deb
mkdir -p "$work/tree/DEBIAN"
printf 'Package: fixture\nVersion: 1\nArchitecture: all\nMaintainer: Test <test@example.invalid>\nDescription: fixture\n' > "$work/tree/DEBIAN/control"
dpkg-deb --root-owner-group --build "$work/tree" "$work/app.deb" >/dev/null
t_assert_ok gpu_package_open deb "$work/app.deb" "$work/open"
t_assert_eq payload "$(cat "$work/open/deb/opt/app/file")"

t_summary
