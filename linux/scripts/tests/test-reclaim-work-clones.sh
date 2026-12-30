#!/usr/bin/env bash
# Real git clones of a local origin, fakes for nerdctl, df and pgrep: pins every keep and delete rule of the work-clone step.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/reclaim-fixture.sh"
work="$(reclaim_fixture_quiet "$@")"
home="${work}/home"
wave="${home}/.cache/wave"
vols="${work}/vols"

printf '#!/usr/bin/env bash\nprintf "Avail\\n900G\\n"\n' > "${work}/bin/df"
# FAKE_OTHER_DISK names a path that lies on a disk of its own, FAKE_MOUNTPOINT one that something is mounted on.
printf '#!/usr/bin/env bash\ncase "$*" in "-c %%d "*"${FAKE_OTHER_DISK:-none}"*) echo 999 ;; *) exec /usr/bin/stat "$@" ;; esac\n' > "${work}/bin/stat"
printf '#!/usr/bin/env bash\ncase "$*" in */mountinfo) printf "%%s\\\\n" / "${FAKE_MOUNTPOINT}" ;; *) exec /usr/bin/cut "$@" ;; esac\n' > "${work}/bin/cut"
chmod +x "${work}/bin/"*

export FAKE_MOUNTPOINT=/proc GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
g() { HOME="${home}" git -c init.defaultBranch=main -c advice.detachedHead=false "$@" >/dev/null 2>&1; }

# A bare origin on main, and a helper clone that plays the other developer.
fixture() {
  rm -rf "${home}" "${work}/origin.git" "${work}/peer" "${vols}" "${work}/calls"
  mkdir -p "${wave}" "${home}/GitHub" "${vols}"
  g init --bare "${work}/origin.git"
  g clone "${work}/origin.git" "${work}/peer"
  printf 'one\n' > "${work}/peer/a"
  g -C "${work}/peer" add a
  g -C "${work}/peer" commit -m one
  g -C "${work}/peer" push origin main
  : > "${work}/calls"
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
  # shellcheck disable=SC2086 # RECLAIM_ARGS holds one argument per word
  reclaim_fixture_run "${work}" FAKE_VOLROOT="${vols}" FAKE_MOUNT_NAME= \
    FAKE_MOUNT_SOURCE=/srv/data FAKE_VOLUMES="${FAKE_VOLUMES:-}" "$@" -- ${RECLAIM_ARGS---work-clones}
}

run_reclaim() { rc=0; out="$(reclaim "$@" 2>&1)" || rc=$?; }

t_case "a merged, clean, pushed and idle clone goes, with its own volumes"
fixture
clone Merged; merge "${wave}/Merged"
g -C "${wave}/Merged" config core.fsmonitor "touch ${work}/watched; false"; age "${wave}/Merged"
FAKE_VOLUMES="merged-sccache merged-build other-sccache" run_reclaim
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq no "$(exists "${work}/watched")" "a repository's own program ran"
t_assert_eq no "$(exists "${wave}/Merged")" "the clone goes"
t_assert_contains "${out}" "removing work clone ("
t_assert_contains "${out}" "merged into origin/main): ${wave}/Merged"
t_assert_grep "${work}/calls" '^nerdctl volume rm merged-sccache$'
t_assert_grep "${work}/calls" '^nerdctl volume rm merged-build$'
t_assert_no_grep "${work}/calls" 'volume rm other-sccache'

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

g init --bare "${work}/sub.git"
g clone "${work}/sub.git" "${work}/subpeer"
printf 's\n' > "${work}/subpeer/s"; g -C "${work}/subpeer" add s; g -C "${work}/subpeer" commit -m s; g -C "${work}/subpeer" push origin main

# clone_with_sub <name>: a merged clone with a submodule in sub/.
clone_with_sub() {
  clone "$1"
  g -C "${wave}/$1" -c protocol.file.allow=always submodule add "${work}/sub.git" sub
  g -C "${wave}/$1" commit -m sub
  g -C "${wave}/$1" push origin feat
  merge "${wave}/$1"
}

t_case "a finished submodule goes with its clone; a stash, a branch or hidden changes in it keep the clone"
fixture
clone_with_sub 'done'; age "${wave}"
run_reclaim
t_assert_eq no "$(exists "${wave}/done")" "nothing in the submodule is left to do: ${out}"
fixture
clone_with_sub stash; printf 'x\n' >> "${wave}/stash/sub/s"; g -C "${wave}/stash/sub" stash; age "${wave}"
run_reclaim
t_assert_contains "${out}" "keeping work clone ${wave}/stash: a stash in ${wave}/stash/sub"
fixture
clone_with_sub branch; g -C "${wave}/branch/sub" checkout -b mine; g -C "${wave}/branch/sub" commit --allow-empty -m mine
g -C "${wave}/branch/sub" checkout main; age "${wave}"
run_reclaim
t_assert_contains "${out}" "keeping work clone ${wave}/branch: 1 unpushed commit(s) in ${wave}/branch/sub"
fixture
clone_with_sub hidden; g -C "${wave}/hidden" config submodule.sub.ignore all; printf 'x\n' > "${wave}/hidden/sub/new"; age "${wave}"
run_reclaim
t_assert_contains "${out}" "keeping work clone ${wave}/hidden: uncommitted changes"

