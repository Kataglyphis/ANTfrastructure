#!/usr/bin/env bash
# Builds develop's tip one arch at a time and publishes each green wrapper beside the next chain: docs/linux-cross-builds.md#the-chain-autopilot
set -euo pipefail

AP_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AP_REPO="$(cd "${AP_SCRIPTS}/../.." && pwd)"
# shellcheck source=linux/scripts/01-core/artifact-common.sh
source "${AP_SCRIPTS}/01-core/artifact-common.sh"
# shellcheck source=linux/scripts/lib-runtime-reuse.sh
source "${AP_SCRIPTS}/lib-runtime-reuse.sh"

AP_ARCHES="amd64,arm64,riscv64"
AP_STATE="${AP_REPO}/logs/autopilot"
AP_WORK_ROOT="${HOME}/.cache/kataglyphis"
AP_POLL=300
AP_ONCE=0
AP_DRY=0
AP_NOW=0
AP_REMOTE=origin
AP_BRANCH=develop
AP_KEEP_LOGS=10
AP_SHA="" AP_ARCH="" AP_DIGEST="" AP_TREE=""

ap_usage() {
  cat <<'EOF'
Usage: chain-autopilot.sh COMMAND [options]

Commands:
  run        Loop: build develop's tip for the next arch, publish a green one
             beside the next chain, wait when every arch has seen the tip.
             With --sha, build that develop commit instead of the tip; stop once
             every arch of --arches is published at it.
  stop       Ask the loop to end after its current step (--now also stops the chain).
  status     Print the last event and the recent history.
  publish    Internal: push one green wrapper, then try the index (the loop starts it).
  retry      Forget one red attempt (--sha, --arch) so the loop builds that pair again.

Options:
  --arches LIST      Rotation order (default amd64,arm64,riscv64)
  --sha SHA          With run: pin the loop to this full commit of develop
  --state-dir DIR    State, history and archived logs (default logs/autopilot)
  --work-root DIR    Where each run's worktree goes (default ~/.cache/kataglyphis)
  --poll SECS        Wait between tip checks when nothing is new (default 300)
  --keep-logs N      Red chains whose build logs stay archived (default 10)
  --once             One iteration, then exit
  --dry-run          Print the plan; build, push and write nothing
  --now              With stop: also stop the running chain
Start the loop with run-user-unit.sh, never in a terminal that may close.
EOF
}

# <option> <value>: one option that takes a value.
ap_set_opt() {
  case "$1" in
    --arches) AP_ARCHES="$(normalize_target_arches "$2")" || exit 2 ;;
    --state-dir) AP_STATE="$2" ;;
    --work-root) AP_WORK_ROOT="$2" ;;
    --poll) AP_POLL="$2" ;;
    --keep-logs) AP_KEEP_LOGS="$2" ;;
    --sha) AP_SHA="$2" ;;
    --arch) AP_ARCH="$2" ;;
    --digest) AP_DIGEST="$2" ;;
    --worktree) AP_TREE="$2" ;;
  esac
}

ap_parse() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --arches|--state-dir|--work-root|--poll|--keep-logs|--sha|--arch|--digest|--worktree)
        [ "$#" -ge 2 ] || { ap_usage >&2; exit 2; }
        ap_set_opt "$1" "$2"; shift 2 ;;
      --once) AP_ONCE=1; shift ;;
      --dry-run) AP_DRY=1; shift ;;
      --now) AP_NOW=1; shift ;;
      -h|--help) ap_usage; exit 0 ;;
      *) ap_usage >&2; exit 2 ;;
    esac
  done
  case "${AP_POLL}" in ''|*[!0-9]*|0) err "--poll ${AP_POLL}: expected a positive number of seconds" ;; esac
  case "${AP_KEEP_LOGS}" in ''|*[!0-9]*|0) err "--keep-logs ${AP_KEEP_LOGS}: expected a positive number" ;; esac
}

