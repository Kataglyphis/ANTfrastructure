#!/usr/bin/env bash
# Real git clones of a local origin, fakes for nerdctl, df and pgrep: pins every keep and delete rule of the work-clone step.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
{ read -r repo; read -r work; } < <(t_suite_init "$@")

box="${work}/box"
mkdir -p "${box}/host-config" "${box}/scripts/01-core" "${work}/bin"
cp "${repo}/linux/host-config/reclaim-build-space.sh" "${repo}/linux/host-config/reclaim-work-clones.sh" \
  "${repo}/linux/host-config/reclaim-windows-space.sh" "${box}/host-config/"
cp "${repo}/linux/scripts/01-core/disk-guard.sh" "${repo}/linux/scripts/01-core/chain-lifecycle.sh" \
  "${repo}/linux/scripts/01-core/runtime-push.sh" "${box}/scripts/01-core/"
calls="${work}/calls"
home="${work}/home"
wave="${home}/.cache/wave"
vols="${work}/vols"

cat > "${work}/bin/df" <<'EOF'
#!/usr/bin/env bash
printf 'Avail\n900G\n'
EOF
cat > "${work}/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "${work}/bin/nerdctl" <<'EOF'
#!/usr/bin/env bash
printf 'nerdctl %s\n' "$*" >> "${FAKE_CALLS}"
case "$*" in
  "ps -q") [ "${FAKE_PS_FAIL}" != 1 ] || exit 1; printf '%s' "${FAKE_CONTAINERS}" ;;
  "inspect --format "*) printf '%s|%s\n' "${FAKE_MOUNT_NAME}" "${FAKE_MOUNT_SOURCE}" ;;
  "volume ls -q") printf '%s\n' ${FAKE_VOLUMES} ;;
  "volume inspect --format {{.Mountpoint}} "*) printf '%s/%s' "${FAKE_VOLROOT}" "${*: -1}" ;;
esac
exit 0
EOF
chmod +x "${work}/bin/"*

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
g() { HOME="${home}" git -c init.defaultBranch=main -c advice.detachedHead=false "$@" >/dev/null 2>&1; }

# A bare origin on main, and a helper clone that plays the other developer.
fixture() {
  rm -rf "${home}" "${work}/origin.git" "${work}/peer" "${vols}" "${calls}"
  mkdir -p "${wave}" "${home}/GitHub" "${vols}"
  g init --bare "${work}/origin.git"
  g clone "${work}/origin.git" "${work}/peer"
  printf 'one\n' > "${work}/peer/a"
  g -C "${work}/peer" add a
  g -C "${work}/peer" commit -m one
  g -C "${work}/peer" push origin main
  : > "${calls}"
}

# clone <name> [parent]: a clone on branch feat with one pushed commit, not merged yet.
clone() {
  local dir="${2:-${wave}}/$1"
  g clone "${work}/origin.git" "${dir}"
  g -C "${dir}" checkout -b feat
  printf '%s\n' "$1" > "${dir}/f"
  g -C "${dir}" add f
  g -C "${dir}" commit -m "$1"
  g -C "${dir}" push -u origin feat
}

# merge <clone>: origin's main moves to the clone's branch, as a merged pull request does.
merge() { g -C "$1" push origin HEAD:main; }

# merge_elsewhere <clone>: origin's main moves past it from another clone, so the clone lacks the tip.
merge_elsewhere() {
  g -C "${work}/peer" fetch origin
  g -C "${work}/peer" checkout -q main
  g -C "${work}/peer" merge --ff-only origin/feat
  printf 'two\n' >> "${work}/peer/a"
  g -C "${work}/peer" commit -am two
  g -C "${work}/peer" push origin main
}

age() { find "$1" -exec touch -h -d '5 days ago' {} +; }

reclaim() {
  env PATH="${work}/bin:/usr/local/bin:/usr/bin:/bin" HOME="${home}" FAKE_CALLS="${calls}" XDG_RUNTIME_DIR="${work}" \
    CROSS_CHAIN_PIDFILE="${work}/chain.pid" BUILDKIT_CACHE_DIR="${work}/cache" FAKE_VOLROOT="${vols}" \
    CROSS_CONTEXT_ROOT="${work}/none" RUNTIME_CONTEXT_ROOT="${work}/none" FAKE_MOUNT_NAME= FAKE_MOUNT_SOURCE=/srv/data \
    FAKE_VOLUMES="${FAKE_VOLUMES:-}" "$@" bash "${box}/host-config/reclaim-build-space.sh" ${RECLAIM_ARGS---work-clones}
}

run_reclaim() { rc=0; out="$(reclaim "$@" 2>&1)" || rc=$?; }

exists() { if [ -e "$1" ]; then echo yes; else echo no; fi; }

