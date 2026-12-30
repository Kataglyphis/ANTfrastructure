#!/usr/bin/env bash
# The one command, reclaim-build-space.sh --agent, on a fixture home: what it runs, what it refuses, and which old logs of a hub checkout go.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/reclaim-fixture.sh"
work="$(reclaim_fixture_quiet "$@")"
# shellcheck disable=SC2016 # the fake expands this when it runs
printf '#!/usr/bin/env bash\ncase "$*" in *--output=size*) echo 1000G ;; *) echo Avail; echo "${FAKE_FREE}G" ;; esac\n' > "${work}/bin/df"
# The box's setup check is a stand-in: test-host-reclaim-setup.sh owns the real one.
printf '#!/usr/bin/env bash\necho "setup check $*"\n' > "${work}/box/host-config/verify-host-config.sh"
# FAKE_OTHER_DISK names a path that lies on a disk of its own.
printf '#!/usr/bin/env bash\ncase "$*" in "-c %%d "*"${FAKE_OTHER_DISK}"*) echo 999 ;; *) exec /usr/bin/stat "$@" ;; esac\n' > "${work}/bin/stat"
chmod +x "${work}/bin/"*
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
git_as() { git -C "$1" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "${@:2}"; }

# hub_repo <dir> <origin>: a checkout that ignores logs/ and names two of its folders, one in BACKLOG.md and one on another branch only.
hub_repo() {
  git init -q -b develop "$1"
  git -C "$1" remote add origin "$2"
  printf '/logs\n' > "$1/.gitignore"
  printf 'proof: logs/evidence-1/run.txt\n' > "$1/BACKLOG.md"
  git_as "$1" add .gitignore BACKLOG.md
  git_as "$1" commit -q -m base
  git -C "$1" switch -q -c other
  printf 'see evidence-2.\n' > "$1/notes.md"
  git_as "$1" add notes.md
  git_as "$1" commit -q -m notes
  git -C "$1" switch -q develop
}

# log_folder <hub> <name> <age>: a folder in logs/ whose files were all written <age> ago.
log_folder() {
  mkdir -p "$1/logs/$2/sub"
  printf 'x\n' > "$1/logs/$2/sub/f"
  find "$1/logs/$2" -exec touch -d "$3" {} +
}

# age_all <path>: dates it and all it holds twenty days back, links included.
age_all() { find "$1" -exec touch -h -d '20 days ago' {} +; }

