#!/usr/bin/env bash
# flutter-storage-mirror.py: what the command it starts sees of a filled, an empty and a missing engine store; not covered: the flutter tool itself.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
MIRROR="${TESTS_DIR}/../06-packaging/flutter-storage-mirror.py"
t_skip_unless "a POSIX Python" t_posix_python
unset FLUTTER_STORAGE_BASE_URL

_W="$(t_mktemp -d)"
_ZIP=flutter_infra_release/flutter/abc/dart-sdk-linux-riscv64.zip
mkdir -p "${_W}/empty" "${_W}/store/${_ZIP%/*}"
printf 'dart' > "${_W}/store/${_ZIP}"
# Stands in for the flutter tool: asks the URL it is given for a file the store has and for one it lacks, then another local address.
cat > "${_W}/tool.py" <<'PY'
import http.client
import os
import sys


def ask(host: str, path: str) -> str:
    connection = http.client.HTTPConnection(host, int(port), timeout=10)
    try:
        connection.request("GET", path)
    except ConnectionRefusedError:
        return "refused"
    answer = connection.getresponse()
    return f"{answer.status} {answer.read().decode()}" if answer.status == 200 else str(answer.status)


url, path = os.environ["FLUTTER_STORAGE_BASE_URL"], "/" + sys.argv[1]
own, port = url.removeprefix("http://").split(":")
print("url", url)
print("held", ask(own, path))
print("missing", ask(own, path + ".sha256"))
print("elsewhere", ask("127.0.0.2", path))
print("inherited", os.environ.get("PUB_CACHE"))
sys.exit(5)
PY

# _mirror <store> <command...>: its output in _OUT, the port left out, and its exit code in _RC; a mirror that outlives its command runs into the limit.
_mirror() {
  local store="$1"
  shift
  _RC=0
  timeout 60 python3 -I "${MIRROR}" "${store}" -- "$@" > "${_W}/out" 2>&1 || _RC=$?
  _OUT="$(sed -E 's/^(url http:\/\/127\.0\.0\.1:)[0-9]+$/\1PORT/' "${_W}/out")"
}

t_case "the command sees the store on a loopback port, and gets its own environment and exit code through (mutation)"
PUB_CACHE=/var/cache/pub _mirror "${_W}/store" python3 -I "${_W}/tool.py" "${_ZIP}"
t_assert_eq "url http://127.0.0.1:PORT
held 200 dart
missing 404
elsewhere refused
inherited /var/cache/pub" "${_OUT}" "the store, a 404 for what it lacks, no other address, no line of the mirror's own"
t_assert_eq 5 "${_RC}" "the command's exit code"

t_case "nothing listens on that port once the command is done (mutation)"
_URL="$(sed -n 's/^url //p' "${_W}/out")"
t_assert_contains "$(FLUTTER_STORAGE_BASE_URL="${_URL}" python3 -I "${_W}/tool.py" "${_ZIP}" 2>&1)" "held refused"

t_case "a second mirror starts beside a running one, as in lanes that build at the same time (mutation)"
_mirror "${_W}/store" python3 -I "${MIRROR}" "${_W}/store" -- python3 -I "${_W}/tool.py" "${_ZIP}"
t_assert_contains "${_OUT}" "held 200 dart"
t_assert_eq 5 "${_RC}" "the exit code through both"

t_case "an empty store starts the command against Google's host and keeps its exit code (mutation)"
_mirror "${_W}/empty" bash -c 'printenv FLUTTER_STORAGE_BASE_URL; exit 7'
t_assert_eq "" "${_OUT}" "no mirror is named to the command"
t_assert_eq 7 "${_RC}" "the command's exit code"

t_case "a store that is not there stops the build instead of asking Google's host (mutation)"
_mirror "${_W}/no-store" bash -c 'echo started'
t_assert_eq 1 "${_RC}" "a forgotten mount fails"
t_assert_eq 0 "$(grep -c '^started$' "${_W}/out" || true)" "and the command never starts"

t_summary
