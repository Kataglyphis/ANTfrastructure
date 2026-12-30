#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: removes finished work clones and their own volumes: docs/automatic-reclaim.md#work-clones

# shellcheck source=../scripts/01-core/path-helpers.sh
source "${HERE}/../scripts/01-core/path-helpers.sh"

WORK_CLONES=0
CLONE_ROOTS=()
CLONE_AGE_DAYS=3
CLONE_FETCH_TIMEOUT=60
LOCAL_GIT_SECONDS=600

# 0 when it took the argument; the caller checks the values afterwards.
clone_parse_arg() {
  case "$1" in
    --work-clones) ;;
    --clone-root=?*) CLONE_ROOTS+=("${1#*=}") ;;
    --clone-age-days=*) CLONE_AGE_DAYS="${1#*=}" ;;
    --clone-fetch-timeout=*) CLONE_FETCH_TIMEOUT="${1#*=}" ;;
    *) return 1 ;;
  esac
  WORK_CLONES=1
  return 0
}

clone_args_valid() {
  _disk_guard_positive_integer "${CLONE_AGE_DAYS}" || return 1
  _disk_guard_positive_integer "${CLONE_FETCH_TIMEOUT}"
}

# One root per line: those given, or every folder in ~/.cache, whose children are the candidates.
clone_roots() {
  local dir
  if [ "${#CLONE_ROOTS[@]}" -gt 0 ]; then
    printf '%s\n' "${CLONE_ROOTS[@]}"
    return 0
  fi
  for dir in "${HOME}"/.cache/*/; do
    [ -d "${dir}" ] && printf '%s\n' "${dir%/}"
  done
  return 0
}

# 0 when the folder itself, not a link to it, lies on the disk of the home folder: no share and no other disk is ever touched.
on_home_disk() {
  if [ -L "${1%/}" ]; then return 1; fi
  if [ "$(stat -c %d "$1/.")" != "$(stat -c %d "${HOME}/.")" ]; then return 1; fi
}

# 0 when the path is ~/GitHub or inside it, symlinks resolved: the owner's own checkouts.
clone_is_protected() {
  path_under_roots keep "$(realpath -m -- "$1")" "$(realpath -m -- "${HOME}/GitHub")"
}

# The volume prefix run-in-ci-image.sh derives from a checkout's folder name.
clone_volume_slug() {
  local slug="${1##*/}"
  slug="${slug,,}"
  slug="${slug//[^a-z0-9_.-]/-}"
  slug="${slug#"${slug%%[a-z0-9]*}"}"
  printf '%s' "${slug:-repo}"
}

# Every cwd, open file, program and absolute path in the arguments of every process this user can read, one per line; a process that ends mid-scan is no error.
open_paths() {
  find /proc/[0-9]*/cwd /proc/[0-9]*/exe /proc/[0-9]*/fd -maxdepth 1 -type l -printf '%l\n' 2>/dev/null || true
  # An interpreter closes the script it runs, so only its arguments still name it.
  cat /proc/[0-9]*/cmdline 2>/dev/null | tr '\0=' '\n\n' | grep -a -e '^/' || true
}

# 0 when a listed path is the clone or lies inside it.
clone_path_in_use() {
  local path
  while IFS= read -r path; do
    if path_under_roots keep "${path}" "$1"; then return 0; fi
  done <<< "$2"
  return 1
}

# 0 when a running container mounts the clone, a path inside it, or a folder that holds it.
clone_mounted() {
  local source
  while IFS='|' read -r _ source; do
    [ -n "${source}" ] || continue
    if path_under_roots keep "${source}" "$1" || path_under_roots keep "$1" "${source}"; then return 0; fi
  done <<< "$2"
  return 1
}

# Prints why the clone holds local work, or nothing; a git command that fails counts as work.
clone_local_work() {
  local changes ahead
  changes="$(git -C "$1" --no-optional-locks status --porcelain --untracked-files=all 2>/dev/null)" || changes="git status failed"
  if [ -n "${changes}" ]; then printf 'uncommitted changes'; return 0; fi
  if git -C "$1" rev-parse -q --verify refs/stash >/dev/null 2>&1; then printf 'a stash'; return 0; fi
  ahead="$(git -C "$1" rev-list --count HEAD --branches --not --remotes 2>/dev/null)" || ahead="unknown"
  if [ "${ahead}" != 0 ]; then printf '%s unpushed commit(s)' "${ahead}"; fi
  return 0
}

# git_trees_in <folder>: every checkout in it, itself and submodules included, and every bare repository, whose branches may exist nowhere else.
git_trees_in() {
  local head
  find "$1" -name .git -prune -printf '%h\n' 2>/dev/null
  while IFS= read -r head; do
    if [ -d "${head}/objects" ]; then printf '%s\n' "${head}"; fi
  done < <(find "$1" -name .git -prune -o -type f -name HEAD -printf '%h\n' 2>/dev/null)
}

