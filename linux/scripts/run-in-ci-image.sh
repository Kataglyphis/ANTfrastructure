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
SECRET_FILE=""
CMD=()

[ "$#" -ge 1 ] || die "the repo root is required (got no arguments)"
REPO_ROOT="$(cd "$1" 2>/dev/null && pwd)" || die "repo root not found: $1"
# A linked worktree's .git names its gitdir by a host path the container cannot open, so every git gate would fail.
if [ -f "${REPO_ROOT}/.git" ] && grep -q '^gitdir: .*/worktrees/' "${REPO_ROOT}/.git"; then
  die "${REPO_ROOT} is a linked git worktree, whose gitdir the container cannot reach; run from a clone"
fi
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
    --secret-file)
      # The sccache S3 key file, mounted read-only at /run/secrets/sccache_s3, where the image's compile launcher looks.
      [ -f "${2-}" ] || die "--secret-file needs an existing file, got \"${2-}\""
      [ "$(stat -c '%a' "$2")" = 600 ] || die "--secret-file $2 must be mode 600 (chmod 600 it)"
      SECRET_FILE="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift 2 ;;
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

# host_kind: windows (Git Bash, MSYS, Cygwin), wsl (a WSL distro) or linux; uname -s, then /proc/version for WSL.
host_kind() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) echo windows ;;
    Linux) if grep -qi microsoft /proc/version 2>/dev/null; then echo wsl; else echo linux; fi ;;
    *) echo other ;;
  esac
}

# win_path <path>: the C:/... form wslc binds for a host path; empty when the path is on no Windows drive.
win_path() {
  local path="$1"
  case "${HOST_KIND}" in
    windows) path="$(cygpath -m "${path}")" ;;
    wsl) path="$(wslpath -m "${path}" 2>/dev/null)" || return 0 ;;
  esac
  case "${path}" in [A-Za-z]:/*) printf '%s\n' "${path}" ;; esac
}

HOST_KIND="$(host_kind)"
ENGINE_CMD=()
# A Windows host runs Linux images in WSL containers; see docs/linux-containers-on-windows.md.
if [ -z "${ENGINE}" ] && [ "${HOST_KIND}" != linux ] && command -v wslc.exe >/dev/null 2>&1 \
  && MSYS_NO_PATHCONV=1 wslc.exe --version >/dev/null 2>&1; then
  ENGINE=wslc.exe
fi
WSLC=0
case "${ENGINE##*/}" in wslc|wslc.exe) WSLC=1 ;; esac
if [ "${WSLC}" -eq 1 ]; then
  WIN_ROOT="$(win_path "${REPO_ROOT}")"
  [ -n "${WIN_ROOT}" ] || die "${REPO_ROOT} is not on a Windows drive, so wslc cannot mount it; move the checkout to C: or pass --engine"
  REPO_ROOT="${WIN_ROOT}"
  # wslc rejects these flags, and dropping one would run another container than the one asked for.
  [ -z "${PLATFORM}" ] || die "wslc has no --platform; run ${PLATFORM} on a Linux host"
  [ "${PRIVILEGED}" -eq 0 ] || die "wslc has no --privileged; run this lane on a Linux host"
  [ -z "${SECRET_FILE}" ] || die "--secret-file is not passed through wslc; run from a Linux host"
fi
if [ -z "${ENGINE}" ]; then
  if command -v nerdctl >/dev/null 2>&1; then ENGINE=nerdctl; else ENGINE=docker; fi
fi
if [ "${#ENGINE_CMD[@]}" -eq 0 ]; then
  command -v "${ENGINE}" >/dev/null 2>&1 || die "${ENGINE} is not on PATH"
  ENGINE_CMD=("${ENGINE}")
fi
# engine <args...>: the chosen engine, with MSYS's path rewriting off so -v and -w paths arrive as written.
engine() { MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "${ENGINE_CMD[@]}" "$@"; }

if [ -z "${IMAGE}" ]; then
  IMAGE="$(bash "${_SCRIPT_DIR}/ci-image-ref.sh")" || die "could not resolve the CI image reference"
fi

# engine_says <args...>: the first line of an engine query; empty when the engine cannot answer.
engine_says() { engine "$@" 2>/dev/null | head -n 1 || true; }

