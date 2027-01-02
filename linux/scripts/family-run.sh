#!/usr/bin/env bash
# Builds :latest, then nvidia, then rocm; each variant uploads beside the next build: docs/family-run.md#how-it-works
set -euo pipefail

FR_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FR_REPO="$(cd "${FR_SCRIPTS}/../.." && pwd)"
# shellcheck source=linux/scripts/01-core/artifact-common.sh
source "${FR_SCRIPTS}/01-core/artifact-common.sh"
# shellcheck source=linux/scripts/01-core/chain-lifecycle.sh
source "${FR_SCRIPTS}/01-core/chain-lifecycle.sh"
# shellcheck source=linux/scripts/01-core/disk-guard.sh
source "${FR_SCRIPTS}/01-core/disk-guard.sh"
# The :latest profile: arches, first stage, the shared worktree and the family unit.
# shellcheck source=linux/scripts/chain-latest.env
source "${FR_SCRIPTS}/chain-latest.env"

FR_ORDER=(latest nvidia rocm)
FR_SELF="${FR_SCRIPTS}/family-run.sh"
FR_CHAIN_LATEST="${FR_SCRIPTS}/chain-latest.sh"
FR_CHAIN="${FR_SCRIPTS}/build-cross-chain.sh"
FR_MANIFEST="${FR_SCRIPTS}/build-runtime-manifest.sh"
FR_POLL=30
FR_SIBLING_WAIT_MAX=21600
FR_MODE=start FR_FROM=latest FR_PUSH=1 FR_DRY=0 FR_SPLIT=0 FR_VARIANT="" FR_RESUME=""
FR_STATE="${CHAIN_FAMILY_STATE:-}"
FR_FAILED=""
FR_ADDONS_FAILED=""
FR_UP_VARIANTS=()
FR_UP_PIDS=()
declare -A FR_UP_SEEN=()

fr_usage() {
  cat <<'EOF'
Usage: family-run.sh [--from-variant latest|nvidia|rocm] [--split-arches] [--resume DIR] [--no-push] [--dry-run]

Builds :latest, then nvidia, then rocm, one build at a time, as the user unit CHAIN_FAMILY_UNIT
in the chain worktree (chain-latest.env). Each green variant uploads beside the next build.

  --dry-run        Print the plan; build, push and write nothing
  --no-push        Build every variant locally and upload nothing; a variant then builds on the
                   registry's shared sdk, so it needs CROSS_NO_PUSH_FORCE=1
  --from-variant V Resume at V after a failure; the chain re-checks the shared ancestry
  --split-arches   Build one arch at a time, for a disk that cannot hold a variant's arches at once;
                   each arch uploads beside the next build, the index follows the last one; the layers
                   only that arch needs leave BuildKit's store before the next build
  --resume DIR     Go on in the state directory of a stopped run, with that run's other options: an uploaded
                   build is skipped, and a green one is only uploaded
  --run            Internal: the unit's body
  --upload V --state DIR
                   Internal, and the retry of a failed upload: push V's gated wrappers, then its index
                   (V is <variant>.<arch> in a --split-arches run)
EOF
}

fr_parse() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --from-variant|--upload|--state|--resume)
        [ "$#" -ge 2 ] || { fr_usage >&2; exit 2; }
        case "$1" in
          --from-variant) FR_FROM="$2" ;;
          --upload) FR_MODE=upload; FR_VARIANT="$2" ;;
          --state) FR_STATE="$2" ;;
          --resume) FR_RESUME="$2" FR_STATE="$2" ;;
        esac
        shift 2 ;;
      --no-push) FR_PUSH=0; shift ;;
      --split-arches) FR_SPLIT=1; shift ;;
      --dry-run) FR_DRY=1; shift ;;
      --run) FR_MODE=run; shift ;;
      -h|--help) fr_usage; exit 0 ;;
      *) fr_usage >&2; exit 2 ;;
    esac
  done
  fr_names_known || { fr_usage >&2; exit 2; }
}

fr_names_known() {
  fr_index "${FR_FROM}" >/dev/null || return 1
  [ "${FR_MODE}" = upload ] || return 0
  fr_index "$(fr_variant "${FR_VARIANT}")" >/dev/null || return 1
}

