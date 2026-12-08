#!/usr/bin/env bash
# Real frames through the CPU onnxinference element; does NOT cover GPU vendors, a consumer's model or pipeline, or the build chain.
set -euo pipefail

_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/06-packaging/smoke-common.sh
source "${_SCRIPT_DIR}/smoke-common.sh"

readonly FRAMES=3 WIDTH=64 HEIGHT=48
FRAME_BYTES=$((WIDTH * HEIGHT * 3))
# The Cast-then-ReduceMean graph the Windows lane runs, so both lanes test one model.
readonly MODEL_B64='CAg6ewoXCgF4EgFmIgRDYXN0KgkKAnRvGAGgAQIKIwoBZhIBeSIKUmVkdWNlTWVhbioPCghrZWVwZGltcxgBoAECEgFtWhsKAXgSFgoUCAISEAoCCAEKAggwCgIIQAoCCANiGwoBeRIWChQIARIQCgIIAQoCCAEKAggBCgIIAUIECgAQDQ=='

_gst_bin="${GSTREAMER_PREFIX:-/opt/gstreamer}/bin"
_gst_inspect="$(smoke_resolve_bin gst-inspect-1.0 "${_gst_bin}/gst-inspect-1.0")"
_gst_launch="$(smoke_resolve_bin gst-launch-1.0 "${_gst_bin}/gst-launch-1.0")"
if ! command -v "${_gst_inspect}" >/dev/null 2>&1 || ! command -v "${_gst_launch}" >/dev/null 2>&1; then
  fail "gst-inspect-1.0 or gst-launch-1.0 not found (checked PATH and ${_gst_bin})"
  smoke_summary
fi

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
# A fresh registry: a cached one can still list a plugin whose library has gone.
export GST_REGISTRY="${_work}/registry.bin"

if "${_gst_inspect}" onnx >/dev/null 2>&1; then
  pass "onnx plugin loads (gst-inspect-1.0 onnx)"
else
  fail "onnx plugin missing or not loadable (gst-inspect-1.0 onnx exited non-zero)"
fi
if "${_gst_inspect}" onnxinference >/dev/null 2>&1; then
  pass "onnxinference element registers"
else
  fail "onnxinference element absent (gst-inspect-1.0 onnxinference exited non-zero)"
fi

# onnxinference refuses a model without its .modelinfo sidecar beside it.
_write_model() {
  printf '%s' "${MODEL_B64}" | base64 -d > "$1"
  cat > "$1.modelinfo" <<'MODELINFO'
[modelinfo]
version=1.0
group-id=smoke

[x]
id=smoke-in
type=uint8
dims=1,48,64,3
dir=input
ranges=0.0,255.0

[y]
id=smoke-out
type=float32
dims=1,1,1,1
dir=output
MODELINFO
}

# The src pad carries the video frame, not the tensor, so the frame count and size are the proof.
_run_frames() {
  local out="${_work}/out" rc=0 good sizes
  mkdir -p "${out}"
  _write_model "${_work}/smoke.onnx"
  timeout 120 "${_gst_launch}" -q videotestsrc num-buffers="${FRAMES}" ! videoconvert ! videoscale \
    ! "video/x-raw,format=RGB,width=${WIDTH},height=${HEIGHT}" \
    ! onnxinference model-file="${_work}/smoke.onnx" ! multifilesink location="${out}/f%d.bin" \
    > "${_work}/gst.log" 2>&1 || rc=$?
  good="$(find "${out}" -name 'f*.bin' -size "${FRAME_BYTES}c" | wc -l)"
  sizes="$(find "${out}" -name 'f*.bin' -exec stat -c %s {} + | sort -u | tr '\n' ' ')"
  if [ "${rc}" -eq 0 ] && [ "${good}" -eq "${FRAMES}" ]; then
    pass "onnxinference: ${good} of ${FRAMES} real frames out, ${FRAME_BYTES} bytes each"
  else
    fail "onnxinference: ${good} of ${FRAMES} output frames arrived at ${FRAME_BYTES} bytes (gst-launch exit ${rc}, sizes seen: ${sizes:-none}): $(tail -n 2 "${_work}/gst.log" | tr '\n' ' ')"
  fi
}

_run_frames
smoke_summary
