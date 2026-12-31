#!/usr/bin/env bash
# The --no-push handoff layouts: each lives until its last reader is built, and an export that cannot fit is refused.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
unset CROSS_VARIANT ENABLE_NVIDIA ENABLE_AMD FORCE_LOW_DISK
CORE="${TESTS_DIR}/../01-core"
source "${CORE}/platform.sh"
source "${CORE}/build-helpers.sh"
source "${CORE}/tag-naming.sh"
source "${CORE}/stage-defs.sh"
source "${CORE}/cross-handoff-lifetime.sh"

W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT
export IMAGE_REPO="example.io/repo"; LOGF="${W}/log"
_said() { local level="$1"; shift; printf '%s %s\n' "${level}" "$*" >> "${LOGF}"; }
log() { _said LOG "$@"; }
warn() { _said WARN "$@"; }
is_dry_run() { return 1; }
cross_local_handoff_enabled() { return 0; }
cross_stage_context_dir() { printf '%s' "${CROSS_CONTEXT_WORKDIR}/${1}${2:+-${2}}"; }
ENABLED="base compiler sdk flutter media android runtime"
stage_enabled() { case " ${ENABLED} " in *" $1 "*) return 0 ;; esac; return 1; }

_fresh() {
  CROSS_CONTEXT_WORKDIR="${W}/flow.$1"
  rm -rf "${CROSS_CONTEXT_WORKDIR}"; mkdir -p "${CROSS_CONTEXT_WORKDIR}"
  shift
  local d; for d in "$@"; do mkdir -p "${CROSS_CONTEXT_WORKDIR}/${d}"; : > "${CROSS_CONTEXT_WORKDIR}/${d}/index.json"; done
  : > "${LOGF}"
}
_left() { (cd "${CROSS_CONTEXT_WORKDIR}" && ls -1 | tr '\n' ' '); }

export TARGET_ARCHES="amd64,arm64,riscv64"
t_case "the real graph: who reads each layout"
t_assert_eq "compiler" "$(cross_handoff_consumers base)"
t_assert_eq "sdk-amd64 sdk-arm64 sdk-riscv64" "$(cross_handoff_consumers compiler | tr '\n' ' ' | sed 's/ $//')"
t_assert_eq "media-amd64" "$(cross_handoff_consumers sdk amd64)"
t_assert_eq "flutter-riscv64 media-riscv64" "$(cross_handoff_consumers sdk riscv64 | tr '\n' ' ' | sed 's/ $//')"
t_assert_eq "android-arm64" "$(cross_handoff_consumers media arm64)"
t_assert_eq "runtime" "$(cross_handoff_consumers android amd64)" "the runtime lane reads android's layout"
# The package takes riscv64's SDK and engine from the published image, by digest (FLUTTER_ENGINE_FROM), never from flutter's layout.
t_assert_fails cross_handoff_has_consumer flutter riscv64

t_case "a stage outside the run's range reads nothing"
ENABLED="base compiler sdk flutter media android"
t_assert_fails cross_handoff_has_consumer android amd64
t_assert_ok cross_handoff_has_consumer media amd64
ENABLED="base compiler sdk flutter media android runtime"

t_case "without the run's stage range every layout counts as read and pending"
_saved="$(declare -f stage_enabled)"; unset -f stage_enabled
t_assert_ok cross_handoff_has_consumer android amd64
t_assert_ok cross_handoff_pending media amd64
eval "${_saved}"

export TARGET_ARCHES="amd64"
t_case "a linear amd64 chain keeps only the layout the next stage reads"
_fresh lin base
cross_handoff_release_parent compiler; mkdir -p "${CROSS_CONTEXT_WORKDIR}/compiler"
t_assert_eq "compiler " "$(_left)" "compiler's build releases base"
cross_handoff_release_parent sdk amd64; mkdir -p "${CROSS_CONTEXT_WORKDIR}/sdk-amd64"
cross_handoff_release_parent media amd64; mkdir -p "${CROSS_CONTEXT_WORKDIR}/media-amd64"
t_assert_eq "media-amd64 " "$(_left)"
cross_handoff_release_parent android amd64
t_assert_eq "" "$(_left)" "android's export finds no older layout on disk"
mkdir -p "${CROSS_CONTEXT_WORKDIR}/android-amd64"
t_assert_ok test -d "${CROSS_CONTEXT_WORKDIR}/android-amd64"
t_assert_ok cross_handoff_pending android amd64
t_assert_contains "$(cat "${LOGF}")" "every reader of media-amd64 is built"