fr_index() {
  local i
  for i in "${!FR_ORDER[@]}"; do
    if [ "${FR_ORDER[$i]}" = "$1" ]; then printf '%s' "${i}"; return 0; fi
  done
  return 1
}

# A build unit is <variant>, or <variant>.<arch> in a --split-arches run.
fr_variant() { printf '%s' "${1%%.*}"; }

fr_selected() { printf '%s\n' "${FR_ORDER[@]:$(fr_index "${FR_FROM}")}"; }

fr_cross_variant() { [ "${1%%.*}" = latest ] || fr_variant "$1"; }

# <variant> <command...>: the command in that variant's environment, as its chain sees it.
fr_env() {
  local v="$1"
  shift
  env CROSS_VARIANT="$(fr_cross_variant "${v}")" "$@"
}

# <variant> <function> [args]: a stage-graph answer for that variant, which stage-defs.sh decides at source time.
fr_ask() {
  local v="$1"
  shift
  fr_env "${v}" bash -c 'source "$1" >/dev/null && shift && "$@"' _ "${FR_SCRIPTS}/01-core/artifact-common.sh" "$@"
}

fr_arches() {
  if [ "$1" != "${1#*.}" ]; then printf '%s' "${1#*.}"; return 0; fi
  if [ "$1" = latest ]; then printf '%s' "${CHAIN_ARCHES}"; else fr_ask "$1" cross_variant_default_arches; fi
}

fr_from_stage() {
  if [ "$(fr_variant "$1")" = latest ]; then printf '%s' "${CHAIN_FROM_STAGE}"; else printf 'gpu'; fi
}

# <variant>: its build units, in build order.
fr_units_of() {
  local arches arch
  if [ "${FR_SPLIT}" = 0 ]; then printf '%s\n' "$1"; return 0; fi
  arches="$(fr_arches "$1")" || return 1
  for arch in $(arch_list_to_words "${arches}"); do printf '%s.%s\n' "$1" "${arch}"; done
}

fr_units() {
  local v
  for v in $(fr_selected); do fr_units_of "${v}" || return 1; done
}

fr_push_flag() { if [ "${FR_PUSH}" = 1 ]; then printf -- '--push'; else printf -- '--no-push'; fi; }

# The chain's archive regex keeps a YYYYmmdd-HHMMSS-<word> run id, so the stamp leads.
fr_run_id() { printf '%s-%s' "$(basename "${FR_STATE}")" "$(fr_variant "$1")"; }

fr_validate() {
  # The driver sets the variant per build; an inherited one would build the wrong member.
  if [ -n "${CROSS_VARIANT:-}" ] || [ "${ENABLE_NVIDIA:-false}" = true ] || [ "${ENABLE_AMD:-false}" = true ]; then
    err "family-run.sh sets CROSS_VARIANT per build; unset CROSS_VARIANT, ENABLE_NVIDIA and ENABLE_AMD"
  fi
  [ -z "${FR_RESUME}" ] || [ -s "${FR_RESUME}/history.log" ] || err "--resume ${FR_RESUME}: no run left its history there"
  [ "${CROSS_VERIFY_ANCESTRY:-1}" = 1 ] || err "family-run.sh keeps the ancestry checks; unset CROSS_VERIFY_ANCESTRY"
  local v
  [ "${FR_PUSH}" = 0 ] && [ "${CROSS_NO_PUSH_FORCE:-0}" != 1 ] || return 0
  for v in $(fr_selected); do
    [ "${v}" = latest ] || err "--no-push: ${v} would build on the registry's shared sdk, not this run's. Set CROSS_NO_PUSH_FORCE=1 to accept that, or resume nothing past :latest."
  done
}