# <event> <sha> <arch> <detail>: one history line and the latest event as JSON.
ap_record() {
  local now; now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '%s %s %s %s %s\n' "${now}" "$1" "${2:0:12}" "$3" "$4" >> "${AP_STATE}/history.log"
  python3 -c 'import json,sys; print(json.dumps(dict(zip(["time","event","sha","arch","detail"], sys.argv[1:]))))' \
    "${now}" "$1" "$2" "$3" "$4" > "${AP_STATE}/status.json.tmp"
  mv "${AP_STATE}/status.json.tmp" "${AP_STATE}/status.json"
  log "[autopilot] $1 ${2:0:12} ${3} ${4}"
}

ap_tip() { git -C "${AP_REPO}" ls-remote "${AP_REMOTE}" "refs/heads/${AP_BRANCH}" | cut -f1; }

# The commit this loop builds: the pin of run --sha, else develop's tip.
ap_target() {
  if [ -n "${AP_SHA}" ]; then printf '%s\n' "${AP_SHA}"; else ap_tip; fi
}

# <sha>: 0 when it is a full commit reachable from develop; a short or foreign sha would build something else.
ap_validate_pin() {
  local sha="$1" ref="refs/remotes/${AP_REMOTE}/${AP_BRANCH}"
  if ! [[ "${sha}" =~ ^[0-9a-f]{40}$ ]]; then
    warn "[autopilot] --sha ${sha}: expected a full 40-hex commit"; return 1
  fi
  git -C "${AP_REPO}" fetch -q "${AP_REMOTE}" "+refs/heads/${AP_BRANCH}:${ref}" \
    || { warn "[autopilot] cannot fetch ${AP_REMOTE}/${AP_BRANCH}"; return 1; }
  if ! git -C "${AP_REPO}" merge-base --is-ancestor "${sha}" "${ref}" 2>/dev/null; then
    warn "[autopilot] --sha ${sha} is not a commit reachable from ${AP_REMOTE}/${AP_BRANCH}"; return 1
  fi
  return 0
}

# One revision per child of the published index; rc 3 when none is published, 1 when unreadable.
ap_published_revisions() {
  local image out digest rev
  image="$(cross_final_image_tag)"
  out="$(runtime_published_index "${image}")" || return
  out="$(printf '%s' "${out}" | python3 -c 'import json,sys; print("\n".join(m["digest"] for m in json.load(sys.stdin)["manifests"] if m.get("platform",{}).get("os")!="unknown"))')" \
    && [ -n "${out}" ] || return 1
  while IFS= read -r digest; do
    rev="$(python3 "${AP_SCRIPTS}/01-core/registry-config-label.py" "${image%:*}@${digest}" org.opencontainers.image.revision)" || return 1
    printf '%s\n' "${rev}"
  done <<< "${out}"
}

# <sha>: 0 unless the published index already ships a newer develop commit; an unreadable index is refused, never assumed older.
ap_not_behind_index() {
  local sha="$1" revs rev rc=0 is=0
  revs="$(ap_published_revisions)" || rc=$?
  [ "${rc}" -ne 3 ] || return 0
  if [ "${rc}" -ne 0 ]; then
    warn "[autopilot] cannot read the commit of the published $(cross_final_image_tag); refusing rather than risk moving it backwards"
    return 1
  fi
  while IFS= read -r rev; do
    [ -n "${rev}" ] && [ "${rev}" != "${sha}" ] || continue
    git -C "${AP_REPO}" cat-file -e "${rev}^{commit}" 2>/dev/null || git -C "${AP_REPO}" fetch -q "${AP_REMOTE}" "${rev}" 2>/dev/null || true
    is=0; git -C "${AP_REPO}" merge-base --is-ancestor "${sha}" "${rev}" 2>/dev/null || is=$?
    [ "${is}" -ne 1 ] || continue
    if [ "${is}" -eq 0 ]; then
      warn "[autopilot] ${sha:0:12} is older than ${rev:0:12}, which the published $(cross_final_image_tag) ships"
    else
      warn "[autopilot] cannot order ${sha:0:12} against the published commit ${rev:0:12}; refusing"
    fi
    return 1
  done <<< "${revs}"
  return 0
}

