#!/usr/bin/env bash
# run-in-ci-image.sh <repo-root> [options] -- <cmd...> in the CI image. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -euo pipefail

_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=linux/scripts/lib/cli-value-options.sh
source "${_SCRIPT_DIR}/lib/cli-value-options.sh"

die() { printf 'run-in-ci-image.sh: %s\n' "$*" >&2; exit 2; }

REPO_ROOT=""
ENGINE=""
IMAGE=""
PLATFORM=""
WORKDIR="/workspace"
NAME=""
USER_SPEC=""
# Owned at the reader, not in lint-env-knobs.allow: empty means no cap, the default an operator overrides.
: "${RUN_IN_CI_IMAGE_MEMORY:=}"
: "${RUN_IN_CI_IMAGE_CPUS:=}"
# A local copy older than this many days is pulled again before the run; 0 keeps any local copy.
: "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS:=7}"
# A cap turns a runaway build into one killed container instead of a host that swaps until it freezes.
MEMORY="${RUN_IN_CI_IMAGE_MEMORY:-}"
CPUS="${RUN_IN_CI_IMAGE_CPUS:-}"
KEEP=0
MOUNT_HUB=0
PRIVILEGED=0
VOLUMES=()
ENVS=()
CMD=()

[ "$#" -ge 1 ] || die "the repo root is required (got no arguments)"
REPO_ROOT="$(cd "$1" 2>/dev/null && pwd)" || die "repo root not found: $1"
shift

declare -A CI_IMAGE_VALUE_OPTIONS=(
  [--image]=IMAGE [--engine]=ENGINE [--platform]=PLATFORM
  [--workdir]=WORKDIR [--name]=NAME [--user]=USER_SPEC
  [--memory]=MEMORY [--cpus]=CPUS
)
while [ "$#" -gt 0 ]; do
  if [ -n "${CI_IMAGE_VALUE_OPTIONS[$1]:-}" ]; then
    [ -n "${2-}" ] || die "$1 needs a nonempty value"
    assign_cli_value_option CI_IMAGE_VALUE_OPTIONS "$1" "${2-}" "$#"
    shift 2
    continue
  fi
  case "$1" in
    --keep|--keep-container) KEEP=1; shift ;;
    --mount-hub-scripts) MOUNT_HUB=1; shift ;;
    --privileged) PRIVILEGED=1; shift ;;
    --volume)
      # No comma or second colon: both would end the name or the path inside --mount.
      [[ "${2-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*:/[^,:]*$ ]] || die "--volume needs name:/absolute/path, got \"${2-}\""
      VOLUMES+=("$2"); shift 2 ;;
    --env)
      [[ "${2-}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] || die "--env needs NAME=value, got \"${2-}\""
      ENVS+=("$2"); shift 2 ;;
    --) shift; CMD=("$@"); break ;;
    *) die "unknown argument \"$1\" (did you forget the -- before the command?)" ;;
  esac
done

[ "${#CMD[@]}" -gt 0 ] || die "no command given; everything after -- is the command"
[ -z "${MEMORY}" ] || [[ "${MEMORY}" =~ ^[1-9][0-9]*[kmgKMG]?$ ]] || die "--memory needs a size like 12g, got \"${MEMORY}\""
[ -z "${CPUS}" ] || [[ "${CPUS}" =~ ^[0-9]+(\.[0-9]+)?$ && ! "${CPUS}" =~ ^0+(\.0+)?$ ]] \
  || die "--cpus needs a positive number like 6 or 2.5, got \"${CPUS}\""
[[ "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" =~ ^[0-9]+$ ]] \
  || die "RUN_IN_CI_IMAGE_MAX_AGE_DAYS needs whole days like 7, got \"${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}\""

if [ -z "${ENGINE}" ]; then
  if command -v nerdctl >/dev/null 2>&1; then ENGINE=nerdctl; else ENGINE=docker; fi
fi
command -v "${ENGINE}" >/dev/null 2>&1 || die "${ENGINE} is not on PATH"

if [ -z "${IMAGE}" ]; then
  IMAGE="$(bash "${_SCRIPT_DIR}/ci-image-ref.sh")" || die "could not resolve the CI image reference"
fi

# engine_says <args...>: the first line of an engine query; empty when the engine cannot answer.
engine_says() { "${ENGINE}" "$@" 2>/dev/null | head -n 1 || true; }

# A rootless engine on Linux maps the host user to the container's root; any other user cannot write the checkout.
if [ -z "${USER_SPEC}" ] && [ "$(uname -s)" = Linux ] \
  && [[ "$(engine_says info --format '{{.SecurityOptions}}')" == *rootless* ]]; then
  USER_SPEC=0:0
  # As root GNU tar restores an archive's owners, and one beyond the subuid range fails the extraction.
  [[ " ${ENVS[*]%%=*} " == *" TAR_OPTIONS "* ]] || ENVS+=(TAR_OPTIONS=--no-same-owner)
fi

ON_PLATFORM=()
[ -z "${PLATFORM}" ] || ON_PLATFORM=(--platform "${PLATFORM}")

# image_age_days <created>: whole days since an engine's Created stamp; nothing when date cannot read it.
image_age_days() {
  local created_at
  created_at="$(date -d "$1" +%s 2>/dev/null)" || return 0
  echo $(( ($(date +%s) - created_at) / 86400 ))
}

# A month-old local copy reads as broken code, so every run says how old the image is.
CREATED="$(engine_says image inspect --format '{{.Created}}' "${IMAGE}")"
AGE_DAYS=""
[ -z "${CREATED}" ] || AGE_DAYS="$(image_age_days "${CREATED}")"
# A three-week-old local :latest once graded a branch with another toolchain than CI's, so a stale copy is pulled.
if [ -n "${AGE_DAYS}" ] && [ "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" -gt 0 ] && [ "${AGE_DAYS}" -gt "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" ]; then
  printf 'run-in-ci-image.sh: the local copy of %s is %s days old (over %s); pulling the current one\n' \
    "${IMAGE}" "${AGE_DAYS}" "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" >&2
  if "${ENGINE}" pull "${ON_PLATFORM[@]}" "${IMAGE}" >&2; then
    CREATED="$(engine_says image inspect --format '{{.Created}}' "${IMAGE}")"
  else
    printf 'run-in-ci-image.sh: WARNING: could not pull %s; running the %s-day-old local copy\n' "${IMAGE}" "${AGE_DAYS}" >&2
  fi
fi
if [ -n "${CREATED}" ]; then AGE="local copy created ${CREATED}"; else AGE="no local copy; the engine pulls it"; fi
LIMITS=""
[ -z "${MEMORY}" ] || LIMITS+=", memory ${MEMORY}"
[ -z "${CPUS}" ] || LIMITS+=", ${CPUS} cpus"
printf 'run-in-ci-image.sh: image %s, %s%s\n' "${IMAGE}" "${AGE}" "${LIMITS}" >&2

COMMON=("${ON_PLATFORM[@]}")
if [ "${ENGINE##*/}" = nerdctl ]; then COMMON+=(--security-opt apparmor=unconfined); fi

# hand_volumes_to <user>: a new named volume is root's, so a run under another user could not write its cache.
hand_volumes_to() {
  local volume
  for volume in "${VOLUMES[@]}"; do
    "${ENGINE}" run --rm "${COMMON[@]}" --user 0:0 --mount "type=volume,source=${volume%%:*},target=${volume#*:}" \
      "${IMAGE}" chown "$1" "${volume#*:}" >&2 || die "could not hand volume ${volume%%:*} to user $1"
  done
}
RUN_USER="${USER_SPEC}"
if [ "${#VOLUMES[@]}" -gt 0 ] && [ -z "${RUN_USER}" ]; then
  # The image's own user is known only from a local copy.
  [ -n "${CREATED}" ] || "${ENGINE}" pull "${ON_PLATFORM[@]}" "${IMAGE}" >&2 || die "could not pull ${IMAGE}"
  RUN_USER="$(engine_says image inspect --format '{{.Config.User}}' "${IMAGE}")"
fi
case "${RUN_USER}" in
  ''|0|0:*|root|root:*) ;;
  *) hand_volumes_to "${RUN_USER}" ;;