fr_print_plan() {
  local v image
  echo "family-run plan ($(fr_push_flag); one build at a time)"
  for v in $(fr_units); do
    if fr_uploaded "${v}"; then echo "  ${v}: uploaded before the stop, skipped"; continue; fi
    image="$(fr_ask "${v}" cross_final_image_tag)"
    echo "  ${v}: ${image}, arches $(fr_arches "${v}"), from-stage $(fr_from_stage "${v}")"
    echo "    build:  CROSS_VARIANT=$(fr_cross_variant "${v}") CHAIN_PUSH=$(fr_push_flag) CROSS_RUNTIME_DEFER_PUBLISH=${FR_PUSH} bash linux/scripts/chain-latest.sh --run"
    [ "${FR_PUSH}" = 1 ] || continue
    if fr_ships_index "${v}"; then
      echo "    upload: beside the next build, the wrappers ${image}-<arch>, then the index ${image}"
    else
      echo "    upload: beside the next build, the wrapper ${image}-$(fr_arches "${v}"); the index waits for the last arch"
    fi
  done
  echo "  addons: ${CHAIN_ADDON_ENV[*]:-the defaults} (docs/addon-images.md)"
  echo "  disk:   a build starts beside a pending upload only when build-cross-chain.sh --disk-check passes; else it waits"
  echo "  memory: the index step runs consumer builds, so it never runs beside a build"
  echo "  logs:   logs/family-run/<stamp>/{build,upload}-<variant>.log, history.log, verdict"
}

# <unit>: 0 when its upload also writes the index; in a split run only the variant's last arch does.
fr_ships_index() {
  local arches
  [ "$1" != "${1#*.}" ] || return 0
  arches="$(fr_arches "$(fr_variant "$1")")" || return 1
  [ "${arches##*,}" = "${1#*.}" ] || return 1
  return 0
}

fr_note() {
  printf '%s %s %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "${2:--}" "$3" >> "${FR_STATE}/history.log"
  log "[family] $1 ${2:--} $3"
}

fr_fail() {
  FR_FAILED="${FR_FAILED:+${FR_FAILED}; }$1"
  fr_note red - "$1"
}

fr_build() {
  local v="$1"
  fr_env "${v}" CHAIN_ARCHES="$(cat "${FR_STATE}/${v}.arches")" CHAIN_FROM_STAGE="$(fr_from_stage "${v}")" \
    CHAIN_PUSH="$(fr_push_flag)" CROSS_RUNTIME_DEFER_PUBLISH="${FR_PUSH}" CROSS_RUN_ID="$(fr_run_id "${v}")" \
    CHAIN_LOG="${FR_STATE}/build-${v}.log" flock "${FR_STATE}/heavy.lock" bash "${FR_CHAIN_LATEST}" --run < /dev/null
}

fr_start_upload() {
  local v="$1"
  ( rc=0
    fr_env "${v}" bash "${FR_SELF}" --upload "${v}" --state "${FR_STATE}" \
      > "${FR_STATE}/upload-${v}.log" 2>&1 < /dev/null || rc=$?
    printf '%s\n' "${rc}" > "${FR_STATE}/upload-${v}.rc" ) &
  FR_UP_VARIANTS+=("${v}")
  FR_UP_PIDS+=("$!")
  fr_note upload-start "${v}" "pid $! log ${FR_STATE}/upload-${v}.log"
}

# <unit>: 0 when this run uploaded it before it stopped, with the index where the unit ships one.
fr_uploaded() { [ -e "${FR_STATE}/pushed.$1" ] && [ "$(cat "${FR_STATE}/upload-$1.rc" 2>/dev/null)" = 0 ] || return 1; }

# <unit>: a new build has a new digest, so neither the old pins nor an old verdict may meet it.
fr_forget() { rm -f "${FR_STATE}"/{pushed.,green.,index-wait.}"$1" "${FR_STATE}/upload-$1.rc" "${FR_STATE}/$1.digests"; }