# <sha>: 0 when every arch of --arches is published at the pin and no publish still runs; its index was tried by the last one.
ap_pin_done() {
  local arch
  ap_index_ready "$1" || return 1
  for arch in $(arch_list_to_words "${AP_ARCHES}"); do
    if ap_publish_busy "${arch}"; then return 1; fi
  done
  return 0
}

# <sha>: one line per arch of --arches, what a pinned loop does with it.
ap_pin_plan() {
  local arch state
  for arch in $(arch_list_to_words "${AP_ARCHES}"); do
    if [ -s "${AP_STATE}/published/${1}.${arch}" ]; then state="skip: published"
    elif [ -e "${AP_STATE}/attempts/${1}.${arch}" ]; then state="skip: $(head -n 1 "${AP_STATE}/attempts/${1}.${arch}")"
    else state="build: $(ap_chain_cmd "${1}" "${arch}")"; fi
    log "[autopilot] [DRY RUN] pin ${1:0:12} ${arch} ${state}"
  done
}

ap_publish_unit() { printf 'autopilot-publish-%s' "$1"; }

ap_publish_busy() { systemctl --user is-active --quiet "$(ap_publish_unit "$1")"; }

# <cmdline file>: 0 when a shell runs build-cross-chain.sh as its script; a tool or `bash -c` that only names it is not a chain.
ap_argv_is_chain() {
  local -a argv=()
  local i=1
  mapfile -d '' -t argv < "$1" 2>/dev/null || return 1
  case "${argv[0]:-}" in bash|sh|*/bash|*/sh) ;; *) return 1 ;; esac
  while [[ "${argv[i]:-}" == -* ]]; do
    case "${argv[i]}" in --*) ;; -o|-O) i=$((i + 1)) ;; -*c*) return 1 ;; esac
    i=$((i + 1))
  done
  local script="${argv[i]:-}"
  case "${script##*/}" in build-cross-chain.sh) return 0 ;; esac
  return 1
}

# A hand-started chain shares buildkitd and the disk, so the loop waits for it like for its own.
ap_chain_running() {
  local pid
  for pid in $(pgrep -f 'build-cross-chain\.sh' 2>/dev/null || true); do
    if ap_argv_is_chain "/proc/${pid}/cmdline"; then return 0; fi
  done
  return 1
}

# <tip>: the next arch in the rotation that has not seen the tip and whose wrapper is not being pushed.
ap_next_arch() {
  local tip="$1" start n i arch
  local -a arches
  IFS=',' read -r -a arches <<< "${AP_ARCHES}"
  n="${#arches[@]}"
  start="$(cat "${AP_STATE}/rotation" 2>/dev/null || printf 0)"
  case "${start}" in ''|*[!0-9]*) start=0 ;; esac
  for (( i = 0; i < n; i++ )); do
    arch="${arches[$(( (start + i) % n ))]}"
    [ ! -e "${AP_STATE}/attempts/${tip}.${arch}" ] || continue
    [ ! -s "${AP_STATE}/published/${tip}.${arch}" ] || continue
    # The next chain rebuilds this arch's wrapper tag, which the publish is still reading.
    if ap_publish_busy "${arch}"; then continue; fi
    printf '%s %s\n' "${arch}" "$(( (start + i + 1) % n ))"
    return 0
  done
  return 1
}

# <secs>: sleep in slices; 1 when a stop was asked.
ap_wait() {
  local left="$1"
  while [ "${left}" -gt 0 ]; do
    [ ! -e "${AP_STATE}/stop" ] || return 1
    sleep "$(( left < 10 ? left : 10 ))"
    left=$(( left - 10 ))
  done
  if [ -e "${AP_STATE}/stop" ]; then return 1; fi
  return 0
}