t_case "a merged, clean, pushed and idle clone goes, with its own volumes"
fixture
clone Merged; merge "${wave}/Merged"; age "${wave}/Merged"
FAKE_VOLUMES="merged-sccache merged-build other-sccache" run_reclaim
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq no "$(exists "${wave}/Merged")" "the clone goes"
t_assert_contains "${out}" "removing work clone ("
t_assert_contains "${out}" "merged into origin/main): ${wave}/Merged"
t_assert_grep "${calls}" '^nerdctl volume rm merged-sccache$'
t_assert_grep "${calls}" '^nerdctl volume rm merged-build$'
t_assert_no_grep "${calls}" 'volume rm other-sccache'

t_case "a branch deleted on origin goes once its commits are on a remote ref"
fixture
clone gone; g -C "${work}/peer" push origin --delete feat; age "${wave}/gone"
run_reclaim
t_assert_eq no "$(exists "${wave}/gone")" "the clone goes"
t_assert_contains "${out}" "branch feat deleted on origin): ${wave}/gone"

t_case "an unmerged branch that origin still has stays"
fixture
clone open; age "${wave}/open"
run_reclaim
t_assert_eq yes "$(exists "${wave}/open")" "the clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/open: not merged into origin/main"

t_case "uncommitted changes, an untracked file or a stash keep a merged clone"
fixture
clone dirty; merge "${wave}/dirty"; printf 'x\n' >> "${wave}/dirty/f"
clone untracked; merge "${wave}/untracked"; printf 'x\n' > "${wave}/untracked/new"
clone stashed; merge "${wave}/stashed"; printf 'x\n' >> "${wave}/stashed/f"; g -C "${wave}/stashed" stash
age "${wave}"
run_reclaim
for name in dirty untracked stashed; do t_assert_eq yes "$(exists "${wave}/${name}")" "${name} stays"; done
t_assert_contains "${out}" "keeping work clone ${wave}/dirty: uncommitted changes"
t_assert_contains "${out}" "keeping work clone ${wave}/untracked: uncommitted changes"
t_assert_contains "${out}" "keeping work clone ${wave}/stashed: a stash"

t_case "an unpushed commit keeps a merged clone"
fixture
clone ahead; merge "${wave}/ahead"; printf 'y\n' >> "${wave}/ahead/f"; g -C "${wave}/ahead" commit -am local
age "${wave}/ahead"
run_reclaim
t_assert_eq yes "$(exists "${wave}/ahead")" "the clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/ahead: 1 unpushed commit(s)"

t_case "an unpushed commit in a submodule keeps a merged clone"
fixture
rm -rf "${work}/sub.git" "${work}/subpeer"
g init --bare "${work}/sub.git"
g clone "${work}/sub.git" "${work}/subpeer"
printf 's\n' > "${work}/subpeer/s"; g -C "${work}/subpeer" add s; g -C "${work}/subpeer" commit -m s; g -C "${work}/subpeer" push origin main
clone subbed
g -C "${wave}/subbed" -c protocol.file.allow=always submodule add "${work}/sub.git" sub
g -C "${wave}/subbed" commit -m sub
printf 't\n' >> "${wave}/subbed/sub/s"; g -C "${wave}/subbed/sub" commit -am local
g -C "${wave}/subbed" add sub; g -C "${wave}/subbed" commit -m bump; g -C "${wave}/subbed" push origin feat
merge "${wave}/subbed"; age "${wave}/subbed"
run_reclaim
t_assert_eq yes "$(exists "${wave}/subbed")" "the clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/subbed: 1 unpushed submodule commit(s)"

t_case "a clone written within the age limit stays; --clone-age-days moves the limit"
fixture
clone fresh; merge "${wave}/fresh"
run_reclaim
t_assert_eq yes "$(exists "${wave}/fresh")" "the fresh clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/fresh: written within 3 days"
age "${wave}/fresh"
RECLAIM_ARGS=--clone-age-days=10 run_reclaim
t_assert_eq yes "$(exists "${wave}/fresh")" "five days is fresh under a ten-day limit"

t_case "a process working in a clone or holding a file open keeps it"
fixture
clone cwd; merge "${wave}/cwd"; clone held; merge "${wave}/held"; age "${wave}"
(cd "${wave}/cwd" && exec sleep 60) &
cwd_pid=$!
sleep 60 < "${wave}/held/f" &
held_pid=$!
run_reclaim
t_stop_children "${cwd_pid}" "${held_pid}"
t_assert_eq yes "$(exists "${wave}/cwd")" "the clone a process works in stays"
t_assert_eq yes "$(exists "${wave}/held")" "the clone with an open file stays"
t_assert_contains "${out}" "keeping work clone ${wave}/held: a process works in it"

