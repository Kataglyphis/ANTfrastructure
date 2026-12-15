#!/usr/bin/env bash
# dump_compiler_cache_stats names a full cache that misses as a cap below the working set, from sccache's exact JSON sizes; stubbed sccache, no server.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
CACHE="${1:-${TESTS_DIR}/../01-core/compiler-cache.sh}"
W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT

# dump REQ HITS SIZE MAX: the warnings dump_compiler_cache_stats prints for these numbers; SIZE or MAX "null" as sccache writes an empty cache.
dump() {
  bash -c '
    source "$1"
    REQ="$2" HITS="$3" SIZE="$4" MAX="$5"
    command() { [ "${1:-}" = -v ] && [ "${2:-}" = sccache ] && return 0; builtin command "$@"; }
    sccache() {
      if [ "$*" = "--show-stats --stats-format json" ]; then
        printf "{\"stats\":{\"compile_requests\":%s},\"cache_size\":%s,\"max_cache_size\":%s}\n" "$REQ" "$SIZE" "$MAX"
        return 0
      fi
      printf "%s\n" "Compile requests  $REQ" "Compile requests executed  $REQ" "Cache hits  $HITS" "Cache hits (C/C++)  $HITS"
    }
    dump_compiler_cache_stats 2>&1 | grep "WARNING" || true
  ' _ "${CACHE}" "$@"
}

GIB=1073741824
CAP=1258291200

t_case 'a full cache with no hits is reported as a cap below the working set, not a dead cache'
out="$(dump 584 0 "$((CAP - 1000))" "${CAP}")"
t_assert_contains "${out}" 'cap is below this build'"'"'s working set'
t_assert_contains "${out}" '(1199 of 1200 MiB) with 0 hits in 584 compile requests'
t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -c WARNING)" 'one warning, the specific one'

t_case 'a full cache with a few hits still thrashes'
out="$(dump 584 46 "${CAP}" "${CAP}")"
t_assert_contains "${out}" 'cap is below this build'"'"'s working set'

t_case 'a full cache that serves most requests is healthy'
t_assert_eq '' "$(dump 540 527 "$((2 * GIB))" "$((2 * GIB))")"

t_case 'exactly half the requests served is not thrashing'
t_assert_eq '' "$(dump 100 50 "${CAP}" "${CAP}")"

t_case 'a cache at 90 % of its cap counts as full, below 90 % does not'
t_assert_contains "$(dump 10 0 "$((CAP * 9 / 10 + 1))" "${CAP}")" 'working set'
out="$(dump 10 0 "$((CAP * 9 / 10 - 1000))" "${CAP}")"
t_assert_contains "${out}" 'cache may be dead'
t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -c WARNING)"

t_case 'a cache with room and no hits keeps the dead-cache warning'
out="$(dump 510 0 "$((24 * 1048576))" "$((30 * GIB))")"
t_assert_contains "${out}" '510 compile requests, 0 cache hits'
t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -c WARNING)"

t_case 'an empty cache (size null) never claims a full cap'
t_assert_contains "$(dump 5 0 null "${CAP}")" 'cache may be dead'

t_case 'a zero cap is no full cache'
t_assert_contains "$(dump 5 0 0 0)" 'cache may be dead'

t_case 'no compile requests warn of nothing'
t_assert_eq '' "$(dump 0 0 "${CAP}" "${CAP}")"

t_summary
