#!/usr/bin/env bash
# Runs playbooks/backup.yml for real against local fakes: needs the ansible venv and age, so it is run by hand; see ../README.md#backups-to-the-nas
set -u
ANSIBLE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ANSIBLE_DIR}/../scripts/tests/test-harness.sh"
PLAYBOOK_BIN="${ANSIBLE_PLAYBOOK:-${HOME}/venvs/ansible/bin/ansible-playbook}"
t_skip_unless "ansible-playbook" test -x "${PLAYBOOK_BIN}"
t_skip_unless "age" command -v age-keygen

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
repo="${_work}/aio/borg" ha="${_work}/ha" nas="${_work}/nas" secret="${_work}/secret"
mkdir -p "${repo}/data/0" "${ha}" "${nas}" "${secret}"
age-keygen -o "${_work}/key.txt" 2> /dev/null
recipient="$(age-keygen -y "${_work}/key.txt")"

repo_config() { printf '[repository]\nversion = 1\nid = %s\n' "$1" > "${repo}/config"; }
repo_config "$(printf 'a%.0s' $(seq 64))"
head -c 4096 /dev/urandom > "${repo}/data/0/1"
# Borg rewrites its index on every commit; the read-back dates the mirror by it.
echo "INDEX" > "${repo}/index.1"
echo "SECRET-WG-KEY" > "${secret}/wg0.conf"
python3 -c 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("pragma journal_mode=wal"); c.execute("create table task(log)"); c.execute("insert into task values (\"RUN-7-LOG\")"); c.commit()' "${secret}/history.sqlite"
# archive_list <hours ago>: AIO's list, its last line dated in UTC.
archive_list() { echo "20261026_040135-nextcloud-aio,$(date -u -d "-$1 hours" '+%Y-%m-%d %H:%M:%S')" > "${_work}/aio/list"; }
archive_list 2
# ha_archive <name> <hours ago> <protected>
ha_archive() {
  python3 - "${ha}/$1" "$(date -d "-$2 hours" --iso-8601=seconds)" "$3" <<'PY'
import io
import json
import sys
import tarfile

meta = json.dumps({"name": sys.argv[1], "date": sys.argv[2], "protected": sys.argv[3] == "true"}).encode()
with tarfile.open(sys.argv[1], "w") as tar:
    info = tarfile.TarInfo("./backup.json")
    info.size = len(meta)
    tar.addfile(info, io.BytesIO(meta))
PY
}
ha_archive old.tar 30 true
ha_archive new.tar 3 true

# The monitoring's stores: a fake nerdctl that writes its calls down, and a volume with one known file in it.
mkdir -p "${_work}/prom-volume" "${_work}/stage"
printf 'PROM-SAMPLES-1\n' > "${_work}/prom-volume/block-1"
cat > "${_work}/fake-nerdctl" <<FAKE
#!/usr/bin/env bash
echo "\$*" >> "${_work}/nerdctl.log"
FAKE
chmod +x "${_work}/fake-nerdctl"
cat > "${_work}/hosts.yml" <<EOF
all:
  hosts:
    hub:
      ansible_connection: local
      backup_root: ${nas}
      backup_age_recipients: [${recipient}]
      backup_homeassistant: true
      backup_homeassistant_dir: ${ha}
      backup_homeassistant_keep: 1
      backup_secret_paths: [${secret}/wg0.conf, ${secret}/history.snapshot, ${_work}/stage/prometheus.tar]
      backup_monitoring_data: true
      backup_monitoring_compose: ${_work}/compose.yaml
      backup_monitoring_stage: ${_work}/stage
      backup_monitoring_volumes: [{name: prometheus, volume: ${_work}/prom-volume}]
      backup_nerdctl: ${_work}/fake-nerdctl
      backup_sqlite_snapshots: [{src: ${secret}/history.sqlite, dest: ${secret}/history.snapshot}]
    aio:
      ansible_connection: local
      backup_nextcloud_aio_repo: ${repo}
      backup_nextcloud_aio_archives_list: ${_work}/aio/list
