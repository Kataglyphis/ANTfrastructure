#!/usr/bin/env bash
# chain-autopilot.sh against a stub engine, git and systemd; not covered: a real chain, a real push or a real index.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/01-core/*.sh
# shellcheck source=linux/scripts/chain-autopilot.sh
source "${TESTS_DIR}/../chain-autopilot.sh"
set +e +o pipefail

TIP=0123456789abcdef0123456789abcdef01234567
work="$(t_mktemp -d)"
eval "real_$(declare -f ap_chain_running)"

# fresh: a new state dir and the default stubs, so no case reads another's records.
fresh() {
  AP_STATE="${work}/state.$1"; AP_ARCHES="amd64,arm64,riscv64"; AP_DRY=0; AP_TREE=""
  mkdir -p "${AP_STATE}/attempts" "${AP_STATE}/published" "${AP_STATE}/logs"
  : > "${work}/calls"
  BUSY=""
  ap_publish_busy() { [ -n "${BUSY}" ] && [ "$1" = "${BUSY}" ]; }
  ap_chain_running() { return 1; }
  ap_tip() { printf '%s\n' "${TIP}"; }
  log() { :; }
  _runtime_local_digest() { printf '%s' "${LOCAL_DIGEST-sha256:aa}"; }
  ap_image_env_gate() { printf 'ENVGATE %s\n' "$1" >> "${work}/calls"; return "${ENV_RC:-0}"; }
  runtime_push_tag() { printf 'PUSH %s\n' "$1" >> "${work}/calls"; return "${PUSH_RC:-0}"; }
}

t_case "the rotation starts at its saved index and names the one after"
fresh rot
t_assert_eq "amd64 1" "$(ap_next_arch "${TIP}")"
printf '2\n' > "${AP_STATE}/rotation"
t_assert_eq "riscv64 0" "$(ap_next_arch "${TIP}")" "the rotation wraps"

t_case "an arch that has seen the tip is not retried, a new tip is"
fresh seen
printf 'red rc=1\n' > "${AP_STATE}/attempts/${TIP}.amd64"
t_assert_eq "arm64 2" "$(ap_next_arch "${TIP}")"
t_assert_eq "amd64 1" "$(ap_next_arch "${TIP%7}8")" "develop moved"

t_case "an arch whose wrapper is still being pushed is skipped"
fresh busy
BUSY=amd64
t_assert_eq "arm64 2" "$(ap_next_arch "${TIP}")"

t_case "every arch seen: nothing to build"
fresh all
for a in amd64 arm64 riscv64; do printf 'green x\n' > "${AP_STATE}/attempts/${TIP}.${a}"; done
t_assert_rc 1 ap_next_arch "${TIP}"

t_case "a stop file ends the loop before any build"
fresh stop
: > "${AP_STATE}/stop"
t_assert_rc 1 ap_iteration
t_assert_rc 1 ap_wait 30
t_assert_eq 0 "$(find "${AP_STATE}/attempts" -type f | wc -l | tr -d ' ')" "no attempt recorded"

t_case "a dry run plans and writes nothing"
fresh dry
AP_DRY=1
out="$( { log() { printf '%s\n' "$*"; }; ap_iteration; } 2>&1)"
t_assert_contains "${out}" "--target-arches amd64 --to-stage runtime --no-push"
t_assert_contains "${out}" "CROSS_RUN_ID=ap-0123456789ab"
t_assert_eq "" "$(ls "${AP_STATE}/attempts")" "no attempt"
t_assert_eq 0 "$([ -e "${AP_STATE}/rotation" ] && echo 1 || echo 0)" "no rotation"

t_case "one run id per commit, whatever the arch"
t_assert_eq "$(ap_run_id "${TIP}")" "ap-0123456789ab"

