#!/usr/bin/env bash
# Local wheel files and stubbed builders cover orchestration, not compilation, installation or real wheel ABI validation.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/../01-core/logging.sh"
WHEELHOUSE="${1:-${TESTS_DIR}/../05-frameworks/torch/build-app-wheelhouse.sh}"
TORCH_LIB="${2:-${TESTS_DIR}/../05-frameworks/torch/torch-build-lib.sh}"
source "${TESTS_DIR}/../05-frameworks/torch/torch-source-pins.sh"
eval "$(t_fn_src "$WHEELHOUSE" install_host_torch_for_vision)"
for fn in _torch_select_max_jobs parse_wheel_version torch_fetch_source; do
    eval "$(t_fn_src "$TORCH_LIB" "$fn")"
done
for fn in build_torch_wheel build_torchvision_wheel _collect_torch_wheel _collect_torchvision_wheel; do
    eval "$(t_fn_src "$WHEELHOUSE" "$fn")"
done
for fn in _wheelhouse_build_component _build_torch_component _build_torchvision_component _wheelhouse_prepare_torch_source _wheelhouse_collect_component; do
    if grep -q "^$fn() {" "$WHEELHOUSE"; then eval "$(t_fn_src "$WHEELHOUSE" "$fn")"; fi
done
eval "$(t_fn_src "${TESTS_DIR}/../01-core/common.sh" shell_quote_args)"
_work=$(mktemp -d)
trap 'rm -rf "$_work"' EXIT

t_case "Torch honors an explicit MAX_JOBS override"
MAX_JOBS=7
t_assert_eq 7 "$MAX_JOBS"
t_assert_eq 7 "$(_torch_select_max_jobs)"
unset MAX_JOBS

t_case "Torch prefers the memory-heavy parallelism profile"
compute_cpp_heavy_jobs() { if [ "$#" -eq 1 ] && [ -z "$1" ]; then printf 'heavy'; fi; }
compute_jobs_with_mem_cap() { printf 'generic-%s-%s' "$1" "$2"; }
nproc() { printf 'cores'; }
t_assert_eq heavy "$(compute_cpp_heavy_jobs '')"
t_assert_eq heavy "$(_torch_select_max_jobs)"
unset -f compute_cpp_heavy_jobs

t_case "IREE takes its own estimate, and an explicit MAX_JOBS still wins"
t_assert_eq generic--2500 "$(eval "$(grep '^iree_jobs=' "$WHEELHOUSE"); printf '%s' \"\$iree_jobs\"")"
t_assert_eq 7 "$(MAX_JOBS=7; _torch_select_max_jobs 2500)"

t_case "Torch falls back to the 4096 MB generic cap"
t_assert_eq generic--4096 "$(compute_jobs_with_mem_cap '' 4096)"
t_assert_eq generic--4096 "$(_torch_select_max_jobs)"
unset -f compute_jobs_with_mem_cap

t_case "Torch falls back to nproc when parallelism helpers are absent"
t_assert_eq cores "$(nproc)"
t_assert_eq cores "$(_torch_select_max_jobs)"

t_case "common.sh remains the single owner of parallelism loading"
t_assert_contains "$(cat "${TESTS_DIR}/../01-core/common.sh")" \
    "[ -f \"\${_COMMON_SH_DIR}/parallelism.sh\" ] && source \"\${_COMMON_SH_DIR}/parallelism.sh\""
t_assert_contains "$(cat "$TORCH_LIB")" 'for _core_leaf in common.sh '
t_assert_contains "$(cat "$TORCH_LIB")" '"/opt/scripts/core/${_core_leaf}"'
t_assert_eq 0 "$(cat "$WHEELHOUSE" "$TORCH_LIB" | grep -c 'source /opt/scripts/core/parallelism.sh' || true)"
t_assert_contains "$(cat "$WHEELHOUSE")" '/torch-build-lib.sh"'
t_assert_contains "$(cat "${TESTS_DIR}/../05-frameworks/torch/build-torch-rocm-wheels.sh")" '/torch-build-lib.sh"' "both torch builds share one bootstrap"