t_case "an unpushed commit in a submodule keeps a merged clone"
fixture
clone_with_sub subbed
printf 't\n' >> "${wave}/subbed/sub/s"; g -C "${wave}/subbed/sub" commit -am local
g -C "${wave}/subbed" add sub; g -C "${wave}/subbed" commit -m bump; g -C "${wave}/subbed" push origin feat
merge "${wave}/subbed"; age "${wave}/subbed"
run_reclaim
t_assert_eq yes "$(exists "${wave}/subbed")" "the clone stays"
t_assert_contains "${out}" "keeping work clone ${wave}/subbed: 1 unpushed commit(s) in ${wave}/subbed/sub"

t_case "a worktree elsewhere keeps the clone that holds its repository"
fixture
clone main; merge "${wave}/main"; g -C "${wave}/main" worktree add --detach "${home}/elsewhere"; age "${wave}"
run_reclaim
t_assert_contains "${out}" "keeping work clone ${wave}/main: a worktree outside the folder: ${home}/elsewhere"
t_assert_eq yes "$(exists "${wave}/main")" "the clone stays"

t_case "a folder that arrived with old write times is as young as its arrival"
fixture
clone copied; merge "${wave}/copied"; age "${wave}"
run_reclaim FAKE_CHANGED=1
t_assert_contains "${out}" "keeping work clone ${wave}/copied: written within 3 days"

t_case "nothing goes that holds a mount, or that lies on another disk"
fixture
clone "a b"; merge "${wave}/a b"; age "${wave}"
run_reclaim FAKE_MOUNTPOINT="${wave}/a\\040b/share"
t_assert_contains "${out}" "keeping ${wave}/a b: something is mounted in it"
run_reclaim FAKE_OTHER_DISK="${wave}/a b"
t_assert_contains "${out}" "never touching ${wave}/a b: it is a link or on another disk"
run_reclaim FAKE_OTHER_DISK="${wave}"
t_assert_contains "${out}" "never touching ${wave}: it is a link or on another disk"
t_assert_eq yes "$(exists "${wave}/a b")" "the clone stays"
run_reclaim
t_assert_eq no "$(exists "${wave}/a b")" "a mount and a disk of its own were all that kept it: ${out}"

t_case "a git call that hangs keeps the clone"
fixture
clone slow; merge "${wave}/slow"; age "${wave}"
printf '#!/usr/bin/env bash\ncase "$*" in *" status "*) exec sleep 60 ;; esac\nexec %s "$@"\n' "$(command -v git)" > "${work}/bin/git"
chmod +x "${work}/bin/git"
cp "${work}/box/host-config/reclaim-work-clones.sh" "${work}/whole"
sed -i 's/^LOCAL_GIT_SECONDS=.*/LOCAL_GIT_SECONDS=1/' "${work}/box/host-config/reclaim-work-clones.sh"
run_reclaim
mv "${work}/whole" "${work}/box/host-config/reclaim-work-clones.sh"
mv "${work}/bin/git" "${work}/no-git"
t_assert_contains "${out}" "keeping work clone ${wave}/slow: uncommitted changes"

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
clone cwd; merge "${wave}/cwd"; clone held; merge "${wave}/held"; clone named; merge "${wave}/named"; age "${wave}"
(cd "${wave}/cwd" && exec sleep 60) &
cwd_pid=$!
bash -c 'exec 3< "$1"; exec sleep 60' _ "${wave}/held/f" &
held_pid=$!
bash -c 'sleep 60; :' "${wave}/named/server.py" &
named_pid=$!
await_argument "${named_pid}" "${wave}/named/server.py"
run_reclaim
t_stop_children "${cwd_pid}" "${held_pid}" "${named_pid}"
t_assert_contains "${out}" "keeping work clone ${wave}/named: a process works in it"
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

t_case "the owner's GitHub folder is never touched, named as a root or reached through a symlink"
fixture
clone proj "${home}/GitHub"; merge "${home}/GitHub/proj"; age "${home}/GitHub/proj"
ln -s "${home}/GitHub/proj" "${wave}/link"
RECLAIM_ARGS="--clone-root=${home}/GitHub --clone-root=${wave}" run_reclaim
t_assert_eq yes "$(exists "${home}/GitHub/proj/.git")" "the owner's checkout stays"
t_assert_contains "${out}" "never touching ${home}/GitHub: it is ~/GitHub or inside it"
t_assert_contains "${out}" "never touching ${wave}/link: it is a link or on another disk"
fixture
clone proj "${home}/projects"; merge "${home}/projects/proj"; age "${home}/projects"
ln -s "${home}/projects" "${home}/.cache/work"
run_reclaim
t_assert_contains "${out}" "never touching ${home}/.cache/work: it is a link or on another disk"
t_assert_eq yes "$(exists "${home}/projects/proj/.git")" "a folder behind a link is no work clone"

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
t_assert_no_grep "${work}/calls" '^nerdctl volume rm'

t_case "--dry-run removes nothing and names what would go"
fixture
clone Merged; merge "${wave}/Merged"; age "${wave}/Merged"
RECLAIM_ARGS="--work-clones --dry-run" FAKE_VOLUMES="merged-sccache" run_reclaim
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq yes "$(exists "${wave}/Merged")" "the clone stays"
t_assert_contains "${out}" "would remove volume merged-sccache of work clone Merged"
t_assert_no_grep "${work}/calls" '^nerdctl volume rm'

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
t_assert_eq 0 "$(wc -l < "${work}/calls")" "nothing ran"

t_summary
