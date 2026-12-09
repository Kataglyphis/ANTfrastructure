#!/usr/bin/env bash
# Sourced, sets no shell options: a moved tag must fail here, not inside the build.
acl_verify_commit() {
  local src_dir="$1" pinned="$2" head
  head="$(git -C "${src_dir}" rev-parse HEAD)" || return 1
  if [ "${head}" != "${pinned}" ]; then
    printf 'ACL checkout %s is at %s, not the pinned commit %s\n' "${src_dir}" "${head}" "${pinned}" >&2
    return 1
  fi
}
# Clones the tag through the shared helpers, then checks the commit; args: repo, dir, tag, pin.
acl_clone_pinned() {
  retry 3 10 "ACL git clone" clone_or_update_repo "$1" "$2" "$3" || return 1
  acl_verify_commit "$2" "$4"
}
# The suite runs the check as a program: bash acl-commit.sh <checkout> <commit>.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then acl_verify_commit "$@"; fi
