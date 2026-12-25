#!/usr/bin/env bash
# The shared license catalogue, its reader, and the tree reader's rows that name only an id.
set -u
# test-deps: shared/licenses/* linux/scripts/03-media/build/ffmpeg/* windows/scripts/build/Build-FfmpegCodecs.ps1 windows/scripts/build/Build-GstreamerFromSource.ps1
tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${tests_dir}/test-harness.sh"
t_case 'the license catalogue and its readers pass their unit tests'
t_assert_ok python3 -I "${tests_dir}/test_native_license_catalogue.py"
t_summary
