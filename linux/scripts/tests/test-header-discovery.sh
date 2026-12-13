#!/usr/bin/env bash
# Mocked finds and private header copies cover discovery policy, not actual compiler builds or SDK completeness.
export LC_ALL=C # the golden receipts record glob order, which follows the locale's collation
exec python3 "${BASH_SOURCE[0]%/*}/header_discovery_tests.py" "${1:-${BASH_SOURCE[0]%/*}/..}"