t_case "Wheelhouse loads the shared Torch source pin resolver"
t_assert_contains "$(cat "$WHEELHOUSE")" '/torch-source-pins.sh'

t_case "Torch source pins resolve to the package version passed to uv"
_resolved="$(
    unset PYTORCH_REF TORCHVISION_REF
    PYTORCH_VERSION=v2.14.1 TORCHVISION_VERSION=v0.29.1
    export BUILD_PYTHON=fixture-python DEFAULT_PYPI_INDEX_URL=https://pypi.example/simple PYTORCH_HOST_INDEX_URL=https://torch.example/cpu
    uv() { printf '%s\n' "$*"; }
    resolve_torch_source_refs && install_host_torch_for_vision
)"
t_assert_contains "$_resolved" 'torch==2.14.1+cpu pillow'

t_case "Torch source pins have no old fallback when versions.env is absent"
_missing="$(
    unset PYTORCH_REF PYTORCH_VERSION TORCHVISION_REF TORCHVISION_VERSION
    resolve_torch_source_refs 2>&1
)"
_missing_rc=$?
t_assert_eq 1 "$_missing_rc"
t_assert_contains "$_missing" 'Torch source pin missing'

t_case "TorchVision source pins cannot be silently omitted"
_missing="$(
    unset TORCHVISION_REF TORCHVISION_VERSION
    PYTORCH_VERSION=v2.14.1 PYTORCH_REF=v2.14.1
    resolve_torch_source_refs 2>&1
)"
_missing_rc=$?
t_assert_eq 1 "$_missing_rc"
t_assert_contains "$_missing" 'TorchVision source pin missing'

t_case "A commit ref needs an explicit Torch package version"
_missing="$(
    unset PYTORCH_VERSION TORCHVISION_VERSION
    PYTORCH_REF=deadbeefdeadbeefdeadbeefdeadbeefdeadbeef TORCHVISION_REF=v0.29.1
    resolve_torch_source_refs 2>&1
)"
_missing_rc=$?
t_assert_eq 1 "$_missing_rc"
t_assert_contains "$_missing" 'Torch package version is required for a non-release source ref'

t_case "A commit ref can use an explicit package version"
_resolved="$(
    export PYTORCH_VERSION=v2.14.1 PYTORCH_REF=deadbeefdeadbeefdeadbeefdeadbeefdeadbeef TORCHVISION_REF=v0.29.1
    unset TORCHVISION_VERSION
    resolve_torch_source_refs && printf '%s|%s' "$PYTORCH_REF" "$PYTORCH_VERSION"
)"
t_assert_eq 'deadbeefdeadbeefdeadbeefdeadbeefdeadbeef|2.14.1' "$_resolved"

_assert_pin_mismatch() {
    local label="$1" torch_ref="$2" vision_ref="$3" expected="$4" mismatch rc
    t_case "$label"
    mismatch="$(
        export PYTORCH_VERSION=v2.14.1 PYTORCH_REF="$torch_ref" TORCHVISION_VERSION=v0.29.1 TORCHVISION_REF="$vision_ref"
        resolve_torch_source_refs 2>&1
    )"
    rc=$?
    t_assert_eq 1 "$rc"
    t_assert_contains "$mismatch" "$expected"
}
_assert_pin_mismatch "Torch source ref cannot disagree with its release" v2.13.0 v0.29.1 'Torch source ref and package version differ'
_assert_pin_mismatch "Numeric Torch source ref cannot disagree with its release" 2.13.0 v0.29.1 'Torch source ref and package version differ'
_assert_pin_mismatch "TorchVision source ref cannot disagree with its release" v2.14.1 v0.28.0 'TorchVision source ref and version differ'
_assert_pin_mismatch "Numeric TorchVision source ref cannot disagree with its release" v2.14.1 0.28.0 'TorchVision source ref and version differ'

