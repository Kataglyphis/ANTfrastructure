#!/usr/bin/env bash
# The plugin EP suites' shared preamble (EP_SCRIPT=<script> source it; leaves TESTS_DIR, EP, ENVF, _T, VERIFY): the harness, the sourced script with its CLI inert, versions.env and a private work tree.
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
EP="${TESTS_DIR}/../03-media/build/onnxruntime/build/${EP_SCRIPT:?EP_SCRIPT names the plugin build script}"
ENVF="${TESTS_DIR}/../01-core/versions.env"
_T="$(mktemp -d)"
trap 'rm -rf "${_T}"' EXIT
# shellcheck source=/dev/null
source "${EP}"
# The build scripts turn errexit on when sourced; the harness counts failures itself.
set +e
# shellcheck source=linux/scripts/01-core/load-versions-env.sh
source "${TESTS_DIR}/../01-core/load-versions-env.sh"
load_versions_env "${ENVF}"
VERIFY="${TESTS_DIR}/../03-media/runtime/verify-media-artifacts.sh"
# _verify <stage> <prefix>: the media verify stage over a fixture tree, its output in _out and its status in _rc.
_out=""; _rc=0
# <dir> <count> <inactive>: <dir>/rows.txt holds <count> hash-pinned seeds that cover <dir>/declared.txt; leaves <dir>/seeded.txt.
_seeds_cover() {
  t_assert_eq "$2" "$(cut -d' ' -f5 "$1/rows.txt" | grep -cE '^[0-9a-f]{64}$')" "every seed is hash-pinned"
  cut -d' ' -f1-3 "$1/rows.txt" > "$1/seeded.txt"
  t_assert_ok plugin_ep_assert_seeded "$1/declared.txt" "$1/seeded.txt" "$3"
}
# <base stage> <name> <module> <root variable> <Dockerfile.package switch>: the plugin's own media stage, the media merge, the package ENV, the payload row and the census contract.
_image_wiring() {
  local top="${TESTS_DIR}/../.." root="/usr/local/lib/onnxruntime-ep-$2" media
  media="$(cat "${top}/Dockerfile.media")"
  t_assert_contains "${media}" "FROM $1 AS onnxruntime-ep-$2"
  t_assert_contains "${media}" "COPY --link --from=onnxruntime-ep-$2 ${root} ${root}"
  t_assert_contains "$(cat "${top}/Dockerfile.package")" "ENV $4=\${$5:+${root}}"
  t_assert_contains "$(cat "${TESTS_DIR}/../06-packaging/media-payloads.sh")" "${root}|observe"
  t_assert_contains "$(cat "${TESTS_DIR}/../06-packaging/check-ort-provenance.sh")" "'$2-ep|$3|${root}/ort-provenance/$2-ep.json'"
}
_verify() { _out="$(bash "${VERIFY}" "$@" 2>&1)"; _rc=$?; }
