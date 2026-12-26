#!/usr/bin/env bash
# The shared license catalogue, its readers, and the check that holds a repository's inventories to it.
set -u
# test-deps: shared/licenses/* linux/scripts/01-core/versions.env linux/scripts/01-core/tool-pins.env linux/scripts/05-frameworks/flutter/fallback-fonts.lock linux/scripts/03-media/build/ffmpeg/* windows/scripts/build/Build-FfmpegCodecs.ps1 windows/scripts/build/Build-GstreamerFromSource.ps1
tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${tests_dir}/test-harness.sh"
t_case 'the license catalogue, its readers and the repository check pass their unit tests'
t_assert_ok python3 -I "${tests_dir}/test_native_license_catalogue.py"
t_summary