src_dir=parent dist_dir=parent wheel_platform=parent python_sysconfig_export=parent cmake_args_string=parent
target_torch_include=parent target_torch_csrc=parent target_torch_lib=parent

_event() { local IFS='|'; printf '%s\n' "$*" >> "$_case_dir/events"; }
_stage_ok() {
    if [[ "$_failure" == "$1" ]]; then return 1; fi
    return 0
}
wheel_platform_tag() { _event platform; _stage_ok platform || return 7; printf linux_riscv64; }
resolve_target_python_sysconfig_export() { _event sysconfig; _stage_ok sysconfig || return 7; printf 'export FIXTURE_SYS=1'; }
git_clone_ref() {
    _event clone "$@"
    _stage_ok clone || return 7
    mkdir -p "$3"
    printf fixture > "$3/setup.py"
}
install_host_torch_for_vision() { _event host-install; _stage_ok host; }
patch_torchvision_setup() { _event patch "$1"; _stage_ok patch; }
_torch_build_host_protoc() { _event protoc; CROSS_HOST_PROTOC=fixture-protoc; }
_torch_detect_system_sleef() { _event sleef; use_system_sleef=1; }
_fixture_cmake_args() {
    local label="$1"
    local -n output="$2"
    _event "$label" "${@:3}"
    output+=('-DCASE=value with spaces')
}
_torch_cmake_args() { _fixture_cmake_args torch-cmake "$1" "$CROSS_HOST_PROTOC" "$use_system_sleef"; }
append_common_cross_cmake_args() { _fixture_cmake_args vision-cmake "$1"; }
_build_fixture_wheels() {
    local component="$1" fresh=yes
    [[ ! -e "$dist_dir/stale" ]] || fresh=no
    _event setup "$component" "$src_dir" "$dist_dir" "$wheel_platform" "$python_sysconfig_export" "$cmake_args_string" "$fresh"
    if [[ "$component" == torchvision ]]; then _event vision-paths "$target_torch_include" "$target_torch_csrc" "$target_torch_lib" "$TARGET_TORCH_VERSION"; fi
    _stage_ok setup || return 7
    if [[ "$_produce" == yes ]]; then
        printf wheel > "$dist_dir/$component-2.0.0-cp399-cp399-linux_x86_64.whl"
        printf wheel > "$dist_dir/$component-1.0.0-cp399-cp399-linux_x86_64.whl"
    fi
}
_torch_run_setup_py() { _build_fixture_wheels torch; }
_torchvision_run_setup_py() { _build_fixture_wheels torchvision; }
_torchvision_ninja_diagnostic() { _event ninja-diagnostic; }
_torch_require_c_extension() { _event c-ext "$1"; _stage_ok c-ext || return 7; }
_torch_require_build_python() { _event build-python "$1"; _stage_ok build-python || return 7; }
retag_directory_wheels() {
    _event retag "$@"
    _stage_ok retag || return 7
    local file
    for file in "$1"/"$2"-*.whl; do
        [[ ! -f "$file" ]] || mv "$file" "${file%linux_x86_64.whl}$3.whl"
    done
}
cp() { _event copy "$@"; _stage_ok copy || return 7; command cp "$@"; }
extract_torch_wheel() { _event extract "$TARGET_TORCH_WHEEL" "$TARGET_TORCH_VERSION"; _stage_ok extract || return 7; TORCH_STAGING_DIR="$APP_WHEELHOUSE_BUILD_ROOT/torch-staging"; }
_torch_build_free_threaded_wheel() { _event twin "$src_dir" "$dist_dir" "$cmake_args_string" "$TARGET_TORCH_WHEEL"; _stage_ok twin || return 7; }

