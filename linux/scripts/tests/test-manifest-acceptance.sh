#!/usr/bin/env bash
# Stubbed calls isolate publication boundaries; live permissions and consumer execution remain unproved.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/../01-core/chain-lifecycle.sh"
SUBJECT="${TESTS_DIR}/../build-runtime-manifest.sh"
subject="$(t_fn_src "${SUBJECT}" create_manifest)"$'\n'"$(t_fn_src "${SUBJECT}" _manifest_index_refs)"

scenario() (
  eval "${subject}"
  export TARGET_ARCHES=amd64,arm64,riscv64
  export IMAGE_NAME=ghcr.io/kataglyphis/example:latest
  export CROSS_RUN_ID=test-run
  export PUSH_MANIFEST=1
  export RUNTIME_MANIFEST_COHERENCE=1
  export RUNTIME_MANIFEST_COMPLETENESS=1
  export NERDCTL_BIN=engine
  arch_list_to_words() { printf '%s' "${1//,/ }"; }
  runtime_wrapper_tag() { printf 'wrapper:%s' "$1"; }
  is_dry_run() { return 1; }
  runtime_step_phase() { shift; "$@"; }
  _manifest_image_env_gate() { return 0; }
  _manifest_wrapper_gate() { return 0; }
  _manifest_completeness_gate() { return 0; }
  engine() { [ "$1 $2" = 'manifest inspect' ] && return 1; printf 'ENGINE %s\n' "$*"; }
  run() { "$@"; }
  retry() { shift 3; "$@"; }
  _manifest_accept_and_promote() {
    printf 'ACCEPT %s\n' "$1"
    [ "${FAIL_ACCEPTANCE:-0}" = 0 ] || return 1
    printf 'PROMOTE %s\n' "${IMAGE_NAME}"
  }
  create_manifest
)

assert_stopped_before() {
  local command="$1" status out pattern
  shift
  t_capture_command out status "${command}"
  t_assert_eq 1 "${status}"
  for pattern in "$@"; do
    t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -c "${pattern}" || true)"
  done
}

t_case "candidate is published before acceptance, then the public tag is promoted"
out="$(scenario)"
t_assert_contains "${out}" 'manifest create ghcr.io/kataglyphis/example:candidate-test-run wrapper:amd64 wrapper:arm64 wrapper:riscv64'
t_assert_contains "${out}" 'manifest push --purge ghcr.io/kataglyphis/example:candidate-test-run'
t_assert_contains "${out}" 'ACCEPT ghcr.io/kataglyphis/example:candidate-test-run'
t_assert_contains "${out}" 'PROMOTE ghcr.io/kataglyphis/example:latest'
t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -c 'manifest .*example:latest' || true)"

t_case "failed acceptance fails publication and never promotes"
FAIL_ACCEPTANCE=1 assert_stopped_before scenario PROMOTE

acceptance_route() (
  eval "$(t_fn_src "${SUBJECT}" _manifest_accept_and_promote)"$'\n'"$(t_fn_src "${SUBJECT}" _manifest_addon_images)"$'\n'"$(t_fn_src "${SUBJECT}" _manifest_addon_image)"
  eval "$(grep '^: "${CROSS_SLIM_IMAGE:=' "${SUBJECT}")"
  python3() {
    case "$2" in
      resolve) printf 'ghcr.io/kataglyphis/example@sha256:abc' ;;
      check|promote)
        printf '%s\n' "$*"
        [ "$2" != promote ] || return "${FAIL_PROMOTE:-0}"
        ;;
    esac
  }
  bash() {
    case "$1" in
      */build-addon-image.sh) shift; printf 'ADDON %s\n' "$*"; if [[ ",${FAIL_ADDON:-}," = *",$2,"* ]]; then return 5; fi; return 0 ;;
    esac
    printf 'DISPATCH %s\n' "$*"
    return "${FAIL_DISPATCH:-0}"
  }
  warn() { printf 'WARN %s\n' "$*"; }
  REPO_ROOT=/fixture CROSS_RUN_ID=test-run IMAGE_NAME="ghcr.io/kataglyphis/example:${TAG:-latest}" \
    IMAGE_REGISTRY_PREFIX=ghcr.io/kataglyphis/example TARGET_ARCHES=amd64,arm64,riscv64 \
    _manifest_accept_and_promote candidate
)

