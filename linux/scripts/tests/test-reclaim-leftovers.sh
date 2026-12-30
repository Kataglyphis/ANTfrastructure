#!/usr/bin/env bash
# Real folders and a fake nerdctl: pins what the leftovers step removes and what it keeps.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/reclaim-fixture.sh"
work="$(reclaim_fixture_quiet "$@")"
printf '#!/usr/bin/env bash\nprintf "Avail\\n900G\\n"\n' > "${work}/bin/df"
old="$(date -u -d '2 days ago' +%Y-%m-%dT%H:%M:%SZ)"
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
own="${work}/containers"
cat > "${work}/bin/more" <<EOF
#!/usr/bin/env bash
case "\$*" in
  "ps -a --format"*) printf '%s\n' done-old done-new live never-old never-new cut-old cut-new cut-now no-folder labelled compose restart odd gone ;;
  "inspect --type container"*)
    case "\${*: -1}" in
      done-old) echo 'exited|${old}|${old}|/l/x.log|{}' ;;
      done-new) echo 'exited|${now}|${old}|/l/x.log|{}' ;;
      live) echo 'running|${old}|${old}|/l/x.log|{}' ;;
      never-old|cut-old|cut-new|cut-now|no-folder) echo "||${old}|${own}/\${*: -1}/x.log|{}" ;;
      never-new) echo 'created|0001-01-01T00:00:00Z|${now}|/l/x.log|{}' ;;
      labelled) echo 'exited|${old}|${old}|/l/x.log|{"kataglyphis.keep":"reading it"}' ;;
      compose) echo 'exited|${old}|${old}|/l/x.log|{"com.docker.compose.project":"llm"}' ;;
      restart) echo 'exited|${old}|${old}|/l/x.log|{"containerd.io/restart.policy":"always"}' ;;
      odd) echo 'exited|garbled|garbled|/l/x.log|{}' ;;
    esac ;;
esac
EOF
chmod +x "${work}/bin/"*
runs="${work}/runs"

# own_folder <name> <last write> [started]: the files nerdctl keeps beside a container's log; only a started one has a start time.
own_folder() {
  mkdir -p "${own}/$1"
  printf 'line\n' > "${own}/$1/x.log"
  [ $# -lt 3 ] || printf '{"started_at":"2026-01-01T00:00:00Z","create_error":false}\n' > "${own}/$1/lifecycle.json"
  find "${own}/$1" -exec touch -d "$2" {} +
}
own_folder never-old '2 days ago'
own_folder cut-old '4 days ago' started
own_folder cut-new '2 days ago' started
own_folder cut-now '10 minutes ago' started

fixture() {
  local run
  for run in finished fresh; do
    mkdir -p "${runs}/${run}/consumers/repo"
    printf 'x\n' > "${runs}/${run}/consumers/repo/f"
    printf '{}\n' > "${runs}/${run}/receipt.json"
  done
  find "${runs}/finished" -exec touch -d '2 days ago' {} +
  : > "${work}/calls"
}

# [VAR=value...] [-- args...]
reclaim() {
  local -a vars=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do vars+=("$1"); shift; done
  reclaim_fixture_run "${work}" FAKE_NERDCTL_MORE="${work}/bin/more" FAKE_VOLROOT="${work}/none" FAKE_VOLUMES='' \
    FAKE_MOUNT_NAME= FAKE_MOUNT_SOURCE=/srv/data FAKE_CONTAINERS= FAKE_PS_FAIL= "${vars[@]}" \
    -- --leftovers --acceptance-root="${runs}" "${@:2}"
}
removed() { sed -n 's/^nerdctl container rm //p' "${work}/calls" | paste -sd' ' -; }

t_case "only containers that ended, or were created and never started, a day ago go"
fixture
out="$(reclaim)"
t_assert_eq "done-old never-old cut-old" "$(removed)"
t_assert_contains "${out}" "keeping container live: it is running"
t_assert_contains "${out}" "keeping container compose: a service"
t_assert_contains "${out}" "keeping container restart: a service"
t_assert_contains "${out}" "keeping container gone: it is unreadable"
t_assert_contains "${out}" "keeping container odd: its end time is unreadable"
t_assert_contains "${out}" "keeping container done-new: stopped within 24 hours"
t_assert_contains "${out}" "keeping container labelled: labelled kataglyphis.keep"

t_case "a container that a restart cut off has no recorded end: it stays 72 hours after the last thing it wrote"
t_assert_contains "${out}" "keeping container cut-new: stopped within 72 hours"
t_assert_contains "${out}" "keeping container cut-now: stopped within 72 hours"
t_assert_contains "${out}" "keeping container no-folder: its end time is unreadable"

t_case "a finished acceptance loses its checkouts and keeps its receipt"
t_assert_eq "no yes yes" "$(exists "${runs}/finished/consumers") $(exists "${runs}/finished/receipt.json") $(exists "${runs}/fresh/consumers")"

t_case "a mounted checkout stays, and so does every one when the mounts cannot be read"
fixture
reclaim FAKE_CONTAINERS=c1 FAKE_MOUNT_SOURCE="${runs}/finished/consumers/repo" > /dev/null
t_assert_eq yes "$(exists "${runs}/finished/consumers")"
reclaim FAKE_PS_FAIL=1 > /dev/null || true
t_assert_eq yes "$(exists "${runs}/finished/consumers")"

t_case "a dry run names both and removes nothing"
fixture
out="$(reclaim -- --dry-run)"
t_assert_contains "${out}" "would remove stopped container done-old"
t_assert_contains "${out}" "would remove acceptance checkouts"
t_assert_eq " yes" "$(removed) $(exists "${runs}/finished/consumers")"

t_case "without the flag nothing of it runs, and a bad age is refused"
fixture
reclaim_fixture_run "${work}" FAKE_NERDCTL_MORE="${work}/bin/more" FAKE_CONTAINERS= FAKE_PS_FAIL= FAKE_VOLUMES='' FAKE_VOLROOT="${work}/none" -- > /dev/null
t_assert_eq " yes" "$(removed) $(exists "${runs}/finished/consumers")"
status=0
t_capture_command out status reclaim -- --leftover-age-hours=x
t_assert_eq 2 "${status}"
t_summary