_reset_case() {
    _case_dir="$_work/$1 case"
    _failure="$2" _produce=yes
    mkdir -p "$_case_dir"
    : > "$_case_dir/events"
    export APP_WHEELHOUSE_BUILD_ROOT="$_case_dir/build" APP_WHEELHOUSE_DIR="$_case_dir/wheels" BUILD_PYTHON=fixture-python
    export PYTORCH_REF=fixture-torch-ref TORCHVISION_REF=fixture-vision-ref
    export TARGET_TORCH_WHEEL=seed-wheel TARGET_TORCH_VERSION=seed-version TORCH_STAGING_DIR="$_case_dir/seed"
    mkdir -p "$APP_WHEELHOUSE_DIR" "$APP_WHEELHOUSE_BUILD_ROOT/dist-torch" "$APP_WHEELHOUSE_BUILD_ROOT/dist-vision"
    printf stale > "$APP_WHEELHOUSE_BUILD_ROOT/dist-torch/stale"
    printf stale > "$APP_WHEELHOUSE_BUILD_ROOT/dist-vision/stale"
}
_run_component() {
    _rc=0
    "build_${1}_wheel" > "$_case_dir/output" 2>&1 || _rc=$?
    _out=$(cat "$_case_dir/output")
    _events=$(cat "$_case_dir/events")
}

for component in torch torchvision; do
    t_case "$component preserves preparation, flags and collection order"
    _reset_case "$component-success" none
    _run_component "$component"
    t_assert_eq 0 "$_rc" "$_out"
    t_assert_eq 'parent|parent|parent|parent|parent|parent|parent|parent' "$src_dir|$dist_dir|$wheel_platform|$python_sysconfig_export|$cmake_args_string|$target_torch_include|$target_torch_csrc|$target_torch_lib"
    if [[ "$component" == torch ]]; then
        t_assert_contains "$_events" $'platform\nsysconfig\nclone|https://github.com/pytorch/pytorch.git|fixture-torch-ref|'"$APP_WHEELHOUSE_BUILD_ROOT/pytorch"$'|--recursive|--shallow-submodules\nprotoc\nsleef\ntorch-cmake|fixture-protoc|1'
        t_assert_contains "$_events" $'\nbuild-python|the riscv64 cross configure\nc-ext|'"$APP_WHEELHOUSE_BUILD_ROOT/dist-torch"$'\nretag|'"$APP_WHEELHOUSE_BUILD_ROOT/dist-torch|torch|linux_riscv64|fixture-python"
        t_assert_eq "$APP_WHEELHOUSE_DIR/torch-1.0.0-cp399-cp399-linux_riscv64.whl" "$TARGET_TORCH_WHEEL"
        t_assert_eq 1.0.0 "$TARGET_TORCH_VERSION"
        t_assert_eq "$APP_WHEELHOUSE_BUILD_ROOT/torch-staging" "$TORCH_STAGING_DIR"
        t_assert_contains "$_events" $'extract|'"$TARGET_TORCH_WHEEL|1.0.0"$'\ntwin|'
        t_assert_eq wheel "$(cat "$TARGET_TORCH_WHEEL")" "the check leaves the wheel's bytes alone"
    else
        t_assert_contains "$_events" $'host-install\nplatform\nsysconfig\nclone|https://github.com/pytorch/vision.git|fixture-vision-ref|'"$APP_WHEELHOUSE_BUILD_ROOT/vision"$'\npatch|'"$APP_WHEELHOUSE_BUILD_ROOT/vision/setup.py"$'\nvision-cmake'
        t_assert_contains "$_events" "vision-paths|$TORCH_STAGING_DIR/torch/include|$TORCH_STAGING_DIR/torch/include/torch/csrc/api/include|$TORCH_STAGING_DIR/torch/lib|seed-version"
        t_assert_eq seed-wheel "$TARGET_TORCH_WHEEL"
        t_assert_eq seed-version "$TARGET_TORCH_VERSION"
    fi
    t_assert_contains "$_events" '|export FIXTURE_SYS=1|-DCASE=value\ with\ spaces|yes'
    t_assert_ok test -f "$APP_WHEELHOUSE_DIR/$component-1.0.0-cp399-cp399-linux_riscv64.whl"
    t_assert_ok test -f "$APP_WHEELHOUSE_DIR/$component-2.0.0-cp399-cp399-linux_riscv64.whl"
