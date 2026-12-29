#!/usr/bin/env bash
# run-in-ci-image.sh <repo-root> [options] -- <cmd...> in the CI image. See docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
set -euo pipefail

_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=linux/scripts/lib/cli-value-options.sh
source "${_SCRIPT_DIR}/lib/cli-value-options.sh"
# shellcheck source=linux/scripts/01-core/sccache-s3-level.sh
source "${_SCRIPT_DIR}/01-core/sccache-s3-level.sh"
# shellcheck source=linux/scripts/lib/git-hooks-check.sh
source "${_SCRIPT_DIR}/lib/git-hooks-check.sh"
# shellcheck source=linux/scripts/lib/clone-eol.sh
source "${_SCRIPT_DIR}/lib/clone-eol.sh"
# shellcheck source=linux/scripts/01-core/disk-guard.sh
source "${_SCRIPT_DIR}/01-core/disk-guard.sh"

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
# Below this much room on the Windows drive under WSL no container starts; 0 turns the check off.
: "${RUN_IN_CI_IMAGE_MIN_HOST_FREE_GB:=50}"
# A cap turns a runaway build into one killed container instead of a host that swaps until it freezes.
MEMORY="${RUN_IN_CI_IMAGE_MEMORY:-}"
CPUS="${RUN_IN_CI_IMAGE_CPUS:-}"
KEEP=0
MOUNT_HUB=0
PRIVILEGED=0
VOLUMES=()
ENVS=()
SECRET_FILE=""
NO_S3_LEVEL=0
NO_SCCACHE_VOLUME=0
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
    --no-s3-level) NO_S3_LEVEL=1; shift ;;
    --no-sccache-volume) NO_SCCACHE_VOLUME=1; shift ;;
    --) shift; CMD=("$@"); break ;;
    *) die "unknown argument \"$1\" (did you forget the -- before the command?)" ;;
  esac
done

[ "${#CMD[@]}" -gt 0 ] || die "no command given; everything after -- is the command"
HOOKS_FIX="$(git_hooks_fix "${REPO_ROOT}" "${_SCRIPT_DIR}/../..")"
if [ -n "${HOOKS_FIX}" ]; then
  # The hub's clone refuses, since agents commit from it; a consumer keeps the warning its own gates print.
  [ "$(cd "${_SCRIPT_DIR}/../.." && pwd -P)" != "$(cd "${REPO_ROOT}" && pwd -P)" ] \
    || die "no git hooks in ${REPO_ROOT}, so its commits and pushes run no gate; install them: ${HOOKS_FIX}"
  printf 'run-in-ci-image.sh: WARNING: no git hooks in %s, so its commits and pushes run no gate; install them: %s\n' \
    "${REPO_ROOT}" "${HOOKS_FIX}" >&2
fi
[ -z "${SECRET_FILE}" ] || [ "${NO_S3_LEVEL}" -eq 0 ] || die "--secret-file and --no-s3-level contradict each other; pass one"
# has_env <NAME>: 0 when the caller passed NAME with --env, whose value then wins over a default; 1 is an answer, not a failure.
has_env() { [[ " ${ENVS[*]%%=*} " == *" $1 "* ]] || return 1; }
# The consumers' build scripts refuse a host run and look for this to know they are in the container.
has_env KATAGLYPHIS_IN_CONTAINER || ENVS+=(KATAGLYPHIS_IN_CONTAINER=1)
[ -z "${MEMORY}" ] || [[ "${MEMORY}" =~ ^[1-9][0-9]*[kmgKMG]?$ ]] || die "--memory needs a size like 12g, got \"${MEMORY}\""
[ -z "${CPUS}" ] || [[ "${CPUS}" =~ ^[0-9]+(\.[0-9]+)?$ && ! "${CPUS}" =~ ^0+(\.0+)?$ ]] \
  || die "--cpus needs a positive number like 6 or 2.5, got \"${CPUS}\""