t_case "a red chain's per-stage logs outlive its reap; nothing else is copied"
fresh redlogs
tree="${work}/autopilot-0123456-arm64"; mkdir -p "${tree}/logs/build-logs"
printf 'media log\n' > "${tree}/logs/build-logs/media-arm64.log"
printf 't,cpu\n' > "${tree}/logs/build-logs/resources-ap.csv"
printf 'x' > "${tree}/logs/build-logs/blob.tar"
ap_on_red "${TIP}" arm64 "${tree}" 1
dest="${AP_STATE}/logs/0123456-arm64-build-logs"
t_assert_grep "${dest}/media-arm64.log" "media log"
t_assert_ok test -f "${dest}/resources-ap.csv"
t_assert_eq 0 "$([ -e "${dest}/blob.tar" ] && echo 1 || echo 0)" "only logs and csv"
t_assert_grep "${AP_STATE}/history.log" "build-logs=${dest}"
t_assert_grep "${AP_STATE}/reap" "autopilot-0123456-arm64"

t_case "a red tree without build logs is recorded, not fatal"
fresh nologs
t_assert_rc 0 ap_archive_build_logs "${TIP}" amd64 "${work}/no-such-tree"
t_assert_grep "${AP_STATE}/history.log" "logs-missing"

t_case "only the newest --keep-logs archives stay"
fresh keep
AP_KEEP_LOGS=2
for i in 1 2 3; do mkdir -p "${AP_STATE}/logs/000000${i}-amd64-build-logs"; touch -d "2026-01-0${i}" "${AP_STATE}/logs/000000${i}-amd64-build-logs"; done
ap_archive_build_logs "${TIP}" amd64 "${work}/autopilot-0123456-arm64"
t_assert_eq "0000003-amd64-build-logs 0123456-amd64-build-logs" "$(cd "${AP_STATE}/logs" && ls -d -- *-build-logs | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')" "the two newest stay"
AP_KEEP_LOGS=10

t_case "a red chain is recorded with its stage and its tree is reaped"
fresh red
printf '{"stages":{"compiler":{"status":"done"},"media":{"status":"failed"}}}' > "${AP_STATE}/logs/0123456-amd64.status.json"
ap_on_red "${TIP}" amd64 /x/autopilot-0123456-amd64 3
t_assert_grep "${AP_STATE}/attempts/${TIP}.amd64" "red rc=3 stage=media"
t_assert_grep "${AP_STATE}/status.json" '"event": "red"'
t_assert_grep "${AP_STATE}/reap" "autopilot-0123456-amd64"
t_assert_eq "arm64 2" "$(ap_next_arch "${TIP}")" "no retry of the red pair"

t_case "a green chain without a local wrapper is red, and nothing publishes"
fresh nowrap
LOCAL_DIGEST=""
out="$(AP_SCRIPTS="${work}/none" ap_on_green "${TIP}" amd64 /x/t 2>&1)"
t_assert_grep "${AP_STATE}/attempts/${TIP}.amd64" "red no-wrapper"
LOCAL_DIGEST=sha256:aa

t_case "a green chain hands its digest to a publish unit"
fresh green
mkdir -p "${work}/stubs"
printf '#!/usr/bin/env bash\nprintf "UNIT %%s\\n" "$*" >> "%s/calls"\n' "${work}" > "${work}/stubs/run-user-unit.sh"
AP_SCRIPTS="${work}/stubs" ap_on_green "${TIP}" arm64 /x/tree
t_assert_grep "${AP_STATE}/attempts/${TIP}.arm64" "green sha256:aa"
t_assert_grep "${work}/calls" "--unit autopilot-publish-arm64 --max 6h --dir /x/tree"
t_assert_grep "${work}/calls" "publish --sha ${TIP} --arch arm64 --digest sha256:aa"

t_case "publish refuses a wrapper that moved since the chain gated it"
fresh moved
AP_SHA="${TIP}" AP_ARCH=amd64 AP_DIGEST=sha256:bb AP_TREE="${work}"
t_assert_rc 1 ap_cmd_publish
t_assert_no_grep "${work}/calls" "PUSH"
t_assert_grep "${AP_STATE}/status.json" "publish-refused"