done

for component in torch torchvision; do
    for failure in platform clone setup retag copy; do
        t_case "$component refuses failed $failure phase"
        _reset_case "$component-$failure" "$failure"
        _run_component "$component"
        t_assert_eq 1 "$_rc" "$_out"
        case "$failure" in
            platform) t_assert_eq 0 "$(grep -c '^clone|' "$_case_dir/events" || true)" ;;
            clone) t_assert_eq 0 "$(grep -c '^setup|' "$_case_dir/events" || true)" ;;
            setup) t_assert_eq 0 "$(grep -c '^retag|' "$_case_dir/events" || true)" ;;
            retag) t_assert_eq 0 "$(grep -c '^copy|' "$_case_dir/events" || true)" ;;
            copy) t_assert_eq 0 "$(grep -c '^extract|' "$_case_dir/events" || true)" ;;
        esac
        if [[ "$component" == torchvision && "$failure" == setup ]]; then t_assert_contains "$_events" ninja-diagnostic; fi
    done
    t_case "$component rejects a completed build with no matching wheel"
    _reset_case "$component-empty" none
    _produce=no
    _run_component "$component"
    t_assert_eq 1 "$_rc" "$_out"
    t_assert_contains "$_out" 'cross build completed without producing a wheel'
done

for missing in wheel staging; do
    t_case "vision missing $missing precondition precedes host installation and platform selection"
    _reset_case "vision-no-$missing" none
    if [[ "$missing" == wheel ]]; then TARGET_TORCH_WHEEL=''; else TORCH_STAGING_DIR=''; fi
    _run_component torchvision
    t_assert_eq 1 "$_rc"
    t_assert_eq '' "$_events"
done
for component in torch torchvision; do
    t_case "$component cannot clone after sysconfig resolution fails"
    _reset_case "$component-sysconfig" sysconfig
    _run_component "$component"
    t_assert_eq 7 "$_rc"
    t_assert_eq 0 "$(grep -c '^clone|' "$_case_dir/events" || true)"
done
for failure in host patch; do
    t_case "vision $failure failure stops before build setup"
    _reset_case "vision-$failure" "$failure"
    _run_component torchvision
    t_assert_eq 1 "$_rc"
    t_assert_eq 0 "$(grep -c '^setup|' "$_case_dir/events" || true)"
done
for failure in build-python c-ext extract twin; do
    t_case "torch $failure failure propagates and cannot finish a later phase"
    _reset_case "torch-$failure" "$failure"
    _run_component torch
    if [[ "$failure" == twin ]]; then expected=7; else expected=1; fi
    t_assert_eq "$expected" "$_rc" "$_out"
    if [[ "$failure" == build-python ]]; then t_assert_eq 0 "$(grep -c '^c-ext|' "$_case_dir/events" || true)"; fi
    if [[ "$failure" == c-ext ]]; then t_assert_eq 0 "$(grep -c '^retag|' "$_case_dir/events" || true)"; fi
    if [[ "$failure" == extract ]]; then t_assert_eq 0 "$(grep -c '^twin|' "$_case_dir/events" || true)"; fi
done

