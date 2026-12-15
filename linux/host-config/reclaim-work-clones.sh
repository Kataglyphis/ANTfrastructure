#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: removes finished work clones and their own volumes: docs/linux-host-setup.md#b7a-automatic-reclaim

CLONE_ROOTS=()
CLONE_AGE_DAYS=3
CLONE_FETCH_TIMEOUT=60

# The owner's own checkouts; no root, rule or symlink may reach them.
clone_protected_root() { realpath -m -- "${HOME}/GitHub"; }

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

# 0 when the path is the protected root or inside it, symlinks resolved.
clone_is_protected() {
  local real protected
  real="$(realpath -m -- "$1")"
  protected="$(clone_protected_root)"
  case "${real}/" in "${protected}/"*) return 0 ;; esac
  return 1
}

# The volume prefix run-in-ci-image.sh derives from a checkout's folder name.
clone_volume_slug() {
  local slug="${1##*/}"
  slug="${slug,,}"
  slug="${slug//[^a-z0-9_.-]/-}"
  slug="${slug#"${slug%%[a-z0-9]*}"}"
  printf '%s' "${slug:-repo}"
}

# Every cwd and open file of every process this user can read, one path per line; a process that ends mid-scan is no error.
open_paths() {
  find /proc/[0-9]*/cwd /proc/[0-9]*/fd -maxdepth 1 -type l -printf '%l\n' 2>/dev/null || true
}

# 0 when a listed path is the clone or lies inside it.
clone_path_in_use() {
  local clone="$1" paths="$2" path
  while IFS= read -r path; do
    case "${path}" in "${clone}"|"${clone}"/*) return 0 ;; esac
  done <<< "${paths}"
  return 1
}

# 0 when a running container mounts the clone, a path inside it, or a folder that holds it.
clone_mounted() {
  local clone="$1" mounts="$2" source
  while IFS='|' read -r _ source; do
    [ -n "${source}" ] || continue
    case "${source}" in "${clone}"|"${clone}"/*) return 0 ;; esac
    case "${clone}" in "${source}"/*) return 0 ;; esac
  done <<< "${mounts}"
  return 1
}

# Prints why the clone holds local work, or nothing; a git command that fails counts as work.
clone_local_work() {
  local clone="$1" status count
  status="$(git -C "${clone}" --no-optional-locks status --porcelain --untracked-files=all 2>/dev/null)" \
    || { printf 'git status failed'; return 0; }
  if [ -n "${status}" ]; then printf 'uncommitted changes'; return 0; fi
  if git -C "${clone}" rev-parse -q --verify refs/stash >/dev/null 2>&1; then printf 'a stash'; return 0; fi
  count="$(git -C "${clone}" rev-list --count HEAD --branches --not --remotes 2>/dev/null)" \
    || { printf 'the push state cannot be read'; return 0; }
  if [ "${count}" != 0 ]; then printf '%s unpushed commit(s)' "${count}"; return 0; fi
  # shellcheck disable=SC2016 # expanded by git submodule foreach, inside each submodule
  count="$(git -C "${clone}" submodule --quiet foreach --recursive \
    'git rev-list --count HEAD --not --remotes' 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')" \
    || { printf 'the submodules cannot be read'; return 0; }
  if [ "${count}" != 0 ]; then printf '%s unpushed submodule commit(s)' "${count}"; fi
  return 0
}

# The origin branch this checkout's branch pushes to; empty when HEAD is detached.
clone_origin_branch() {
  local branch upstream
  branch="$(git -C "$1" symbolic-ref -q --short HEAD 2>/dev/null)" || return 0
  upstream="$(git -C "$1" rev-parse -q --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)" || upstream=""
  case "${upstream}" in origin/?*) printf '%s' "${upstream#origin/}" ;; *) printf '%s' "${branch}" ;; esac
}

# Prints why origin lets the clone go ("merged into ..." or "deleted on origin"); fails when it does not or cannot say.
clone_done_on_origin() {
  local clone="$1" branch remote default tip quarantine="" merged=1
  branch="$(clone_origin_branch "${clone}")"
  # ls-remote writes nothing into the clone; a prompt or a hang counts as a failed fetch.
  remote="$(GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes' timeout "${CLONE_FETCH_TIMEOUT}" \
    git -C "${clone}" ls-remote --symref origin HEAD ${branch:+"refs/heads/${branch}"} 2>/dev/null)" \
    || { printf 'origin did not answer'; return 2; }
  default="$(awk '$1 == "ref:" && $3 == "HEAD" { sub("^refs/heads/", "", $2); print $2 }' <<< "${remote}")"
  tip="$(awk '$2 == "HEAD" && $1 != "ref:" { print $1 }' <<< "${remote}")"
  if [ -z "${default}" ] || [ -z "${tip}" ]; then printf 'origin names no default branch'; return 2; fi
  if ! git -C "${clone}" cat-file -e "${tip}^{commit}" 2>/dev/null; then
    # A quarantined object store takes the fetched objects, so refs, FETCH_HEAD and packs in the clone stay as they were.
    quarantine="$(mktemp -d)"
    if ! GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes' GIT_OBJECT_DIRECTORY="${quarantine}" \
         GIT_ALTERNATE_OBJECT_DIRECTORIES="${clone}/.git/objects" timeout "${CLONE_FETCH_TIMEOUT}" \
         git -C "${clone}" -c gc.auto=0 -c maintenance.auto=false -c fetch.writeCommitGraph=false \
         fetch --quiet --no-tags --no-write-fetch-head --no-recurse-submodules --refmap= origin "refs/heads/${default}" \
         >/dev/null 2>&1; then
      rm -rf -- "${quarantine}"
      printf 'the fetch of origin/%s failed' "${default}"
      return 2
    fi
  fi
  if [ -n "${quarantine}" ]; then
    GIT_OBJECT_DIRECTORY="${quarantine}" GIT_ALTERNATE_OBJECT_DIRECTORIES="${clone}/.git/objects" \
      git -C "${clone}" merge-base --is-ancestor HEAD "${tip}" 2>/dev/null || merged=0
    rm -rf -- "${quarantine}"
  else
    git -C "${clone}" merge-base --is-ancestor HEAD "${tip}" 2>/dev/null || merged=0
  fi
  if [ "${merged}" = 1 ]; then printf 'merged into origin/%s' "${default}"; return 0; fi
  if [ -n "${branch}" ] && ! grep -q -F -x -e "refs/heads/${branch}" < <(awk '{ print $2 }' <<< "${remote}"); then
    printf 'branch %s deleted on origin' "${branch}"
    return 0
  fi
  printf 'not merged into origin/%s' "${default}"
  return 1
}

# Another checkout folder whose name maps to the same volume prefix, so the volumes are not this clone's alone.
clone_slug_shared() {
  local clone="$1" slug="$2" root dir
  while IFS= read -r root; do
    for dir in "${root}"/*/; do
      dir="${dir%/}"
      [ -d "${dir}" ] && [ "$(realpath -- "${dir}")" != "${clone}" ] || continue
      if [ "$(clone_volume_slug "${dir}")" = "${slug}" ]; then printf '%s' "${dir}"; return 0; fi
    done
  done < <(printf '%s\n' "${HOME}/GitHub"; clone_roots)
  return 1
}

