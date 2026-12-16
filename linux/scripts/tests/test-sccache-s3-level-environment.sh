#!/usr/bin/env bash
# Exercise fake server startup under inherited cache settings; no real S3 credentials, uploads or compile-cache proof.
set -euo pipefail
# test-deps: linux/Dockerfile* linux/scripts/verify_script_copy_coverage.py linux/scripts/script-closures/core-common.txt linux/scripts/script-closures/migraphx-image.txt
SCCACHE_MULTILEVEL_CHAIN=fixture-inherited bash "$(dirname "${BASH_SOURCE[0]}")/test-sccache-s3-level.sh"
