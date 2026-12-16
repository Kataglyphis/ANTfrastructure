#!/usr/bin/env bash
# A clone gets no core.hooksPath, so its commits and pushes run no gate until someone installs the hooks.
# shellcheck source=log-bootstrap.sh
source "${BASH_SOURCE[0]%/*}/log-bootstrap.sh" || return

# _git_hooks_under <root> <path>: a relative core.hooksPath or git dir is read from the work tree.
_git_hooks_under() {
  case "$2" in /*|[A-Za-z]:*) printf '%s\n' "$2" ;; *) printf '%s/%s\n' "$1" "$2" ;; esac
}

# _git_hooks_dir <root>: the directory git runs root's hooks from.
_git_hooks_dir() {
  local set_to
  set_to="$(git -C "$1" config --get core.hooksPath 2>/dev/null)"
  [ -n "${set_to}" ] || set_to="$(git -C "$1" rev-parse --git-common-dir)/hooks"
  _git_hooks_under "$1" "${set_to}"
}

# _git_hooks_install_line <root> <hub>: the command that installs root's hooks.
_git_hooks_install_line() {
  if [ "$(cd "$2" && pwd -P)" = "$(cd "$1" && pwd -P)" ]; then
    printf 'make hooks (or: git -C %s config core.hooksPath linux/host-config/git-hooks)\n' "$1"
  elif [ -d "$1/third_party/ANTfrastructure/shared/linux/templates/git-hooks" ]; then
    printf 'git -C %s config core.hooksPath %s/third_party/ANTfrastructure/shared/linux/templates/git-hooks\n' "$1" "$(cd "$1" && pwd)"
  else
    printf '%s\n' "install the repository's git hooks (docs/adopting-in-a-new-project.md#the-git-hooks-by-reference)"
  fi
}

# git_hooks_fix <root> <hub>: prints the command that installs root's hooks; nothing when they are installed or the check does not apply.
git_hooks_fix() {
  local root="$1" top
  # CI has no hooks by design, and in the container the host-side run already checked the clone.
  [ -z "${CI:-}" ] || return 0
  [ "${KATAGLYPHIS_IN_CONTAINER:-0}" != 1 ] || return 0
  top="$(git -C "${root}" rev-parse --show-toplevel 2>/dev/null)" || return 0
  # A fixture directory inside another checkout is not that checkout.
  [ "$(cd "${top}" && pwd -P)" = "$(cd "${root}" && pwd -P)" ] || return 0
  [ ! -x "$(_git_hooks_dir "${root}")/pre-commit" ] || return 0
  _git_hooks_install_line "${root}" "$2"
}
