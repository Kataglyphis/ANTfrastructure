#!/usr/bin/env bash
# The onnxinference smoke's failure rows on stubbed gst tools; does NOT cover a real session, a model run, a hang or GPU.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-onnxinference.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_sbin="${_work}/sbin"
_nogst="${_work}/nogst"
# Only the tools the smoke calls: a host gst on PATH would hide a failure.
_tools_dir() {
  local tool
  mkdir -p "$1"
  for tool in base64 bash cat dirname find head mkdir mktemp rm sort stat tail timeout tr wc; do
    ln -s "$(command -v "${tool}")" "$1/${tool}"
  done
}
_tools_dir "${_sbin}"
_tools_dir "${_nogst}"

# gst-launch writes FAKE_FRAMES files of FAKE_FRAME_BYTES bytes where multifilesink points, then exits FAKE_LAUNCH_RC.
cat > "${_sbin}/gst-inspect-1.0" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  onnx) exit "${FAKE_PLUGIN_RC:-0}" ;;
  onnxinference) exit "${FAKE_ELEMENT_RC:-0}" ;;
  *) exit 1 ;;
esac
STUB
cat > "${_sbin}/gst-launch-1.0" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_GST_ARGV:?}"
pattern=""
model=""
for arg in "$@"; do
  case "${arg}" in
    location=*) pattern="${arg#location=}" ;;
    model-file=*) model="${arg#model-file=}" ;;
  esac
done
# onnxinference refuses a model without its .modelinfo sidecar.
if [ -n "${model}" ] && [ ! -f "${model}.modelinfo" ]; then
  echo "Failed to load modelinfo" >&2
  exit 255
fi
for ((i = 0; i < ${FAKE_FRAMES:-3}; i++)); do
  head -c "${FAKE_FRAME_BYTES:-9216}" /dev/zero > "$(printf "${pattern}" "${i}")"
done
exit "${FAKE_LAUNCH_RC:-0}"
STUB
chmod +x "${_sbin}/gst-inspect-1.0" "${_sbin}/gst-launch-1.0"

# Runs the smoke on the stubs; a caller sets FAKE_* as a command prefix, and _run forwards each one.
_run() {
  env -i PATH="${_sbin}" TMPDIR="${_work}" FAKE_GST_ARGV="${_work}/argv" \
    FAKE_PLUGIN_RC="${FAKE_PLUGIN_RC:-0}" FAKE_ELEMENT_RC="${FAKE_ELEMENT_RC:-0}" \
    FAKE_FRAMES="${FAKE_FRAMES:-3}" FAKE_FRAME_BYTES="${FAKE_FRAME_BYTES:-9216}" \
    FAKE_LAUNCH_RC="${FAKE_LAUNCH_RC:-0}" bash "${SMOKE}" 2>&1
}
# Runs the smoke with no gst tool on PATH and no gst prefix to fall back to.
_nogst_run() {
  env -i PATH="${_nogst}" TMPDIR="${_work}" GSTREAMER_PREFIX="${_work}/no-gst" "$(command -v bash)" "${SMOKE}" 2>&1
}

t_case "a good run passes all three rows and exits 0"
out="$(_run)"
t_assert_contains "${out}" "PASS onnx plugin loads"
t_assert_contains "${out}" "PASS onnxinference element registers"
t_assert_contains "${out}" "PASS onnxinference: 3 of 3 real frames out, 9216 bytes each"
t_assert_contains "${out}" "Results: 0 failure(s)"
t_assert_rc 0 _run

t_case "a missing onnx plugin fails loudly"
t_assert_contains "$(FAKE_PLUGIN_RC=1 _run)" "FAIL onnx plugin missing or not loadable"
FAKE_PLUGIN_RC=1 t_assert_rc 1 _run

t_case "an absent onnxinference element fails loudly"
t_assert_contains "$(FAKE_ELEMENT_RC=1 _run)" "FAIL onnxinference element absent"
FAKE_ELEMENT_RC=1 t_assert_rc 1 _run

t_case "no output frame fails even when gst-launch exits 0"
t_assert_contains "$(FAKE_FRAMES=0 _run)" "FAIL onnxinference: 0 of 3 output frames arrived at 9216 bytes (gst-launch exit 0"
FAKE_FRAMES=0 t_assert_rc 1 _run

t_case "a short run fails: two frames of three"
t_assert_contains "$(FAKE_FRAMES=2 _run)" "FAIL onnxinference: 2 of 3 output frames arrived"
FAKE_FRAMES=2 t_assert_rc 1 _run

t_case "a gst-launch crash fails and names its exit code"
t_assert_contains "$(FAKE_FRAMES=0 FAKE_LAUNCH_RC=255 _run)" "(gst-launch exit 255"
FAKE_FRAMES=0 FAKE_LAUNCH_RC=255 t_assert_rc 1 _run

t_case "a gst-launch that exits non-zero after every frame still fails"
t_assert_contains "$(FAKE_LAUNCH_RC=255 _run)" "(gst-launch exit 255"
FAKE_LAUNCH_RC=255 t_assert_rc 1 _run

t_case "frames of another size fail: a tensor is not a video frame"
t_assert_contains "$(FAKE_FRAME_BYTES=4 _run)" "sizes seen: 4"
FAKE_FRAME_BYTES=4 t_assert_rc 1 _run

t_case "no gst tool anywhere fails with a message, not a pass"
t_assert_contains "$(_nogst_run)" "gst-inspect-1.0 or gst-launch-1.0 not found"
t_assert_rc 1 _nogst_run

t_case "the pipeline runs onnxinference on a model file into a multifile sink"
_run >/dev/null
t_assert_grep "${_work}/argv" 'onnxinference model-file=[^ ]*smoke\.onnx'
t_assert_grep "${_work}/argv" 'multifilesink location=[^ ]*f%d\.bin'
t_assert_grep "${_work}/argv" 'video/x-raw,format=RGB,width=64,height=48'

t_summary
