#!/usr/bin/env bash
# family-run.sh with stub builds, pushes and index, plus build-cross-chain.sh --disk-check; not covered: a real chain, push or index.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# The expected tags are an amd64 build host's; an arm64 one would add -hostarm64.
export BUILDARCH=amd64
FR="$(cd "${TESTS_DIR}/.." && pwd)/family-run.sh"
CHAIN="${TESTS_DIR}/../build-cross-chain.sh"
W="$(t_mktemp -d)"
mkdir -p "${W}/bin" "${W}/fakebin"
STAMP=20261216-120000
NV_ARCHES="$(env -u ENABLE_NVIDIA -u ENABLE_AMD CROSS_VARIANT=nvidia bash -c 'source "$1" >/dev/null; cross_variant_default_arches' _ "${TESTS_DIR}/../01-core/artifact-common.sh")"

# Ordering comes from awaited events, not sleeps, so a loaded host cannot reorder a case.
cat > "${W}/bin/await.sh" <<'EOF'
# await <event>[:<count>] | <path>: block until that many events or the file exist; a 30 s stall logs AWAIT-TIMEOUT and moves on, so a lost ordering fails an assert instead of hanging.
await() {
  local want="$1" n=1 i
  case "${want}" in /*) ;; *:*) n="${want##*:}"; want="${want%:*}" ;; esac
  for ((i = 0; i < 600; i++)); do
    if [ "${want:0:1}" = / ]; then
      [ ! -e "${want}" ] || return 0
    elif [ "$(grep -c -E -e "^${want}( |$)" "${EVENTS}")" -ge "${n}" ]; then
      return 0
    fi
    sleep 0.05
  done
  printf 'AWAIT-TIMEOUT %s\n' "$1" >> "${EVENTS}"
}
EOF
# A build holds ${FLOW}/building while it runs, so an overlap or an index beside it leaves a mark.
cat > "${W}/bin/stub-build" <<'EOF'
#!/usr/bin/env bash
source "${STUBS}/await.sh"
v="${CROSS_VARIANT:-latest}"
if flock -n "$(dirname "${CHAIN_LOG}")/heavy.lock" true; then printf 'UNLOCKED %s\n' "${v}" >> "${EVENTS}"; fi
mkdir "${FLOW}/building" 2>/dev/null || printf 'OVERLAP %s\n' "${v}" >> "${EVENTS}"
printf 'build-start %s\n' "${v}" >> "${EVENTS}"
env | grep -E '^(CHAIN_ARCHES|CHAIN_FROM_STAGE|CHAIN_PUSH|CROSS_RUNTIME_DEFER_PUBLISH|CROSS_RUN_ID|CROSS_VARIANT|CHAIN_LOG)=' | sort > "${FLOW}/env.${v}"
aw="BUILD_AWAIT_${v}"; [ -z "${!aw:-}" ] || await "${!aw}"
rmdir "${FLOW}/building"
[ "${v}" != latest ] || printf '[INFO] [runtime-push] arch=sdk-%s queued epoch=%s tag=x\n' "${CHAIN_ARCHES}" "${SDK_EPOCH}" > "${CHAIN_LOG}"
printf 'build-end %s\n' "${v}" >> "${EVENTS}"
rc="BUILD_RC_${v}"; exit "${!rc:-0}"
EOF
cat > "${W}/bin/stub-chain" <<'EOF'
#!/usr/bin/env bash
printf 'disk-check %s %s\n' "${CROSS_VARIANT:-latest}" "$*" >> "${EVENTS}"
echo "[INFO] disk-check: 500G free, ~200G needed for stub"
exit "${DISK_RC}"
EOF
cat > "${W}/bin/stub-manifest" <<'EOF'
#!/usr/bin/env bash
v="${CROSS_VARIANT:-latest}"
[ ! -d "${FLOW}/building" ] || printf 'INDEX-BESIDE-BUILD %s\n' "${v}" >> "${EVENTS}"
printf 'index-start %s\n' "${v}" >> "${EVENTS}"
printf '%s run=%s\n' "$*" "${CROSS_RUN_ID:-}" > "${FLOW}/index-args.${v}"
sleep "${INDEX_SECS}"
[ ! -d "${FLOW}/building" ] || printf 'INDEX-BESIDE-BUILD %s\n' "${v}" >> "${EVENTS}"
printf 'index-end %s\n' "${v}" >> "${EVENTS}"
rc="INDEX_RC_${v}"; exit "${!rc:-0}"
EOF
# The real upload path; only the engine calls are stubs.
cat > "${W}/bin/stub-upload" <<'EOF'
#!/usr/bin/env bash
source "${FAMILY_RUN}"
source "${STUBS}/await.sh"
_runtime_local_digest() { printf 'sha256:%s' "${1##*:}"; }
runtime_image_env_gate() { :; }
runtime_pack_tag() { :; }
remove_local_image_if_exists() { printf 'drop %s\n' "$2" >> "${EVENTS}"; }
runtime_push_tag() {
  local v="${CROSS_VARIANT:-latest}" aw="PUSH_AWAIT_${CROSS_VARIANT:-latest}" rc="PUSH_RC_${CROSS_VARIANT:-latest}"
  printf 'push-start %s %s\n' "${v}" "$1" >> "${EVENTS}"
  [ -z "${!aw:-}" ] || await "${!aw}"
  printf 'push-end %s\n' "${v}" >> "${EVENTS}"
  return "${!rc:-0}"
}
FR_MANIFEST="${STUBS}/stub-manifest" FR_POLL=0.1 FR_SIBLING_WAIT_MAX=30
fr_main "$@"
EOF
cat > "${W}/bin/driver" <<'EOF'
#!/usr/bin/env bash
source "${FAMILY_RUN}"
FR_SELF="${STUBS}/stub-upload" FR_CHAIN_LATEST="${STUBS}/stub-build" FR_CHAIN="${STUBS}/stub-chain" FR_POLL=0.1
_disk_guard_drop_layers_since() { printf 'drop-layers %s\n' "$1" >> "${EVENTS}"; }
fr_main --run "$@"
EOF
cat > "${W}/bin/starter" <<'EOF'
#!/usr/bin/env bash
source "${FAMILY_RUN}"
FR_CHAIN_LATEST="${STUBS}/stub-prepare"
fr_main "$@"
EOF
cat > "${W}/bin/stub-prepare" <<'EOF'
#!/usr/bin/env bash
[ "$1" = --prepare ] || exit 9
[ "${PREPARE_RC}" = 0 ] || exit "${PREPARE_RC}"
printf 'refreshed\n%s\n' "${FLOW}/tree"
EOF
for tool in systemctl systemd-run nerdctl git; do
  printf '#!/bin/sh\necho "%s $*" >> "${CALLS:-/dev/null}"\n' "${tool}" > "${W}/fakebin/${tool}"
done
chmod +x "${W}"/bin/* "${W}"/fakebin/*

# flow <name> [VAR=value...] [-- args]: one driver run; sets FLOW, EVENTS, STATE, RC and OUT.
flow() {
  local arg
  local -a envs=(DISK_RC=0 INDEX_SECS=0.2 PREPARE_RC=0 SDK_EPOCH=1700000000)
  FLOW="${W}/$1"
  shift
  for arg in "$@"; do
    shift
    [ "${arg}" != -- ] || break
    envs+=("${arg}")
  done
  mkdir -p "${FLOW}/tree"
  EVENTS="${FLOW}/events" STATE="${FLOW}/${STAMP}" CALLS="${FLOW}/calls"
  : > "${EVENTS}"
  : > "${CALLS}"
  RC=0
  OUT="$(env -u CROSS_VARIANT -u ENABLE_NVIDIA -u ENABLE_AMD -u CROSS_VERIFY_ANCESTRY -u CROSS_NO_PUSH_FORCE \
    -u CHAIN_ARCHES -u CHAIN_FROM_STAGE -u CHAIN_PUSH -u CROSS_RUN_ID PATH="${W}/fakebin:${PATH}" \
    FLOW="${FLOW}" EVENTS="${EVENTS}" CALLS="${CALLS}" STUBS="${W}/bin" FAMILY_RUN="${FR}" CHAIN_FAMILY_STATE="${STATE}" \
    "${envs[@]}" timeout 120 bash "${DRIVER:-${W}/bin/driver}" "$@" 2>&1)" || RC=$?
}

# <event> [last]: the line of its first (or last) occurrence in EVENTS, empty when absent.
_at() {
  local hits
  hits="$(grep -nE -e "^$1( |$)" "${EVENTS}" | cut -d: -f1)"
  if [ "${2:-}" = last ]; then printf '%s' "${hits##*$'\n'}"; else printf '%s' "${hits%%$'\n'*}"; fi
}
# <a> <b>: the first event a happened before the first event b.
before() { _lt "$(_at "$1")" "$(_at "$2")" || return 1; }
# A missing line number is 0 or "infinity", so an absent event never orders.
_lt() { (( ${1:-0} > 0 && ${1:-0} < ${2:-0} )); }
_tail() { printf '%s\n' "${OUT}" | tail -n 8; }

t_case "a green family: builds in order and one at a time, each upload beside the next build, the index never beside one"
flow green 'PUSH_AWAIT_latest=build-start nvidia' 'BUILD_AWAIT_nvidia=push-end latest:3'
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_eq "green" "$(cat "${STATE}/verdict" 2>/dev/null)"
t_assert_ok before "build-end latest" "build-start nvidia"
t_assert_ok before "build-end nvidia" "build-start rocm"
t_assert_no_grep "${EVENTS}" '^(OVERLAP|INDEX-BESIDE-BUILD|UNLOCKED|AWAIT-TIMEOUT)'
t_assert_ok before "build-end latest" "push-start latest"
t_assert_ok _lt "$(_at "build-start nvidia")" "$(_at "push-end latest" last)"
t_assert_ok _lt "$(_at "push-end latest" last)" "$(_at "build-end nvidia")"
t_assert_ok before "build-end nvidia" "index-start latest"
t_assert_ok before "index-end latest" "build-start rocm"
t_assert_eq "3" "$(grep -c -e '^push-start latest' "${EVENTS}")" "one push per :latest arch"
t_assert_grep "${EVENTS}" '^push-start nvidia .*:latest-nvidia-amd64$'
t_assert_grep "${FLOW}/index-args.nvidia" ":latest-nvidia --target-arches ${NV_ARCHES} --manifest-only --push run=${STAMP}-nvidia$"
t_assert_grep "${FLOW}/index-args.rocm" ":latest-rocm --target-arches amd64 --manifest-only --push run=${STAMP}-rocm$"
t_assert_eq "3" "$(t_count_lines "${STATE}/latest.digests" 0)" "the gated digests are pinned"

t_assert_no_grep "${EVENTS}" '^drop-layers' "only a split run clears between builds"

t_case "each build gets its variant's arches, first stage, push choice and run id"
t_assert_grep "${FLOW}/env.latest" '^CHAIN_ARCHES=amd64,arm64,riscv64$'
t_assert_grep "${FLOW}/env.latest" '^CHAIN_FROM_STAGE=base$'
t_assert_grep "${FLOW}/env.latest" '^CROSS_VARIANT=$'
t_assert_grep "${FLOW}/env.latest" '^CHAIN_PUSH=--push$'
t_assert_grep "${FLOW}/env.latest" '^CROSS_RUNTIME_DEFER_PUBLISH=1$'
t_assert_grep "${FLOW}/env.latest" "^CHAIN_LOG=${STATE}/build-latest.log$"
t_assert_grep "${FLOW}/env.nvidia" "^CHAIN_ARCHES=${NV_ARCHES}$"
t_assert_grep "${FLOW}/env.nvidia" '^CHAIN_FROM_STAGE=gpu$'
t_assert_grep "${FLOW}/env.nvidia" "^CROSS_RUN_ID=${STAMP}-nvidia$"
t_assert_grep "${FLOW}/env.rocm" '^CHAIN_ARCHES=amd64$'
t_assert_grep "${FLOW}/env.rocm" '^CROSS_VARIANT=rocm$'

t_assert_no_grep "${EVENTS}" '^drop ' "a whole-variant run leaves its wrappers to the disk guard"

t_case "--split-arches: each arch uploads beside the next arch's build, and one index names them all"
flow split 'PUSH_AWAIT_nvidia=build-start nvidia:2' -- --from-variant nvidia --split-arches
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_no_grep "${EVENTS}" '^(OVERLAP|INDEX-BESIDE-BUILD|UNLOCKED|AWAIT-TIMEOUT)'
t_assert_eq "2" "$(grep -c -e '^build-start nvidia' "${EVENTS}")" "one build per nvidia arch"
t_assert_eq "1" "$(grep -c -e '^build-start rocm' "${EVENTS}")"
t_assert_ok _lt "$(_at "build-start nvidia" last)" "$(_at "push-end nvidia")"
t_assert_eq "1" "$(grep -c -e '^index-start nvidia' "${EVENTS}")" "one index for both arches"
t_assert_ok _lt "$(_at "push-end nvidia" last)" "$(_at "index-start nvidia")"
t_assert_grep "${FLOW}/index-args.nvidia" ":latest-nvidia --target-arches ${NV_ARCHES} --manifest-only --push run=${STAMP}-nvidia$"
t_assert_grep "${FLOW}/env.nvidia" '^CHAIN_ARCHES=arm64$'
t_assert_grep "${FLOW}/env.nvidia" "^CROSS_RUN_ID=${STAMP}-nvidia$"
t_assert_grep "${EVENTS}" '^drop .*:latest-nvidia-amd64$'
t_assert_no_grep "${EVENTS}" '^drop .*-arm64' "the index still reads the last wrapper"
t_assert_eq "3" "$(grep -c -E -e '^drop-layers [0-9]+$' "${EVENTS}")" "each build's own layers go"
t_assert_ok _lt "$(_at "drop-layers [0-9]+")" "$(_at "build-start nvidia" last)"

t_case "a split :latest arch drops what it made after its sdk, which later arches and variants read"
flow split-latest BUILD_RC_nvidia=1 -- --split-arches
t_assert_eq "3" "$(grep -c -x -e 'drop-layers 1700000000' "${EVENTS}")"

t_case "a rebuild after a stop also drops what the first build made"
flow rebuild BUILD_RC_latest=1 -- --split-arches
flow rebuild SDK_EPOCH=1800000000 BUILD_RC_nvidia=1 -- --split-arches
t_assert_eq "drop-layers 1700000000" "$(grep -e '^drop-layers' "${EVENTS}" | head -n 1)"

t_case "a run that stopped goes on: an uploaded build is skipped, a failed one is built again under fresh pins"
flow resume BUILD_RC_rocm=1 -- --from-variant nvidia --split-arches
t_assert_eq "1" "${RC}"
printf 'amd64 sha256:old\n' > "${STATE}/rocm.amd64.digests"
flow resume -- --from-variant nvidia --split-arches
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_eq "build-start rocm" "$(grep -e '^build-start' "${EVENTS}")"
t_assert_no_grep "${EVENTS}" '^(push-start|index-start) nvidia'
t_assert_eq "green" "$(cat "${STATE}/verdict")"

t_case "a build whose upload failed is uploaded again, not built again"
flow reupload PUSH_RC_rocm=1 -- --from-variant rocm --split-arches
t_assert_eq "1" "${RC}"
flow reupload -- --from-variant rocm --split-arches
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_no_grep "${EVENTS}" '^build-start'
t_assert_eq "1" "$(grep -c -e '^index-start rocm' "${EVENTS}")"

t_case "an upload that fails after a later green build still makes the verdict red"
flow late-red 'PUSH_AWAIT_latest=build-end rocm' PUSH_RC_latest=1
t_assert_eq "1" "${RC}" "$(_tail)"
t_assert_no_grep "${EVENTS}" '^AWAIT-TIMEOUT'
t_assert_ok before "build-end rocm" "push-end latest"
t_assert_grep "${STATE}/history.log" ' build-green rocm '
t_assert_contains "$(cat "${STATE}/verdict")" "upload latest rc=1"
t_assert_eq "" "$(_at index-start\ latest)" "a failed push publishes no index"

t_case "a failed build stops the family; the upload already running still finishes, and the verdict names the build"
flow build-red BUILD_RC_nvidia=7 'PUSH_AWAIT_latest=build-end nvidia'
t_assert_eq "1" "${RC}" "$(_tail)"
t_assert_no_grep "${EVENTS}" '^AWAIT-TIMEOUT'
t_assert_eq "" "$(_at build-start\ rocm)" "rocm never starts"
t_assert_ok before "build-end nvidia" "index-end latest"
t_assert_grep "${STATE}/history.log" ' upload-green latest '
t_assert_eq "red: build nvidia rc=7 (log ${STATE}/build-nvidia.log)" "$(cat "${STATE}/verdict")"

t_case "a failed upload stops the family at the next build it reaches"
flow early-red "BUILD_AWAIT_nvidia=${W}/early-red/${STAMP}/upload-latest.rc" PUSH_RC_latest=1
t_assert_eq "1" "${RC}" "$(_tail)"
t_assert_no_grep "${EVENTS}" '^AWAIT-TIMEOUT'
t_assert_eq "" "$(_at build-start\ rocm)" "rocm never starts"
t_assert_grep "${STATE}/history.log" ' stop (nvidia|rocm) not started after a failure$'
t_assert_contains "$(cat "${STATE}/verdict")" "upload latest rc=1"

t_case "a failed add-on lets the variants build and publish, and the verdict is still red"
flow addon-red INDEX_RC_latest=20 DISK_RC=3
t_assert_eq "1" "${RC}" "$(_tail)"
t_assert_ok before "index-end latest" "build-start nvidia"
t_assert_grep "${STATE}/history.log" ' upload-green rocm '
t_assert_eq "red: an add-on of latest was not built (log ${STATE}/upload-latest.log)" "$(cat "${STATE}/verdict")"
flow addon-and-build-red INDEX_RC_latest=20 DISK_RC=3 BUILD_RC_nvidia=7
t_assert_eq "red: build nvidia rc=7 (log ${STATE}/build-nvidia.log); an add-on of latest was not built (log ${STATE}/upload-latest.log)" "$(cat "${STATE}/verdict")"

t_case "a disk the check cannot prove: the next build waits for the upload instead of overlapping it"
flow no-room DISK_RC=3 'PUSH_AWAIT_latest=disk-check nvidia'
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_no_grep "${EVENTS}" '^AWAIT-TIMEOUT'
t_assert_ok before "index-end latest" "build-start nvidia"
t_assert_grep "${STATE}/history.log" ' overlap-refused nvidia '
t_assert_grep "${EVENTS}" "^disk-check nvidia --disk-check --target-arches ${NV_ARCHES} --from-stage gpu$"

t_case "--from-variant rocm resumes there, with its own run id"
flow resume -- --from-variant rocm
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_eq "build-start rocm" "$(grep -e '^build-' "${EVENTS}" | head -n 1)"
t_assert_eq "2" "$(grep -c -e '^build-' "${EVENTS}")" "only rocm builds"
t_assert_grep "${FLOW}/env.rocm" "^CROSS_RUN_ID=${STAMP}-rocm$"

t_case "--no-push builds every variant locally and uploads nothing, once CROSS_NO_PUSH_FORCE accepts the registry's sdk"
flow local CROSS_NO_PUSH_FORCE=1 -- --no-push
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_eq "6" "$(grep -c -e '^build-' "${EVENTS}")" "three builds"
t_assert_no_grep "${EVENTS}" '^(push|index)-'
t_assert_grep "${FLOW}/env.nvidia" '^CHAIN_PUSH=--no-push$'
t_assert_grep "${FLOW}/env.nvidia" '^CROSS_RUNTIME_DEFER_PUBLISH=0$'

t_case "refusals before anything builds"
flow refuse-nopush -- --no-push
t_assert_eq "1" "${RC}"
t_assert_contains "${OUT}" "CROSS_NO_PUSH_FORCE=1"
flow refuse-ancestry CROSS_VERIFY_ANCESTRY=0
t_assert_eq "1" "${RC}"
t_assert_contains "${OUT}" "keeps the ancestry checks"
flow refuse-variant CROSS_VARIANT=nvidia
t_assert_eq "1" "${RC}"
flow refuse-from -- --from-variant gpu
t_assert_eq "2" "${RC}"
t_assert_eq "0" "$(t_count_lines "${W}/refuse-nopush/events" 0)" "no build ran"

t_case "--dry-run prints the plan and runs, writes and starts nothing"
DRIVER="${FR}" flow dry -- --dry-run
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_contains "${OUT}" "  latest: "
t_assert_contains "${OUT}" "  nvidia: "
t_assert_contains "${OUT}" "upload: beside the next build"
t_assert_contains "${OUT}" "--disk-check passes; else it waits"
t_assert_eq "" "$(cat "${CALLS}")" "no systemd, engine or git call"
t_assert_fails test -e "${STATE}"
DRIVER="${FR}" flow dry-resume -- --dry-run --from-variant nvidia
t_assert_eq "0" "$(printf '%s\n' "${OUT}" | grep -c -e '^  latest: ')" "a resume plans no :latest"

DRIVER="${FR}" flow dry-split -- --dry-run --from-variant nvidia --split-arches
t_assert_contains "${OUT}" "  nvidia.amd64: "
t_assert_contains "${OUT}" "the wrapper ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest-nvidia-amd64; the index waits for the last arch"

t_case "a start prepares the worktree, then hands the family to one bounded user unit"
DRIVER="${W}/bin/starter" flow start CROSS_NO_PUSH_FORCE=1 RUNTIME_EARLY_GATES=0 -- --from-variant nvidia --no-push
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_grep "${CALLS}" "^systemd-run .*--unit=family-run -p RuntimeMaxSec=48h .*--working-directory=${FLOW}/tree "
t_assert_grep "${CALLS}" "CHAIN_FAMILY_STATE=${FLOW}/tree/logs/family-run/[0-9]{8}-[0-9]{6} "
t_assert_grep "${CALLS}" "-E RUNTIME_GATE_JOBS=3 -E RUNTIME_EARLY_GATES=0 "
t_assert_grep "${CALLS}" "CROSS_NO_PUSH_FORCE=1 bash linux/scripts/family-run.sh --run --from-variant nvidia --no-push$"
DRIVER="${W}/bin/starter" flow start-split -- --from-variant nvidia --split-arches
t_assert_grep "${CALLS}" "family-run.sh --run --from-variant nvidia --split-arches$"
t_assert_grep "${CALLS}" "-E CROSS_NO_LOCAL_CACHE_EXPORT=1 " "a small disk gets no second copy of a stage"
DRIVER="${W}/bin/starter" flow start-split-export CROSS_NO_LOCAL_CACHE_EXPORT= -- --from-variant nvidia --split-arches
t_assert_grep "${CALLS}" "-E CROSS_NO_LOCAL_CACHE_EXPORT= " "an empty value turns the export on again"
# Every name in the one list, so an add-on cannot be asked for and silently left out.
_switches=()
while read -r _addon; do _switches+=("CROSS_${_addon^^}_IMAGE=1"); done < <(grep -v '^#' "${TESTS_DIR}/../01-core/addon-images.txt")
DRIVER="${W}/bin/starter" flow start-addons "${_switches[@]}" -- --split-arches
for _addon in "${_switches[@]}"; do
  t_assert_grep "${CALLS}" "^systemd-run .*-E ${_addon} .*family-run.sh --run "
  t_assert_contains "${OUT}" "--env ${_addon}" "the plan names the switch"
done
mkdir -p "${W}/stopped"
: > "${W}/stopped/pushed.rocm.amd64"
echo 0 > "${W}/stopped/upload-rocm.amd64.rc"
DRIVER="${W}/bin/starter" flow start-nothing -- --from-variant rocm --split-arches --resume "${W}/stopped"
t_assert_contains "${RC} ${OUT}" "no run left its history there"
t_assert_no_grep "${CALLS}" '^systemd-run'
echo start > "${W}/stopped/history.log"
DRIVER="${W}/bin/starter" flow start-resume -- --from-variant rocm --split-arches --resume "${W}/stopped"
t_assert_contains "${OUT}" "rocm.amd64: uploaded before the stop, skipped"
t_assert_grep "${CALLS}" "CHAIN_FAMILY_STATE=${W}/stopped "
DRIVER="${W}/bin/starter" flow start-refused PREPARE_RC=5
t_assert_eq "5" "${RC}" "a refused prepare is the start's exit code"
t_assert_no_grep "${CALLS}" '^systemd-run'

# The upload alone, in this shell, with recording engine stubs.
# shellcheck source=linux/scripts/family-run.sh
source "${FR}"
set +e +o pipefail
log() { :; }
warn() { :; }
up() {
  export FR_STATE="${W}/up/${STAMP}" FR_VARIANT=latest
  mkdir -p "${FR_STATE}"
  printf 'amd64,arm64' > "${FR_STATE}/latest.arches"
  : > "${W}/up/calls"
}
_rec() { echo "$*" >> "${W}/up/calls"; }
_runtime_local_digest() {
  if [ "${1##*-}" = arm64 ]; then echo sha256:b; else echo "${D_AMD64-sha256:a${_PACKED:+-packed}}"; fi
}
runtime_image_env_gate() { _rec GATE "$1"; return "${GATE_RC:-0}"; }
runtime_push_tag() { _rec PUSH "$1"; return "${PUSH_RC:-0}"; }
runtime_pack_tag() { _PACKED=1; }
printf '#!/usr/bin/env bash\nprintf "INDEX %%s run=%%s\\n" "$*" "${CROSS_RUN_ID}" >> "%s"\n' "${W}/up/calls" > "${W}/bin/rec-manifest"
chmod +x "${W}/bin/rec-manifest"
export FR_MANIFEST="${W}/bin/rec-manifest"
_upload() { RC=0; ( unset CROSS_RUN_ID CROSS_VARIANT; fr_cmd_upload ) || RC=$?; }

t_case "an upload gates and pushes each wrapper, then the index, under the chain's run id"
up
_upload
t_assert_eq "0" "${RC}"
t_assert_eq "GATE PUSH GATE PUSH INDEX" "$(cut -d' ' -f1 "${W}/up/calls" | tr '\n' ' ' | sed 's/ $//')"
t_assert_grep "${W}/up/calls" ":latest-arm64$"
t_assert_grep "${W}/up/calls" "^INDEX --image .*:latest --target-arches amd64,arm64 --manifest-only --push run=${STAMP}-latest$"
t_assert_eq "amd64 sha256:a-packed arm64 sha256:b" "$(tr '\n' ' ' < "${FR_STATE}/latest.digests" | sed 's/ $//')"

t_case "a retry ships only what the chain gated: a moved wrapper is refused before any push"
: > "${W}/up/calls"
: > "${FR_STATE}/green.latest"
D_AMD64=sha256:moved _upload
t_assert_eq "3" "${RC}"
t_assert_fails test -e "${FR_STATE}/green.latest"
t_assert_eq "" "$(cat "${W}/up/calls")"

t_case "a push that broke off after the packing is retried, not refused as a moved wrapper"
up
PUSH_RC=1 _upload
t_assert_eq "1" "${RC}"
_PACKED=1 _upload
t_assert_eq "0" "${RC}"

t_case "a missing wrapper or a refused image-env gate pushes nothing"
up
D_AMD64="" _upload
t_assert_eq "3" "${RC}"
up
GATE_RC=1 _upload
t_assert_eq "4" "${RC}"
t_assert_no_grep "${W}/up/calls" '^(PUSH|INDEX)'

# split <unit>: a fresh state for one arch's upload in a --split-arches run.
split() {
  rm -rf "${W}/up/${STAMP}"
  up
  export FR_VARIANT="$1"
  printf '%s' "${1#*.}" > "${FR_STATE}/$1.arches"
}
remove_local_image_if_exists() { _rec DROP "$2"; }
FR_POLL=0.1 FR_SIBLING_WAIT_MAX=1

t_case "a split upload ships one arch, frees its wrapper and writes no index"
split latest.amd64
_upload
t_assert_eq "0" "${RC}"
t_assert_eq "GATE PUSH DROP DROP DROP" "$(cut -d' ' -f1 "${W}/up/calls" | tr '\n' ' ' | sed 's/ $//')"
t_assert_grep "${W}/up/calls" "^DROP .*:latest-package-amd64$"
: > "${W}/up/calls"
_upload
t_assert_eq "0:" "${RC}:$(cat "${W}/up/calls")" "a retry of a shipped arch does nothing"

t_case "the last arch writes the index over every arch, once the others are in the registry"
split latest.riscv64
touch "${FR_STATE}/pushed.latest.amd64" "${FR_STATE}/pushed.latest.arm64"
_upload
t_assert_eq "0" "${RC}"
t_assert_grep "${W}/up/calls" "^INDEX --image .*:latest --target-arches amd64,arm64,riscv64 --manifest-only --push run=${STAMP}-latest$"
t_assert_no_grep "${W}/up/calls" '^DROP'

t_case "no index while another arch failed to upload or never did"
split latest.riscv64
touch "${FR_STATE}/pushed.latest.amd64"
printf '1\n' > "${FR_STATE}/upload-latest.arm64.rc"
_upload
t_assert_eq "5" "${RC}"
t_assert_no_grep "${W}/up/calls" '^INDEX'
split latest.riscv64
FR_SIBLING_WAIT_MAX=0 _upload
t_assert_eq "5" "${RC}"
t_assert_no_grep "${W}/up/calls" '^INDEX'

t_case "the index waits for the heavy lock a build holds"
up
# shellcheck source=/dev/null
source "${W}/bin/await.sh"
# The holder releases a second after the upload reaches the index, which an unlocked index fills.
( exec 9> "${FR_STATE}/heavy.lock"; flock 9; : > "${W}/up/held"; await "${FR_STATE}/index-wait.latest"; sleep 1
  printf 'RELEASE\n' >> "${W}/up/calls" ) &
holder=$!
await "${W}/up/held"
_upload
wait "${holder}"
t_assert_eq "RELEASE" "$(grep -E -e '^(RELEASE|INDEX)' "${W}/up/calls" | head -n 1 | cut -d' ' -f1)"

t_case "build-cross-chain.sh --disk-check: the preflight's whole-run number against free disk, no push choice needed"
_disk() {
  printf '#!/bin/sh\nprintf "Avail\\n%sG\\n"\n' "$1" > "${W}/fakebin/df"
  printf '#!/bin/sh\nexit 1\n' > "${W}/fakebin/nerdctl"
  chmod +x "${W}/fakebin/df" "${W}/fakebin/nerdctl"
  RC=0
  OUT="$(env -i HOME="${HOME}" TMPDIR="${TMPDIR:-/tmp}" PATH="${W}/fakebin:${PATH}" BUILDARCH=amd64 \
    NERDCTL_BIN="${W}/fakebin/nerdctl" BUILDKIT_CACHE_DIR="${W}" CROSS_RUNTIME_LANE_GB=100 CROSS_DISK_GUARD_GB=40 \
    CROSS_CHAIN_PIDFILE="${W}/pid" timeout 120 bash "${CHAIN}" --disk-check --target-arches amd64 2>&1)" || RC=$?
}
_disk 500
t_assert_eq "0" "${RC}" "$(_tail)"
t_assert_contains "${OUT}" "disk-check: 500G free, ~250G needed for amd64 from-stage base"
_disk 150
t_assert_eq "3" "${RC}" "$(_tail)"
t_assert_fails test -e "${W}/pid"

t_summary
