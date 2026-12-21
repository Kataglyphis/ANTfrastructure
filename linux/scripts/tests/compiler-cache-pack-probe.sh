#!/usr/bin/env bash
# <cache directory> <expected hits>: eight C++ compiles through sccache's disk cache alone; actions-selftest.yml runs it in the CI image around compiler-cache-pack.
set -euo pipefail
cache="$1"
expected="$2"
work="$(mktemp -d)"
trap 'sccache --stop-server > /dev/null 2>&1 || true; rm -rf -- "${work}"' EXIT
export SCCACHE_DIR="${cache}" SCCACHE_SERVER_UDS="${work}/sccache.sock" SCCACHE_CONF=/dev/null
unset SCCACHE_MULTILEVEL_CHAIN SCCACHE_BUCKET SCCACHE_WEBDAV_ENDPOINT
# A fixed directory: sccache's key holds the path, so a random one would never hit.
source_dir=/tmp/compiler-cache-pack-probe
mkdir -p "${source_dir}"
cd "${source_dir}"
for unit in 1 2 3 4 5 6 7 8; do
  printf '#include <iostream>\n#include <map>\n#include <regex>\n#include <string>\nint probe%s() { std::map<std::string, int> m{{"a", %s}}; std::cout << m["a"]; return std::regex_match("a", std::regex("a|b")); }\n' "${unit}" "${unit}" > "probe${unit}.cpp"
  sccache clang++ -std=c++20 -g -c "probe${unit}.cpp" -o "probe${unit}.o"
done
hits="$(sccache --show-stats --stats-format json | python3 -c 'import json, sys; print(sum(json.load(sys.stdin)["stats"]["cache_hits"]["counts"].values()))')"
echo "sccache hits: ${hits} of 8"
[ "${hits}" = "${expected}" ] || { echo "::error::expected ${expected} sccache hits, got ${hits}"; exit 1; }