t_case "a running container that mounts a clone, or a folder holding it, keeps it"
fixture
clone mounted; merge "${wave}/mounted"; age "${wave}"
run_reclaim FAKE_CONTAINERS=c1 FAKE_MOUNT_SOURCE="${wave}/mounted"
t_assert_eq yes "$(exists "${wave}/mounted")" "a mounted clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/mounted: a running container mounts it"
run_reclaim FAKE_CONTAINERS=c1 FAKE_MOUNT_SOURCE="${wave}"
t_assert_eq yes "$(exists "${wave}/mounted")" "a mounted parent holds it too"
run_reclaim FAKE_PS_FAIL=1
t_assert_eq yes "$(exists "${wave}/mounted")" "unreadable mounts keep every clone"
t_assert_contains "${out}" "keeping every work clone: the running containers' mounts cannot be read"

t_case "~/GitHub is never touched, named as a root or reached through a symlink"
fixture
clone proj "${home}/GitHub"; merge "${home}/GitHub/proj"; age "${home}/GitHub/proj"
ln -s "${home}/GitHub/proj" "${wave}/link"
RECLAIM_ARGS="--clone-root=${home}/GitHub --clone-root=${wave}" run_reclaim
t_assert_eq yes "$(exists "${home}/GitHub/proj/.git")" "the owner's checkout stays"
t_assert_contains "${out}" "never touching ${home}/GitHub: it is ~/GitHub or inside it"
t_assert_contains "${out}" "never touching ${home}/GitHub/proj: it resolves into ~/GitHub"

t_case "an origin that does not answer keeps the clone"
fixture
clone lost; merge "${wave}/lost"; g -C "${wave}/lost" remote set-url origin "${work}/missing.git"; age "${wave}/lost"
run_reclaim
t_assert_eq yes "$(exists "${wave}/lost")" "the clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/lost: origin did not answer"

t_case "a tip the clone lacks is fetched into quarantine; the clone stays as it was"
fixture
clone behind; merge_elsewhere; age "${wave}/behind"
touch -d '1 hour ago' "${work}/marker"
RECLAIM_ARGS="--work-clones --dry-run" run_reclaim
t_assert_contains "${out}" "would remove work clone ("
t_assert_contains "${out}" "merged into origin/main): ${wave}/behind"
t_assert_eq "" "$(find "${wave}/behind" -newer "${work}/marker" -print -quit)" "nothing in the clone was written"
# The quarantine took the new tip, so the clone still lacks it.
t_assert_fails env HOME="${home}" git -C "${wave}/behind" cat-file -e "$(HOME="${home}" git -C "${work}/peer" rev-parse HEAD)"
run_reclaim
t_assert_eq no "$(exists "${wave}/behind")" "the real run removes it"

t_case "a failed quarantined fetch keeps the clone"
fixture
clone stuck; merge_elsewhere; age "${wave}/stuck"
cat > "${work}/bin/git" <<EOF
#!/usr/bin/env bash
for a in "\$@"; do [ "\${a}" != fetch ] || exit 128; done
exec $(command -v git) "\$@"
EOF
chmod +x "${work}/bin/git"
run_reclaim
rm -f "${work}/bin/git"
t_assert_eq yes "$(exists "${wave}/stuck")" "the clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/stuck: the fetch of origin/main failed"

t_case "volumes another checkout's name maps to, or a running container mounts, stay"
fixture
clone Shared; merge "${wave}/Shared"; mkdir -p "${home}/GitHub/shared"
clone used; merge "${wave}/used"; age "${wave}"
FAKE_VOLUMES="shared-sccache used-build" run_reclaim FAKE_CONTAINERS=c1 FAKE_MOUNT_NAME=used-build
t_assert_eq no "$(exists "${wave}/Shared")" "the clone itself goes"
t_assert_contains "${out}" "keeping volume shared-sccache: ${home}/GitHub/shared shares its name"
t_assert_contains "${out}" "keeping volume used-build: a running container mounts it"
t_assert_no_grep "${calls}" '^nerdctl volume rm'

t_case "--dry-run removes nothing and names what would go"
fixture
clone Merged; merge "${wave}/Merged"; age "${wave}/Merged"
RECLAIM_ARGS="--work-clones --dry-run" FAKE_VOLUMES="merged-sccache" run_reclaim
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq yes "$(exists "${wave}/Merged")" "the clone stays"
t_assert_contains "${out}" "would remove volume merged-sccache of work clone Merged"
t_assert_no_grep "${calls}" '^nerdctl volume rm'

t_case "without --work-clones the step does not run"
fixture
clone Merged; merge "${wave}/Merged"; age "${wave}/Merged"
RECLAIM_ARGS="" run_reclaim
t_assert_eq yes "$(exists "${wave}/Merged")" "the clone stays"
t_assert_eq 0 "$(grep -c -e 'work_clones' <<< "${out}" || true)" "no step line"

t_case "a bad clone argument is refused before anything runs"
fixture
for bad in --clone-age-days=0 --clone-fetch-timeout=x --clone-root=; do
  RECLAIM_ARGS="${bad}" run_reclaim
  t_assert_eq 2 "${rc}" "${bad} is refused"
done
t_assert_eq 0 "$(wc -l < "${calls}")" "nothing ran"

t_summary