# Prints why one git tree inside the folder still holds work, or nothing: local work, or a worktree on either side of the folder's edge.
nested_repo_reason() {
  local repo="$1" folder="$2" work trees tree
  work="$(clone_local_work "${repo}")"
  if [ -n "${work}" ]; then printf '%s in %s' "${work}" "${repo}"; return 0; fi
  trees="$(git -C "${repo}" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')" || trees=""
  if [ -z "${trees}" ]; then printf 'git cannot read %s' "${repo}"; return 0; fi
  while IFS= read -r tree; do
    if ! path_under_roots keep "${tree}" "${folder}"; then printf 'a worktree outside the folder: %s' "${tree}"; return 0; fi
  done <<< "${trees}"
}

# Prints the first reason a git tree in the folder gives to keep it, or nothing.
git_work_in() {
  local repo why
  while IFS= read -r repo; do
    why="$(nested_repo_reason "${repo}" "$1")"
    if [ -n "${why}" ]; then printf '%s' "${why}"; return 0; fi
  done < <(git_trees_in "$1")
}

# The origin branch this checkout's branch pushes to; empty when HEAD is detached.
clone_origin_branch() {
  local branch upstream
  branch="$(git -C "$1" symbolic-ref -q --short HEAD 2>/dev/null)" || return 0
  upstream="$(git -C "$1" rev-parse -q --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)" || upstream=""
  case "${upstream}" in origin/?*) printf '%s' "${upstream#origin/}" ;; *) printf '%s' "${branch}" ;; esac
}

# Every local git call ends: one that hangs fails, and a failed answer keeps the folder. No repository may start its own file watcher.
git() { timeout "${LOCAL_GIT_SECONDS}" "$(type -P git)" -c core.fsmonitor=false "$@"; }

# Runs git against origin without a prompt or a hang: either counts as a failed fetch.
origin_git() {
  GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes' LOCAL_GIT_SECONDS="${CLONE_FETCH_TIMEOUT}" git "$@"
}

# 0 when HEAD is in <tip>, 2 when the fetch fails; a missing tip goes into a throwaway object store, so the clone's refs, packs and FETCH_HEAD stay as they were.
clone_head_in() {
  local clone="$1" default="$2" tip="$3" store rc=0
  if git -C "${clone}" cat-file -e "${tip}^{commit}" 2>/dev/null; then
    git -C "${clone}" merge-base --is-ancestor HEAD "${tip}" 2>/dev/null || rc=1
    return "${rc}"
  fi
  store="$(mktemp -d)"
  if ! GIT_OBJECT_DIRECTORY="${store}" GIT_ALTERNATE_OBJECT_DIRECTORIES="${clone}/.git/objects" origin_git -C "${clone}" \
       -c gc.auto=0 -c maintenance.auto=false -c fetch.writeCommitGraph=false fetch --quiet --no-tags \
       --no-write-fetch-head --no-recurse-submodules --refmap= origin "refs/heads/${default}" >/dev/null 2>&1; then
    rm -rf -- "${store}"
    return 2
  fi
  GIT_OBJECT_DIRECTORY="${store}" GIT_ALTERNATE_OBJECT_DIRECTORIES="${clone}/.git/objects" \
    git -C "${clone}" merge-base --is-ancestor HEAD "${tip}" 2>/dev/null || rc=1
  rm -rf -- "${store}"
  return "${rc}"
}

# Prints why origin lets the clone go ("merged into ..." or "... deleted on origin"), or why not and fails.
clone_done_on_origin() {
  local branch heads default tip rc=0
  branch="$(clone_origin_branch "$1")"
  heads="$(origin_git -C "$1" ls-remote --symref origin HEAD ${branch:+"refs/heads/${branch}"} 2>/dev/null)" \
    || { printf 'origin did not answer'; return 1; }
  default="$(awk '$1 == "ref:" && $3 == "HEAD" { sub("^refs/heads/", "", $2); print $2 }' <<< "${heads}")"
  tip="$(awk '$2 == "HEAD" && $1 != "ref:" { print $1 }' <<< "${heads}")"
  if [ -z "${default}" ] || [ -z "${tip}" ]; then printf 'origin names no default branch'; return 1; fi
  clone_head_in "$1" "${default}" "${tip}" || rc=$?
  case "${rc}" in
    0) printf 'merged into origin/%s' "${default}"; return 0 ;;
    2) printf 'the fetch of origin/%s failed' "${default}"; return 1 ;;
  esac
  if [ -n "${branch}" ] && ! awk '{ print $2 }' <<< "${heads}" | grep -q -F -x -e "refs/heads/${branch}"; then
    printf 'branch %s deleted on origin' "${branch}"
    return 0
  fi
  printf 'not merged into origin/%s' "${default}"
  return 1
}

