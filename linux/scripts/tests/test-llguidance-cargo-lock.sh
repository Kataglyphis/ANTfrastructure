#!/usr/bin/env bash
# llguidance's lock bumps (CON333): the patch, the pin check and every lane's wiring (Linux, Android, Windows) on fixtures; no build, container or network runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ROOT="$(cd "${_T_SCRIPTS}/../.." && pwd)"
UPSTREAM="${1:-${ROOT}/shared/upstream/llguidance}"
PRODUCER="${2:-${TESTS_DIR}/../03-media/build/onnxruntime/build/60-build-genai.sh}"
LOCK_LIB="${3:-$(dirname "${PRODUCER}")/lib/llguidance-lock.sh}"
PATCH="${UPSTREAM}/patches/0001-cargo-lock-security-bumps.patch"
CHECK="${UPSTREAM}/check-cargo-lock.py"
PINS="${UPSTREAM}/security-pins.txt"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# <dir>: a git repo whose Cargo.lock is the patch's pre-image, the lines upstream's lock holds around both bumps.
_upstream_lock() {
  mkdir -p "$1" && git -C "$1" init -q || return 1
  { printf 'version = 4\n\n'; sed -n '/^@@/,$p' "${PATCH}" | grep -v '^@@' | grep -v '^+' | sed 's/^[ -]//'; } > "$1/Cargo.lock"
  git -C "$1" add Cargo.lock || return 1
  git -C "$1" -c user.name=t -c user.email=t@t commit -qm fixture
}

# <file> <name> <version>...: a lock with one package row per name/version pair
_lock() {
  local file="$1"; shift
  printf 'version = 4\n' > "${file}"
  while [ "$#" -gt 1 ]; do printf '\n[[package]]\nname = "%s"\nversion = "%s"\n' "$1" "$2" >> "${file}"; shift 2; done
}

_check() { python3 -I "${CHECK}" --lock "$1" --pins "${2:-${PINS}}"; }

t_case "pins: exactly the two advisories' fixed versions"
t_assert_eq 'anyhow|1.0.103|RUSTSEC-2026-0190 crossbeam-epoch|0.9.20|RUSTSEC-2026-0204' "$(grep -v '^#' "${PINS}" | tr '\n' ' ' | sed 's/ $//')"

t_case "patch: applied to upstream's lines, the lock passes the check"
_upstream_lock "${WORK}/up" || exit 1
t_assert_fails _check "${WORK}/up/Cargo.lock"
t_assert_ok git -C "${WORK}/up" apply "${PATCH}"
t_assert_ok _check "${WORK}/up/Cargo.lock"
t_assert_eq '4 4' "$(git -C "${WORK}/up" diff --numstat | awk '{print $1, $2}')" "a version and a checksum line per crate, nothing else"

t_case "check: a pinned crate at its vulnerable version fails and names the advisory"
_lock "${WORK}/old.lock" anyhow 1.0.98 crossbeam-epoch 0.9.20 serde 1.0.219
t_assert_fails _check "${WORK}/old.lock"
t_assert_contains "$(_check "${WORK}/old.lock" 2>&1)" 'locks anyhow 1.0.98, not 1.0.103 (RUSTSEC-2026-0190)'

t_case "check: a second, older copy beside the fixed one fails"
_lock "${WORK}/two.lock" anyhow 1.0.103 crossbeam-epoch 0.9.20 crossbeam-epoch 0.9.18
t_assert_contains "$(_check "${WORK}/two.lock" 2>&1)" 'locks crossbeam-epoch 0.9.18, not 0.9.20 (RUSTSEC-2026-0204)'

t_case "check: a pin that names no locked crate fails, so a renamed crate cannot pass silently"
_lock "${WORK}/none.lock" anyhow 1.0.103
t_assert_contains "$(_check "${WORK}/none.lock" 2>&1)" 'has no crossbeam-epoch'

t_case "check: an empty or malformed pin file fails"
printf '# nothing\n' > "${WORK}/empty.txt"
_lock "${WORK}/ok.lock" anyhow 1.0.103 crossbeam-epoch 0.9.20
t_assert_ok _check "${WORK}/ok.lock"
t_assert_fails _check "${WORK}/ok.lock" "${WORK}/empty.txt"
printf 'anyhow|1.0.103\n' > "${WORK}/short.txt"
t_assert_fails _check "${WORK}/ok.lock" "${WORK}/short.txt"