[[ "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" =~ ^[0-9]+$ ]] \
  || die "RUN_IN_CI_IMAGE_MAX_AGE_DAYS needs whole days like 7, got \"${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}\""
[[ "${RUN_IN_CI_IMAGE_MIN_HOST_FREE_GB}" =~ ^[0-9]+$ ]] \
  || die "RUN_IN_CI_IMAGE_MIN_HOST_FREE_GB needs whole GB like 50, got \"${RUN_IN_CI_IMAGE_MIN_HOST_FREE_GB}\""
_disk_guard_host_floor "${RUN_IN_CI_IMAGE_MIN_HOST_FREE_GB}" "this container run" || exit 3

# host_kind: windows (Git Bash, MSYS, Cygwin), wsl (a WSL distro) or linux; uname -s, then uname -r for WSL.
host_kind() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) echo windows ;;
    Linux) case "$(uname -r)" in *[Mm]icrosoft*) echo wsl ;; *) echo linux ;; esac ;;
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
# Only a Windows-drive clone can be a core.autocrlf=true checkout, and the container would grade its CRLF bytes.
if [ -n "$(win_path "${REPO_ROOT}")" ] && EOL_WARNING="$(clone_eol_crlf "${REPO_ROOT}")"; then
  printf 'run-in-ci-image.sh: WARNING: %s\n' "${EOL_WARNING}" >&2
fi
ENGINE_CMD=()
# answers <engine> <query...>: 0 when the engine is on PATH and answers the query; 1 is an answer, not a failure.
answers() { command -v "$1" >/dev/null 2>&1 || return 1; MSYS_NO_PATHCONV=1 "$@" >/dev/null 2>&1; }
# A Windows host runs Linux images in WSL containers; see docs/linux-containers-on-windows.md.
if [ -z "${ENGINE}" ] && [ "${HOST_KIND}" != linux ]; then
  # A distro's own engine mounts its ext4 checkouts and passes the S3 key file, which wslc cannot.
  if [ "${HOST_KIND}" = wsl ] && answers nerdctl info; then
    ENGINE=nerdctl
  elif [ "${HOST_KIND}" = wsl ] && answers docker info; then
    ENGINE=docker
  elif answers wslc.exe --version; then
    ENGINE=wslc.exe
  fi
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
# Off unless asked: CI has no S3 level, and a server the runner starts changes what a test sees. docs/sccache-standard.md#local-container-runs
S3_KEY_FILE="$(sccache_s3_host_key_file)"
if [ -n "${SECRET_FILE}" ]; then
  S3_LEVEL="on (--secret-file ${SECRET_FILE})"
elif [ "${NO_S3_LEVEL}" -eq 1 ]; then
  S3_LEVEL="off (--no-s3-level)"
elif [ -z "${KATAGLYPHIS_SCCACHE_S3:-}" ]; then
  S3_LEVEL="off (as in CI; KATAGLYPHIS_SCCACHE_S3=on mounts the host key file)"
elif [[ "${KATAGLYPHIS_SCCACHE_S3}" =~ ^(0|off|false|no)$ ]]; then
  S3_LEVEL="off (KATAGLYPHIS_SCCACHE_S3=${KATAGLYPHIS_SCCACHE_S3})"
elif [ ! -e "${S3_KEY_FILE}" ]; then
  S3_LEVEL="off (no key file at ${S3_KEY_FILE})"
elif [ "${WSLC}" -eq 1 ]; then
  # wslc takes no --secret-file, so an asked-for level must not fail every run there.
  S3_LEVEL="off (wslc cannot pass ${S3_KEY_FILE}; run from a Linux host for the S3 level)"