export TARGET_ARCHES="amd64,arm64"
t_case "a shared parent waits for every arch that reads it"
_fresh shared compiler
cross_handoff_release_parent sdk amd64
t_assert_ok test -d "${CROSS_CONTEXT_WORKDIR}/compiler"
cross_handoff_release_parent sdk arm64
t_assert_fails test -d "${CROSS_CONTEXT_WORKDIR}/compiler"

t_case "a per-arch parent is released by its own arch only"
_fresh perarch media-amd64 media-arm64
cross_handoff_release_parent android amd64
t_assert_eq "media-arm64 " "$(_left)"

export TARGET_ARCHES="riscv64"
t_case "riscv64's sdk waits for both flutter and media"
_fresh rv sdk-riscv64
cross_handoff_release_parent flutter riscv64
t_assert_ok test -d "${CROSS_CONTEXT_WORKDIR}/sdk-riscv64"
cross_handoff_release_parent media riscv64
t_assert_fails test -d "${CROSS_CONTEXT_WORKDIR}/sdk-riscv64"

t_case "no workdir: nothing is touched"
CROSS_CONTEXT_WORKDIR=""
t_assert_ok cross_handoff_release_parent media riscv64

# Sizes: the stub nerdctl reports blobs per tag, and free space is a fixture.
GIB=1073741824
NERDCTL_BIN="${W}/nerdctl"
cat > "${NERDCTL_BIN}" <<'STUB'
#!/usr/bin/env bash
case "${*: -1}" in
  *cross-media-amd64) printf '1000 %s %s ' 5368709120 5368709120 ;;
  *cross-android-amd64) printf '1000 %s %s ' 8589934592 8589934592 ;;
  *) exit 1 ;;
esac
STUB
chmod +x "${NERDCTL_BIN}"
t_case "free space is the disk guard's reading, in bytes"
_disk_guard_free_gb() { printf '3'; }
t_assert_eq "3221225472" "$(_cross_handoff_free_bytes /x)"
unset -f _disk_guard_free_gb
t_assert_eq "" "$(_cross_handoff_free_bytes /x)" "no reading, no refusal"
FREE=0
_cross_handoff_free_bytes() { printf '%s' "${FREE}"; }
DIRBYTES=0
_cross_handoff_dir_bytes() { printf '%s' "${DIRBYTES}"; }

export TARGET_ARCHES="amd64"
t_case "the export size is the sum of the image's blobs"
t_assert_eq "10737419240" "$(cross_handoff_image_bytes example.io/repo:cross-media-amd64)"
t_assert_eq "" "$(cross_handoff_image_bytes example.io/repo:unknown)"

t_case "a layout that cannot fit is refused with the numbers"
_fresh fit
FREE=$(( 4 * GIB ))
t_assert_fails cross_handoff_space_ok android-amd64 example.io/repo:cross-android-amd64 0 "its OCI layout"
t_assert_contains "$(cat "${LOGF}")" "needs ~16.0 GiB (the blobs of example.io/repo:cross-android-amd64)"
t_assert_contains "$(cat "${LOGF}")" "only 4.0 GiB is free"
FREE=$(( 17 * GIB ))
t_assert_ok cross_handoff_space_ok android-amd64 example.io/repo:cross-android-amd64 0 "its OCI layout"
t_case "a layout beside an upload is sized from its parent and leaves the disk floor alone"
_fresh up media-amd64
DIRBYTES=$(( 40 * GIB )) FREE=$(( 99 * GIB ))
t_assert_fails cross_handoff_upload_fits android amd64 android-amd64
t_assert_contains "$(cat "${LOGF}")" "99.0 GiB free, ~60.0 GiB for a layout beside the 40 GiB floor"
FREE=$(( 100 * GIB ))
t_assert_ok cross_handoff_upload_fits android amd64 android-amd64
CROSS_DISK_GUARD_GB=41 t_assert_fails cross_handoff_upload_fits android amd64 android-amd64
FREE=""
t_assert_ok cross_handoff_upload_fits android amd64 android-amd64
DIRBYTES=0

t_case "a layout with an upload under way outlives its last reader"
_fresh upl media-amd64
mkdir -p "$(cross_handoff_uploads_dir)"; : > "$(cross_handoff_uploads_dir)/media-amd64"
cross_handoff_release_parent android amd64
t_assert_eq "media-amd64 " "$(_left)" "crane still reads it"
cross_handoff_uploaded media-amd64
t_assert_eq "" "$(_left)"
_fresh upl2 media-amd64
mkdir -p "$(cross_handoff_uploads_dir)"; : > "$(cross_handoff_uploads_dir)/media-amd64"
cross_handoff_uploaded media-amd64
t_assert_eq "media-amd64 " "$(_left)" "uploaded, but android has not been built on it yet"