# <unit>: notes when its own layers begin: after the sdk, which a variant's chain starts from. The first build's time stays, or a rebuild would leave that one's layers behind.
fr_mark_layers() {
  local mark="${FR_STATE}/layers.$1" since
  [ ! -s "${mark}" ] || return 0
  since="$(date +%s)"
  [ "$(fr_variant "$1")" != latest ] \
    || since="$(sed -n "s/^.*\[runtime-push\] arch=sdk-${1#*.} queued epoch=\([0-9]*\).*/\1/p" "${FR_STATE}/build-$1.log" 2>/dev/null | head -n 1 || true)"
  [ -z "${since}" ] || printf '%s\n' "${since}" > "${mark}"
}

# <unit>: no later build reads what this one made after its sdk, and the registry has those stages.
fr_drop_layers() {
  [ "${FR_SPLIT}${FR_PUSH}" = 11 ] || return 0
  fr_mark_layers "$1"
  _disk_guard_drop_layers_since "$(cat "${FR_STATE}/layers.$1" 2>/dev/null)"
}

# Each finished upload's verdict, recorded once.
fr_collect_uploads() {
  local v rc
  for v in "${FR_UP_VARIANTS[@]}"; do
    [ -e "${FR_STATE}/upload-${v}.rc" ] && [ -z "${FR_UP_SEEN[${v}]:-}" ] || continue
    FR_UP_SEEN[${v}]=1
    rc="$(cat "${FR_STATE}/upload-${v}.rc")"
    if [ "${rc}" = 0 ]; then
      fr_note upload-green "${v}" "wrappers and index published"
    elif [ "${rc}" = "${CHAIN_ADDONS_FAILED_RC}" ]; then
      # No variant derives from an add-on, so the builds go on and only the verdict turns red.
      FR_ADDONS_FAILED="an add-on of ${v} was not built (log ${FR_STATE}/upload-${v}.log)"
      fr_note addons-red "${v}" "${FR_ADDONS_FAILED}"
    else
      fr_fail "upload ${v} rc=${rc} (log ${FR_STATE}/upload-${v}.log)"
    fi
  done
}

fr_upload_pending() {
  local v
  for v in "${FR_UP_VARIANTS[@]}"; do
    [ -e "${FR_STATE}/upload-${v}.rc" ] || return 0
  done
  return 1
}

fr_wait_uploads() {
  local pid
  for pid in "${FR_UP_PIDS[@]}"; do wait "${pid}" 2>/dev/null || true; done
  fr_collect_uploads
}

# <variant>: 0 when its chain's own disk numbers fit with the pending upload's wrappers still on disk.
fr_overlap_fits() {
  local v="$1" out rc=0 line
  out="$(fr_env "${v}" bash "${FR_CHAIN}" --disk-check --target-arches "$(cat "${FR_STATE}/${v}.arches")" \
    --from-stage "$(fr_from_stage "${v}")" 2>&1)" || rc=$?
  line="$(printf '%s\n' "${out}" | grep -e 'disk-check:' | tail -n 1 || true)"
  fr_note disk-check "${v}" "rc=${rc} ${line#*disk-check: }"
  return "${rc}"
}

# A waiting index goes before the next build, so a promotion does not wait a whole build.
fr_wait_index_queue() {
  local f v waiting
  while :; do
    waiting=""
    for f in "${FR_STATE}"/index-wait.*; do
      [ -e "${f}" ] || continue
      v="${f##*/index-wait.}"
      [ -e "${FR_STATE}/upload-${v}.rc" ] || waiting="${v}"
    done
    [ -n "${waiting}" ] || return 0
    sleep "${FR_POLL}"
  done
}

fr_before_build() {
  local v="$1"
  if fr_upload_pending && ! fr_overlap_fits "${v}"; then
    fr_note overlap-refused "${v}" "the disk does not prove ${v} fits beside the pending upload; waiting for it"
    fr_wait_uploads
  fi
  fr_wait_index_queue
  fr_collect_uploads
}

fr_on_signal() {
  warn "[family] SIG$1: stopping the build and every upload"
  chain_terminate_descendants TERM "$$"
  trap - "$1"
  case "$1" in INT) exit 130 ;; *) exit 143 ;; esac
}

fr_verdict() {
  FR_FAILED="${FR_FAILED}${FR_FAILED:+${FR_ADDONS_FAILED:+; }}${FR_ADDONS_FAILED}"
  if [ -z "${FR_FAILED}" ]; then
    printf 'green\n' > "${FR_STATE}/verdict"
    fr_note green - "every build and upload of $(fr_selected | tr '\n' ' ')passed"
    return 0
  fi
  printf 'red: %s\n' "${FR_FAILED}" > "${FR_STATE}/verdict"
  warn "[family] RED: ${FR_FAILED}"
  return 1
}