ap_tree_path() { printf '%s/autopilot-%s-%s' "${AP_WORK_ROOT}" "${1:0:7}" "$2"; }

# One run id per commit, so the three arches of one tip pass the index's coherence gate together.
ap_run_id() { printf 'ap-%s' "${1:0:12}"; }

ap_chain_cmd() {
  printf 'CROSS_RUN_ID=%s CROSS_CHAIN_PIDFILE=%s bash linux/scripts/build-cross-chain.sh --target-arches %s --to-stage runtime --no-push' \
    "$(ap_run_id "$1")" "${AP_STATE}/chain.pid" "$2"
}

# <sha> <arch> <tree>: the chain's rc; its log and status land in the state dir whatever the result.
ap_run_chain() {
  local sha="$1" arch="$2" tree="$3" rc=0 out
  out="${AP_STATE}/logs/${sha:0:7}-${arch}"
  git -C "${AP_REPO}" fetch -q "${AP_REMOTE}" "${sha}" || return 90
  git -C "${AP_REPO}" worktree add -q --detach "${tree}" "${sha}" > "${out}.log" 2>&1 || return 91
  ( cd "${tree}" && CROSS_RUN_ID="$(ap_run_id "${sha}")" CROSS_CHAIN_PIDFILE="${AP_STATE}/chain.pid" \
      bash linux/scripts/build-cross-chain.sh --target-arches "${arch}" --to-stage runtime --no-push ) \
    >> "${out}.log" 2>&1 || rc=$?
  cp -f "${tree}/chain-status.json" "${out}.status.json" 2>/dev/null || true
  return "${rc}"
}

ap_wrapper_tag() { printf '%s-%s' "$(cross_final_image_tag)" "$1"; }

# <sha> <arch> <tree>: hand the wrapper to a publish unit and go on; the digest pins what was gated.
ap_on_green() {
  local sha="$1" arch="$2" tree="$3" digest
  digest="$(_runtime_local_digest "$(ap_wrapper_tag "${arch}")")"
  if [ -z "${digest}" ]; then
    printf 'red no-wrapper\n' > "${AP_STATE}/attempts/${sha}.${arch}"
    ap_record red "${sha}" "${arch}" "green chain but no local $(ap_wrapper_tag "${arch}")"
    printf '%s\n' "${tree}" >> "${AP_STATE}/reap"
    return 0
  fi
  printf 'green %s\n' "${digest}" > "${AP_STATE}/attempts/${sha}.${arch}"
  ap_record green "${sha}" "${arch}" "${digest}"
  # The publish runs the built commit's script, which may predate this guard.
  if ! ap_not_behind_index "${sha}"; then
    ap_record publish-refused "${sha}" "${arch}" "behind the published $(cross_final_image_tag)"
    printf '%s\n' "${tree}" >> "${AP_STATE}/reap"
    return 0
  fi
  bash "${AP_SCRIPTS}/run-user-unit.sh" --unit "$(ap_publish_unit "${arch}")" --max 6h --dir "${tree}" -- \
    bash "${tree}/linux/scripts/chain-autopilot.sh" publish --sha "${sha}" --arch "${arch}" \
    --digest "${digest}" --worktree "${tree}" --state-dir "${AP_STATE}" --arches "${AP_ARCHES}" \
    || ap_record publish-failed "${sha}" "${arch}" "the publish unit did not start"
}