# Removes <slug>-sccache and <slug>-build when no other checkout and no running container claims them.
reclaim_clone_volumes() {
  local clone="$1" mounts="$2" volumes slug volume dir other
  volumes="$(nerdctl volume ls -q 2>/dev/null)" || { say "keeping the volumes of ${clone}: nerdctl volume ls failed"; return 0; }
  slug="$(clone_volume_slug "${clone}")"
  for volume in "${slug}-sccache" "${slug}-build"; do
    grep -q -F -x -e "${volume}" <<< "${volumes}" || continue
    if other="$(clone_slug_shared "${clone}" "${slug}")"; then
      say "keeping volume ${volume}: ${other} shares its name"
      continue
    fi
    dir="$(nerdctl volume inspect --format '{{.Mountpoint}}' "${volume}" 2>/dev/null)" || dir=""
    if [ -z "${dir}" ] || volume_in_use "${volume}" "${dir}" "${mounts}"; then
      say "keeping volume ${volume}: a running container mounts it, or its folder is unknown"
      continue
    fi
    say "$([ "${DRY}" = 1 ] && printf 'would remove' || printf 'removing') volume ${volume} of work clone ${clone##*/}"
    act nerdctl volume rm "${volume}" >/dev/null || say "could not remove volume ${volume}; keeping it"
  done
}

reclaim_work_clones() {
  local mounts paths root clone why size
  if ! mounts="$(running_mounts)"; then
    say "keeping every work clone: the running containers' mounts cannot be read"
    return 0
  fi
  paths="$(open_paths)"
  while IFS= read -r root; do
    [ -d "${root}" ] || continue
    if clone_is_protected "${root}"; then say "never touching ${root}: it is ~/GitHub or inside it"; continue; fi
    for clone in "${root}"/*/; do
      clone="${clone%/}"
      # A linked worktree's .git is a file; its owner removes it with git worktree.
      [ -d "${clone}/.git" ] && [ -O "${clone}" ] || continue
      clone="$(realpath -- "${clone}")"
      if clone_is_protected "${clone}"; then say "never touching ${clone}: it resolves into ~/GitHub"; continue; fi
      # Age first: every later check reads only, so none of them can make the clone look fresh.
      why="$(find "${clone}" -newermt "${CLONE_AGE_DAYS} days ago" -print -quit 2>/dev/null)" || why="unreadable"
      if [ -n "${why}" ]; then say "keeping work clone ${clone}: written within ${CLONE_AGE_DAYS} days"; continue; fi
      why="$(clone_local_work "${clone}")"
      if [ -n "${why}" ]; then say "keeping work clone ${clone}: ${why}"; continue; fi
      if clone_path_in_use "${clone}" "${paths}"; then say "keeping work clone ${clone}: a process works in it"; continue; fi
      if clone_mounted "${clone}" "${mounts}"; then say "keeping work clone ${clone}: a running container mounts it"; continue; fi
      if ! why="$(clone_done_on_origin "${clone}")"; then say "keeping work clone ${clone}: ${why}"; continue; fi
      size="$(du -sh -- "${clone}" 2>/dev/null | cut -f1)"
      if [ "${DRY}" = 1 ]; then
        say "would remove work clone (${size:-?}, clean, pushed, unwritten for ${CLONE_AGE_DAYS}+ days, ${why}): ${clone}"
      else
        say "removing work clone (${size:-?}, clean, pushed, unwritten for ${CLONE_AGE_DAYS}+ days, ${why}): ${clone}"
        rm -rf -- "${clone}" 2>/dev/null || true
        if [ -e "${clone}" ]; then say "could not remove all of ${clone}; keeping the rest and its volumes"; continue; fi
      fi
      reclaim_clone_volumes "${clone}" "${mounts}"
    done
  done < <(clone_roots)
}