fr_cmd_run() {
  local v rc units
  fr_validate
  cd "${FR_REPO}"
  [ -n "${FR_STATE}" ] || FR_STATE="${FR_REPO}/logs/family-run/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "${FR_STATE}"
  rm -f "${FR_STATE}/verdict"
  trap 'fr_on_signal TERM' TERM
  trap 'fr_on_signal INT' INT
  units="$(fr_units)" || { fr_fail "the arches did not resolve"; fr_verdict; return; }
  fr_note start - "builds $(printf '%s' "${units}" | tr '\n' ' ') $(fr_push_flag)"
  for v in ${units}; do
    if fr_uploaded "${v}"; then fr_note skip "${v}" "uploaded before the stop"; continue; fi
    if [ -e "${FR_STATE}/green.${v}" ]; then
      fr_note reuse "${v}" "built and gated before the stop; only its upload runs"
      rm -f "${FR_STATE}/upload-${v}.rc"
      fr_start_upload "${v}"
      continue
    fi
    fr_forget "${v}"
    fr_arches "${v}" > "${FR_STATE}/${v}.arches" || { fr_fail "the arches of ${v} did not resolve"; break; }
    fr_before_build "${v}"
    if [ -n "${FR_FAILED}" ]; then
      fr_note stop "${v}" "not started after a failure"
      break
    fi
    fr_note build-start "${v}" "log ${FR_STATE}/build-${v}.log"
    rc=0
    fr_mark_layers "${v}"
    fr_build "${v}" || rc=$?
    if [ "${rc}" -ne 0 ]; then
      fr_fail "build ${v} rc=${rc} (log ${FR_STATE}/build-${v}.log)"
      break
    fi
    fr_note build-green "${v}" "gated wrappers are local"
    [ "${FR_PUSH}" = 1 ] || continue
    : > "${FR_STATE}/green.${v}"
    fr_start_upload "${v}"
    fr_drop_layers "${v}"
  done
  fr_wait_uploads
  fr_verdict
}

# Pins each wrapper's digest on the first upload and holds a retry to it: what ships is what the chain gated.
fr_pin_digests() {
  local v="$1" image="$2" pins="${FR_STATE}/$1.digests" arch now want
  for arch in $(arch_list_to_words "$(cat "${FR_STATE}/${v}.arches")"); do
    now="$(_runtime_local_digest "${image}-${arch}")"
    [ -n "${now}" ] || { warn "[family] no local ${image}-${arch} to upload"; return 1; }
    # Packing moves the digest, so a retry after a broken push must compare packed with packed.
    runtime_pack_tag "${image}-${arch}" || return 1
    now="$(_runtime_local_digest "${image}-${arch}")"
    if [ -s "${pins}" ]; then
      want="$(sed -n "s/^${arch} //p" "${pins}")"
      [ "${now}" = "${want}" ] || { warn "[family] ${image}-${arch} is ${now}, the chain gated ${want:-nothing}"; return 1; }
    else
      printf '%s %s\n' "${arch}" "${now}" >> "${pins}.tmp"
    fi
  done
  [ ! -s "${pins}.tmp" ] || mv -f "${pins}.tmp" "${pins}"
}

# <unit>: the variant's other arches must be in the registry before its index names them.
fr_wait_siblings() {
  local v="$1" arch sib end
  end=$(( SECONDS + FR_SIBLING_WAIT_MAX ))
  for arch in $(arch_list_to_words "$(fr_arches "$(fr_variant "${v}")")"); do
    sib="$(fr_variant "${v}").${arch}"
    [ "${sib}" != "${v}" ] || continue
    while [ ! -e "${FR_STATE}/pushed.${sib}" ]; do
      # Re-read: the marker and the verdict may both land between the two looks.
      if [ -e "${FR_STATE}/upload-${sib}.rc" ] && [ ! -e "${FR_STATE}/pushed.${sib}" ]; then
        warn "[family] no index: the upload of ${sib} failed"; return 1
      fi
      [ "${SECONDS}" -lt "${end}" ] || { warn "[family] no index: ${sib} was never uploaded"; return 1; }
      sleep "${FR_POLL}"
    done
  done
}

# <image> <arch>: a split run exists for a small disk, so a pushed wrapper makes room for the next build.
fr_drop_pushed() {
  local tag
  for tag in "$1-$2" "$1-$2-tmp-reduced-platform" "$(RUNTIME_IMAGE_PREFIX="$1" runtime_package_tag "$2")"; do
    remove_local_image_if_exists "${NERDCTL_BIN:-nerdctl}" "${tag}" || warn "[family] ${tag} would not remove; it stays local"
  done
}