t_case "consumer logs and receipt live under logs while promotion uses that receipt"
out="$(acceptance_route)"
t_assert_contains "${out}" '--workspace /fixture/logs/image-acceptance/test-run/consumers'
t_assert_contains "${out}" '--receipt /fixture/logs/image-acceptance/test-run/receipt.json'
t_assert_contains "${out}" 'promote --receipt /fixture/logs/image-acceptance/test-run/receipt.json --target ghcr.io/kataglyphis/example:latest'

t_case "after the promotion the consumers' lanes for that tag are dispatched"
t_assert_contains "${out}" 'DISPATCH /fixture/linux/scripts/dispatch-consumer-lanes.sh --tag latest'
t_assert_eq 1 "$(printf '%s\n' "${out}" | tail -n 1 | grep -c '^DISPATCH ' || true)"

t_case "a failed promotion blocks consumer dispatch under a conditional caller"
FAIL_PROMOTE=7 assert_stopped_before acceptance_route '^DISPATCH ' '^WARN ' '^ADDON '

t_case "a refused dispatch warns and leaves the promotion standing"
FAIL_DISPATCH=1 t_capture_command out status acceptance_route
t_assert_eq 0 "${status}"
t_assert_contains "${out}" 'WARN some consumer lanes were not dispatched'

_steps() { grep -oE '^(ADDON .*|DISPATCH|WARN)' <<< "$1"; }

t_case "a promoted :latest rebuilds the Android add-on before the lanes that run in it start"
t_assert_eq $'ADDON --addon android --push\nDISPATCH' "$(_steps "$(acceptance_route)")"

t_case "the knobs add the other add-ons, gates after slim, and turn Android off"
t_assert_eq $'ADDON --addon slim --arches amd64,arm64,riscv64 --push\nADDON --addon gates --push\nADDON --addon esp --push\nDISPATCH' \
  "$(_steps "$(CROSS_SLIM_IMAGE=1 CROSS_GATES_IMAGE=1 CROSS_ESP_IMAGE=1 CROSS_ANDROID_IMAGE=0 acceptance_route)")"

t_case "a failed add-on holds no other back, but gates never derives from a slim that failed"
_built() { grep -oE '^(ADDON --addon [a-z]+|WARN the add-on.*)' <<< "$1" | sed 's/^ADDON --addon //'; }
out="$(CROSS_SLIM_IMAGE=1 CROSS_GATES_IMAGE=1 CROSS_ESP_IMAGE=1 FAIL_ADDON=android,gates acceptance_route)" || true
t_assert_eq $'android\nWARN the add-on android was not built (rc 5)\nslim\ngates\nWARN the add-on gates was not built (rc 5)\nesp' "$(_built "${out}")"
out="$(CROSS_SLIM_IMAGE=1 CROSS_GATES_IMAGE=1 CROSS_ESP_IMAGE=1 FAIL_ADDON=slim acceptance_route)" || true
t_assert_eq $'android\nslim\nWARN the add-on slim was not built (rc 5)\nesp' "$(_built "${out}")"

t_case "a variant's tag builds no add-on, since add-ons derive from :latest"
t_assert_eq DISPATCH "$(_steps "$(TAG=latest-nvidia acceptance_route)")"

t_case "a failed add-on still tells the consumers, then fails the run and says what stands"
FAIL_ADDON=android t_capture_command out status acceptance_route
t_assert_eq 20 "${status}" "family-run.sh tells this code from a failed promotion"
t_assert_eq $'ADDON --addon android --push\nWARN\nDISPATCH\nWARN' "$(_steps "${out}")"
t_assert_contains "${out}" 'example:latest is promoted, but an add-on image was not built (rc 20)'
t_summary