EOF
run() {
  (cd "${ANSIBLE_DIR}" && "${PLAYBOOK_BIN}" -i "${_work}/hosts.yml" -e backup_hub=hub -e "backup_verify_textfile=${_work}/backup.prom" playbooks/backup.yml "$@") > "${_work}/run.log" 2>&1
}
copy="${nas}/nextcloud/aio/borg"

t_case "a green run mirrors the repo, copies the newest encrypted archive and bundles the secrets"
t_assert_ok run
t_assert_ok cmp "${repo}/data/0/1" "${copy}/data/0/1"
t_assert_fails test -e "${repo}/aio-lockfile"
t_assert_eq "new.tar" "$(ls "${nas}/homeassistant")"
bundle="$(ls "${nas}"/secrets/hub/*.age)"
t_assert_eq "SECRET-WG-KEY" "$(age -d -i "${_work}/key.txt" "${bundle}" | tar -xzOf - --wildcards '*/wg0.conf')"
# The snapshot in the bundle opens as a database of its own, without the live one's -wal beside it.
mkdir -p "${_work}/restored" && age -d -i "${_work}/key.txt" "${bundle}" | tar -xzf - -C "${_work}/restored" --wildcards '*/history.snapshot'
t_assert_eq "RUN-7-LOG" "$(python3 -c 'import sqlite3, sys; print(sqlite3.connect(sys.argv[1]).execute("select log from task").fetchone()[0])' "$(find "${_work}/restored" -name history.snapshot)")"
t_assert_fails grep -q -e SECRET-WG-KEY "${bundle}"
t_assert_contains "$(cat "${_work}/run.log")" "BACKUP: nextcloud aio: newest archive 20261026_040135-nextcloud-aio"

t_case "the copies are read back from the NAS: each whole, each dated"
prom="$(cat "${_work}/backup.prom")"
t_assert_contains "${prom}" 'fleet_backup_verified{source="secrets-hub"} 1'
t_assert_contains "${prom}" 'fleet_backup_verified{source="nextcloud-aio"} 1'
t_assert_contains "${prom}" 'fleet_backup_verified{source="homeassistant"} 1'
t_assert_fails grep -q -e 'fleet_backup_newest_timestamp_seconds{source="[a-z-]*"} 0$' "${_work}/backup.prom"

t_case "a bundle whose header names too few keys, or no bundle at all, reads back as broken"
verify() { python3 "${ANSIBLE_DIR}/scripts/backup_verify.py" --target "${nas}" "$@"; }
t_assert_contains "$(verify --recipients 2 --secrets hub)" 'fleet_backup_verified{source="secrets-hub"} 0'
t_assert_contains "$(verify --secrets nobody)" 'fleet_backup_verified{source="secrets-nobody"} 0'

t_case "the mirror follows deletions, and the NAS keeps only the newest Home Assistant copies"
rm "${repo}/data/0/1"
ha_archive newer.tar 1 true
t_assert_ok run
t_assert_fails test -e "${copy}/data/0/1"
t_assert_eq "newer.tar" "$(ls "${nas}/homeassistant")"

t_case "AIO writing its repo (lock.roster): not copied, the run fails, the other sources still go"
touch "${repo}/lock.roster" "${repo}/data/0/2"
rm "${nas}/homeassistant/newer.tar"
t_assert_fails run
t_assert_fails test -e "${copy}/data/0/2"
t_assert_fails test -e "${repo}/aio-lockfile"
t_assert_eq "newer.tar" "$(ls "${nas}/homeassistant")"
t_assert_contains "$(cat "${_work}/run.log")" "the repo is busy (roster)"
rm "${repo}/lock.roster"

t_case "someone else's aio-lockfile is left alone and stops the copy"
echo "external sync" > "${repo}/aio-lockfile"
t_assert_fails run
t_assert_eq "external sync" "$(cat "${repo}/aio-lockfile")"
t_assert_fails test -e "${copy}/data/0/2"

t_case "a lockfile a killed run of ours left behind is taken over, reported and released"
echo "ansible-backup 20261024-070000 hub" > "${repo}/aio-lockfile"
t_assert_ok run
t_assert_fails test -e "${repo}/aio-lockfile"
t_assert_ok test -e "${copy}/data/0/2"
t_assert_contains "$(cat "${_work}/run.log")" "took over a stale aio-lockfile"

