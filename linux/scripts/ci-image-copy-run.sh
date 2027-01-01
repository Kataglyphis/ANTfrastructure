#!/usr/bin/env bash
# run-in-ci-image.sh's run on a copy, handed to the container's bash -c as text: <user> <command> [--fresh] [--exclude=./<volume>...]. See docs/rootless-container-runs.md#what-the-copy-leaves-out
u="$1" cmd="$2"
shift 2
fresh=0
[ "${1:-}" != --fresh ] || { fresh=1; shift; }
volumes=("$@")
before=/tmp/run-in-ci-image.git copied=/tmp/run-in-ci-image.copied
# A lock that travels blocks git on the other side, where nobody holds it.
locks=(--no-anchored --wildcards '--exclude=.git/*.lock')

say() { printf 'run-in-ci-image.sh: %s\n' "$*" >&2; }
# names <path...>: the paths for a message, one shell word each.
names() { printf ' %q' "${@#./}"; }

# cache_dirs: NUL-ended, each directory below . that a valid CACHEDIR.TAG marks, outside the volumes.
cache_dirs() {
  # On a Windows drive the walk takes a minute, a fifth of it in .git, where no build puts a directory.
  local volume tag skip=(-name .git -prune -o)
  for volume in "${volumes[@]}"; do skip+=(-path "${volume#--exclude=}" -prune -o); done
  find . "${skip[@]}" ! -path ./CACHEDIR.TAG -name CACHEDIR.TAG -type f -print0 | while IFS= read -r -d '' tag; do
    [ "$(head -c 43 "${tag}")" = 'Signature: 8a477f597d28d172789f06886806bc55' ] || continue
    # uv tags its virtual environments too, and the next run starts the Python in one.
    [ ! -e "${tag%/*}/pyvenv.cfg" ] || continue
    # Tracked files are source whatever the tag says, and without them git shows the run a deletion.
    [ -n "$(git -c safe.directory='*' -C "${tag%/*}" ls-files 2>/dev/null | head -c 1)" ] || printf '%s\0' "${tag%/*}"
  done
}

# file_state: "<mtime> <size> <path>", NUL-ended and sorted, of each NUL-ended path on stdin that exists below . as a file.
file_state() { find -files0-from - -maxdepth 0 ! -type d -printf '%T@ %s %p\0' 2>/dev/null | LC_ALL=C sort -z; }

# host_kept: NUL-ended, each file under .git that the run wrote and the host no longer has as it was copied in: the run's older index would undo a commit.
host_kept() {
  find . -path '*/.git/*' ! -name '*.lock' -cnewer "${copied}" ! -type d -print0 | (cd /host-checkout && file_state) \
    | LC_ALL=C comm -z23 - "${before}" | cut -z -d' ' -f3-
}

# fresh_files: NUL-ended, every git directory and every tracked file of the checkout and its submodules, as a runner's checkout has them.
fresh_files() {
  # Another user owns the mount, and git asks a submodule's own process again, which reads only the config file.
  git config --global --add safe.directory '*' || return 1
  printf './.git\0'
  git submodule --quiet foreach --recursive 'printf "./%s/.git\0" "$displaypath"' || return 1
  git ls-files -z --recurse-submodules
}

g="$(id -g "$u")" && h="$(getent passwd "$u" | cut -d: -f6)" || { say "the image has no user $u"; exit 2; }
if [ -e /run/secrets/sccache_s3 ]; then install -m 600 -o "$u" -g "$g" /run/secrets/sccache_s3 /tmp/sccache_s3 && export SCCACHE_S3_SECRET_FILE=/tmp/sccache_s3 || exit 2; fi
if [ "${fresh}" -eq 1 ]; then
  (set -o pipefail; cd /host-checkout && fresh_files | tar --format=posix --anchored --no-wildcards "${volumes[@]}" "${locks[@]}" --null -T - -cf - | tar -C /workspace -xpf -) \
    && chown -R "$u:$g" /workspace || { say "could not copy the tracked files for $u"; exit 2; }
  HOME="$h" exec setpriv --reuid="$u" --regid="$g" --init-groups bash -lc "$cmd"
fi
mapfile -d '' -t left < <(cd /host-checkout && cache_dirs)
[ "${#left[@]}" -eq 0 ] || say "not copied in, marked as a cache by CACHEDIR.TAG:$(names "${left[@]}")"
# posix keeps an mtime's nanoseconds; tar's exit 1 only says a file changed meanwhile.
(set -o pipefail; tar -C /host-checkout --format=posix --anchored --no-wildcards "${volumes[@]}" "${left[@]/#/--exclude=}" "${locks[@]}" -cf - . | tar -C /workspace -xpf -) || [ "$?" -eq 1 ] && chown -R "$u:$g" /workspace || { say "could not copy the checkout for $u"; exit 2; }
# The copy's own mtimes, not the clock: the host's may run behind, and a second run brings back files older than this one.
(cd /workspace && find . -path '*/.git/*' -print0 | file_state) > "${before}"
touch "${copied}"
HOME="$h" setpriv --reuid="$u" --regid="$g" --init-groups bash -lc "$cmd"; rc=$?
cd /workspace || exit 2
mapfile -d '' -t left < <(cache_dirs)
[ "${#left[@]}" -eq 0 ] || say "not copied back, marked as a cache by CACHEDIR.TAG (--volume keeps one between runs):$(names "${left[@]}")"
mapfile -d '' -t kept < <(host_kept)
[ "${#kept[@]}" -eq 0 ] || say "not copied back, changed on the host during the run:$(names "${kept[@]}")"
left+=("${kept[@]}")
# ctime also finds a file whose old mtime a tool restored.
(find . -cnewer "${copied}" ! -type d -print0 | tar --anchored --no-wildcards "${volumes[@]}" "${left[@]/#/--exclude=}" "${locks[@]}" --null -T - -cf - | tar -C /host-checkout -xf - --no-same-owner) \
  || { say "could not copy the run's files back to the checkout"; [ "$rc" -ne 0 ] || rc=2; }
exit "$rc"
