<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Slang shader compilation (SPIR-V + WGSL)

Two behaviourally identical drivers compile a Slang shader tree:

| Lane | File |
|---|---|
| Linux / POSIX | `linux/scripts/lib/slang-compile.sh` |
| Windows | `windows/scripts/modules/WindowsSlang.Common.psm1` |

**They must be kept in step.** Both are project-agnostic — nothing about a
specific project is hard-coded. A thin wrapper sets the path variables, sources
the library, and calls `slang_compile_main`. Everything else is data, read from
a manifest JSON the wrapper points at.

Both lanes compile with the `slangc` that `SLANG_VERSION` pins. Consumers compare the generated WGSL as
text, and each release words it anew. The Linux image names its copy in `$SLANGC`. On Windows,
`Install-PinnedSlang` fetches the release on first use. `$env:SLANGC` overrides it. The Vulkan SDK's
`slangc` is not used there.

The shell library deliberately does not set `-e`/`-u`/`-o pipefail`, so sourcing
it cannot change the caller's shell options; wrappers run under
`set -euo pipefail` themselves.

## Caller variables

**Required:**

| Variable | Meaning |
|---|---|
| `SLANG_COMPILE_MANIFEST` | the manifest JSON (schema below) |
| `SLANG_COMPILE_SOURCE_ROOT` | root of the `.slang` tree; every manifest path and every `-I` include path resolves against it |

**Optional** (default in the right column):

| Variable | Meaning | Default |
|---|---|---|
| `SLANG_COMPILE_SPIRV_OUTPUT_ROOT` | where `spirv` targets are written | `<source root>/build/spirv` |
| `SLANG_COMPILE_WGSL_OUTPUT_ROOT` | where `wgsl` targets are written | `<source root>/build/wgsl` |
| `SLANG_COMPILE_COMBINED_OUTPUT_DIR` | staging dir for the combined WGSL emit, before validation and copy | `<source root>/build` |
| `SLANG_COMPILE_DEST_ROOT` | root the manifest's `wgslMap` `dst` paths resolve against, i.e. the consuming repo root | `$PWD` |
| `SLANG_COMPILE_EXTRA_SOURCE_ROOTS` | Bash array of additional pinned source trees, searched after the primary root | empty array |
| `SLANG_COMPILE_JOBS` | how many `slangc` run at once, on Linux | one a core, 1 GB each |

The PowerShell twin accepts `-AdditionalSourceRoots [string[]]`. Both drivers
resolve each logical source against the roots in order, add their subdirectories
to the import search path and include all source trees in staleness checks.
An explicitly configured root that is missing fails the run.

### PowerShell caller

`Invoke-SlangShaderCompile` takes `-ManifestPath`, `-SourceRoot`,
`-AdditionalSourceRoots`, `-SpirvOutputRoot`, `-WgslOutputRoot`,
`-CombinedOutputDir` and `-DestinationRoot`. Output defaults match the Bash
table. Pass the roots as a string array within the same PowerShell process.
`Get-SlangShaderManifest` exposes the composed manifest, and
`Resolve-SlangSourcePath` resolves one logical file against the ordered roots.

The PowerShell driver measures staleness across all source roots and imported
manifests, then compiles each entry point and target separately. Its combined
emit helper validates each staged WGSL file before copying it; the caller keeps
the final failure and artifact counts. The Pester suite checks cache reuse,
imported-manifest staleness, missing-source failure and destination preservation
when a combined emit is invalid.

`Copy-SlangPinnedWgslSnapshot` preserves every mapped destination before the
compiler can overwrite it; the caller removes that temporary tree on every exit.
`Assert-SlangWgslOutputsMatch` is the optional Windows CI proof after a combined
emit. Pass the composed manifest's `wgslMap`, its combined output directory and
the snapshot root. It requires a nonempty map, a file for every
`combined_<out>` name and every pinned `dst/<out>` file, then compares strict
UTF-8 content after CRLF-to-LF normalization. Missing, duplicate or changed
outputs fail. A caller that needs freshness must clear its expected combined
files before compilation, because this assertion cannot identify an old cache
file by itself. Ballett snapshots the pinned files, clears the expected combined
outputs, then compiles and carries the verified emits into the ARM test artifact.
The local source-time guard still applies to a single working tree.

## Manifest schema

Keys starting with `_` are documentation and ignored.