t_case "publish refuses a wrapper whose ENV names the build host"
fresh env
AP_SHA="${TIP}" AP_ARCH=amd64 AP_DIGEST=sha256:aa AP_TREE="${work}"
ENV_RC=1 t_assert_rc 1 ap_cmd_publish
t_assert_no_grep "${work}/calls" "PUSH"
t_assert_eq 0 "$([ -e "${AP_STATE}/published/${TIP}.amd64" ] && echo 1 || echo 0)" "nothing recorded as published"

t_case "a failed push records nothing as published"
fresh pushfail
AP_SHA="${TIP}" AP_ARCH=amd64 AP_DIGEST=sha256:aa AP_TREE="${work}"
PUSH_RC=1 t_assert_rc 1 ap_cmd_publish
t_assert_eq 0 "$([ -e "${AP_STATE}/published/${TIP}.amd64" ] && echo 1 || echo 0)"

t_case "a pushed wrapper waits for the other arches of its commit before the index"
fresh waits
mkdir -p "${work}/tree/linux/scripts"
printf '#!/usr/bin/env bash\nprintf "INDEX %%s %%s\\n" "${CROSS_RUN_ID}" "$*" >> "%s/calls"\n' "${work}" > "${work}/tree/linux/scripts/build-runtime-manifest.sh"
AP_SHA="${TIP}" AP_ARCH=amd64 AP_DIGEST=sha256:aa AP_TREE="${work}/tree"
t_assert_rc 0 ap_cmd_publish
t_assert_grep "${work}/calls" "PUSH ghcr.io/.*:latest-amd64"
t_assert_grep "${AP_STATE}/published/${TIP}.amd64" "sha256:aa"
t_assert_no_grep "${work}/calls" "INDEX"
t_assert_grep "${AP_STATE}/status.json" "index-waits"

t_case "the last arch of a commit assembles the index through every gate, never --force"
printf 'sha256:x\n' > "${AP_STATE}/published/${TIP}.arm64"
printf 'sha256:y\n' > "${AP_STATE}/published/${TIP}.riscv64"
t_assert_rc 0 ap_cmd_publish
t_assert_grep "${work}/calls" "INDEX ap-0123456789ab --image ghcr.io/.*:latest --target-arches amd64,arm64,riscv64 --manifest-only --push"
t_assert_no_grep "${work}/calls" "force"
t_assert_grep "${AP_STATE}/status.json" '"event": "index"'

t_case "the reaper keeps a tree its publish still reads and removes the rest"
fresh reap
git_calls="${work}/git-calls"; : > "${git_calls}"
git() { printf '%s\n' "$*" >> "${git_calls}"; }
systemctl() { printf '/x/autopilot-0123456-arm64'; }
BUSY=arm64
printf '/x/autopilot-0123456-arm64\n/x/autopilot-0123456-amd64\n' > "${AP_STATE}/reap"
ap_reap
t_assert_grep "${git_calls}" "worktree remove --force /x/autopilot-0123456-amd64"
t_assert_no_grep "${git_calls}" "arm64"
t_assert_grep "${AP_STATE}/reap" "autopilot-0123456-arm64"
unset -f git systemctl

