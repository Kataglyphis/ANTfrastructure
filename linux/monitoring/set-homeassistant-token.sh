#!/usr/bin/env bash
# Checks a long-lived Home Assistant token, stores it and deploys it for Prometheus (README.md#home-assistant): <token>, or - for stdin.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "${here}/../.." && pwd)"
ha="${HOMEASSISTANT_URL:-http://127.0.0.1:8123}"
token_file="${repo}/linux/homeassistant/prometheus-token"
playbook_bin="${ANSIBLE_PLAYBOOK:-${HOME}/venvs/ansible/bin/ansible-playbook}"

case "${1:-}" in
  "") echo "usage: $(basename "$0") <token> | -   (- reads it from stdin)" >&2; exit 2 ;;
  -) IFS= read -r token ;;
  *) token="$1" ;;
esac
token="$(tr -d '[:space:]' <<< "${token}")"
[ -n "${token}" ] || { echo "set-homeassistant-token.sh: the token is empty" >&2; exit 2; }

# One try only: Home Assistant bans an address after a few failed logins, 127.0.0.1 too, and the alerts reach the phone through it.
code="$(curl -s -m 10 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer ${token}" "${ha}/api/")"
case "${code}" in
  200) echo "Home Assistant accepts the token." ;;
  401|403) echo "set-homeassistant-token.sh: Home Assistant refused the token (HTTP ${code}); nothing was stored" >&2; exit 1 ;;
  *) echo "set-homeassistant-token.sh: Home Assistant did not answer as expected (HTTP ${code}); nothing was stored" >&2; exit 1 ;;
esac
[ "$(curl -s -m 10 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer ${token}" "${ha}/api/prometheus")" = 200 ] \
  || { echo "set-homeassistant-token.sh: /api/prometheus does not answer; is packages/prometheus_export.yaml loaded (restart Home Assistant)?" >&2; exit 1; }

umask 077
printf '%s\n' "${token}" > "${token_file}"
echo "Stored in ${token_file#"${repo}/"} (gitignored, mode 0600)."

# The server run hands the token to Prometheus and adds Home Assistant as a target.
(cd "${repo}/linux/ansible" && "${playbook_bin}" playbooks/monitoring-server.yml) > /dev/null \
  || { echo "set-homeassistant-token.sh: the server run failed; run playbooks/monitoring-server.yml by hand to see why" >&2; exit 1; }

for _ in $(seq 1 30); do
  health="$(curl -s -m 5 'http://127.0.0.1:9090/api/v1/targets?state=active' \
    | python3 -c 'import json,sys; t=[x for x in json.load(sys.stdin)["data"]["activeTargets"] if x["labels"]["job"]=="homeassistant"]; print(t[0]["health"] if t else "none")')"
  [ "${health}" = up ] && break
  sleep 5
done
[ "${health}" = up ] || { echo "set-homeassistant-token.sh: Prometheus reports the homeassistant target as ${health}" >&2; exit 1; }
series="$(curl -s -m 5 --data-urlencode 'query=count({__name__=~"hass_sensor_(power|energy)_.*"})' http://127.0.0.1:9090/api/v1/query \
  | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)')"
echo "Prometheus reads Home Assistant: ${series} power and energy series. The Fleet overview's Energy panel fills from now on."