# image_field <Created|Config.User>: one field of the local image; empty without a local copy.
image_field() {
  if [ "${WSLC}" -eq 0 ]; then engine_says image inspect --format "{{.$1}}" "${IMAGE}"; return; fi
  # wslc prints JSON only; its image JSON names User once, inside Config.
  engine image inspect --format json "${IMAGE}" 2>/dev/null | grep -o "\"${1#Config.}\":\"[^\"]*\"" | head -n 1 | cut -d'"' -f4 || true
}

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
CREATED="$(image_field Created)"
AGE_DAYS=""
[ -z "${CREATED}" ] || AGE_DAYS="$(image_age_days "${CREATED}")"
# A three-week-old local :latest once graded a branch with another toolchain than CI's, so a stale copy is pulled.
if [ -n "${AGE_DAYS}" ] && [ "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" -gt 0 ] && [ "${AGE_DAYS}" -gt "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" ]; then
  printf 'run-in-ci-image.sh: the local copy of %s is %s days old (over %s); pulling the current one\n' \
    "${IMAGE}" "${AGE_DAYS}" "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" >&2
  if engine pull "${ON_PLATFORM[@]}" "${IMAGE}" >&2; then
    CREATED="$(image_field Created)"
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
    engine run --rm "${COMMON[@]}" --user 0:0 --mount "type=volume,source=${volume%%:*},target=${volume#*:}" \
      "${IMAGE}" chown "$1" "${volume#*:}" >&2 || die "could not hand volume ${volume%%:*} to user $1"
  done
}
RUN_USER="${USER_SPEC}"
if [ "${#VOLUMES[@]}" -gt 0 ] && [ -z "${RUN_USER}" ]; then
  # The image's own user is known only from a local copy.
  [ -n "${CREATED}" ] || engine pull "${ON_PLATFORM[@]}" "${IMAGE}" >&2 || die "could not pull ${IMAGE}"
  RUN_USER="$(image_field Config.User)"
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
# Swap equals memory, so the cap kills rather than swaps; wslc has no --memory-swap and sets no swap.
if [ -n "${MEMORY}" ]; then
  ARGS+=(--memory "${MEMORY}")
  [ "${WSLC}" -eq 1 ] || ARGS+=(--memory-swap "${MEMORY}")
fi
[ -z "${CPUS}" ] || ARGS+=(--cpus "${CPUS}")
for volume in "${VOLUMES[@]}"; do ARGS+=(--mount "type=volume,source=${volume%%:*},target=${volume#*:}"); done
for pair in "${ENVS[@]}"; do ARGS+=(-e "${pair}"); done
ARGS+=(-v "${REPO_ROOT}:/workspace" -w "${WORKDIR}")
if [ "${MOUNT_HUB}" -eq 1 ]; then
  HUB_ROOT="$(cd "${_SCRIPT_DIR}/../.." && pwd)"
  [ "${WSLC}" -eq 0 ] || HUB_ROOT="$(win_path "${HUB_ROOT}")"
  ARGS+=(-v "${HUB_ROOT}:/opt/kataglyphis-scripts:ro")
fi
# An engine that cannot see the checkout binds an empty directory without an error; stop there instead of testing nothing.
# shellcheck disable=SC2016 # it expands in the container's bash, not here.
EMPTY_CHECK='[ -n "$(ls -A /workspace 2>/dev/null)" ] || { echo "run-in-ci-image.sh: /workspace is empty in the container: the engine mounted no checkout" >&2; exit 2; }'
# Every directory: a Windows-drive mount is root-owned to uid 1001, submodules too; the config dies with the container.
WRAP_OPEN=""
WRAP_CLOSE=""
if [ -n "${SECRET_FILE}" ]; then
  ARGS+=(--mount "type=bind,source=${SECRET_FILE},target=/run/secrets/sccache_s3,readonly")
  # The subshell keeps an exit from skipping the S3 drain; a failed drain fails the run.
  # shellcheck disable=SC2016 # expands in the container's bash, not here.
  WRAP_OPEN='( '
  # shellcheck disable=SC2016 # expands in the container's bash, not here.
  WRAP_CLOSE=' ); __run_rc=$?; bash /opt/scripts/core/sccache-s3-level.sh drain; __drain_rc=$?; [ "${__run_rc}" -eq 0 ] || exit "${__run_rc}"; exit "${__drain_rc}"'
fi
ARGS+=("${IMAGE}" bash -lc "${EMPTY_CHECK}; git config --global --add safe.directory '*' >/dev/null 2>&1 || true; ${WRAP_OPEN}$(printf '%q ' "${CMD[@]}")${WRAP_CLOSE}")

exec_engine() { MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' exec "${ENGINE_CMD[@]}" "$@"; }
exec_engine "${ARGS[@]}"