# <sha> <arch> <tree>: the red tree's per-stage logs outlive its reap; only the newest AP_KEEP_LOGS stay.
ap_archive_build_logs() {
  local sha="$1" arch="$2" tree="$3" dest old
  dest="${AP_STATE}/logs/${sha:0:7}-${arch}-build-logs"
  [ -d "${tree}/logs/build-logs" ] || { ap_record logs-missing "${sha}" "${arch}" "no ${tree}/logs/build-logs to archive"; return 0; }
  if ! { mkdir -p "${dest}" && find "${tree}/logs/build-logs" -maxdepth 1 -type f \( -name '*.log' -o -name '*.csv' \) \
      -exec cp -p {} "${dest}/" \; ; }; then
    ap_record logs-archive-failed "${sha}" "${arch}" "could not copy ${tree}/logs/build-logs to ${dest}"
    return 0
  fi
  while IFS= read -r old; do
    if [ -n "${old}" ]; then rm -rf -- "${old}"; fi
  done < <(find "${AP_STATE}/logs" -mindepth 1 -maxdepth 1 -type d -name '*-build-logs' -printf '%T@ %p\n' \
    | LC_ALL=C sort -rn | tail -n +"$(( AP_KEEP_LOGS + 1 ))" | cut -d' ' -f2- || true)
}

ap_on_red() {
  local sha="$1" arch="$2" tree="$3" rc="$4" stage
  ap_archive_build_logs "${sha}" "${arch}" "${tree}"
  stage="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(next((k for k,v in (d.get("stages") or {}).items() if isinstance(v,dict) and v.get("status")=="failed"),"unknown"))' \
    "${AP_STATE}/logs/${sha:0:7}-${arch}.status.json" 2>/dev/null || printf unknown)"
  printf 'red rc=%s stage=%s\n' "${rc}" "${stage}" > "${AP_STATE}/attempts/${sha}.${arch}"
  ap_record red "${sha}" "${arch}" "rc=${rc} stage=${stage} log=${AP_STATE}/logs/${sha:0:7}-${arch}.log build-logs=${AP_STATE}/logs/${sha:0:7}-${arch}-build-logs"
  printf '%s\n' "${tree}" >> "${AP_STATE}/reap"
}

# Removes the worktrees whose chain failed or whose publish ended; a tree under a live publish stays.
ap_reap() {
  local tree arch keep=""
  [ -s "${AP_STATE}/reap" ] || return 0
  while IFS= read -r tree; do
    [ -n "${tree}" ] || continue
    arch="${tree##*-}"
    if ap_publish_busy "${arch}" && [ "$(systemctl --user show -p WorkingDirectory --value "$(ap_publish_unit "${arch}")" 2>/dev/null)" = "${tree}" ]; then
      keep="${keep}${tree}"$'\n'
      continue
    fi
    git -C "${AP_REPO}" worktree remove --force "${tree}" 2>/dev/null || [ ! -e "${tree}" ] || keep="${keep}${tree}"$'\n'
  done < "${AP_STATE}/reap"
  printf '%s' "${keep}" > "${AP_STATE}/reap"
}

# One step of the loop: 0 go on, 1 stop.
ap_iteration() {
  local tip pick arch next tree rc=0
  [ ! -e "${AP_STATE}/stop" ] || return 1
  [ "${AP_DRY}" = 1 ] || ap_reap
  if ap_chain_running && [ "${AP_DRY}" = 1 ]; then
    log "[autopilot] [DRY RUN] a chain is running; a real run would wait for it"
  elif ap_chain_running; then
    log "[autopilot] a chain is running; waiting ${AP_POLL}s"
    ap_wait "${AP_POLL}"; return
  fi
  tip="$(ap_target)" || true
  [ -n "${tip}" ] || { warn "[autopilot] cannot read ${AP_REMOTE}/${AP_BRANCH}; waiting ${AP_POLL}s"; ap_wait "${AP_POLL}"; return; }
  if [ -n "${AP_SHA}" ] && ap_pin_done "${tip}"; then
    ap_record pin-done "${tip}" "" "every arch of ${AP_ARCHES} is published at the pin"
    return 1
  fi
  if ! pick="$(ap_next_arch "${tip}")"; then
    log "[autopilot] every arch has seen ${tip:0:12} or is publishing; waiting ${AP_POLL}s"
    ap_wait "${AP_POLL}"; return
  fi
  read -r arch next <<< "${pick}"
  tree="$(ap_tree_path "${tip}" "${arch}")"
  if [ "${AP_DRY}" = 1 ]; then
    log "[autopilot] [DRY RUN] tip ${tip:0:12} arch ${arch}: worktree ${tree}"
    log "[autopilot] [DRY RUN] chain: $(ap_chain_cmd "${tip}" "${arch}")"
    log "[autopilot] [DRY RUN] green: publish unit $(ap_publish_unit "${arch}") pushes $(ap_wrapper_tag "${arch}")"
    return 0
  fi
  printf '%s\n' "${next}" > "${AP_STATE}/rotation"
  printf 'started\n' > "${AP_STATE}/attempts/${tip}.${arch}"
  ap_record start "${tip}" "${arch}" "${tree}"
  ap_run_chain "${tip}" "${arch}" "${tree}" || rc=$?
  if [ "${rc}" -eq 0 ]; then ap_on_green "${tip}" "${arch}" "${tree}"; else ap_on_red "${tip}" "${arch}" "${tree}" "${rc}"; fi
}