| Key | Shape | Meaning |
|---|---|---|
| `manifest[]` | `{ file, entry, stage, targets[], disabled? }` | one row per (entry point, target). `file` is relative to the source root; `targets` is any mix of `"spirv"` and `"wgsl"`; `disabled` rows stay as documentation without being compiled |
| `wgslMap[]` | `{ src, out, dst }` | the combined (whole-module) WGSL emit |
| `depthTexturePatches` | `{ "<out>": [ { pattern, replacement } ] }` | post-emit regex patches applied to that combined emit |
| `minSlangcVersionForWgsl` | `"MAJOR.MINOR"` | toolchain floor for the combined emit |
| `wgslManifest` | relative or absolute path | imports a separate owner's WebGPU entries, copy map, patches and compiler floor |
| `wgslDestinationPrefix` | path prefix | prepended to imported `wgslMap` destinations; defaults to empty |
| `spirvInvariantPosition` | `true` or absent | marks each SPIR-V `Position` output `Invariant` after `slangc` ([below](#invariant-position)); never imported |

`wgslManifest` resolves relative to the consuming manifest. It appends the
owner's entries to the consumer's `manifest`, and takes the map, patches and
compiler floor from that owner. The owner's source tree is supplied separately
through the additional source roots. This lets a renderer compile independently
while a consumer composes its Vulkan entries with the same WebGPU definition.

## Return codes from `slang_compile_main`

| Code | Meaning |
|---|---|
| 0 | success — also when the source root is absent and there is nothing to do |
| 1 | a `slangc` invocation failed, or an emit was rejected by the WGSL validator |
| 2 | a prerequisite is missing (`python3`, the manifest, or `slangc` itself) |

Code 2 is deliberately **not** a silent skip: a missing `slangc` once let CI pass
green with no compiled shaders at all.

## The combined-emit outcomes

`_slang_emit_one_wgsl` handles one `wgslMap` row and reports which of four
things happened; `slang_compile_combined_wgsl` owns the counters and turns them
into the summary line and the exit code.

| Return | Meaning | What the caller does |
|---|---|---|
| 0 | emitted, patched, validated, copied to `dst` | counts it into `SLANG_COMPILE_WGSL_EMITTED_COUNT` |
| 1 | `slangc` itself failed | records the source in the emit-failed WARN block; the run still exits 0 |
| 2 | the emit has a varying struct member with neither `@builtin` nor `@location` | records it in `SLANG_COMPILE_INVALID_EMITS`, which makes `slang_compile_main` exit 1 |
| 3 | the row names a source file that is not in the tree | nothing — a row can point at a shader another repo owns |

The asymmetry between 1 and 2 is deliberate. A failed `slangc` is a build
problem the log already shows; an emit that *succeeded* and is structurally
wrong is the regression this guard exists for, because the only thing standing
between it and a committed, naga-rejected shader is that exit code. In both
cases the destination file is left exactly as it was: nothing is copied until
the validator has passed.

The guard exists because slangc 2026.1 (the Vulkan SDK build in the Linux image)
drops `@location(N)` from varying struct members in the combined emit while
emitting it per entry point, so a regeneration yields WGSL naga rejects. Two
defences are both needed: below `minSlangcVersionForWgsl` nothing is emitted, so
the checked-in WGSL is never overwritten, and at or above it every emit is
validated. The manifest is read with python3, not jq, because older images have no jq.

A `depthTexturePatches` pattern that matches nothing is a WARNING, not a
refusal — it means `slangc`'s output moved under the pattern, which is worth
seeing but is not itself proof the emit is wrong.

## Invariant Position

Two pipelines can share a vertex shader and still compute different depths. A driver
may compile each vertex stage with its fragment stage and fuse the position math
differently. A later pass that tests a prepass's depth with `LessOrEqual` then loses
fragments. SPIR-V's `Invariant` on the `Position` output forbids that. `slangc` cannot
emit it ([shader-slang/slang#14772](https://github.com/shader-slang/slang/issues/14772)).
An `OpDecorate` in `spirv_asm` makes a second `Position` variable, which `spirv-val` rejects.

With `spirvInvariantPosition: true` the drivers patch each compiled SPIR-V module
(`slang_compile_spirv_invariant_position`, `Add-SpirvInvariantPosition`):

- An `Output` variable decorated `BuiltIn Position` gains `Invariant`.
- An `Output` block's `Position` member gains the member form.
- An `Input` `Position` stays as it is. So does one already invariant, so the pass is idempotent.
- A module that gained a decoration goes through `spirv-val`, found beside `slangc`, on Windows also in the Vulkan SDK, or on `PATH`.
  The target environment is `vulkan1.3`.
- A rejected module fails the run and is deleted, so the next run compiles it again.
- Without `spirv-val` the run warns and keeps the module.

WGSL targets are untouched. WGSL has `@invariant`, which needs its own emit support.

## Staleness

An output is reused only when it is newer than its source **and** every `.slang`
file under every source tree **and** both manifest files. That is
conservative on purpose — an import or a manifest edit rebuilds every dependent.
