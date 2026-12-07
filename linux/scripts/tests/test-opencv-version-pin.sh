#!/usr/bin/env bash
# Both OpenCV builds need versions.env's OPENCV_VERSION and fail without it; static and shell-level only, a chain proves the forwarding.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
OCV="${1:-${TESTS_DIR}/../03-media/build/opencv/build-opencv.sh}"
AND="${2:-${TESTS_DIR}/../03-media/build/opencv/android/build-android.sh}"
DF="${3:-${TESTS_DIR}/../../Dockerfile.android}"

t_case "build-opencv.sh: no literal default, and the guard fails without the pin"
t_assert_no_grep "${OCV}" 'OPENCV_VERSION:[=-]'
_guard="$(grep -E -e '^: "\$\{OPENCV_VERSION:\?' "${OCV}")"
t_assert_eq 1 "$(grep -c -e . <<<"${_guard}")" "exactly one required-pin guard"
t_assert_fails env -u OPENCV_VERSION bash -c "${_guard}"
t_assert_ok env OPENCV_VERSION=9.9.9 bash -c "${_guard}"

t_case "android build-android.sh: env or \$1, never a literal"
_line="$(grep -E -e '^OPENCV_VERSION=' "${AND}")"
t_assert_eq 1 "$(grep -c -e . <<<"${_line}")" "one assignment"
t_assert_no_grep "${AND}" 'OPENCV_VERSION:-\$\{1:-'
t_assert_fails env -u OPENCV_VERSION bash -c "${_line}"
t_assert_eq "9.9.9" "$(env OPENCV_VERSION=9.9.9 bash -c "${_line}"$'\n''printf %s "${OPENCV_VERSION}"')"
t_assert_eq "8.8.8" "$(env -u OPENCV_VERSION bash -c "${_line}"$'\n''printf %s "${OPENCV_VERSION}"' _ 8.8.8)"

t_case "Dockerfile.android forwards the pin into the library stages"
t_assert_grep "${DF}" '^ARG OPENCV_VERSION='
t_assert_grep "${DF}" '^[[:space:]]+OPENCV_VERSION=\$\{OPENCV_VERSION\}'

t_summary
