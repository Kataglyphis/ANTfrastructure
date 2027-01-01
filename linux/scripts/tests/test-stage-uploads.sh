#!/usr/bin/env bash
# lib-stage-uploads.sh over the real stage runner, with a stub nerdctl and crane: docs/stage-uploads.md#what-the-tests-cover. -k knob|crane|chain|failure|disk|runtime|wiring picks cases
set -u
# test-deps: linux/scripts/01-core/*.sh linux/scripts/01-core/tool-pins.env linux/scripts/01-core/versions.env
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
unset CROSS_VARIANT ENABLE_NVIDIA ENABLE_AMD CROSS_NO_PUSH DRY_RUN BUILD_ATTEST CROSS_ASYNC_PUSH CROSS_LOCAL_CONTEXT_HANDOFF CROSS_CONTEXT_WORKDIR CROSS_DISK_GUARD_GB PUSH_MAX_ATTEMPTS
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
CHAIN="${SCRIPTS}/build-cross-chain.sh"
W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT
export R="${W}/run"
mkdir -p "${W}/bin"

# A build writes the layout or, for an inline push, the registry entry; the digest is a hash of the tag.
cat > "${W}/bin/nerdctl" <<'STUB'
#!/usr/bin/env bash
[ "$1" = build ] || exit 0
printf '%s\n' "$*" >> "${R}/builds"
while [ "$#" -gt 0 ]; do
  case "$1" in -t) tag="$2" ;; --output) out="$2" ;; esac
  shift
done
echo "build ${tag##*:}" >> "${R}/events"
digest="sha256:$(printf '%s' "${tag}" | sha256sum | cut -c1-64)"
case "${out}" in
  type=oci,*)
    dest="${out#*dest=}"; dest="${dest%%,*}"
    more=""; [ "${TWO_MANIFESTS:-}" != "${tag##*:}" ] || more=",{\"digest\":\"sha256:$(printf '2%.0s' {1..64})\"}"
    printf '{"manifests":[{"digest":"%s"}%s]}' "${digest}" "${more}" > "${dest}/index.json" ;;
  *) printf '%s' "${digest}" > "${R}/registry.${tag##*:}" ;;
esac
STUB
# Each names a tag: SLOW_TAG uploads until ${R}/release exists, DENIED_TAG is refused, FLAKY_TAG loses its first connection, MOVED_TAG ends on another digest.
cat > "${W}/bin/crane" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = digest ]; then cat "${R}/registry.${2##*:}"; exit; fi
name="${3##*:}"
echo "start ${name}" >> "${R}/events"
if [ "${SLOW_TAG:-}" = "${name}" ]; then timeout 30 bash -c 'until [ -e "$1" ]; do sleep 0.1; done' _ "${R}/release"; fi
if [ "${DENIED_TAG:-}" = "${name}" ]; then echo "DENIED: requested access to the resource is denied"; exit 1; fi
if [ "${FLAKY_TAG:-}" = "${name}" ] && [ ! -e "${R}/flaked" ]; then : > "${R}/flaked"; echo "write: connection reset by peer"; exit 1; fi
grep -oE 'sha256:[0-9a-f]{64}' "$2/index.json" | head -1 | tr -d '\n' > "${R}/registry.${name}"
[ "${MOVED_TAG:-}" != "${name}" ] || printf 'sha256:%064d' 7 > "${R}/registry.${name}"
echo "end ${name}" >> "${R}/events"
STUB
chmod +x "${W}/bin/nerdctl" "${W}/bin/crane"