t_case "producer: the lock is patched and checked, and a lock the patch does not fit stops the build"
eval "$(t_fn_src "${LOCK_LIB}" genai_patch_llguidance_lock)" || exit 1
eval "$(t_fn_src "${LOCK_LIB}" genai_check_llguidance_lock)" || exit 1
err() { printf 'ERR:%s\n' "$*"; exit 1; }
_producer() {
  bash -c "$(declare -f err genai_patch_llguidance_lock genai_check_llguidance_lock)
GENAI_APPLY_PATCH='${ROOT}/linux/scripts/01-core/apply-patch.sh' HOST_PYTHON=python3
genai_patch_llguidance_lock '$1' '${UPSTREAM}'"
}
_upstream_lock "${WORK}/prod" || exit 1
t_assert_ok _producer "${WORK}/prod"
t_assert_ok _producer "${WORK}/prod"
mkdir -p "${WORK}/stale" && git -C "${WORK}/stale" init -q && _lock "${WORK}/stale/Cargo.lock" anyhow 1.0.97
t_assert_fails _producer "${WORK}/stale"
t_assert_contains "$(_producer "${WORK}/stale" 2>&1)" "ERR:cannot apply llguidance's lock bumps to ${WORK}/stale"

t_case "producer: the install's llguidance LICENSE comes from the pinned source GenAI builds"
eval "$(t_fn_src "${PRODUCER}" genai_install_licenses)" || exit 1
info() { :; }; warn() { printf 'WARN:%s\n' "$*"; }
mkdir -p "${WORK}/gsrc/.pinned-deps/llguidance/parser" "${WORK}/gsrc/build" "${WORK}/gout"
printf 'MIT genai\n' > "${WORK}/gsrc/LICENSE"; printf 'notices\n' > "${WORK}/gsrc/ThirdPartyNotices.txt"
printf 'MIT pinned llguidance\n' > "${WORK}/gsrc/.pinned-deps/llguidance/LICENSE"
cp "${WORK}/gsrc/.pinned-deps/llguidance/LICENSE" "${WORK}/gsrc/.pinned-deps/llguidance/parser/LICENSE"
( genai_install_licenses "${WORK}/gsrc" "${WORK}/gout" ) > "${WORK}/lic.out" 2>&1
t_assert_eq 'MIT pinned llguidance' "$(cat "${WORK}/gout/licenses/onnxruntime-genai/llguidance-LICENSE" 2>/dev/null)"