t_case "a recreated repo does not replace the NAS copy's history, unless that is asked for"
repo_config "$(printf 'b%.0s' $(seq 64))"
t_assert_fails run
t_assert_contains "$(cat "${_work}/run.log")" "if it was recreated on purpose"
t_assert_ok run -e backup_nextcloud_accept_new_repo=true
t_assert_fails test -e "${repo}/aio-lockfile"

t_case "an AIO that stopped backing up is copied, then fails the run"
archive_list 100
touch "${repo}/data/0/3"
t_assert_fails run
t_assert_ok test -e "${copy}/data/0/3"
t_assert_contains "$(cat "${_work}/run.log")" "AIO stopped backing up"
archive_list 2

t_case "an unreachable AIO host fails only its own source: the later sources still go"
cat > "${_work}/gone.yml" <<'EOF'
all:
  hosts:
    gone:
      ansible_host: 127.0.0.1
      ansible_port: 1
      backup_nextcloud_aio_repo: /nonexistent
EOF
rm "${nas}/homeassistant/newer.tar"
t_assert_fails run -i "${_work}/gone.yml"
t_assert_eq "newer.tar" "$(ls "${nas}/homeassistant")"
t_assert_contains "$(cat "${_work}/run.log")" "BACKUP: nextcloud gone: unreachable"
t_assert_contains "$(cat "${_work}/run.log")" "1 source(s) failed: nextcloud gone"

t_case "an rsync that fails once with the NAS's EAGAIN is retried, and the run is green"
real_rsync="$(command -v rsync)"
mkdir -p "${_work}/flaky-bin"
cat > "${_work}/flaky-bin/rsync" <<FLAKY
#!/usr/bin/env bash
if [ ! -e "${_work}/rsync-failed-once" ]; then
  : > "${_work}/rsync-failed-once"
  echo "rsync: readdir failed: Resource temporarily unavailable (11)" >&2
  exit 10
fi
exec "${real_rsync}" "\$@"
FLAKY
chmod +x "${_work}/flaky-bin/rsync"
rm -f "${_work}/rsync-failed-once"
_saved_path="${PATH}"
PATH="${_work}/flaky-bin:${PATH}"
t_assert_ok run -e backup_rsync_retry_delay=1
PATH="${_saved_path}"
t_assert_contains "$(cat "${_work}/run.log")" "FAILED - RETRYING"
t_assert_ok diff -r "${repo}" "${copy}"

t_case "the monitoring's stores stop, their volume is copied into the bundle, and they start again"
rm -f "${_work}/nerdctl.log"
t_assert_ok run
t_assert_eq "compose -f ${_work}/compose.yaml stop prometheus loki" "$(sed -n 1p "${_work}/nerdctl.log")"
t_assert_eq "compose -f ${_work}/compose.yaml start prometheus loki" "$(sed -n 2p "${_work}/nerdctl.log")"
bundle="$(ls -t "${nas}"/secrets/hub/*.age | head -1)"
t_assert_eq "PROM-SAMPLES-1" "$(age -d -i "${_work}/key.txt" "${bundle}" | tar -xOzf - --wildcards '*/stage/prometheus.tar' | tar -xOf - --wildcards '*block-1')" "the volume's file is in the bundle"
t_assert_fails test -e "${_work}/stage/prometheus.tar"

t_case "a copy that fails still starts the stores again, and the run fails"
rm -f "${_work}/nerdctl.log"
t_assert_fails run -e "backup_monitoring_volumes=[{name: prometheus, volume: ${_work}/no-such-volume}]"
t_assert_eq "compose -f ${_work}/compose.yaml stop prometheus loki" "$(sed -n 1p "${_work}/nerdctl.log")"
t_assert_eq "compose -f ${_work}/compose.yaml start prometheus loki" "$(sed -n 2p "${_work}/nerdctl.log")"

t_case "an unencrypted Home Assistant archive stays on the Pi"
ha_archive plain.tar 0 false
t_assert_fails run
t_assert_fails test -e "${nas}/homeassistant/plain.tar"
t_assert_contains "$(cat "${_work}/run.log")" "is not encrypted"

t_summary