else
  [ -f "${S3_KEY_FILE}" ] || die "the sccache S3 key file ${S3_KEY_FILE} is not a regular file (--no-s3-level runs without the S3 level)"
  [ "$(stat -c '%a' "${S3_KEY_FILE}")" = 600 ] \
    || die "the sccache S3 key file ${S3_KEY_FILE} must be mode 600 (chmod 600 it; --no-s3-level runs without the S3 level)"
  SECRET_FILE="${S3_KEY_FILE}"
  S3_LEVEL="on (key file ${S3_KEY_FILE})"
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
ROOTLESS=0
if [ -z "${USER_SPEC}" ] && [ "$(uname -s)" = Linux ] \
  && [[ "$(engine_says info --format '{{.SecurityOptions}}')" == *rootless* ]]; then
  ROOTLESS=1
  USER_SPEC=0:0
fi

ON_PLATFORM=()
[ -z "${PLATFORM}" ] || ON_PLATFORM=(--platform "${PLATFORM}")

# image_age_days <created>: whole days since an engine's Created stamp; nothing when date cannot read it.
image_age_days() {
  local created_at
  created_at="$(date -d "$1" +%s 2>/dev/null)" || return 0
  echo $(( ($(date +%s) - created_at) / 86400 ))
}

# image_digest: the local copy's manifest digest (nerdctl), else its repo digest (docker); empty without a local copy.
image_digest() {
  [ "${WSLC}" -eq 0 ] || return 0
  local digest
  digest="$(engine_says image inspect --mode native --format '{{.ManifestDesc.Digest}}' "${IMAGE}")"
  [[ "${digest}" == sha256:* ]] || digest="$(engine_says image inspect --format '{{index .RepoDigests 0}}' "${IMAGE}")"
  [[ "${digest}" == *sha256:* ]] && printf '%s\n' "sha256:${digest##*sha256:}"
  return 0
}

# registry_digests: every digest the registry's manifest for the tag names; empty when the engine cannot ask.
registry_digests() {
  [ "${WSLC}" -eq 0 ] || return 0
  engine manifest inspect "${IMAGE}" 2>/dev/null | grep -o 'sha256:[0-9a-f]\{64\}' || true
}

# pull_image <why>: pulls the tag, or warns and keeps the local copy, so an offline host still runs.
pull_image() {
  printf 'run-in-ci-image.sh: %s; pulling the current one\n' "$1" >&2
  if engine pull "${ON_PLATFORM[@]}" "${IMAGE}" >&2; then
    CREATED="$(image_field Created)"
  else
    printf 'run-in-ci-image.sh: WARNING: could not pull %s; running the %slocal copy\n' "${IMAGE}" "${AGE_DAYS:+${AGE_DAYS}-day-old }" >&2
  fi
}

# A month-old local copy reads as broken code, so every run says how old the image is.
CREATED="$(image_field Created)"
AGE_DAYS=""
[ -z "${CREATED}" ] || AGE_DAYS="$(image_age_days "${CREATED}")"
LOCAL_DIGEST="$(image_digest)"
REGISTRY_DIGESTS=""
[ "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" -eq 0 ] || REGISTRY_DIGESTS="$(registry_digests)"
# CI pulls the tag on every run, so a local copy the registry's manifest no longer names is pulled.
if [ -n "${REGISTRY_DIGESTS}" ] && [ -n "${LOCAL_DIGEST}" ]; then
  grep -qxF "${LOCAL_DIGEST}" <<<"${REGISTRY_DIGESTS}" \
    || pull_image "the registry's ${IMAGE} no longer names the local copy ${LOCAL_DIGEST}"
# Without a registry answer, a three-week-old local :latest once graded a branch with another toolchain than CI's.
elif [ -n "${AGE_DAYS}" ] && [ "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" -gt 0 ] && [ "${AGE_DAYS}" -gt "${RUN_IN_CI_IMAGE_MAX_AGE_DAYS}" ]; then
  pull_image "the local copy of ${IMAGE} is ${AGE_DAYS} days old (over ${RUN_IN_CI_IMAGE_MAX_AGE_DAYS})"