t_case "torch_fetch_source: a release tag is the upstream tarball checked against its versions.env sha256"
_fetch() (
    local log="$_work/fetch-events"
    : > "$log"
    download_verified_file() { printf 'download|%s|%s|%s\n' "$1" "$2" "$4" >> "$log"; mkdir -p "$_work/tarsrc/top/sub"; printf x > "$_work/tarsrc/top/sub/f"; tar -czf "$3" -C "$_work/tarsrc" top; }
    git_clone_ref() { printf 'clone|%s\n' "$*" >> "$log"; }
    TMPDIR="$_work" PYTORCH_SOURCE_SHA256=aa TORCHVISION_SOURCE_SHA256=bb torch_fetch_source "$1" "$_work/dest-$1" || return $?
    cat "$log"
)
PYTORCH_REF=v2.15.0 TORCHVISION_REF=v0.29.2
t_assert_eq 'download|https://github.com/pytorch/pytorch/releases/download/v2.15.0/pytorch-v2.15.0.tar.gz|aa|file' "$(_fetch torch)"
t_assert_eq 'download|https://github.com/pytorch/vision/archive/refs/tags/v0.29.2.tar.gz|bb|stream' "$(_fetch torchvision)"
t_assert_ok test -f "$_work/dest-torch/sub/f"
t_assert_eq "" "$(compgen -G "$_work/torch-src.*")" "the archive is removed"
t_case "torch_fetch_source: the tarball extracts without its owners, which a rootless build cannot map (mutation)"
t_assert_contains "$(tar() { printf 'tar|%s\n' "$*" >> "$_work/fetch-events"; command tar "$@"; }; _fetch torch)" "tar|--no-same-owner -xzf"
t_case "torch_fetch_source: any other ref is a clone of that ref, and a wrong sha fails the fetch"
PYTORCH_REF=0123abc TORCHVISION_REF=main
t_assert_eq 'clone|https://github.com/pytorch/pytorch.git 0123abc '"$_work"'/dest-torch --recursive --shallow-submodules' "$(_fetch torch)"
t_assert_eq 'clone|https://github.com/pytorch/vision.git main '"$_work"'/dest-torchvision' "$(_fetch torchvision)"
PYTORCH_REF=v2.15.0
t_assert_eq 1 "$(download_verified_file() { return 1; }; TMPDIR="$_work" PYTORCH_SOURCE_SHA256=aa t_rc torch_fetch_source torch "$_work/dest-bad")"
t_assert_contains "$( (PYTORCH_SOURCE_SHA256='' torch_fetch_source torch "$_work/dest-bad") 2>&1; echo "rc=$?")" "PYTORCH_SOURCE_SHA256 unset: versions.env pins the torch source tarball"$'\n'"rc=1" "an unset sha256 refuses the fetch"

t_case "_torch_require_c_extension: the wheel must carry torch/_C tagged with its own ABI; nothing is injected (mutation)"
_cext() (
    eval "$(t_fn_src "$TORCH_LIB" _torch_require_c_extension)"
    warn() { printf 'WARN %s\n' "$*"; }
    _torch_require_c_extension "$1"
)
_cx="$_work/cext"
t_zip "$_cx/ok/torch-2.15.0-cp314-cp314-linux_riscv64.whl" torch/__init__.py torch/_C.cpython-314-riscv64-linux-gnu.so
t_zip "$_cx/ft/torch-2.15.0-cp314-cp314t-linux_riscv64.whl" torch/_C.cpython-314t-riscv64-linux-gnu.so
t_zip "$_cx/untagged/torch-2.15.0-cp314-cp314-linux_riscv64.whl" torch/__init__.py torch/_C.so
t_zip "$_cx/gil-in-ft/torch-2.15.0-cp314-cp314t-linux_riscv64.whl" torch/_C.cpython-314-riscv64-linux-gnu.so
t_zip "$_cx/nested/torch-2.15.0-cp314-cp314-linux_riscv64.whl" torch/lib/_C.cpython-314-riscv64-linux-gnu.so
mkdir -p "$_cx/empty" "$_cx/broken" && printf 'not a zip' > "$_cx/broken/torch-2.15.0-cp314-cp314-linux_riscv64.whl"
t_assert_eq 0 "$(t_rc _cext "$_cx/ok")" "the GIL wheel"
t_assert_eq 0 "$(t_rc _cext "$_cx/ft")" "the free-threaded twin's 314t"
t_assert_eq 0 "$(t_rc _cext "$_cx/empty")" "no wheel is the collector's failure, not this one's"
for _bad in untagged gil-in-ft nested broken; do t_assert_eq 1 "$(t_rc _cext "$_cx/$_bad")" "$_bad"; done
t_assert_contains "$(_cext "$_cx/untagged")" "has no torch/_C.cpython-314-*.so" "the warning names the module it wanted"
_cx_sum="$(sha256sum "$_cx/untagged/torch-2.15.0-cp314-cp314-linux_riscv64.whl")"
_cext "$_cx/untagged" >/dev/null || true
t_assert_eq "$_cx_sum" "$(sha256sum "$_cx/untagged/torch-2.15.0-cp314-cp314-linux_riscv64.whl")" "the wheel is not repacked"