t_case "producer: llguidance's crate texts come from the hub's stager, the pinned source and the upstream policy"
eval "$(t_fn_src "${LOCK_LIB}" genai_install_llguidance_crate_licenses)" || exit 1
printf 'import pathlib, sys
a = sys.argv[1:]
out = pathlib.Path(a[a.index("--output-dir") + 1])
out.mkdir(parents=True)
(out / "manifest.json").write_text(" ".join(a))
sys.exit(3 if "fail" in a[1] else 0)
' > "${WORK}/stager.py"
printf '#!/bin/sh
echo "$* ${CARGO_HOME}" > fetched; [ "$2" = --locked ] && [ "$(basename "$PWD")" != nofetch ]
' > "${WORK}/cargo" && chmod +x "${WORK}/cargo"
mkdir -p "${WORK}/gout/licenses/onnxruntime-genai/llguidance-crates/stale" "${WORK}/llg" "${WORK}/fail" "${WORK}/nofetch"
_crates() { ( GENAI_CARGO="${WORK}/cargo" GENAI_CARGO_LICENSE_STAGER="${WORK}/stager.py" HOST_PYTHON=python3 genai_install_llguidance_crate_licenses "$1" "${WORK}/gout" "${UPSTREAM}" riscv64gc-unknown-linux-gnu ) > "${WORK}/crates.out" 2>&1; }
t_assert_ok _crates "${WORK}/llg"
crates="${WORK}/gout/licenses/onnxruntime-genai/llguidance-crates"
args="$(cat "${crates}/manifest.json" 2>/dev/null)"
t_assert_contains "${args}" "/llg --root-package llguidance --target riscv64gc-unknown-linux-gnu --policy "
t_assert_contains "${args}" "shared/upstream/llguidance/crate-license-policy.json --output-dir "
t_assert_contains "${args}" "gout/licenses/onnxruntime-genai/llguidance-crates"
t_assert_eq no "$([ -e "${crates}/stale" ] && echo yes || echo no)" "a previous run's tree is cleared, so the stager never refuses an existing output"
fetched="$(cat "${WORK}/llg/fetched" 2>/dev/null)"
t_assert_eq 'fetch --locked' "${fetched% *}" "every locked crate is fetched first"
t_assert_contains "${fetched##* }" "genai-crate-licenses." "into a scratch CARGO_HOME"
t_assert_eq no "$([ -e "${fetched##* }" ] && echo yes || echo no)" "the scratch CARGO_HOME is removed"
t_assert_fails _crates "${WORK}/nofetch"
t_assert_contains "$(cat "${WORK}/crates.out")" "ERR:cargo cannot fetch llguidance's locked crates into "
t_assert_fails _crates "${WORK}/fail"
t_assert_contains "$(cat "${WORK}/crates.out")" "ERR:cannot stage the licence texts of llguidance's crates from ${WORK}/fail"

t_case "producer: the crate texts follow Corrosion's cargo target"
eval "$(t_fn_src "${PRODUCER}" genai_rust_target)" || exit 1
t_assert_eq aarch64-unknown-linux-gnu "$(GENAI_CROSS_BUILD=true CROSS_RUST_TARGET=aarch64-unknown-linux-gnu genai_rust_target)"
t_assert_fails bash -c "$(declare -f err genai_rust_target); GENAI_CROSS_BUILD=true CROSS_RUST_TARGET= genai_rust_target"
rustc() { printf 'rustc 1.0
host: x86_64-unknown-linux-gnu
'; }
t_assert_eq x86_64-unknown-linux-gnu "$(GENAI_CROSS_BUILD=false CROSS_RUST_TARGET=aarch64-unknown-linux-gnu genai_rust_target)"
unset -f rustc
t_assert_grep "${PRODUCER}" '^  genai_install_llguidance_crate_licenses "\$\{_genai_llguidance_src\}" "\$\{GENAI_OUTPUT_DIR\}" '

# <script> <label>: the shared lock functions patch before build.py and check after it, with the pinned copy as FetchContent's source.
_assert_lock_wiring() {
  local patch_line build_line check_line
  t_assert_grep "$1" 'FETCHCONTENT_SOURCE_DIR_LLGUIDANCE=\$\{_?g[a-z_]*_src\}'
  patch_line="$(grep -nE '^ *genai_patch_llguidance_lock "' "$1" | head -1 | cut -d: -f1)"
  build_line="$(grep -n 'build.py \\$' "$1" | head -1 | cut -d: -f1)"
  check_line="$(grep -nE '^(genai_check_llguidance_lock|.* \|\| genai_check_llguidance_lock) "' "$1" | tail -1 | cut -d: -f1)"
  t_assert_eq ok "$([ "${patch_line:-0}" -gt 0 ] && [ "${patch_line}" -lt "${build_line:-0}" ] && [ "${build_line:-0}" -lt "${check_line:-0}" ] && echo ok)" "$2 patch < build < check"
}

t_case "Linux wiring: fetch, patch before the build, the FetchContent override, the check after, and the mount"
ORT="${TESTS_DIR}/../03-media/build/onnxruntime/build"
t_assert_grep "${ORT}/lib/source-pins.txt" '^llguidance\|-\|94fa39128ef184ffeda33845f6d333f332a34b4d\|'
t_assert_grep "${ORT}/20-fetch.sh" 'llguidance - "\$\{_genai_llguidance_url\}" "\$\(genai_llguidance_src_dir\)"$'
t_assert_grep "${PRODUCER}" '^source "\$\{SCRIPT_DIR\}/lib/llguidance-lock\.sh"$'
t_assert_grep "${PRODUCER}" '^  genai_patch_llguidance_lock "\$\{_genai_llguidance_src\}" '
t_assert_grep "${PRODUCER}" '^\[ -z "\$\{_genai_llguidance_src\}" \] \|\| genai_check_llguidance_lock '
_assert_lock_wiring "${PRODUCER}" linux
t_assert_grep "${ROOT}/linux/Dockerfile.media" 'source=shared/upstream/llguidance,target=/opt/scripts/upstream/llguidance,readonly'
for f in stage-cargo-licenses.py cargo_license_tree.py; do
  t_assert_grep "${ROOT}/linux/Dockerfile.media" "source=linux/scripts/06-packaging/${f},target=/opt/scripts/06-packaging/${f},readonly"
done

t_case "Android wiring (LAI-H6): the pins, patch before the build, the override, the check after, and every stage's mount"
AND="${TESTS_DIR}/../03-media/build/onnxruntime/android"
GA="${AND}/build-genai-android.sh"
t_assert_grep "${GA}" 'ort_source_fetch llguidance - "\$\{guidance_url\}" "\$\{guidance_src\}"'
t_assert_grep "${GA}" '^source "\$\{GENAI_INPUTS\}/llguidance-lock\.sh"$'
_assert_lock_wiring "${GA}" android
genai_line="$(grep -n 'build-genai-android.sh" /opt/onnxruntime-android' "${AND}/build-android.sh" | cut -d: -f1)"
rm_line="$(grep -n '^rm -rf onnxruntime-android$' "${AND}/build-android.sh" | cut -d: -f1)"
t_assert_eq ok "$([ "${genai_line:-0}" -gt 0 ] && [ "${genai_line}" -lt "${rm_line:-0}" ] && echo ok)" "GenAI builds before the ORT source goes"
t_assert_eq 5 "$(grep -c -- '--mount=type=bind,from=android-genai-inputs,target=/opt/scripts/genai,ro' "${ROOT}/linux/Dockerfile.android")"
t_assert_grep "${ROOT}/linux/Dockerfile.android" '^COPY shared/upstream/llguidance/ /llguidance/$'
t_assert_grep "${ROOT}/linux/Dockerfile.android" '^COPY linux/scripts/06-packaging/stage-cargo-licenses\.py linux/scripts/06-packaging/cargo_license_tree\.py /cargo-licenses/$'
t_assert_grep "${ROOT}/linux/Dockerfile.android" '^COPY linux/scripts/03-media/build/onnxruntime/build/lib/llguidance-lock\.sh /llguidance-lock\.sh$'
t_assert_grep "${GA}" '^genai_install_llguidance_crate_licenses "\$\{guidance_src\}" "\$\{INSTALL_DIR\}" "\$\{UPSTREAM\}" "\$\{rust_target\}"$'
t_assert_grep "${GA}" 'GENAI_CARGO_LICENSE_STAGER="\$\{GENAI_INPUTS\}/cargo-licenses/stage-cargo-licenses\.py"'
# OxidANT's verify_chain_build wants the desktop chain's build path embedded on Android too.
t_assert_grep "${GA}" '^GENAI_SRC=/opt/onnxruntime-genai$'
t_assert_contains "$(ANDROID_ABI=armeabi-v7a ANDROID_API_LEVEL=34 bash "${GA}" /nonexistent /nonexistent /nonexistent 2>&1)" "no GenAI build wired for Android ABI armeabi-v7a"
t_assert_fails env ANDROID_ABI=armeabi-v7a ANDROID_API_LEVEL=34 bash "${GA}" /nonexistent /nonexistent /nonexistent
t_assert_grep "${AND}/build-android.sh" 'build-genai-android\.sh" /opt/onnxruntime-android "\$\{INSTALL_DIR\}" "\$\{_ort_source_fetch_lib\}"$'

t_case "Windows wiring: the source override and the check after the build"
WIN="${ROOT}/windows/scripts/build/Build-OnnxGenaiFromSource.ps1"
t_assert_grep "${WIN}" '^\$cmakeExtraGenAi \+= Get-GenaiLlguidanceCmakeArgs -SourceDir \$SourceDir '
t_assert_grep "${WIN}" '^Assert-GenaiLlguidanceLock -LlguidanceDir '
t_assert_grep "${WIN}" '^Install-GenaiLlguidanceCrateLicense -LlguidanceDir '
for f in stage-cargo-licenses.py cargo_license_tree.py; do
  t_assert_grep "${ROOT}/windows/Dockerfile.media-builder" "source=linux/scripts/06-packaging/${f},target=C:\\\\bkmnt\\\\cargo-licenses\\\\${f},readonly"
done
t_assert_grep "${ROOT}/windows/Dockerfile.media-builder" 'source=shared/upstream/llguidance,target=C:\\bkmnt\\llguidance,readonly'

t_summary
