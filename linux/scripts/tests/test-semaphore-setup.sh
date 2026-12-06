#!/usr/bin/env bash
# The Semaphore project is what semaphore-setup.sh says, run after run; see linux/ansible/README.md#semaphore-ui
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ANSIBLE_DIR="$(cd "${TESTS_DIR}/../../ansible" && pwd)"
SETUP="${ANSIBLE_DIR}/scripts/semaphore-setup.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
mkdir -p "${_work}/bin" "${_work}/api"
printf 'SEMAPHORE_ADMIN=admin\nSEMAPHORE_ADMIN_PASSWORD=S3CRET-PW\n' > "${_work}/semaphore.env"

# A curl that keeps each API collection as a JSON list in FAKE_API, and logs its arguments but never its stdin.
cat > "${_work}/bin/curl" <<'PY'
#!/usr/bin/env python3
import json
import os
import pathlib
import sys

args = sys.argv[1:]
root = pathlib.Path(os.environ["FAKE_API"])
with (root / "argv.log").open("a") as log:
    log.write(" ".join(args) + "\n")
method = args[args.index("--request") + 1]
path = args[-1].split("/api", 1)[1]
body = json.loads(sys.stdin.read() or "null") if "--data-binary" in args else None
if path == "/auth/login":
    sys.exit(0 if body == {"auth": "admin", "password": os.environ.get("FAKE_PASSWORD", "S3CRET-PW")} else 22)
parts = path.strip("/").split("/")
ident = int(parts.pop()) if parts[-1].isdigit() else None
# /project/7 is an item of /projects; /project/7/keys is a collection of its own.
name = "projects" if parts == ["project"] else "_".join(parts)
store = root / (name + ".json")
rows = json.loads(store.read_text()) if store.exists() else []
if method == "GET":
    print(json.dumps(rows))
elif method == "POST":
    row = dict(body, id=len(rows) + 1)
    rows.append(row)
    print(json.dumps(row))
elif method == "PUT":
    if body.get("id") != ident or not any(row["id"] == ident for row in rows):
        sys.exit(22)
    rows = [body if row["id"] == ident else row for row in rows]
store.write_text(json.dumps(rows))
PY
chmod +x "${_work}/bin/curl"

setup() { PATH="${_work}/bin:${PATH}" FAKE_API="${_work}/api" SEMAPHORE_ENV_FILE="${_work}/semaphore.env" bash "${SETUP}" "$@"; }
rows() { jq -r "$2" "${_work}/api/$1.json"; }

t_case "the first run creates the project, with one task at a time and alerts on"
t_assert_ok setup
t_assert_eq "Fleet 1 true" "$(rows projects '.[] | "\(.name) \(.max_parallel_tasks) \(.alert)"')"

t_case "the repository is this checkout's ansible directory, used in place"
t_assert_eq "${ANSIBLE_DIR}" "$(rows project_1_repositories '.[0].git_url')"
t_assert_eq "file inventory/hosts.yml" "$(rows project_1_inventory '.[0] | "\(.type) \(.inventory)"')"
t_assert_ok test -f "${ANSIBLE_DIR}/inventory/hosts.yml"

t_case "every template runs a playbook that exists"
t_assert_ok test "$(rows project_1_templates 'length')" -ge 3
while IFS= read -r _playbook; do
  t_assert_ok test -f "${ANSIBLE_DIR}/${_playbook}"
done < <(rows project_1_templates '.[].playbook')

t_case "the update runs on Sunday 04:30 and the backup on Saturday 07:00"
_scheduled() { rows project_1_schedules "$(printf '.[] | select(.cron_format == "%s" and .active) | .template_id' "$1")"; }
_playbook_of() { rows project_1_templates "$(printf '.[] | select(.id == %s) | .playbook' "$1")"; }
t_assert_eq "playbooks/update.yml" "$(_playbook_of "$(_scheduled '30 4 * * 0')")"
t_assert_eq "playbooks/backup.yml" "$(_playbook_of "$(_scheduled '0 7 * * 6')")"

t_case "the device and Windows lanes run before the fleet's update, which may reboot the control node"
t_assert_eq "playbooks/update-tasmota.yml" "$(_playbook_of "$(_scheduled '30 3 * * 0')")"
t_assert_eq "playbooks/update-bitshake.yml" "$(_playbook_of "$(_scheduled '40 3 * * 0')")"
t_assert_eq "playbooks/update-windows.yml" "$(_playbook_of "$(_scheduled '50 3 * * 0')")"

t_case "the exporters deploy nightly, and the monitoring server after them, since it writes the targets they serve"
t_assert_eq "playbooks/monitoring-agents.yml" "$(_playbook_of "$(_scheduled '17 2 * * *')")"
t_assert_eq "playbooks/monitoring-server.yml" "$(_playbook_of "$(_scheduled '47 2 * * *')")"
t_assert_eq "9" "$(rows project_1_schedules 'length')"

t_case "the GitHub copy starts daily at 01:15; the playbook decides when a set is due"
t_assert_eq "playbooks/backup-github.yml" "$(_playbook_of "$(_scheduled '15 1 * * *')")"

t_case "the drift check runs Saturday 06:00 as a Python script, before the backup at 07:00"
t_assert_eq "scripts/drift_check.py python" "$(_playbook_of "$(_scheduled '0 6 * * 6')") $(rows project_1_templates '.[] | select(.name == "Check for drift") | .app')"
t_assert_ok test -x "${ANSIBLE_DIR}/scripts/drift_check.py"

t_case "only the dry run passes ansible-playbook arguments, each its own list item"
t_assert_eq '["--check","--diff"]' "$(rows project_1_templates '.[] | select(.name == "Deploy the exporters (dry run)") | .arguments')"
t_assert_eq "[]" "$(rows project_1_templates '[.[] | select(.name != "Deploy the exporters (dry run)" and .name != "Check for drift") | .arguments] | unique | .[]')"

t_case "the backup and the update keep the names Home Assistant's overdue watchdogs count green runs by"
_package="${ANSIBLE_DIR}/../homeassistant/config/packages/semaphore_alert.yaml"
_watched_playbooks="$(sed -n 's/^ *\(.*\): input_datetime\.semaphore_[a-z]*_last_ok$/\1/p' "${_package}" | while IFS= read -r _name; do
  rows project_1_templates "$(printf '.[] | select(.name == "%s") | .playbook' "${_name}")"
done | sort | tr '\n' ' ')"
t_assert_eq "playbooks/backup.yml playbooks/update.yml " "${_watched_playbooks}"

t_case "the password reaches curl on stdin, never as an argument"
t_assert_fails grep -q -e S3CRET-PW "${_work}/api/argv.log"

t_case "a second run updates what is there and adds nothing"
_before="$(cat "${_work}"/api/*.json | jq -s 'map(length)')"
rows project_1_templates '.[0].playbook = "playbooks/moved.yml"' > "${_work}/edited" && cp "${_work}/edited" "${_work}/api/project_1_templates.json"
t_assert_ok setup
t_assert_eq "${_before}" "$(cat "${_work}"/api/*.json | jq -s 'map(length)')"
t_assert_fails grep -q -e moved.yml "${_work}/api/project_1_templates.json"

t_case "a refused login fails the run"
FAKE_PASSWORD=other t_assert_fails setup

t_case "a missing semaphore.env is named"
t_assert_contains "$(SEMAPHORE_ENV_FILE="${_work}/gone.env" bash "${SETUP}" 2>&1)" "gone.env"

t_summary