fi
LOCAL_DIGEST="$(image_digest)"
if [ -n "${CREATED}" ]; then AGE="local copy created ${CREATED}"; else AGE="no local copy; the engine pulls it"; fi
[ -z "${LOCAL_DIGEST}" ] || AGE+=", digest ${LOCAL_DIGEST}"
LIMITS=""
[ -z "${MEMORY}" ] || LIMITS+=", memory ${MEMORY}"
[ -z "${CPUS}" ] || LIMITS+=", ${CPUS} cpus"
printf 'run-in-ci-image.sh: image %s, %s%s\n' "${IMAGE}" "${AGE}" "${LIMITS}" >&2

# CI runs as the image's user, and a test of a refusal only refuses for a user that is not root: docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image
CI_USER=""
CHECKOUT_MOUNT=/workspace
# image_user: the image's own user, which only a local copy names.
image_user() {
  [ -n "${CREATED}" ] || engine pull "${ON_PLATFORM[@]}" "${IMAGE}" >&2 || die "could not pull ${IMAGE}"
  image_field Config.User
}
if [ "${ROOTLESS}" -eq 1 ]; then
  CI_USER="$(image_user)"
  case "${CI_USER}" in ''|0|0:*|root|root:*) CI_USER="" ;; esac
fi
if [ -n "${CI_USER}" ]; then
  # Only the container's root can write the bind mount, so the run works on a copy owned by the image's user.
  CHECKOUT_MOUNT=/host-checkout
  printf 'run-in-ci-image.sh: user %s, as in CI; the checkout is copied in and the files the run writes are copied back (deletions are not)\n' "${CI_USER}" >&2
elif [ "${ROOTLESS}" -eq 1 ]; then
  # As root GNU tar restores an archive's owners, and one beyond the subuid range fails the extraction.
  has_env TAR_OPTIONS || ENVS+=(TAR_OPTIONS=--no-same-owner)
fi

SCCACHE_DISK_DIR=/var/cache/sccache
for pair in "${ENVS[@]}"; do [[ "${pair}" != SCCACHE_DIR=* ]] || SCCACHE_DISK_DIR="${pair#SCCACHE_DIR=}"; done
DISK_LEVEL="${SCCACHE_DISK_DIR} in the container, gone after the run"
for volume in "${VOLUMES[@]}"; do
  case "${SCCACHE_DISK_DIR}/" in "${volume#*:}"/*) DISK_LEVEL="volume ${volume%%:*} at ${volume#*:}" ;; esac
done
# A disk level that dies with the container caches nothing between runs, so every caller would mount the same volume.
SCCACHE_VOLUME=""
if [ "${NO_SCCACHE_VOLUME}" -eq 1 ]; then
  DISK_LEVEL+=" (--no-sccache-volume)"
elif [[ "${DISK_LEVEL}" != volume\ * ]]; then
  SCCACHE_VOLUME="$(basename "${REPO_ROOT}")"
  SCCACHE_VOLUME="${SCCACHE_VOLUME,,}"
  SCCACHE_VOLUME="${SCCACHE_VOLUME//[^a-z0-9_.-]/-}"
  SCCACHE_VOLUME="${SCCACHE_VOLUME#"${SCCACHE_VOLUME%%[a-z0-9]*}"}"
  SCCACHE_VOLUME="${SCCACHE_VOLUME:-repo}-sccache"
  DISK_LEVEL="volume ${SCCACHE_VOLUME} at ${SCCACHE_DISK_DIR} (default)"
fi
if has_env RUSTC_WRAPPER; then RUSTC_WRAPPER_SAYS="the caller's"; else RUSTC_WRAPPER_SAYS="the guarded launcher, resolved in the container"; fi
IN_CONTAINER_SAYS="$(printf '%s\n' "${ENVS[@]}" | sed -n 's/^KATAGLYPHIS_IN_CONTAINER=//p' | tail -n 1)"
# One line names every cache default, so a log shows whether the cache outlived the run and reached the bucket.
printf 'run-in-ci-image.sh: sccache: disk level %s, S3 level %s, RUSTC_WRAPPER %s; KATAGLYPHIS_IN_CONTAINER=%s\n' \
  "${DISK_LEVEL}" "${S3_LEVEL}" "${RUSTC_WRAPPER_SAYS}" "${IN_CONTAINER_SAYS}" >&2

COMMON=("${ON_PLATFORM[@]}")
if [ "${ENGINE##*/}" = nerdctl ]; then COMMON+=(--security-opt apparmor=unconfined); fi

