#!/usr/bin/env bash
# The registry client and its three scripts. registry_pin_ref pins an index's own digest and never its first child; see docs/addon-images.md#has-no-linuxamd64-child
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/01-core/*.sh linux/scripts/01-core/registry*.py linux/scripts/02-toolchain/registry-platform-digest.py
FIX="${TESTS_DIR}/fixtures/registry-digest"
CORE="${TESTS_DIR}/../01-core"
PINNING="${CORE}/digest-pinning.sh"
WORK="$(t_mktemp -d)"
export DOCKER_CONFIG="${WORK}/docker" STUB_CALLS="${WORK}/calls"
mkdir -p "${DOCKER_CONFIG}"
STUB_PID=""
PORT=""

sha_of() { printf 'sha256:%s' "$(sha256sum "$1" | cut -d' ' -f1)"; }
child() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[int(sys.argv[2])]["Descriptor"]["digest"])' "${FIX}/verbose-index.json" "$1"; }

# <manifest file> [mode] [blob file]: (re)starts the loopback registry serving that file.
serve() {
  stop_registry
  rm -f "${WORK}/port"
  : > "${WORK}/registry.log"
  python3 "${FIX}/registry_stub.py" --manifest "$1" --mode "${2:-normal}" --blob "${3:-}" \
    --port-file "${WORK}/port" --log "${WORK}/registry.log" &
  STUB_PID=$!
  t_wait_file "${WORK}/port" 50 || return 1
  PORT="$(cat "${WORK}/port")"
}
stop_registry() {
  if [ -n "${STUB_PID}" ]; then kill "${STUB_PID}" 2>/dev/null; wait "${STUB_PID}" 2>/dev/null; fi
  STUB_PID=""
  return 0
}

# <verbose fixture> <tag>: registry_pin_ref through the stub nerdctl, as callers run it (conditional, so its diagnostics print); stderr to ${WORK}/stderr.
pin() {
  STUB_VERBOSE="$1" STUB_INDEX="${FIX}/index.json" bash -c 'set -euo pipefail; source "$1"; registry_pin_ref "$2" "$3" || exit $?' \
    _ "${PINNING}" "${FIX}/nerdctl" "127.0.0.1:${PORT}/kataglyphis/image:$2" 2>"${WORK}/stderr"
}

printf '{}' > "${DOCKER_CONFIG}/config.json"

t_case "an index pins its own digest, which the registry serves, not its first child"
serve "${FIX}/index.json"
t_assert_eq "127.0.0.1:${PORT}/kataglyphis/image@$(sha_of "${FIX}/index.json")" "$(pin "${FIX}/verbose-index.json" latest)"
t_assert_no_grep "${WORK}/stderr" "$(child 0)"

t_case "the registry is asked for the tag with every index and manifest type in Accept"
t_assert_grep "${WORK}/registry.log" "manifest /v2/kataglyphis/image/manifests/latest accept=application/vnd.oci.image.index.v1.json"
t_assert_grep "${WORK}/registry.log" "accept=.*application/vnd.docker.distribution.manifest.list.v2.json"

t_case "without a login the token is fetched anonymously, and the token is never printed"
t_assert_grep "${WORK}/registry.log" "^token anonymous"
t_assert_no_grep "${WORK}/stderr" "stub-token"

t_case "a login for the registry in DOCKER_CONFIG goes to the token endpoint as Basic"
printf '{"auths":{"127.0.0.1:%s":{"auth":"%s"}}}' "${PORT}" "$(printf 'user:secret' | base64)" > "${DOCKER_CONFIG}/config.json"
pin "${FIX}/verbose-index.json" latest >/dev/null
t_assert_grep "${WORK}/registry.log" "^token Basic $(printf 'user:secret' | base64)$"

# <auths object>: the login that reaches the token endpoint when the config holds only that.
token_login() {
  printf '{"auths":%s}' "$1" > "${DOCKER_CONFIG}/config.json"
  : > "${WORK}/registry.log"
  pin "${FIX}/verbose-index.json" latest >/dev/null
  sed -n 's/^token //p' "${WORK}/registry.log"
}
_login="$(printf 'user:secret' | base64)"

t_case "a login counts for exactly its registry, never for one whose name only contains it"
for _key in "not-127.0.0.1:${PORT}" "https://proxy.example/127.0.0.1:${PORT}" "127.0.0.1"; do
  t_assert_contains "$(token_login "{\"${_key}\":{\"auth\":\"${_login}\"}}")" "anonymous" "${_key}"
done

t_case "a login stored under the registry's address, or as user name and password, counts too"
t_assert_eq "Basic ${_login}" "$(token_login "{\"https://127.0.0.1:${PORT}/v2/\":{\"auth\":\"${_login}\"}}")"
t_assert_eq "Basic ${_login}" "$(token_login "{\"127.0.0.1:${PORT}\":{\"username\":\"user\",\"password\":\"secret\"}}")"

t_case "a one-child index, which nerdctl prints as one descriptor with a platform, pins the index"
serve "${FIX}/index-one-child.json"
t_assert_eq "127.0.0.1:${PORT}/kataglyphis/image@$(sha_of "${FIX}/index-one-child.json")" "$(pin "${FIX}/verbose-one-child.json" rocm)"

t_case "a registry without Docker-Content-Digest still pins the sha256 of the bytes"
serve "${FIX}/index.json" no-header
t_assert_eq "127.0.0.1:${PORT}/kataglyphis/image@$(sha_of "${FIX}/index.json")" "$(pin "${FIX}/verbose-index.json" latest)"

t_case "a Docker-Content-Digest that is not the bytes' sha256 fails the pin"
serve "${FIX}/index.json" lie
t_assert_eq "" "$(pin "${FIX}/verbose-index.json" latest)"
t_assert_grep "${WORK}/stderr" "announced sha256:0000"

t_case "an index that no longer lists a child nerdctl saw fails the pin: the tag moved between reads"
serve "${FIX}/index-moved.json"
t_assert_eq "" "$(pin "${FIX}/verbose-index.json" latest)"
t_assert_grep "${WORK}/stderr" "moved between reads.*$(child 0)"

t_case "an unreachable registry fails an index pin and never falls back to the first child"
stop_registry
t_assert_eq "" "$(pin "${FIX}/verbose-index.json" latest)"
t_assert_grep "${WORK}/stderr" "cannot reach"

t_case "a single manifest pins its descriptor without asking the registry, which is down"
t_assert_eq "127.0.0.1:${PORT}/kataglyphis/image@sha256:3f210364d2876a1db7cc59984678924453609d53d8af151612f795d534ff9fd5" \
  "$(pin "${FIX}/verbose-manifest.json" cross-sdk-amd64)"

t_case "the add-on dry run prints the index pin and each arch's child of it"
serve "${FIX}/index.json"
out="$(NERDCTL_BIN="${FIX}/nerdctl" STUB_VERBOSE="${FIX}/verbose-index.json" STUB_INDEX="${FIX}/index.json" \
  bash "${TESTS_DIR}/../build-addon-image.sh" --addon esp --source "127.0.0.1:${PORT}/kataglyphis/image:latest" --dry-run 2>&1)"
t_assert_contains "${out}" "from 127.0.0.1:${PORT}/kataglyphis/image@$(sha_of "${FIX}/index.json")"
t_assert_contains "${out}" "amd64: from 127.0.0.1:${PORT}/kataglyphis/image@$(child 1)"
t_assert_contains "${out}" "arm64: from 127.0.0.1:${PORT}/kataglyphis/image@$(child 0)"

t_case "the platform lookup prints that platform's child of the index the registry serves"
_lookup() { python3 "${TESTS_DIR}/../02-toolchain/registry-platform-digest.py" "127.0.0.1:${PORT}/kataglyphis/image:latest" "$1" 2>"${WORK}/stderr"; }
t_assert_eq "$(child 1)" "$(_lookup linux/amd64)"
t_assert_eq 1 "$(t_rc _lookup linux/s390x)"
t_assert_grep "${WORK}/stderr" "0 manifests for linux/s390x"

# <key>: registry-config-label.py on the served image; prints the value and its exit code.
label() {
  local rc=0
  python3 "${CORE}/registry-config-label.py" "127.0.0.1:${PORT}/kataglyphis/image:latest" "$1" 2>"${WORK}/stderr" || rc=$?
  printf ' rc=%s' "${rc}"
}
printf '{"config":{"Labels":{"org.example.revision":"abc123"}}}' > "${WORK}/config.json"
printf '{"config":{"digest":"%s"}}' "$(sha_of "${WORK}/config.json")" > "${WORK}/image.json"

t_case "an index has no label of its own, which is unreadable and not absent"
t_assert_eq " rc=1" "$(label org.example.revision)"
t_assert_grep "${WORK}/stderr" "is not one image"

t_case "a label comes from the config blob, and the storage host behind it never sees the login"
serve "${WORK}/image.json" normal "${WORK}/config.json"
t_assert_eq "abc123 rc=0" "$(label org.example.revision)"
t_assert_grep "${WORK}/registry.log" "^storage auth=none$"
t_assert_eq " rc=2" "$(label org.example.other)" "a label the image does not have"

t_case "a config blob whose bytes are not the manifest's digest is refused"
serve "${WORK}/image.json" normal "${FIX}/index.json"
t_assert_eq " rc=1" "$(label org.example.revision)"
t_assert_grep "${WORK}/stderr" "announced $(sha_of "${WORK}/config.json") but its bytes hash to"

t_case "an unreachable registry or a name without one is unreadable, never absent"
stop_registry
t_assert_eq " rc=1" "$(label org.example.revision)"
t_assert_eq 1 "$(t_rc python3 "${CORE}/registry-config-label.py" image:latest org.example.revision 2>/dev/null)"

t_case "a reference splits by Docker's rules, and a digest wins over the tag beside it"
_split() { PYTHONPATH="${CORE}" python3 -c 'import registry_client, sys; print(*registry_client.split_ref(sys.argv[1]))' "$1"; }
t_assert_eq "ghcr.io k/img sha256:abc" "$(_split ghcr.io/k/img:tag@sha256:abc)"
t_assert_eq "ghcr.io k/img latest" "$(_split ghcr.io/k/img)"
t_assert_eq "localhost:5000 img tag" "$(_split localhost:5000/img:tag)"
t_assert_eq "registry-1.docker.io library/ubuntu 26.04" "$(_split ubuntu:26.04)"
t_assert_eq "registry-1.docker.io grafana/loki latest" "$(_split grafana/loki)"

t_summary