t_case "_torch_require_build_python: a configure that turned BUILD_PYTHON off fails the GIL pass too (mutation)"
_bpy() (
    eval "$(t_fn_src "$TORCH_LIB" _torch_require_build_python)"
    warn() { printf 'WARN %s\n' "$*"; }
    src_dir="$_work/bpy"; mkdir -p "$src_dir/build"; printf '%s\n' "$1" > "$src_dir/build/CMakeCache.txt"
    _torch_require_build_python "the riscv64 cross configure"
)
t_assert_eq 0 "$(t_rc _bpy 'BUILD_PYTHON:BOOL=ON')"
t_assert_eq 1 "$(t_rc _bpy 'BUILD_PYTHON:BOOL=OFF')"
t_assert_contains "$(_bpy 'BUILD_PYTHON:BOOL=OFF')" "WARN torch: the riscv64 cross configure turned BUILD_PYTHON off"
t_assert_contains "$(sed -n '/^_build_torch_component() {/,/^}/p' "$WHEELHOUSE")" $'    fi\n    _torch_require_build_python "the riscv64 cross configure" || return 1\n' "the GIL pass checks right after its configure"

t_case "PYTORCH_VERSION carries the upstream fixes that retired the _C injection and the setup.py detour (2.15.0)"
_torch_pin="$(sed -n 's/^PYTORCH_VERSION=v\{0,1\}//p' "${TESTS_DIR}/../01-core/versions.env")"
t_assert_eq "2.15.0" "$(printf '%s\n' 2.15.0 "$_torch_pin" | sort -V | head -n 1)" "PYTORCH_VERSION=$_torch_pin predates pytorch#189388: a cross wheel drops torch/_C again"

t_case "a release's torch is stamped with its version in both passes; a git ref keeps upstream's own (mutation)"
_stamp() (
    eval "$(t_fn_src "$WHEELHOUSE" _torch_export_release_version; t_fn_src "$WHEELHOUSE" _torch_run_setup_py)"
    unset PYTORCH_BUILD_VERSION PYTORCH_BUILD_NUMBER
    _wheelhouse_prepare_cross_env() { :; }
    _wheelhouse_build_pip_wheel() { printf '%s|%s' "${PYTORCH_BUILD_VERSION:-unset}" "${PYTORCH_BUILD_NUMBER:-unset}"; }
    PYTORCH_REF="$1" PYTORCH_VERSION=2.15.0 BUILD_PYTHON=py MAX_JOBS=1 use_system_sleef=0 _torch_run_setup_py
)
t_assert_eq "2.15.0|0" "$(_stamp v2.15.0)" "the release tarball"
t_assert_eq "unset|unset" "$(_stamp 0123abc)" "a commit"
t_assert_contains "$(t_fn_src "$TORCH_LIB" _torch_build_free_threaded_wheel)" 'if ! _torch_run_setup_py; then' "the free-threaded pass takes the same stamp"