# Earlier root runs leave root-owned entries in a volume, so the whole tree is handed over but only what is not owned yet is changed; a user without a group gets its primary one, or 0 as the engine does.
HAND_OVER_SCRIPT='u="${1%%:*}" g="${1#*:}"; [ "$g" != "$1" ] || g="$(id -g "$u" 2>/dev/null)" || g=0; find "$2" \( ! -user "$u" -o ! -group "$g" \) -exec chown -h "$u:$g" {} +'
# hand_volumes_to <user[:group]>: hands every named volume's whole tree to the run's user and group.
hand_volumes_to() {
  local volume
  for volume in "${VOLUMES[@]}"; do
    engine run --rm "${COMMON[@]}" --user 0:0 --mount "type=volume,source=${volume%%:*},target=${volume#*:}" \
      "${IMAGE}" sh -c "${HAND_OVER_SCRIPT}" sh "$1" "${volume#*:}" >&2 || die "could not hand volume ${volume%%:*} to user $1"
  done
}
RUN_USER="${CI_USER:-${USER_SPEC}}"
if [ "${#VOLUMES[@]}" -gt 0 ] && [ -z "${RUN_USER}" ]; then
  RUN_USER="$(image_user)"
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
# Not handed to the run's user: the images make SCCACHE_DIR world-writable, and a new volume copies that mode.
[ -z "${SCCACHE_VOLUME}" ] || ARGS+=(--mount "type=volume,source=${SCCACHE_VOLUME},target=${SCCACHE_DISK_DIR}")
for pair in "${ENVS[@]}"; do ARGS+=(-e "${pair}"); done
ARGS+=(-v "${REPO_ROOT}:${CHECKOUT_MOUNT}" -w "${WORKDIR}")
if [ "${MOUNT_HUB}" -eq 1 ]; then
  HUB_ROOT="$(cd "${_SCRIPT_DIR}/../.." && pwd)"
  [ "${WSLC}" -eq 0 ] || HUB_ROOT="$(win_path "${HUB_ROOT}")"
  ARGS+=(-v "${HUB_ROOT}:/opt/kataglyphis-scripts:ro")
fi
# An engine that cannot see the checkout binds an empty directory without an error; stop there instead of testing nothing.
# shellcheck disable=SC2016 # it expands in the container's bash, not here.
EMPTY_CHECK='[ -n "$(ls -A '"${CHECKOUT_MOUNT}"' 2>/dev/null)" ] || { echo "run-in-ci-image.sh: '"${CHECKOUT_MOUNT}"' is empty in the container: the engine mounted no checkout" >&2; exit 2; }'
# Every directory: a Windows-drive mount is root-owned to uid 1001, submodules too; the config dies with the container.
WRAP_OPEN=""
WRAP_CLOSE=""
if ! has_env RUSTC_WRAPPER; then
  # The image's copy first, else the checkout's hub; cc-rs ignores a wrapper not named sccache, so its C stays direct.
  # shellcheck disable=SC2016 # expands in the container's bash, not here.
  WRAP_OPEN='for __rw in /opt/scripts/core/sccache-launcher.sh /workspace/third_party/ANTfrastructure/linux/scripts/01-core/sccache-launcher.sh; do [ -x "${__rw}" ] && { export RUSTC_WRAPPER="${__rw}"; break; }; done; if [ -n "${RUSTC_WRAPPER:-}" ]; then echo "run-in-ci-image.sh: RUSTC_WRAPPER=${RUSTC_WRAPPER}" >&2; else echo "run-in-ci-image.sh: RUSTC_WRAPPER stays empty: no guarded launcher in the image or the checkout" >&2; fi; '
