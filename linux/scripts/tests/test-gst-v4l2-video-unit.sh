#!/usr/bin/env bash
# The three v4l2 patches for a SpacemiT K3's video unit apply once, and keep what webrtcsink needs (CON375); the sources are rebuilt from the patches' own context.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
SCRIPTS="${TESTS_DIR}/.."
PATCHER="${SCRIPTS}/03-media/build/gstreamer/common/patch-gstreamer-sources.sh"
PATCHES="${SCRIPTS}/patches/gstreamer"
V4L2="subprojects/gst-plugins-good/sys/v4l2"

_SB="$(mktemp -d)"; trap 'rm -rf "${_SB}"' EXIT

# Each hunk's old lines at their old line numbers, with empty lines between them.
python3 -I - "${_SB}/src" "${PATCHES}"/008-v4l2-*.patch "${PATCHES}"/009-v4l2-*.patch "${PATCHES}"/010-v4l2-*.patch <<'PY'
import re
import sys
from pathlib import Path

for patch in sys.argv[2:]:
    lines, target = [], None
    for line in Path(patch).read_text().splitlines():
        if line.startswith('--- a/'):
            target = Path(sys.argv[1], line[6:])
        elif start := re.match(r'@@ -(\d+)', line):
            lines += [''] * (int(start[1]) - 1 - len(lines))
        elif target and lines and line[:1] in (' ', '-') and not line.startswith('---'):
            lines.append(line[1:])
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text('\n'.join(lines + [''] * 9) + '\n')
PY
git -C "${_SB}/src" init -q

t_case "the GStreamer patcher applies the three v4l2 patches, once"
_out="$(bash "${PATCHER}" "${_SB}/src" 2>&1)"
t_assert_contains "${_out}" "APPLIED: v4l2 registers a device that decodes and encodes"
t_assert_contains "${_out}" "APPLIED: v4l2 encoders offer constrained-baseline"
t_assert_contains "${_out}" "APPLIED: v4l2 leaves the caller's caps alone"
t_assert_eq "3" "$(bash "${PATCHER}" "${_SB}/src" 2>&1 | grep -c "SKIP: v4l2")" "idempotent"

t_case "a device with raw and coded formats on both sides gets a decoder and encoders"
_else="$(sed -n '/gst_v4l2_is_transform/,/etc\. /p' "${_SB}/src/${V4L2}/gstv4l2.c")"
t_assert_contains "${_else}" "gst_v4l2_register_combined_codec (plugin, basename, it->device_path," \
  "without it no v4l2h264enc appears on a K3"
_combined="$(sed -n '/^gst_v4l2_register_combined_codec/,/^}/p' "${_SB}/src/${V4L2}/gstv4l2.c")"
t_assert_contains "${_combined}" "raw_sink, coded_src" "an encoder reads raw and writes coded video"
t_assert_contains "${_combined}" "coded_sink, raw_src" "a decoder does the reverse"

t_case "an encoder that names only baseline takes webrtcsink's constrained-baseline"
_enc="${_SB}/src/${V4L2}/gstv4l2videoenc.c"
t_assert_contains "$(sed -n '/gst_v4l2_codec_probe_profiles/,+1p' "${_enc}")" "gst_v4l2_add_constrained_baseline (&value);" \
  "webrtcsink's discovery ends in not-negotiated without the name"
t_assert_contains "$(sed -n '/g_str_equal (profile, "constrained-baseline")/,+1p' "${_enc}")" 'profile_from_string ("baseline")' \
  "the driver refuses the longer name, so it gets its own"

t_case "the probe tags its own caps, not the caller's"
_probe="$(cat "${_SB}/src/${V4L2}/gstv4l2object.c")"
t_assert_contains "${_probe}" "gst_caps_append_structure_full (format_caps,"
t_assert_eq "0" "$(grep -c "gst_caps_set_features (filter, 0," "${_SB}/src/${V4L2}/gstv4l2object.c")" "the old line is gone"

t_summary