# written_since <dir> <age>: prints a sign when something in it was written since, or a folder was put there since: cp -a and tar keep old write times. So does a part that cannot be read, since it may hide a fresh file.
written_since() { find "$1" \( -newermt "$2 ago" -o -type d -newerct "$2 ago" \) -print -quit 2>/dev/null || printf 'unreadable'; }

# Sets MOUNTS and OPEN_PATHS for folder_user; mounts that cannot be read keep <what>.
load_users() {
  load_mounts "$1" || return 1
  OPEN_PATHS="$(open_paths)"
}

# Prints who uses the folder now, or nothing; the step has called load_users.
folder_user() {
  if clone_path_in_use "$1" "${OPEN_PATHS}"; then printf 'a process works in it'; return 0; fi
  if clone_mounted "$1" "${MOUNTS}"; then printf 'a running container mounts it'; fi
  return 0
}

# Prints why the clone stays, or nothing; the cheap local checks run before origin is asked.
clone_keep_reason() {
  local clone="$1" work
  # Age first: every later check reads only, so none of them can make the clone look fresh.
  if [ -n "$(written_since "${clone}" "${CLONE_AGE_DAYS} days")" ]; then printf 'written within %s days' "${CLONE_AGE_DAYS}"; return 0; fi
  work="$(git_work_in "${clone}")"
  if [ -n "${work}" ]; then printf '%s' "${work}"; return 0; fi
  folder_user "${clone}"
}

# Another folder whose name maps to the same volume prefix, so the volumes are not this clone's alone.
clone_slug_shared() {
  local root dir
  while IFS= read -r root; do
    for dir in "${root}"/*/; do
      dir="${dir%/}"
      [ -d "${dir}" ] && [ "$(realpath -- "${dir}")" != "$1" ] || continue
      if [ "$(clone_volume_slug "${dir}")" = "$2" ]; then printf '%s' "${dir}"; return 0; fi
    done
  done < <(printf '%s\n' "${HOME}/GitHub"; clone_roots)
  return 1
}

# Removes <slug>-sccache and <slug>-build when no other checkout and no running container claims them.
reclaim_clone_volumes() {
  local clone="$1" volumes slug volume dir other
  volumes="$(nerdctl volume ls -q 2>/dev/null)" || { say "keeping the volumes of ${clone}: nerdctl volume ls failed"; return 0; }
  slug="$(clone_volume_slug "${clone}")"
  for volume in "${slug}-sccache" "${slug}-build"; do
    grep -q -F -x -e "${volume}" <<< "${volumes}" || continue
    if other="$(clone_slug_shared "${clone}" "${slug}")"; then
      say "keeping volume ${volume}: ${other} shares its name"
      continue
    fi
    dir="$(nerdctl volume inspect --format '{{.Mountpoint}}' "${volume}" 2>/dev/null)" || dir=""
    if [ -z "${dir}" ] || volume_in_use "${volume}" "${dir}" "${MOUNTS}"; then
      say "keeping volume ${volume}: a running container mounts it, or its folder is unknown"
      continue
    fi
    say "$([ "${DRY}" = 1 ] && printf 'would remove' || printf 'removing') volume ${volume} of work clone ${clone##*/}"
    act nerdctl volume rm "${volume}" >/dev/null || say "could not remove volume ${volume}; keeping it"
  done
}

# A partial removal keeps the volumes: what is left may still use them.
reclaim_one_clone() {
  remove_dir "work clone" "$1" "$1" "clean, pushed, unwritten for ${CLONE_AGE_DAYS}+ days, $2" || return 0
  reclaim_clone_volumes "$1"
}

reclaim_work_clones() {
  local root clone why
  [ "${WORK_CLONES}" = 1 ] || return 0
  load_users "every work clone" || return 0
  while IFS= read -r root; do
    [ -d "${root}" ] || continue
    if clone_is_protected "${root}"; then say "never touching ${root}: it is ~/GitHub or inside it"; continue; fi
    if ! on_home_disk "${root}"; then say "never touching ${root}: it is a link or on another disk"; continue; fi
    for clone in "${root}"/*/; do
      # A linked worktree's .git is a file; its owner removes it with git worktree.
      [ -d "${clone}.git" ] && [ -O "${clone}" ] || continue
      if ! on_home_disk "${clone}"; then say "never touching ${clone%/}: it is a link or on another disk"; continue; fi
      clone="$(realpath -- "${clone}")"
      why="$(clone_keep_reason "${clone}")"
      [ -z "${why}" ] || { say "keeping work clone ${clone}: ${why}"; continue; }
      if why="$(clone_done_on_origin "${clone}")"; then reclaim_one_clone "${clone}" "${why}"
      else say "keeping work clone ${clone}: ${why}"; fi
    done
  done < <(clone_roots)
}