# One chain process in a fresh ${R}: the real libraries, tiny stages, then $1.
_chain() {
  R="${W}/run"; rm -rf "${R}"; mkdir -p "${R}"; : > "${R}/events"; : > "${R}/builds"
  cat > "${W}/chain.sh" <<PRELUDE
set -euo pipefail
source $(printf '%q' "${SCRIPTS}/lib-orchestrator.sh")
cross_stage_init_pins
PRELUDE
  cat >> "${W}/chain.sh" <<'PRELUDE'
RANGE=" base compiler sdk media android "
stage_enabled() { case "${RANGE}" in *" $1 "*) return 0 ;; esac; return 1; }
cross_stage_dockerfile() { printf 'Dockerfile.%s' "$1"; }
cross_stage_build_args() { :; }
append_script_closure_context() { :; }
append_common_build_args() { :; }
append_buildkit_host_arg() { :; }
_cross_build_append_sccache_s3_secret() { :; }
_cross_build_salvage_exports() { :; }
stage_uploads_crane() { CROSS_CRANE_BIN="${STUBS}/crane"; }
registry_pin_ref() { printf '%s@%s' "${2%:*}" "$(cat "${R}/registry.${2##*:}")"; }
_disk_guard_free_gb() { printf '%s' "${FREE_GB:-900}"; }
_wait_event() { for _ in $(seq 200); do grep -qx "$1" "${R}/events" && return 0; sleep 0.1; done; echo "NO-EVENT $1"; }
_layouts() { ls "${CROSS_CONTEXT_WORKDIR}" | tr '\n' ' '; }
trap 'stage_uploads_finish exit || true' EXIT
PRELUDE
  printf '%s\n' "$1" >> "${W}/chain.sh"
  STUBS="${W}/bin" NERDCTL_BIN="${W}/bin/nerdctl" IMAGE_REPO=reg.example/repo TARGET_ARCHES="${ARCHES:-amd64}" LOG_DIR='' \
    KATAGLYPHIS_SCCACHE_S3=off BUILDKIT_CACHE_DIR="${R}/cache" CROSS_CONTEXT_ROOT="${R}/ctx" RUNTIME_PUSH_POLL_SECS=0.2 PUSH_RETRY_BASE_SECS=0 \
    bash "${W}/chain.sh" 2>&1
}
_digest() { printf 'sha256:%s' "$(printf 'reg.example/repo:%s' "$1" | sha256sum | cut -c1-64)"; }
_events() { tr '\n' ',' < "${R}/events"; }

_section_knob() {
t_case "the knob: background by default, 0 is inline, anything else stops the chain"
_mode() { env "$@" bash -c "source '${SCRIPTS}/lib-stage-uploads.sh'; stage_uploads_mode" 2>&1; }
t_assert_eq "async" "$(_mode A=1)"
t_assert_eq "inline" "$(_mode CROSS_ASYNC_PUSH=0)"
t_assert_contains "$(_mode CROSS_ASYNC_PUSH=yes || true)" "CROSS_ASYNC_PUSH=yes: expected 1"
t_assert_eq "2" "$(t_rc _mode CROSS_ASYNC_PUSH=yes)"
t_case "attestations and a disabled handoff keep the upload inline"
t_assert_eq "inline" "$(_mode BUILD_ATTEST=1)" "a layout with an attestation is an index of two manifests"
t_assert_eq "inline" "$(_mode CROSS_LOCAL_CONTEXT_HANDOFF=0)"

t_case "no uploader without a push, on a dry run, or inline"
for _env in CROSS_NO_PUSH=1 DRY_RUN=1 CROSS_ASYNC_PUSH=0; do
  _out="$(_chain "export ${_env}; stage_uploads_start; echo \"RC=\$? ON=\${CROSS_STAGE_UPLOADS_ON} PID=[\${RUNTIME_PUSHER_PID:-}]\"")"
  t_assert_contains "${_out}" "RC=0 ON=0 PID=[]" "${_env}"
done

t_case "without crane the chain stops at its start and names the way out"
_out="$(_chain 'stage_uploads_crane() { return 1; }; stage_uploads_start && echo RC=0 || echo "RC=$?"')"
t_assert_contains "${_out}" "RC=1"
t_assert_contains "${_out}" "CROSS_ASYNC_PUSH=0 uploads each stage inline"
}

