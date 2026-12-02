#!/usr/bin/env bash
# fleet-watchdog.sh against a local HTTP server and a fake docker: no push while alive, one after three misses, one on recovery; see linux/monitoring/README.md#watchdog
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
WATCHDOG="${TESTS_DIR}/../../ansible/files/fleet-watchdog/fleet-watchdog.sh"
t_skip_unless "python3" command -v python3

_work="$(mktemp -d)"
mkdir -p "${_work}/www/api/v2" "${_work}/www/ha" "${_work}/state"
echo '<html>Home Assistant</html>' > "${_work}/www/ha/index.html"
cat > "${_work}/docker" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${PUSH_LOG}"
FAKE
chmod +x "${_work}/docker"
port="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
python3 -m http.server "${port}" --bind 127.0.0.1 --directory "${_work}/www" > /dev/null 2>&1 &
_server=$!
trap 'kill "${_server}" 2> /dev/null; rm -rf "${_work}"' EXIT
for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:${port}/" && break; sleep 0.1; done

# alerts <json>: what Alertmanager answers for the Watchdog filter.
alerts() { printf '%s' "$1" > "${_work}/www/api/v2/alerts"; }
check() {
  PUSH_LOG="${_work}/push.log" WATCH_NOTIFY="${_work}/docker" WATCH_STATE_DIR="${_work}/state" WATCH_NAME=pi-1 \
    WATCH_ALERTMANAGER_URL="http://127.0.0.1:${port}" WATCH_AUTH=admin:pw WATCH_HA_URL="http://127.0.0.1:${port}/${HA_PATH:-ha/}" \
    NEXTCLOUD_USER=owner bash "${WATCHDOG}"
}
# pushes: how many notifications the fake docker was asked to send.
pushes() { grep -c . "${_work}/push.log" 2> /dev/null || echo 0; }

t_case "the Watchdog alert in Alertmanager and Home Assistant answering: no push"
alerts '[{"labels":{"alertname":"Watchdog"}}]'
t_assert_contains "$(check)" "pi-1 answers"
t_assert_eq "0" "$(pushes)"

t_case "no Watchdog alert: a miss each check, one push at the third, none at the fourth"
alerts '[]'
t_assert_contains "$(check)" "miss 1: Prometheus or Alertmanager"
check > /dev/null
t_assert_eq "0" "$(pushes)"
check > /dev/null
t_assert_eq "1" "$(pushes)"
t_assert_contains "$(cat "${_work}/push.log")" "occ notification:generate owner pi-1 does not answer: Prometheus or Alertmanager"
check > /dev/null
t_assert_eq "1" "$(pushes)"

t_case "back again: one push that says so, and the count starts over"
alerts '[{"labels":{"alertname":"Watchdog"}}]'
check > /dev/null
t_assert_eq "2" "$(pushes)"
t_assert_contains "$(tail -n 1 "${_work}/push.log")" "pi-1 answers again"
t_assert_eq "0" "$(cat "${_work}/state/misses")"

t_case "Home Assistant down counts as a miss, named with its HTTP status"
t_assert_contains "$(HA_PATH=gone/ check)" "Home Assistant (HTTP 404)"

t_case "a recovery without a push before it stays quiet"
check > /dev/null
t_assert_eq "2" "$(pushes)"

t_summary