ap_init_state() {
  [ "${AP_DRY}" = 1 ] && [ ! -d "${AP_STATE}" ] && return 0
  mkdir -p "${AP_STATE}/attempts" "${AP_STATE}/published" "${AP_STATE}/logs"
}

ap_cmd_run() {
  if [ -n "${AP_SHA}" ]; then
    ap_validate_pin "${AP_SHA}" || err "[autopilot] refusing --sha ${AP_SHA}"
    ap_not_behind_index "${AP_SHA}" || err "[autopilot] refusing --sha ${AP_SHA}: it would move $(cross_final_image_tag) backwards"
  fi
  ap_init_state
  if [ -n "${AP_SHA}" ] && [ "${AP_DRY}" = 1 ]; then ap_pin_plan "${AP_SHA}"; return 0; fi
  if [ "${AP_DRY}" = 0 ]; then
    exec 9> "${AP_STATE}/lock"
    flock -n 9 || err "[autopilot] another autopilot holds ${AP_STATE}/lock"
    rm -f "${AP_STATE}/stop"
    ap_record loop-start "${AP_SHA}" "" "arches=${AP_ARCHES}${AP_SHA:+ pin}"
  fi
  while ap_iteration; do
    [ "${AP_ONCE}" = 0 ] && [ "${AP_DRY}" = 0 ] || break
  done
  [ "${AP_DRY}" = 1 ] || ap_record loop-end "" "" "stop=$([ -e "${AP_STATE}/stop" ] && printf asked || printf no)"
}

ap_cmd_stop() {
  mkdir -p "${AP_STATE}"
  : > "${AP_STATE}/stop"
  log "[autopilot] stop asked; the loop ends after its current step"
  [ "${AP_NOW}" = 1 ] || return 0
  [ -s "${AP_STATE}/chain.pid" ] || { log "[autopilot] no chain pidfile; nothing to stop"; return 0; }
  CROSS_CHAIN_PIDFILE="${AP_STATE}/chain.pid" bash "${AP_SCRIPTS}/stop-cross-chain.sh"
}

# A red pair is never retried on its own; a human clears it after fixing the host.
ap_cmd_retry() {
  local marker
  [ -n "${AP_SHA}" ] && [ -n "${AP_ARCH}" ] || err "retry needs --sha and --arch"
  marker="${AP_STATE}/attempts/${AP_SHA}.${AP_ARCH}"
  [ -f "${marker}" ] || err "[autopilot] no attempt ${AP_SHA}.${AP_ARCH} in ${AP_STATE}/attempts (give the full sha)"
  case "$(head -n 1 "${marker}")" in
    red*) ;;
    *) err "[autopilot] ${AP_SHA:0:12} ${AP_ARCH} is '$(head -n 1 "${marker}")', not red; only a red attempt is retried" ;;
  esac
  rm -f -- "${marker}"
  ap_record retry "${AP_SHA}" "${AP_ARCH}" "red attempt cleared by hand"
}

