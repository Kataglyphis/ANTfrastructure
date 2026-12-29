#!/usr/bin/env bash
# Creates or updates the Semaphore project that runs this directory's playbooks; see linux/ansible/README.md#semaphore-ui
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
url="${SEMAPHORE_URL:-http://127.0.0.1:3000}"
env_file="${SEMAPHORE_ENV_FILE:-${here}/../homeassistant/semaphore.env}"
project_name="${SEMAPHORE_PROJECT:-Fleet}"

# name|playbook|cron in SEMAPHORE_SCHEDULE_TIMEZONE (empty: by hand only)[|arguments, split at spaces[|app, default ansible]]
templates=(
  'Ping the fleet|playbooks/ping.yml|'
  # Before the fleet's update: that one may reboot the control node five minutes after it ends.
  'Update the Tasmota plugs|playbooks/update-tasmota.yml|30 3 * * 0'
  'Update the bitShake reader|playbooks/update-bitshake.yml|40 3 * * 0'
  'Update Windows|playbooks/update-windows.yml|50 3 * * 0'
  'Update the fleet|playbooks/update.yml|30 4 * * 0'
  # By hand: the PCs are not always on.
  'Update my PCs|playbooks/update-pcs.yml|'
  'Back up to the NAS|playbooks/backup.yml|0 7 * * 6'
  # Daily, before the exporters; the playbook writes a set only once the newest is 3 days old.
  'Back up the GitHub repositories|playbooks/backup-github.yml|15 1 * * *'
  'Report the Tasmota plugs|playbooks/report-tasmota.yml|'
  # Nightly, so a host added to the inventory is monitored the next morning; the server after the exporters, whose targets it writes.
  'Deploy the exporters|playbooks/monitoring-agents.yml|17 2 * * *'
  'Deploy the monitoring server|playbooks/monitoring-server.yml|47 2 * * *'
  'Deploy the exporters (dry run)|playbooks/monitoring-agents.yml||--check --diff'
  # Before the backup: a dry run that would change something means a host drifted from the repository.
  'Check for drift|scripts/drift_check.py|0 6 * * 6|playbooks/monitoring-agents.yml playbooks/monitoring-server.yml|python'
)

[ -r "${env_file}" ] || { echo "semaphore-setup.sh: cannot read ${env_file} (copy semaphore.env.example first)" >&2; exit 2; }
setting() { sed -n "s/^$1=//p" "${env_file}" | head -n 1; }

jar="$(mktemp)"
trap 'rm -f "${jar}"' EXIT

# api <method> <path> [json]: the body goes in on stdin, so the password never shows in a process list.
api() {
  local method="$1" path="$2" body="${3:-}"
  local -a send=()
  if [ -n "${body}" ]; then send=(--header 'Content-Type: application/json' --data-binary @-); fi
  curl --silent --show-error --fail --max-time 30 --cookie "${jar}" --cookie-jar "${jar}" \
    --request "${method}" "${send[@]}" "${url}/api${path}" <<<"${body}"
}

# ensure <list path> <item path> <name field> <json>: updates the object of that name or creates it, and prints its id.
ensure() {
  local list="$1" item="$2" field="$3" body="$4" name id
  name="$(jq -r --arg f "${field}" '.[$f]' <<<"${body}")"
  id="$(api GET "${list}" | jq -r --arg f "${field}" --arg n "${name}" 'map(select(.[$f] == $n))[0].id // empty')"
  if [ -z "${id}" ]; then
    api POST "${list}" "${body}" | jq -r .id
  else
    api PUT "${item}/${id}" "$(jq --argjson id "${id}" '. + {id: $id}' <<<"${body}")" > /dev/null
    echo "${id}"
  fi
}

api POST /auth/login "$(jq -n --arg u "$(setting SEMAPHORE_ADMIN)" --arg p "$(setting SEMAPHORE_ADMIN_PASSWORD)" \
  '{auth: $u, password: $p}')" > /dev/null

# One task at a time: a backup must not copy from a host the update is rebooting. alert: a failed task reaches the phone.
project="$(ensure /projects /project name "$(jq -n --arg n "${project_name}" '{name: $n, max_parallel_tasks: 1, alert: true}')")"
base="/project/${project}"
obj() { jq -n --argjson project_id "${project}" "$@"; }

# The deploy key is read from .ssh/ through ssh_config, so the inventory carries Semaphore's empty key.
key="$(ensure "${base}/keys" "${base}/keys" name "$(obj '{name: "None", type: "none", project_id: $project_id}')")"
# A local path is used in place: what a run sees is the checkout, uncommitted lines and gitignored host_vars included.
repository="$(ensure "${base}/repositories" "${base}/repositories" name "$(obj --arg d "${here}" --argjson k "${key}" \
  '{name: "linux/ansible", project_id: $project_id, git_url: $d, git_branch: "", ssh_key_id: $k}')")"
inventory="$(ensure "${base}/inventory" "${base}/inventory" name "$(obj --argjson k "${key}" --argjson r "${repository}" \
  '{name: "fleet", project_id: $project_id, type: "file", inventory: "inventory/hosts.yml", ssh_key_id: $k, repository_id: $r}')")"
# profile_tasks ends each log with its slowest tasks.
environment="$(ensure "${base}/environment" "${base}/environment" name "$(obj '{name: "fleet", project_id: $project_id, json: "{}",
  env: ({ANSIBLE_CALLBACKS_ENABLED: "ansible.posix.profile_tasks", PROFILE_TASKS_TASK_OUTPUT_LIMIT: "10"} | tojson)}')")"

for entry in "${templates[@]}"; do
  IFS='|' read -r name playbook cron arguments app <<<"${entry}"
  template="$(ensure "${base}/templates" "${base}/templates" name "$(obj --arg n "${name}" --arg p "${playbook}" \
    --argjson i "${inventory}" --argjson r "${repository}" --argjson e "${environment}" --arg a "${arguments:-}" --arg app "${app:-ansible}" \
    '{project_id: $project_id, name: $n, playbook: $p, app: $app, type: "",
      arguments: ($a | split(" ") | map(select(. != "")) | tojson),
      inventory_id: $i, repository_id: $r, environment_id: $e}')")"
  if [ -n "${cron}" ]; then
    ensure "${base}/schedules" "${base}/schedules" name "$(obj --arg n "${name}" --arg c "${cron}" --argjson t "${template}" \
      '{project_id: $project_id, name: $n, cron_format: $c, template_id: $t, active: true}')" > /dev/null
  fi
  echo "${name}: ${playbook}${cron:+, scheduled ${cron}}"
done
echo "Semaphore project ${project_name} is set up at ${url}/project/${project}"
