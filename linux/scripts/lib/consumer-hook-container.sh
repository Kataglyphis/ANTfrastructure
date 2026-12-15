#!/usr/bin/env bash
# Sourced by the consumer hooks: the container sees only the repository, so every path it gets is relative to its root.
# shellcheck source=log-bootstrap.sh
source "${BASH_SOURCE[0]%/*}/log-bootstrap.sh" || return

# <hook> <what> <path>: <path> relative to the working directory, both spelled by pwd -P; outside it, a refusal on stderr and 1.
hook_repo_relative() {
  local here dir full
  here="$(pwd -P)"
  # Native git on Windows names paths C:/..., which no Bash path starts with until pwd -P spells it.
  dir="$(cd "$(dirname "$3")" 2>/dev/null && pwd -P)" || dir="$(dirname "$3")"
  full="${dir}/${3##*/}"
  case "${full}" in
    "${here}"/*) printf '%s\n' "${full#"${here}"/}" ;;
    *)
      echo "$1: $2 at $3 is outside $(pwd), so scripts/linux/run-in-container.sh cannot reach it" >&2
      return 1 ;;
  esac
}