# clone_in <folder> [file]: a finished clone in the folder, or one with that untracked file.
clone_in() {
  git clone -q "${work}/origin.git" "$1/repo" 2>/dev/null
  [ $# -lt 2 ] || printf 'x\n' > "$1/repo/$2"
  age_all "$1"
}

git init -q --bare -b develop "${work}/origin.git"
git init -q -b develop "${work}/seed"
git_as "${work}/seed" commit -q --allow-empty -m seed
git -C "${work}/seed" push -q "${work}/origin.git" develop 2>/dev/null

# fixture: a new home with a hub checkout and another project's; earlier homes stay in the work dir.
homes=0
fixture() {
  local name
  homes=$((homes + 1))
  home="${work}/home${homes}"
  hub="${home}/hub"
  mkdir -p "${home}/GitHub"
  hub_repo "${hub}" https://github.com/Kataglyphis/ANTfrastructure.git
  hub_repo "${home}/GitHub/other" https://github.com/Kataglyphis/OxidANT.git
  for name in old evidence-1 evidence-2 evidence-10 linked finished dirty; do log_folder "${hub}" "${name}" '20 days ago'; done
  log_folder "${hub}" recent '10 days ago'
  log_folder "${home}/GitHub/other" old '20 days ago'
  ln -s "${work}/seed" "${hub}/logs/linked/out"
  touch -h -d '20 days ago' "${hub}/logs/linked/out" "${hub}/logs/linked"
  clone_in "${hub}/logs/finished"
  clone_in "${hub}/logs/dirty" work.txt
  printf '{}\n' > "${hub}/logs/settings.json"
  touch -d '90 days ago' "${hub}/logs/settings.json"
  : > "${work}/calls"
}

# run [VAR=value...] [-- args...]: sets out and rc.
run() {
  rc=0
  out="$(reclaim_fixture_run "${work}" HOME="${home}" FAKE_VOLROOT="${work}/none" FAKE_VOLUMES='' FAKE_MOUNT_NAME= FAKE_MOUNT_SOURCE=/srv/data \
    FAKE_CONTAINERS= FAKE_PS_FAIL= FAKE_FREE=900 FAKE_OTHER_DISK=none "$@" 2>&1)" || rc=$?
}
left() { (cd "${hub}/logs" && printf '%s\n' *) | paste -sd' ' -; }

t_case "old, finished logs that no document names go; evidence, links, open work and loose files stay"
fixture
run -- --agent --no-windows
t_assert_eq 0 "${rc}" "exit status: ${out}"
t_assert_eq "dirty evidence-1 evidence-2 linked recent settings.json" "$(left)" "what stays"
t_assert_contains "${out}" "logs/evidence-1: a document names it"
t_assert_contains "${out}" "logs/evidence-2: a document names it"
t_assert_contains "${out}" "logs/linked: it holds a link"
t_assert_contains "${out}" "logs/dirty: uncommitted changes in "
t_assert_contains "${out}" "logs/recent: written within 14 days"
t_assert_eq yes "$(exists "${home}/GitHub/other/logs/old")" "another project's logs are not the hub's"

t_case "a worktree on the other side of the folder's edge keeps it, and so does a mount"
fixture
git -C "${hub}/logs/finished/repo" worktree add -q --detach "${work}/outside" 2>/dev/null
age_all "${hub}/logs/finished"
run FAKE_CONTAINERS=c1 FAKE_MOUNT_SOURCE="${hub}/logs/old/sub" -- --agent --no-windows
t_assert_contains "${out}" "a worktree outside the folder: ${work}/outside"
t_assert_contains "${out}" "logs/old: a running container mounts it"
t_assert_eq yes "$(exists "${hub}/logs/old/sub/f")"

t_case "a bare repository keeps the folder, since its branches may exist nowhere else"
fixture
git clone -q --bare "${work}/origin.git" "${hub}/logs/old/sub/mirror.git" 2>/dev/null
age_all "${hub}/logs/old"
run -- --agent --no-windows
t_assert_contains "${out}" "logs/old: uncommitted changes in ${hub}/logs/old/sub/mirror.git"

t_case "a git bundle anywhere, or a patch on top, is work that no remote has"
fixture
log_folder "${hub}" bundled '20 days ago'
log_folder "${hub}" patched '20 days ago'
log_folder "${hub}" sources '20 days ago'
mv "${hub}/logs/bundled/sub/f" "${hub}/logs/bundled/sub/fix.bundle"
mv "${hub}/logs/patched/sub/f" "${hub}/logs/patched/fix.patch"
mv "${hub}/logs/sources/sub/f" "${hub}/logs/sources/sub/fix.patch"
for name in bundled patched sources; do age_all "${hub}/logs/${name}"; done
run -- --agent --no-windows
t_assert_contains "${out}" "logs/bundled: it holds a git bundle or a patch"
t_assert_contains "${out}" "logs/patched: it holds a git bundle or a patch"
t_assert_eq no "$(exists "${hub}/logs/sources")" "a patch among sources is part of them"

t_case "a repository that the caller's environment names is never read instead"
fixture
finished="${work}/finished${homes}"
git clone -q "${work}/origin.git" "${finished}" 2>/dev/null
run GIT_DIR="${finished}/.git" GIT_WORK_TREE="${finished}" -- --agent --no-windows
t_assert_eq "dirty evidence-1 evidence-2 linked recent settings.json" "$(left)" "what stays: ${out}"

t_case "a process that works in a folder keeps it"
fixture
(cd "${hub}/logs/old" && exec sleep 20) &
sleeper=$!
run -- --agent --no-windows
t_stop_children "${sleeper}"
t_assert_contains "${out}" "logs/old: a process works in it"

t_case "a checkout on another disk is never read"
fixture
run FAKE_OTHER_DISK="${hub}" -- --agent --no-windows
t_assert_eq yes "$(exists "${hub}/logs/old")"

t_case "no answer from git about the documents keeps every folder"
# On a file it cannot read, git 2.56 ends with 128; older ones complain and end with 1.
for reply in 'exit 128' 'echo "error: unable to read a file" >&2; exit 1'; do
  fixture
  # shellcheck disable=SC2016 # the fake expands this when it runs
  printf '#!/usr/bin/env bash\ncase "$*" in *" grep "*) %s ;; esac\nexec /usr/bin/git "$@"\n' "${reply}" > "${work}/bin/git"
  chmod +x "${work}/bin/git"
  run -- --agent --no-windows
  mv "${work}/bin/git" "${work}/no-git"
  t_assert_contains "${out}" "keeping ${hub}/logs: git cannot tell which folders its documents name"
  t_assert_eq yes "$(exists "${hub}/logs/old")" "after: ${reply}"
done

t_case "branches or files git cannot read keep every folder, and a partial clone fetches nothing"
fixture
printf 'broken\n' > "${hub}/.git/packed-refs"
run -- --agent --no-windows
t_assert_contains "${out}" "keeping ${hub}/logs: git cannot tell which folders its documents name"
fixture
git -C "${hub}" config uploadpack.allowFilter true
git clone -q -o store --filter=blob:none "file://${hub}" "${home}/part"
git -C "${home}/part" remote add origin https://github.com/Kataglyphis/ANTfrastructure.git
log_folder "${home}/part" evidence-2 '20 days ago'
packs="$(find "${home}/part/.git/objects" -type f | sort)"
run -- --agent --no-windows
t_assert_contains "${out}" "keeping ${home}/part/logs: git cannot tell which folders its documents name"
t_assert_eq "${packs}" "$(find "${home}/part/.git/objects" -type f | sort)" "the clone grew"

t_case "the documents are searched only for the folders that would go"
fixture
printf '#!/usr/bin/env bash\ncase "$*" in *" grep "*) printf "%%s\\n" "$*" >> "%s/greps" ;; esac\nexec /usr/bin/git "$@"\n' "${work}" > "${work}/bin/git"
chmod +x "${work}/bin/git"
: > "${work}/greps"
run -- --agent --no-windows --dry-run
t_assert_grep "${work}/greps" ' -e old '
t_assert_no_grep "${work}/greps" 'recent|linked|dirty'
find "${hub}/logs" -exec touch -h -d '10 days ago' {} +
: > "${work}/greps"
run -- --agent --no-windows
mv "${work}/bin/git" "${work}/no-git"
t_assert_eq 0 "$(wc -l < "${work}/greps")" "nothing old, so no search"

t_case "a logs folder that git does not ignore, or that is a link, is somebody's data"
fixture
printf '\n' > "${hub}/.gitignore"
run -- --agent --no-windows
t_assert_eq yes "$(exists "${hub}/logs/old")"
fixture
mv "${hub}/logs" "${home}/elsewhere"
ln -s "${home}/elsewhere" "${hub}/logs"
run -- --agent --no-windows
t_assert_eq yes "$(exists "${home}/elsewhere/old")"

t_case "the one command runs every step, reports each disk and ends with the setup check"
fixture
mkdir -p "${home}/.cache/task"
git clone -q "${work}/origin.git" "${home}/.cache/task/clone" 2>/dev/null
age_all "${home}/.cache/task/clone"
run -- --agent --dry-run --no-windows
t_assert_eq 0 "${rc}" "a report never fails"
for step in stale_build_trees leftovers work_clones agent_logs; do t_assert_contains "${out}" "step ${step}"; done
t_assert_contains "${out}" "would remove old agent logs"
t_assert_contains "${out}" "would remove work clone"
t_assert_contains "${out}" "RESULT: done; would remove 4, kept 5"
t_assert_contains "${out}" "setup check --reclaim"
t_assert_eq "yes yes" "$(exists "${hub}/logs/old") $(exists "${home}/.cache/task/clone")" "nothing went"

t_case "it takes no other option: ages, floors and paths keep their defaults"
for extra in --leftover-age-hours=1 --always --min-free-gb=900 --clone-root=/srv --windows-scratch-root=/mnt/c/x; do
  run -- --agent "${extra}"
  t_assert_eq 2 "${rc}" "${extra} is refused"
done
t_assert_eq yes "$(exists "${hub}/logs/old")" "a refused call removes nothing"

t_case "a skipped run on a short disk fails, so nobody reads it as room made"
fixture
run FAKE_FREE=5 FAKE_PS_FAIL=1 -- --agent --no-windows
t_assert_eq 3 "${rc}" "exit status"
t_assert_contains "${out}" "RESULT: done but for the floor-driven steps"

t_case "a run that meets another one says so, and fails while a disk is short"
fixture
(flock 9; exec sleep 20) 9> "${work}/kataglyphis-reclaim.lock" &
other=$!
until ! flock -n "${work}/kataglyphis-reclaim.lock" true; do sleep 0.1; done
run FAKE_FREE=5 -- --agent --no-windows
t_stop_children "${other}"
t_assert_eq 3 "${rc}" "exit status: ${out}"
t_assert_contains "${out}" "SKIPPED: another reclaim is running"
t_assert_contains "${out}" "RESULT: skipped"
t_assert_eq yes "$(exists "${hub}/logs/old")"

# A PATH without any container engine, whatever this host has.
mkdir "${work}/tools"
ln -s /usr/bin/* "${work}/tools/"
rm -f "${work}/tools/"{nerdctl,docker,podman}
mkdir "${work}/engine-bin"
run_without_nerdctl() {
  mv "${work}/bin/nerdctl" "${work}/engine-bin/"
  run PATH="${work}/bin:${work}/tools" NERDCTL_PREFIX="${work}/none" "$@"
  mv "${work}/engine-bin/nerdctl" "${work}/bin/"
}

t_case "a host without a container engine has no mounts, so finished work goes there too"
fixture
run_without_nerdctl -- --agent --no-windows
t_assert_eq no "$(exists "${hub}/logs/old")" "the old folder goes: ${out}"

t_case "containers without a tool that lists them keep everything"
fixture
mv "${work}/bin/pgrep" "${work}/no-pgrep"
printf '#!/usr/bin/env bash\ncase "$*" in *containerd-shim*) exit "${FAKE_SHIM}" ;; esac\nexit 1\n' > "${work}/bin/pgrep"
chmod +x "${work}/bin/pgrep"
for answer in 0 3; do
  run_without_nerdctl FAKE_SHIM="${answer}" -- --agent --no-windows
  t_assert_contains "${out}" "keeping every agent log: the running containers' mounts cannot be read"
done
mv "${work}/no-pgrep" "${work}/bin/pgrep"

t_case "without nerdctl, Docker says what its containers mount"
fixture
cp "${work}/bin/nerdctl" "${work}/bin/docker"
run_without_nerdctl FAKE_CONTAINERS=c1 FAKE_MOUNT_SOURCE="${hub}/logs/old/sub" -- --agent --no-windows
mv "${work}/bin/docker" "${work}/no-docker"
t_assert_contains "${out}" "logs/old: a running container mounts it"

t_case "without the flag no log folder is looked at"
fixture
run -- --leftovers
t_assert_eq yes "$(exists "${hub}/logs/old")"
t_summary
