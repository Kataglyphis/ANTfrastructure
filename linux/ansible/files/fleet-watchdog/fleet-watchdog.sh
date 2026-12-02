#!/usr/bin/env bash
# Watches the monitoring host from another host (../../../monitoring/README.md#watchdog): a few misses in a row send one Nextcloud notification, the recovery another.
set -euo pipefail

: "${WATCH_ALERTMANAGER_URL:?}" "${WATCH_AUTH:?}" "${WATCH_HA_URL:?}" "${NEXTCLOUD_USER:?}"
container="${NEXTCLOUD_CONTAINER:-nextcloud-aio-nextcloud}"
threshold="${WATCH_MISSES:-3}"
name="${WATCH_NAME:-pi-1}"
state="${WATCH_STATE_DIR:-/var/lib/fleet-watchdog}"
mkdir -p "${state}"
misses="$(cat "${state}/misses" 2> /dev/null || echo 0)"
notified="$(cat "${state}/notified" 2> /dev/null || echo 0)"

# notify <subject> <message>: a notification in Nextcloud, which its app pushes to the phone, also away from home.
notify() {
  "${WATCH_NOTIFY:-docker}" exec --user www-data "${container}" php occ notification:generate "${NEXTCLOUD_USER}" "$1" -l "$2" > /dev/null
}

problems=()
# Alertmanager holds the always-firing Watchdog alert only while Prometheus evaluates the rules and hands them over.
alerts="$(curl -sk -m 15 -u "${WATCH_AUTH}" "${WATCH_ALERTMANAGER_URL}/api/v2/alerts?filter=alertname%3D%22Watchdog%22" || true)"
if ! python3 -c 'import json, sys; sys.exit(0 if json.loads(sys.argv[1] or "[]") else 1)' "${alerts}" 2> /dev/null; then
  problems+=("Prometheus or Alertmanager")
fi
ha="$(curl -s -m 15 -o /dev/null -w '%{http_code}' "${WATCH_HA_URL}" || true)"
[ "${ha}" = 200 ] || problems+=("Home Assistant (HTTP ${ha:-none})")

if [ "${#problems[@]}" -eq 0 ]; then
  if [ "${notified}" = 1 ]; then
    notify "${name} answers again" "The monitoring and Home Assistant on ${name} are back; alerts reach the phone again."
  fi
  echo 0 > "${state}/misses"
  echo 0 > "${state}/notified"
  echo "fleet-watchdog: ${name} answers"
  exit 0
fi

misses=$(( misses + 1 ))
echo "${misses}" > "${state}/misses"
echo "fleet-watchdog: ${name} miss ${misses}: ${problems[*]}"
if [ "${misses}" -ge "${threshold}" ] && [ "${notified}" != 1 ]; then
  notify "${name} does not answer: ${problems[*]}" \
    "Checked from $(hostname) ${misses} times in a row. While this lasts, no alert of the fleet reaches the phone."
  echo 1 > "${state}/notified"
fi