fi
if [ -n "${SECRET_FILE}" ]; then
  ARGS+=(--mount "type=bind,source=${SECRET_FILE},target=/run/secrets/sccache_s3,readonly")
  # A server the first compile autostarts has no S3 level, and the drain would fail the run for it.
  # shellcheck disable=SC2016 # expands in the container's bash, not here.
  WRAP_OPEN+='if command -v sccache >/dev/null 2>&1; then export SCCACHE_SERVER_UDS="${SCCACHE_SERVER_UDS:-/tmp/sccache-$(id -u).sock}"; source /opt/scripts/core/sccache-s3-level.sh && sccache_start_server; fi; '
  # The subshell keeps an exit from skipping the S3 drain; a failed drain fails the run.
  WRAP_OPEN+='( '
  # shellcheck disable=SC2016 # expands in the container's bash, not here.
  WRAP_CLOSE=' ); __run_rc=$?; bash /opt/scripts/core/sccache-s3-level.sh drain; __drain_rc=$?; [ "${__run_rc}" -eq 0 ] || exit "${__run_rc}"; exit "${__drain_rc}"'
fi
# HOME may name a directory the image lacks (--env HOME=/tmp/home); git writes no config into a missing one.
INNER="{ mkdir -p \"\${HOME}\" && git config --global --add safe.directory '*'; } >/dev/null 2>&1 || true; ${WRAP_OPEN}$(printf '%q ' "${CMD[@]}")${WRAP_CLOSE}"
if [ -z "${CI_USER}" ]; then
  ARGS+=("${IMAGE}" bash -lc "${EMPTY_CHECK}; ${INNER}")
else
  # What is in a volume stays there, as on a bind mount: a cargo target/ would cost tens of GB in each direction.
  VOLUME_EXCLUDES=()
  for volume in "${VOLUMES[@]}"; do
    volume="${volume%/}"
    case "${volume#*:}" in /workspace/?*) VOLUME_EXCLUDES+=("--exclude=./${volume#*:/workspace/}") ;; esac
  done
  # ctime also finds a file whose old mtime a tool restored; posix keeps an mtime's nanoseconds; tar's exit 1 only says a file changed meanwhile.
  # shellcheck disable=SC2016 # expands in the container's bash, not here.
  COPY_RUN='u="$1"; cmd="$2"; shift 2; g="$(id -g "$u")" && h="$(getent passwd "$u" | cut -d: -f6)" || { echo "run-in-ci-image.sh: the image has no user $u" >&2; exit 2; }
(set -o pipefail; tar -C /host-checkout --format=posix --anchored --no-wildcards "$@" -cf - . | tar -C /workspace -xpf -) || [ "$?" -eq 1 ] && chown -R "$u:$g" /workspace || { echo "run-in-ci-image.sh: could not copy the checkout for $u" >&2; exit 2; }
if [ -e /run/secrets/sccache_s3 ]; then install -m 600 -o "$u" -g "$g" /run/secrets/sccache_s3 /tmp/sccache_s3 && export SCCACHE_S3_SECRET_FILE=/tmp/sccache_s3 || exit 2; fi
touch /tmp/run-in-ci-image.copied
HOME="$h" setpriv --reuid="$u" --regid="$g" --init-groups bash -lc "$cmd"; rc=$?
(cd /workspace && find . -cnewer /tmp/run-in-ci-image.copied ! -type d -print0 | tar --anchored --no-wildcards "$@" --null -T - -cf - | tar -C /host-checkout -xf - --no-same-owner) \
  || { echo "run-in-ci-image.sh: could not copy the run'"'"'s files back to the checkout" >&2; [ "$rc" -ne 0 ] || rc=2; }
exit "$rc"'
  ARGS+=("${IMAGE}" bash -c "${EMPTY_CHECK}; ${COPY_RUN}" run-in-ci-image "${CI_USER}" "${INNER}" "${VOLUME_EXCLUDES[@]}")
fi

exec_engine() { MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' exec "${ENGINE_CMD[@]}" "$@"; }
exec_engine "${ARGS[@]}"