fr_cmd_upload() {
  local v="${FR_VARIANT}" image arch arches rc=0
  [ -s "${FR_STATE}/${v}.arches" ] || err "--upload ${v} needs the family run's --state DIR"
  [ "$(cross_variant)" = "$(fr_cross_variant "${v}")" ] || err "--upload ${v} needs CROSS_VARIANT=$(fr_cross_variant "${v}")"
  image="$(cross_final_image_tag)"
  # The index's coherence gate reads the run id the chain stamped on each wrapper.
  : "${CROSS_RUN_ID:=$(fr_run_id "${v}")}"
  export CROSS_RUN_ID
  arches="$(cat "${FR_STATE}/${v}.arches")"
  if [ -e "${FR_STATE}/pushed.${v}" ] && ! fr_ships_index "${v}"; then log "[family] ${v} is already uploaded"; return 0; fi
  # Without its wrapper a resumed run has to build the unit again.
  fr_pin_digests "${v}" "${image}" || { rm -f "${FR_STATE}/green.${v}"; return 3; }
  for arch in $(arch_list_to_words "${arches}"); do
    runtime_image_env_gate "${image}-${arch}" "${arch}" || { warn "[family] image-env gate refused ${image}-${arch}"; return 4; }
    runtime_push_tag "${image}-${arch}" || { warn "[family] push of ${image}-${arch} failed"; return 1; }
  done
  : > "${FR_STATE}/pushed.${v}"
  if ! fr_ships_index "${v}"; then fr_drop_pushed "${image}" "${arches}"; return 0; fi
  if [ "${v}" != "$(fr_variant "${v}")" ]; then
    fr_wait_siblings "${v}" || return 5
    arches="$(fr_arches "$(fr_variant "${v}")")" || return 5
  fi
  : > "${FR_STATE}/index-wait.${v}"
  flock "${FR_STATE}/heavy.lock" bash "${FR_MANIFEST}" --image "${image}" \
    --target-arches "${arches}" --manifest-only --push < /dev/null || rc=$?
  rm -f "${FR_STATE}/index-wait.${v}"
  return "${rc}"
}

fr_cmd_start() {
  local tree state
  local -a args=(--run --from-variant "${FR_FROM}") unit_env=()
  [ "${FR_PUSH}" = 1 ] || args+=(--no-push)
  if [ "${FR_SPLIT}" = 1 ]; then
    args+=(--split-arches)
    # A second copy of every stage is what a small disk cannot hold: docs/family-run.md#a-disk-too-small-for-all-arches
    unit_env+=(--env "CROSS_NO_LOCAL_CACHE_EXPORT=${CROSS_NO_LOCAL_CACHE_EXPORT-1}")
  fi
  fr_validate
  fr_print_plan
  tree="$(bash "${FR_CHAIN_LATEST}" --prepare | tail -n 1)" || exit $?
  state="${FR_RESUME:-${tree}/logs/family-run/$(date +%Y%m%d-%H%M%S)}"
  bash "${FR_SCRIPTS}/run-user-unit.sh" --unit "${CHAIN_FAMILY_UNIT}" --max "${CHAIN_FAMILY_RUNTIME_MAX}" --dir "${tree}" \
    --env "RUNTIME_GATE_JOBS=${RUNTIME_GATE_JOBS}" --env "RUNTIME_EARLY_GATES=${RUNTIME_EARLY_GATES}" \
    --env "CHAIN_FAMILY_STATE=${state}" --env "CROSS_NO_PUSH_FORCE=${CROSS_NO_PUSH_FORCE:-0}" "${unit_env[@]}" "${CHAIN_ADDON_ENV[@]}" \
    -- bash linux/scripts/family-run.sh "${args[@]}"
  echo "family-run: started ${CHAIN_FAMILY_UNIT}; state ${state}"
}

fr_main() {
  fr_parse "$@"
  if [ "${FR_DRY}" = 1 ]; then
    fr_validate
    fr_print_plan
    return 0
  fi
  case "${FR_MODE}" in
    start) fr_cmd_start ;;
    run) fr_cmd_run ;;
    upload) fr_cmd_upload ;;
  esac
}

[ "${BASH_SOURCE[0]}" != "$0" ] || fr_main "$@"
