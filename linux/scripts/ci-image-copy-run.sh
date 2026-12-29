#!/usr/bin/env bash
# run-in-ci-image.sh's run on a copy, handed to the container's bash -c as text: <user> <command> [--exclude=./<volume>...]. See docs/rootless-container-runs.md#what-the-copy-leaves-out
u="$1" cmd="$2"
shift 2
volumes=("$@")
started=/tmp/run-in-ci-image.started copied=/tmp/run-in-ci-image.copied
# A lock that travels blocks git on the other side, where nobody holds it.
locks=(--no-anchored --wildcards '--exclude=.git/*.lock')

say() { printf 'run-in-ci-image.sh: %s\n' "$*" >&2; }

# cache_dirs: NUL-ended, each directory below . that a valid CACHEDIR.TAG marks, outside the volumes.
cache_dirs() {
  local volume tag skip=()
  for volume in "${volumes[@]}"; do skip+=(-path "${volume#--exclude=}" -prune -o); done
  find . "${skip[@]}" ! -path ./CACHEDIR.TAG -name CACHEDIR.TAG -type f -print0 | while IFS= read -r -d '' tag; do
    [ "$(head -c 43 "${tag}")" = 'Signature: 8a477f597d28d172789f06886806bc55' ] || continue
    # uv tags its virtual environments too, and the next run starts the Python in one.
    [ -e "${tag%/*}/pyvenv.cfg" ] || printf '%s\0' "${tag%/*}"
  done
}

# host_kept: NUL-ended, each file under .git that the run wrote and the host has changed since the copy: the run's older index would undo a commit.
host_kept() {
  local path
  find . -path '*/.git/*' ! -name '*.lock' -cnewer "${copied}" ! -type d -print0 | while IFS= read -r -d '' path; do
    if [ "/host-checkout/${path}" -nt "${started}" ]; then printf '%s\0' "${path}"; fi
  done
}

g="$(id -g "$u")" && h="$(getent passwd "$u" | cut -d: -f6)" || { say "the image has no user $u"; exit 2; }
touch "${started}"
mapfile -d '' -t left < <(cd /host-checkout && cache_dirs)
[ "${#left[@]}" -eq 0 ] || say "not copied in, marked as a cache by CACHEDIR.TAG: ${left[*]#./}"
# posix keeps an mtime's nanoseconds; tar's exit 1 only says a file changed meanwhile.
(set -o pipefail; tar -C /host-checkout --format=posix --anchored --no-wildcards "${volumes[@]}" "${left[@]/#/--exclude=}" "${locks[@]}" -cf - . | tar -C /workspace -xpf -) || [ "$?" -eq 1 ] && chown -R "$u:$g" /workspace || { say "could not copy the checkout for $u"; exit 2; }
if [ -e /run/secrets/sccache_s3 ]; then install -m 600 -o "$u" -g "$g" /run/secrets/sccache_s3 /tmp/sccache_s3 && export SCCACHE_S3_SECRET_FILE=/tmp/sccache_s3 || exit 2; fi
touch "${copied}"
HOME="$h" setpriv --reuid="$u" --regid="$g" --init-groups bash -lc "$cmd"; rc=$?
cd /workspace || exit 2
mapfile -d '' -t left < <(cache_dirs)
[ "${#left[@]}" -eq 0 ] || say "not copied back, marked as a cache by CACHEDIR.TAG (--volume keeps one between runs): ${left[*]#./}"
mapfile -d '' -t kept < <(host_kept)
[ "${#kept[@]}" -eq 0 ] || say "not copied back, changed on the host during the run: ${kept[*]#./}"
left+=("${kept[@]}")
# ctime also finds a file whose old mtime a tool restored.
(find . -cnewer "${copied}" ! -type d -print0 | tar --anchored --no-wildcards "${volumes[@]}" "${left[@]/#/--exclude=}" "${locks[@]}" --null -T - -cf - | tar -C /host-checkout -xf - --no-same-owner) \
  || { say "could not copy the run's files back to the checkout"; [ "$rc" -ne 0 ] || rc=2; }
exit "$rc"
