<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# ORT run paths: final at build time

The chain's ONNX Runtime libraries leave the media build with the run path they ship with. This page
says where that happens, why nothing after the build may change it, and what still rewrites a run path.

## Why the core's bytes are fixed after its build

The WebGPU receipt (`ort-webgpu-build.json`), the `ort-provenance` manifests and every consumer stamp
hash the core's bytes. The consumers are GenAI, the OpenVINO plugin, OpenCV, GStreamer and FFmpeg. A run
path change after them, even one dropped byte, fails all of them in the runtime smoke. So the core and
every library beside it get their final run path before strip, proof or stamp.

## The core leaves the build with its final run path

`finalize_onnx_native_output` in `03-media/build/onnxruntime/build/lib/common.sh` is the install tail of
every native build. After it copies the libraries and stages `libdnnl.so.3`, it calls two steps from
`lib/dnnl-runtime.sh` on the output's `lib/`:

- `onnx_final_run_paths` rewrites each run path. oneDNN's build-tree lib dir becomes `$ORIGIN`, where
  `libdnnl.so.3` is staged. Empty and repeated entries go, and a run path left empty is removed. A
  `DT_RPATH` stays a `DT_RPATH`.
- `assert_onnx_final_run_paths` fails the build on any library that still has an empty entry or names
  a directory under the build tree.

The DNNL wheel gets the same two steps on its `capi/` when it is repacked with `libdnnl.so.3`.

An empty entry makes `ld.so` search the working directory. CMake pads a build-tree run path with one,
and ORT's core links oneDNN from the build tree, so the raw core reads `$ORIGIN:<build dir>/dnnl/install/lib:`.

## Split the row by expansion, never by `read`

The ORT build's `lib/common.sh` sets `IFS` to newline and tab. A `read -r tag value` under that `IFS`
puts the whole `RUNPATH <value>` row into the tag and leaves the value empty. The rewrite then sees
nothing to change and skips every library without a word. That is how the first oneDNN rewrite
shipped the raw core: its test sourced the helper alone, under the default `IFS`.
`_onnx_each_run_path` splits the row with parameter expansion instead.
`test-onnx-dnnl-runtime.sh` runs the steps on the `build_native_cpu` layout under the `IFS` that
`common.sh` sets.

## The packaging pass is the safety net

`06-packaging/normalize-ort-run-paths.sh` runs as the last RUN of `Dockerfile.torch`, over the runtime
gate's roots. It drops empty entries from libraries no chain proof names, such as the OpenVINO plugin's
`/opt/openvino/runtime/lib/intel64:`. It refuses, and leaves untouched, any library beside a chain core
(a `libonnxruntime.so*` in the same directory) that still has an empty entry. The provenance manifest
names those bytes, so a rewrite there would only move the failure to the census.

The runtime smoke's `check_ort_run_paths` then refuses a relative or empty entry on every shipped ORT
and GenAI library ([the gate](cross-build-verification.md)).

## What this does not cover

- No test runs a real ORT build: the suites link fixture libraries with the shipped run path shapes.
- The pass guards only libraries that share a directory with a core. A proven library elsewhere would
  still be rewritten.
- GenAI fixes its own run paths in `60-build-genai.sh`, and the pass skips it.