_section_crane() {
t_case "each host arch gets its own asset and pin"
_asset() { bash -c "source '${SCRIPTS}/lib-stage-uploads.sh'; source '${SCRIPTS}/01-core/load-versions-env.sh'; load_versions_env '${SCRIPTS}/01-core/tool-pins.env'
uname() { if [ \"\$1\" = -s ]; then echo Linux; else echo $1; fi; }; _stage_uploads_crane_asset"; }
for _row in x86_64:x86_64:X86_64 aarch64:arm64:ARM64 riscv64:riscv64:RISCV64; do
  IFS=: read -r _host _name _key <<< "${_row}"
  _pin="$(sed -n "s/^CRANE_LINUX_${_key}_SHA256=//p" "${SCRIPTS}/01-core/tool-pins.env")"
  t_assert_eq "64" "${#_pin}" "${_key} has a pin"
  t_assert_eq "go-containerregistry_Linux_${_name}.tar.gz ${_pin}" "$(_asset "${_host}")"
done
t_assert_fails _asset s390x

t_case "a download that does not match its pin is refused, and a cached crane needs no network"
t_fake_curl "${W}/curl-bin"
_version="$(sed -n 's/^CRANE_VERSION=//p' "${SCRIPTS}/01-core/tool-pins.env")"
_url="github.com/google/go-containerregistry/releases/download/${_version}"
mkdir -p "${W}/www/${_url}"
for _name in x86_64 arm64 riscv64; do echo tampered > "${W}/www/${_url}/go-containerregistry_Linux_${_name}.tar.gz"; done
_get() { env PATH="${W}/curl-bin:${PATH}" FAKE_CURL_ROOT="${W}/www" XDG_CACHE_HOME="${W}/cache" DOWNLOAD_RETRIES=1 bash -c \
  "source '${SCRIPTS}/lib-stage-uploads.sh'; warn() { echo \"\$*\"; }; log() { :; }; uname() { if [ \"\$1\" = -s ]; then echo Linux; else echo x86_64; fi; }; stage_uploads_crane && echo \"BIN=\${CROSS_CRANE_BIN}\"" 2>&1; }
t_assert_fails _get
t_assert_contains "$(cat "${W}/www/requested")" "https://${_url}/go-containerregistry_Linux_x86_64.tar.gz"
_bin="${W}/cache/kataglyphis/crane-${_version}/crane"
t_assert_fails test -e "${_bin}"
mkdir -p "$(dirname "${_bin}")"; cp "${W}/bin/crane" "${_bin}"; : > "${W}/www/requested"
t_assert_contains "$(_get)" "BIN=${_bin}"
t_assert_eq "" "$(cat "${W}/www/requested")"
}

_section_chain() {
t_case "the next stage builds on the layout while its parent still uploads"
_out="$(SLOW_TAG=base _chain 'stage_uploads_start
cross_stage_run base
_wait_event "start base"
cross_stage_run compiler
cross_stage_run sdk amd64
echo "HELD=$(_layouts)"
touch "${R}/release"
stage_uploads_finish; echo "FINISH=$? LEFT=[$(ls -A "${R}/ctx")]"')"
t_assert_contains "${_out}" "FINISH=0 LEFT=[]" "the drain passes and drops every layout"
t_assert_eq "build base,start base,build cross-compiler-amd64,build cross-sdk-amd64,end base,start cross-compiler-amd64,end cross-compiler-amd64,start cross-sdk-amd64,end cross-sdk-amd64," \
  "$(_events)" "two stages build during the first upload, and the uploads keep the chain's order"
_builds="$(cat "${R}/builds")"
t_assert_contains "${_builds}" "--build-arg BASE_IMAGE=reg.example/repo@$(_digest base)"
t_assert_contains "${_builds}" "--build-context reg.example/repo@$(_digest base)=oci-layout://"
t_assert_contains "${_builds}" "/base "
t_assert_eq "0" "$(grep -c 'push=true' "${R}/builds" || true)"
t_assert_eq "$(_digest cross-sdk-amd64)" "$(cat "${R}/registry.cross-sdk-amd64")" "the registry serves the digest that was pinned"

t_case "a layout leaves the disk once its readers are built and its upload is through, not before"
t_assert_contains "${_out}" "HELD=base compiler sdk-amd64 " "base is built on, but its upload still reads the layout"
_out="$(_chain 'stage_uploads_start
cross_stage_run base
_wait_event "end base"
cross_stage_run compiler
_wait_event "end cross-compiler-amd64"
sleep 0.6
echo "KEPT=[$(_layouts)]"
cross_stage_run sdk amd64
stage_uploads_finish')"
t_assert_contains "${_out}" "KEPT=[compiler ]" "uploaded, but the sdk still has to read it"

t_case "each arch reads its own parent, and one worker's queue is the chain's"
_out="$(ARCHES=amd64,arm64 _chain "$(t_fn_src "${CHAIN}" _cross_per_arch_build)"'
stage_uploads_start
cross_stage_run base; cross_stage_run compiler
_CROSS_CURRENT_STAGE=sdk PARALLEL_ARCHS=1
run_parallel_arch_loop _cross_per_arch_build "$(arch_loop_flag_prefix t)" 2 amd64 arm64
stage_uploads_finish; echo "FINISH=$?"' )"
t_assert_contains "${_out}" "FINISH=0"
for _arch in amd64 arm64; do t_assert_contains "$(_events)" "end cross-sdk-${_arch},"; done
}

_section_failure() {
t_case "a failed upload stops the next stage and the chain"
_out="$(DENIED_TAG=base _chain 'stage_uploads_start
cross_stage_run base
for _ in $(seq 100); do [ -z "$(push_queue_failed)" ] || break; sleep 0.1; done
cross_stage_run compiler && echo COMPILER=0 || echo "COMPILER=$?"
stage_uploads_finish && echo FINISH=0 || echo "FINISH=$?"' || true)"
t_assert_contains "${_out}" "refusing to build on: the upload FAILED for base(rc=1)"
t_assert_contains "${_out}" "COMPILER=1"
t_assert_contains "${_out}" "FINISH=1"
t_assert_contains "${_out}" "requested access to the resource is denied" "the registry's own words reach the log"
t_assert_eq "build base,start base," "$(_events)" "a refusal is not retried"

t_case "a broken connection is retried"
_out="$(FLAKY_TAG=base _chain 'stage_uploads_start; cross_stage_run base; stage_uploads_finish; echo "FINISH=$?"')"
t_assert_contains "${_out}" "attempt 1/4 hit a transient registry/network error"
t_assert_contains "${_out}" "FINISH=0"
t_assert_eq "build base,start base,start base,end base," "$(_events)"

t_case "a registry that serves another digest fails the upload"
_out="$(MOVED_TAG=base _chain 'stage_uploads_start; cross_stage_run base; stage_uploads_finish && echo FINISH=0 || echo "FINISH=$?"' || true)"
t_assert_contains "${_out}" "but its children were built on $(_digest base)"
t_assert_contains "${_out}" "FINISH=1"

t_case "a layout that names two manifests is not pinned"
_out="$(TWO_MANIFESTS=base _chain 'stage_uploads_start; cross_stage_run base && echo BASE=0 || echo "BASE=$?"')"
t_assert_contains "${_out}" "BASE=1"
t_assert_contains "${_out}" "nothing to pin"
t_assert_eq "build base," "$(_events)"

t_case "a chain that dies still lands the stages it built"
_out="$(SLOW_TAG=base _chain 'stage_uploads_start; cross_stage_run base; _wait_event "start base"; ( sleep 1; touch "${R}/release" ) & exit 7'; echo "CHAIN=$?")"
t_assert_contains "${_out}" "CHAIN=7"
t_assert_contains "$(_events)" "end base,"
}

_section_disk() {
t_case "too little space for a layout: that stage uploads inline, and its child reads the registry"
_out="$(FREE_GB=50 _chain 'stage_uploads_start; cross_stage_run base; cross_stage_run compiler; stage_uploads_finish; echo "FINISH=$?"')"
t_assert_contains "${_out}" "50.0 GiB free, ~60.0 GiB for a layout beside the 40 GiB floor"
t_assert_contains "${_out}" "FINISH=0"
t_assert_eq "2" "$(grep -c 'push=true' "${R}/builds" || true)"
t_assert_eq "0" "$(grep -c 'build-context' "${R}/builds" || true)"
t_assert_contains "$(cat "${R}/builds")" "--build-arg BASE_IMAGE=reg.example/repo@$(_digest base)"
}

_section_runtime() {
t_case "the runtime lane reads the android layouts during their upload, but only where nothing else needs the registry"
_ask='stage_uploads_start
: "${CROSS_CONTEXT_WORKDIR:=${R}/flow}"
mkdir -p "${CROSS_CONTEXT_WORKDIR}/android-amd64" "${CROSS_CONTEXT_WORKDIR}/android-riscv64"
for _a in amd64 riscv64; do printf "{\"manifests\":[{\"digest\":\"%s\"}]}" "${layout}" > "${CROSS_CONTEXT_WORKDIR}/android-${_a}/index.json"; done
export RUNTIME_ANDROID_PIN_amd64="${pin}" RUNTIME_ANDROID_PIN_riscv64="${pin}"
stage_uploads_runtime_reads_layouts && echo READS || echo WAITS'
_one="sha256:$(printf '%064d' 1)" _two="sha256:$(printf '%064d' 2)"
_reads() {  # <layout digest> <pin> [env...]
  local decl="layout=$1 pin=$2"; shift 2
  (for _kv in "$@"; do export "${_kv?}"; done; _chain "${decl}"$'\n'"${_ask}" | grep -xE 'READS|WAITS')
}
t_assert_eq "READS" "$(_reads "${_one}" "repo@${_one}" CROSS_RUNTIME_DEFER_PUBLISH=1)"
t_assert_eq "WAITS" "$(_reads "${_one}" "repo@${_one}" CROSS_RUNTIME_DEFER_PUBLISH=0)" "a chain that publishes by itself must know its stages are in the registry"
t_assert_eq "WAITS" "$(_reads "${_one}" "repo@${_one}" CROSS_RUNTIME_DEFER_PUBLISH=1 RUNTIME_WHEELS_SOURCE=image)" "the torch RUN mounts the image by its registry digest"
t_assert_eq "WAITS" "$(_reads "${_one}" "repo@${_one}" CROSS_RUNTIME_DEFER_PUBLISH=1 CROSS_ASYNC_PUSH=0)" "an inline upload leaves no layout"
t_assert_eq "WAITS" "$(_reads "${_two}" "repo@${_one}" CROSS_RUNTIME_DEFER_PUBLISH=1)" "the layout is another image than the pin"
t_assert_eq "WAITS" "$(_reads "${_one}" "" CROSS_RUNTIME_DEFER_PUBLISH=1)" "a resumed chain has no pin"
t_assert_eq "WAITS" "$(_reads "${_one}" "repo@${_one}" CROSS_RUNTIME_DEFER_PUBLISH=1 ARCHES=riscv64)" "riscv64 takes its flutter image from the registry"
}

_section_wiring() {
t_case "the chain starts the uploader before its first stage and waits for it before it reports success"
_order="$(t_fn_src "${CHAIN}" main | grep -oE 'stage_uploads_start|_chain_run_build_loop|stage_uploads_finish|Cross chain complete' | tr '\n' ',')"
t_assert_eq "stage_uploads_start,_chain_run_build_loop,stage_uploads_finish,Cross chain complete," "${_order}"
t_case "a dying chain drains before its layouts are removed"
_order="$(t_fn_src "${CHAIN}" _chain_on_exit | grep -oE '^ *(stage_uploads_finish exit|cross_cleanup_local_context_workdir)' | tr -d ' ' | tr '\n' ',')"
t_assert_eq "stage_uploads_finishexit,cross_cleanup_local_context_workdir," "${_order}"
t_case "a typo in the knob stops the real driver before it builds"
_out="$(cd "${W}" && CROSS_ASYNC_PUSH=later DISK_PREFLIGHT=0 CROSS_CHAIN_STATUS_FILE="${W}/status.json" bash "${CHAIN}" --push --dry-run --log-dir '' --to-stage base 2>&1; echo "RC=$?")"
t_assert_contains "${_out}" "CROSS_ASYNC_PUSH=later: expected 1"
t_assert_contains "${_out}" "RC=2"
}

t_sections _section_knob _section_crane _section_chain _section_failure _section_disk _section_runtime _section_wiring -- "$@"
t_summary