t_case "an unknown size or free space never refuses"
FREE=1
t_assert_ok cross_handoff_space_ok x example.io/repo:unknown 0 "its OCI layout"
FREE=""
t_assert_ok cross_handoff_space_ok android-amd64 example.io/repo:cross-android-amd64 0 "its OCI layout"

t_case "the entry check sizes the child from its parent and credits the parent it releases"
_fresh entry media-amd64
FREE=$(( 4 * GIB )); DIRBYTES=$(( 7 * GIB ))
t_assert_ok cross_handoff_entry_check android amd64 android-amd64
DIRBYTES=$(( 5 * GIB ))
t_assert_fails cross_handoff_entry_check android amd64 android-amd64
t_assert_contains "$(cat "${LOGF}")" "at least its parent's size, needs ~10.0 GiB (the blobs of example.io/repo:cross-media-amd64)"
t_assert_contains "$(cat "${LOGF}")" "refused before the build"
t_case "a parent another stage still reads earns no credit"
export TARGET_ARCHES="riscv64"
_fresh entryrv sdk-riscv64
cat > "${NERDCTL_BIN}" <<'STUB'
#!/usr/bin/env bash
printf '1000 %s ' 5368709120
STUB
FREE=$(( 2 * GIB )); DIRBYTES=$(( 9 * GIB ))
t_assert_fails cross_handoff_entry_check media riscv64 media-riscv64
mkdir -p "$(_cross_handoff_done_dir)"; : > "$(_cross_handoff_done_dir)/flutter-riscv64"
t_assert_ok cross_handoff_entry_check media riscv64 media-riscv64
t_case "FORCE_LOW_DISK=1 builds past the estimate"
FREE=1; DIRBYTES=0; rm -f "$(_cross_handoff_done_dir)/flutter-riscv64"
FORCE_LOW_DISK=1 t_assert_ok cross_handoff_entry_check media riscv64 media-riscv64
t_assert_contains "$(cat "${LOGF}")" "FORCE_LOW_DISK=1, building anyway"

# The real record step from cross-stage-build.sh, with the export stubbed.
eval "$(sed -n '/^_cross_stage_record_local() {/,/^}/p' "${CORE}/cross-stage-build.sh")"
_cross_stage_mark_built() { :; }
EXPORTS="${W}/exports"
export_image_to_oci_layout() { printf '%s|%s\n' "$3" "$(_left)" >> "${EXPORTS}"; mkdir -p "$3"; }
cat > "${NERDCTL_BIN}" <<'STUB'
#!/usr/bin/env bash
printf '1000 %s ' 5368709120
STUB
export TARGET_ARCHES="amd64"
t_case "the record step releases the parent before it exports, and android exports once"
_fresh rec media-amd64; : > "${EXPORTS}"; FREE=$(( 100 * GIB ))
t_assert_ok _cross_stage_record_local android amd64 android-amd64 example.io/repo:cross-android-amd64
t_assert_eq "${CROSS_CONTEXT_WORKDIR}/android-amd64|" "$(cat "${EXPORTS}")" \
  "one export, with media's layout already gone"

t_case "the record step exports nothing no later stage reads"
ENABLED="base compiler sdk flutter media android"
_fresh tostage media-amd64; : > "${EXPORTS}"
t_assert_ok _cross_stage_record_local android amd64 android-amd64 example.io/repo:cross-android-amd64
t_assert_eq "" "$(cat "${EXPORTS}")"
ENABLED="base compiler sdk flutter media android runtime"

t_case "the record step refuses an export that cannot fit, before tar starts"
_fresh full sdk-amd64; : > "${EXPORTS}"; FREE=$(( 1 * GIB ))
t_assert_fails _cross_stage_record_local media amd64 media-amd64 example.io/repo:cross-media-amd64
t_assert_eq "" "$(cat "${EXPORTS}")"

t_case "cross_stage_run checks the entry before it builds"
_run_body="$(sed -n '/^cross_stage_run() {/,/^}/p' "${CORE}/cross-stage-build.sh")"
t_assert_contains "$(t_fn_src "${CORE}/cross-stage-build.sh" _cross_stage_handoff_prepare)" 'cross_handoff_entry_check "${stage}" "${arch}" "${label}" || return 1'
t_assert_contains "${_run_body}" '"${push_flag}" || return 1'
t_assert_ok test "$(printf '%s\n' "${_run_body}" | grep -n -e _cross_stage_handoff_prepare | cut -d: -f1)" \
  -lt "$(printf '%s\n' "${_run_body}" | grep -n -e '_cross_stage_run_dispatch' | head -1 | cut -d: -f1)"

t_summary