esac

ARGS=(run --rm)
[ "${KEEP}" -eq 0 ] || ARGS=(run)
ARGS+=("${COMMON[@]}")
[ -z "${NAME}" ] || ARGS+=(--name "${NAME}")
[ -z "${USER_SPEC}" ] || ARGS+=(--user "${USER_SPEC}")
[ "${PRIVILEGED}" -eq 0 ] || ARGS+=(--privileged)
# The swap limit equals the memory limit, so the container is killed at the cap rather than swapping past it.
[ -z "${MEMORY}" ] || ARGS+=(--memory "${MEMORY}" --memory-swap "${MEMORY}")
[ -z "${CPUS}" ] || ARGS+=(--cpus "${CPUS}")
for volume in "${VOLUMES[@]}"; do ARGS+=(--mount "type=volume,source=${volume%%:*},target=${volume#*:}"); done
for pair in "${ENVS[@]}"; do ARGS+=(-e "${pair}"); done
ARGS+=(-v "${REPO_ROOT}:/workspace" -w "${WORKDIR}")
if [ "${MOUNT_HUB}" -eq 1 ]; then
  ARGS+=(-v "$(cd "${_SCRIPT_DIR}/../.." && pwd):/opt/kataglyphis-scripts:ro")
fi
ARGS+=("${IMAGE}" bash -lc "git config --global --add safe.directory /workspace >/dev/null 2>&1 || true; $(printf '%q ' "${CMD[@]}")")

# From Git Bash, MSYS would rewrite every -v/-w path into a Windows one.
MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' exec "${ENGINE}" "${ARGS[@]}"