t_case "a release's torch wheel under another version stops the build, the free-threaded twin's too (mutation)"
_named() (
    eval "$(t_fn_src "$WHEELHOUSE" _torch_require_release_version)"
    err() { printf 'ERR %s\n' "$*"; exit 1; }
    APP_WHEELHOUSE_DIR="$_work/named/$2" APP_WHEELHOUSE_FT_DIR="$_work/named/$3" PYTORCH_REF="$1" PYTORCH_VERSION=2.15.0 \
      _torch_require_release_version && printf ok
)
mkdir -p "$_work/named/good" "$_work/named/good-ft" "$_work/named/pre" "$_work/named/pre-ft" "$_work/named/none"
: > "$_work/named/good/torch-2.15.0-cp315-cp315-linux_riscv64.whl"
: > "$_work/named/good/torchvision-0.29.2-cp315-cp315-linux_riscv64.whl"
: > "$_work/named/good-ft/torch-2.15.0-cp315-cp315t-linux_riscv64.whl"
: > "$_work/named/pre/torch-2.15.0a0+gitunknown-cp315-cp315-linux_riscv64.whl"
: > "$_work/named/pre-ft/torch-2.15.0a0+gitunknown-cp315-cp315t-linux_riscv64.whl"
t_assert_eq ok "$(_named v2.15.0 good good-ft)"
t_assert_eq ok "$(_named v2.15.0 none none)" "no torch wheel is the build's own warning"
t_assert_contains "$(_named v2.15.0 pre good-ft)" "ERR $_work/named/pre/torch-2.15.0a0+gitunknown-cp315-cp315-linux_riscv64.whl is built from v2.15.0 and must be named torch-2.15.0"
t_assert_contains "$(_named v2.15.0 good pre-ft)" "ERR $_work/named/pre-ft/torch-2.15.0a0+gitunknown-cp315-cp315t-linux_riscv64.whl"
t_assert_eq ok "$(_named 0123abc pre pre-ft)" "a git ref keeps its a0"
t_assert_contains "$(t_fn_src "$WHEELHOUSE" _build_app_wheelhouse)" $'        fi\n        _torch_require_release_version\n' "it runs whether the torch build passed or warned"

t_case "torch's host protoc rides CMAKE_ARGS; the shared toolchain file keeps only the cross identity and the target Python"
_tca() (
    eval "$(t_fn_src "$WHEELHOUSE" _torch_cmake_args)"
    append_common_cross_cmake_args() { :; }; torch_append_compiler_cache_args() { :; }
    local -a a=(); CROSS_HOST_PROTOC="$1" _torch_cmake_args a; printf '%s\n' "${a[@]}"
)
t_assert_contains "$(_tca /host/protoc)" "-DCAFFE2_CUSTOM_PROTOC_EXECUTABLE=/host/protoc"
t_assert_eq 0 "$(_tca '' | grep -c -e CAFFE2 || true)" "no protoc, no argument"
_tcf() (
    eval "$(t_fn_src "$WHEELHOUSE" write_cross_cmake_toolchain_file)"
    mkdir -p "$_work/tcf/inc" && : > "$_work/tcf/libpython.so"
    cross_target_python_include_dir() { echo "$_work/tcf/inc"; }; cross_target_python_library() { echo "$_work/tcf/libpython.so"; }
    export APP_WHEELHOUSE_BUILD_ROOT="$_work/tcf" CMAKE_SYSTEM_PROCESSOR=riscv64 CROSS_HOST_PROTOC=/bin/true
    cat "$(write_cross_cmake_toolchain_file)"
)
_tc_text="$(_tcf)"
t_assert_eq 0 "$(grep -c -e CAFFE2 <<<"$_tc_text" || true)" "the protoc left the shared file"
t_assert_contains "$_tc_text" "set(Python_INCLUDE_DIR \"$_work/tcf/inc\" CACHE PATH" "the target Python stays: without it torch turns BUILD_PYTHON off and IREE's FindPython misses"

t_summary
