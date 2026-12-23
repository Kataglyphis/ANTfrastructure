#!/usr/bin/env bash
# The meson that setup-gstreamer.sh leaves installed per target; not covered: a real GStreamer configure.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SETUP="${TESTS_DIR}/../03-media/build/gstreamer/common/setup-gstreamer.sh"

_block="$(sed -n '/^uv pip install -U "meson==/,/^fi$/p' "${SETUP}")"

_last_meson_for() {
  PY_MESON_VERSION=9.9.9 PY_NINJA_VERSION=1 bash -euo pipefail -c "
uv() { printf '%s\\n' \"\$@\"; }
cross_target_arch() { printf '%s' '$1'; }
${_block}" 2>&1 | grep -e '^meson==' | tail -1
}

t_case "a riscv64 cross build ends on the meson that configures one glib"
t_assert_eq "meson==1.11.2" "$(_last_meson_for riscv64)"

t_case "another target keeps the common pin"
t_assert_eq "meson==9.9.9" "$(_last_meson_for arm64)"

t_summary