ap_cmd_status() {
  cat "${AP_STATE}/status.json" 2>/dev/null || printf 'no autopilot state in %s\n' "${AP_STATE}"
  tail -n 20 "${AP_STATE}/history.log" 2>/dev/null || true
}

# The ENV gate build-runtime-manifest.sh runs in create_manifest, which a --no-push chain never reaches.
ap_image_env_gate() { runtime_image_env_gate "$@"; }

# <sha>: 0 when every arch of the rotation has a pushed wrapper from this commit.
ap_index_ready() {
  local arch
  for arch in $(arch_list_to_words "${AP_ARCHES}"); do
    [ -s "${AP_STATE}/published/${1}.${arch}" ] || return 1
  done
  return 0
}

# <sha>: the index moves only over one commit's children, through every gate of the manifest lane, never --force.
ap_try_index() {
  local sha="$1" rc=0
  if ! ap_index_ready "${sha}"; then
    ap_record index-waits "${sha}" "" "the index waits for every arch of ${AP_ARCHES} at this commit"
    return 0
  fi
  ( cd "${AP_TREE}" && CROSS_RUN_ID="$(ap_run_id "${sha}")" bash linux/scripts/build-runtime-manifest.sh \
      --image "$(cross_final_image_tag)" --target-arches "${AP_ARCHES}" --manifest-only --push ) \
    > "${AP_STATE}/logs/${sha:0:7}-index.log" 2>&1 || rc=$?
  if [ "${rc}" -eq 0 ]; then
    ap_record index "${sha}" "" "$(cross_final_image_tag) now lists ${AP_ARCHES}"
  else
    ap_record index-refused "${sha}" "" "rc=${rc} log=${AP_STATE}/logs/${sha:0:7}-index.log"
  fi
  return "${rc}"
}

# The publish unit: what ships is the image the chain gated, or nothing.
ap_cmd_publish() {
  local tag now
  [ -n "${AP_SHA}" ] && [ -n "${AP_ARCH}" ] && [ -n "${AP_DIGEST}" ] && [ -d "${AP_TREE}" ] \
    || err "publish needs --sha, --arch, --digest and an existing --worktree"
  tag="$(ap_wrapper_tag "${AP_ARCH}")"
  now="$(_runtime_local_digest "${tag}")"
  if [ "${now}" != "${AP_DIGEST}" ]; then
    ap_record publish-refused "${AP_SHA}" "${AP_ARCH}" "${tag} is ${now:-gone}, the chain gated ${AP_DIGEST}"
    return 1
  fi
  if ! ap_not_behind_index "${AP_SHA}"; then
    ap_record publish-refused "${AP_SHA}" "${AP_ARCH}" "behind the published $(cross_final_image_tag)"
    return 1
  fi
  if ! ap_image_env_gate "${tag}" "${AP_ARCH}"; then
    ap_record publish-refused "${AP_SHA}" "${AP_ARCH}" "image-env gate: ${tag} carries a build-host setting"
    return 1
  fi
  if ! runtime_push_tag "${tag}"; then
    ap_record publish-failed "${AP_SHA}" "${AP_ARCH}" "push of ${tag} failed"
    return 1
  fi
  printf '%s\n' "${AP_DIGEST}" > "${AP_STATE}/published/${AP_SHA}.${AP_ARCH}"
  ap_record published "${AP_SHA}" "${AP_ARCH}" "${tag}"
  ap_try_index "${AP_SHA}"
}

ap_main() {
  local cmd="${1:-}"
  [ "$#" -eq 0 ] || shift
  ap_parse "$@"
  case "${cmd}" in
    run) ap_cmd_run ;;
    stop) ap_cmd_stop ;;
    status) ap_cmd_status ;;
    publish) ap_cmd_publish ;;
    retry) ap_cmd_retry ;;
    -h|--help) ap_usage ;;
    *) ap_usage >&2; exit 2 ;;
  esac
}

[ "${BASH_SOURCE[0]}" != "$0" ] || ap_main "$@"
