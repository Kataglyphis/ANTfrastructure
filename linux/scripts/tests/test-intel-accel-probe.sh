#!/usr/bin/env bash
# Recorded facts cover parsing and the verdict; no Intel GPU, NPU or OpenVINO EP runs here.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 "${TESTS_DIR}/intel_accel_probe_tests.py"
