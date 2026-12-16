#!/usr/bin/env bash
# Synthetic delivered products and a fake Node prove refusal and orchestration, not compiled ORT or hardware.
exec bash "$(dirname "${BASH_SOURCE[0]}")/test-onnx-webgpu-runtime.sh" --acceptance "$@"
# test-deps: linux/scripts/03-media/build/onnxruntime/build/lib/webgpu-factory-probe/* linux/scripts/03-media/build/onnxruntime/build/lib/ort-webgpu-wasm-runtime.py linux/scripts/tests/fixtures/webgpu-native/node