t_case "only a shell running build-cross-chain.sh as its script is a chain"
argv_file() { local f="${work}/argv.$RANDOM"; printf '%s\0' "$@" > "${f}"; printf '%s' "${f}"; }
t_assert_rc 1 ap_argv_is_chain "$(argv_file shellcheck -x lib.sh linux/scripts/build-cross-chain.sh)"
t_assert_rc 1 ap_argv_is_chain "$(argv_file bash linux/scripts/preflight.sh linux/scripts/build-cross-chain.sh)"
t_assert_rc 1 ap_argv_is_chain "$(argv_file bash -c 'bash linux/scripts/build-cross-chain.sh')"
t_assert_rc 0 ap_argv_is_chain "$(argv_file bash linux/scripts/build-cross-chain.sh --target-arches amd64)"
t_assert_rc 0 ap_argv_is_chain "$(argv_file /usr/bin/bash -x /x/linux/scripts/build-cross-chain.sh)"
t_assert_rc 0 ap_argv_is_chain "$(argv_file bash -o pipefail linux/scripts/build-cross-chain.sh)"
t_assert_rc 1 ap_argv_is_chain "${work}/no-such-cmdline"

t_case "a process that names the chain script as a later argument does not hold the loop"
mkdir -p "${work}/fake"
fake_chain="${work}/fake/build-cross-chain.sh"
printf '#!/usr/bin/env bash\n%s\n' 'while :; do sleep 0.1; done' > "${fake_chain}"
( exec -a shellcheck bash -c 'while :; do sleep 0.1; done' -x "${fake_chain}" ) >/dev/null 2>&1 & lister=$!
bash -c 'while :; do sleep 0.1; done' preflight "${fake_chain}" >/dev/null 2>&1 & shell_lister=$!
# A forked child shows the test's argv until its exec lands; read the claim only after it.
await_argv() { local n=0; until grep -q -e "$2" <<< "$(tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null)"; do n=$((n + 1)); [ "${n}" -lt 100 ] || return 1; sleep 0.05; done; }
await_argv "${lister}" "^shellcheck "
await_argv "${shell_lister}" "^bash -c "
pgrep() { printf '%s\n' ${FAKE_PIDS}; }
FAKE_PIDS="${lister} ${shell_lister}"
t_assert_rc 1 real_ap_chain_running
bash "${fake_chain}" >/dev/null 2>&1 & chain=$!
await_argv "${chain}" "^bash ${fake_chain}"
FAKE_PIDS="${lister} ${chain}"
t_assert_rc 0 real_ap_chain_running
kill "${lister}" "${shell_lister}" "${chain}" 2>/dev/null
wait "${lister}" "${shell_lister}" "${chain}" 2>/dev/null
unset -f pgrep

t_case "retry clears one red attempt so the loop builds that pair again"
fresh retry
printf 'red rc=1 stage=media\n' > "${AP_STATE}/attempts/${TIP}.amd64"
printf 'red rc=1 stage=media\n' > "${AP_STATE}/attempts/${TIP}.arm64"
t_assert_eq "riscv64 0" "$(ap_next_arch "${TIP}")" "both red pairs are skipped"
AP_SHA="${TIP}" AP_ARCH=amd64
t_assert_rc 0 ap_cmd_retry
t_assert_eq 0 "$([ -e "${AP_STATE}/attempts/${TIP}.amd64" ] && echo 1 || echo 0)" "the red marker is gone"
t_assert_ok test -f "${AP_STATE}/attempts/${TIP}.arm64"
t_assert_grep "${AP_STATE}/status.json" '"event": "retry"'
t_assert_eq "amd64 1" "$(ap_next_arch "${TIP}")" "the cleared pair is next again"

t_case "retry refuses a pair that is not red or does not exist"
fresh retryno
printf 'green sha256:aa\n' > "${AP_STATE}/attempts/${TIP}.amd64"
printf 'started\n' > "${AP_STATE}/attempts/${TIP}.arm64"
AP_SHA="${TIP}" AP_ARCH=amd64
t_assert_rc 1 ap_cmd_retry
t_assert_ok test -f "${AP_STATE}/attempts/${TIP}.amd64"
AP_ARCH=arm64
t_assert_rc 1 ap_cmd_retry
t_assert_ok test -f "${AP_STATE}/attempts/${TIP}.arm64"
AP_ARCH=riscv64
t_assert_rc 1 ap_cmd_retry
AP_SHA="" AP_ARCH=""

t_summary
