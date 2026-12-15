<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux failures: compile, link and sccache

Part of [Failure modes](failure-modes.md): the Linux compile, link and sccache notes.

## ORT Web configure: `Could NOT find Threads` and `Could NOT find Iconv`

**Symptom.** The amd64 media stage's `onnxruntime-web` step fails in the first wasm pass. The
configure prints `Check if compiler accepts -pthread - no`, `Could NOT find Threads`,
`Could NOT find Iconv (missing: Iconv_LIBRARY)` and `Configuring incomplete`. Then
`WASM-PROOF FAIL` names `ort-webgpu-wasm.json`. The step's sccache stats show hundreds of
`multiple input files` calls. The real error is in the build tree's `CMakeConfigureLog.yaml`:

```text
clang: error: argument unused during compilation: '-fdiagnostics-color=always' [-Werror,-Wunused-command-line-argument]
emcc: error: subprocess 93/93 failed (returned 1)! (cmdline: .../emcc -c -g -sSTRICT -Werror ... system/lib/compiler-rt/emscripten_tempret.s)
```

**Cause.** emcc runs clang through `EM_COMPILER_WRAPPER`, which is the sccache launcher. sccache
adds `-fdiagnostics-color=always` to each C-family compile it runs, unless the caller turned
colour off. clang reports that flag as unused on a plain-assembler input: a `.s` file, or
`-x assembler`. emcc builds its system libraries with `-Werror`, so the warning is an error.
`libcompiler_rt-mt.a` holds `emscripten_tempret.s`. With an empty emscripten cache, the first
link of a threaded probe builds that library and fails. Every probe that links fails with it, so
CMake finds no threads and no iconv.

**Fix.** For a compiler whose name contains `clang` and a plain-assembler input,
`01-core/sccache-launcher.sh` inserts `-Wno-unused-command-line-argument` after the compiler.
The compile still goes through sccache. `.S` files and `-x assembler-with-cpp` run the
preprocessor, which reads the flag, so they keep their arguments. `test-sccache-launcher.sh`
pins both sides under `sh` and `bash`. A failed web build now fails the amd64 media stage
([ORT Web is mandatory on amd64](linux-accelerator-images.md#wasm-static-plugin-artifacts)).

**Not covered.** clang reached through a name without `clang` in it, such as a `cc` symlink, keeps
the old behaviour. The emcc calls that pass several inputs at once stay uncached, as
`multiple input files`.
