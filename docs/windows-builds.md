# Windows Build Image

IREE's x86-64-v3 floor coexists with explicit clang-cl AVX512 flags on its dispatched kernels. The source patch runs before native and cross-host configuration; it preserves GNU/MSVC options and refuses changed input layouts. See [the ISA invariant](windows-build-invariants.md#avx-512amx-flags-never-go-in-global-cxx-flags). The 24908390 NVIDIA attempt stopped in this kernel compilation after eleven completed phases; earlier stages are not full-lane acceptance.

The reference for the image itself: what is installed, how it is built, how it is verified. Lane
mechanics, resource budgets and host fixes moved to their own pages on 2026-08-25:

| Looking for | Read |
|---|---|
| Which lane to build on; isolation policy, preflight gates, RDNA4 A/B history, Store GC | [`windows-build-lanes.md`](windows-build-lanes.md) |
| CPU/memory envelope, sccache wiring, GPU in containers, the 125-layer budget | [`windows-build-resources.md`](windows-build-resources.md) |
| Stevedore post-install fixes, ghcr login, service recovery | [`windows-stevedore-and-docker.md`](windows-stevedore-and-docker.md) |
| Rules you must not regress when editing `windows/` | [`windows-build-invariants.md`](windows-build-invariants.md) |
| An error message | [`failure-modes.md`](failure-modes.md) |
| Open refactor work | [`windows-refactor-backlog.md`](windows-refactor-backlog.md) |
| Building for Windows-on-ARM | [`windows-cross-builds.md`](windows-cross-builds.md) |
| Building a large project **inside** this image fast: incremental-build measurements, what does not work (named volumes as build directories), why the released sccache is unsafe on clang-cl C++23 modules | [Windows Container Build Performance](windows-container-build-performance.md) |

**Antivirus: exclude your development folder.** Real-time protection locks files during builds
(especially CMake FetchContent and cargo builds) and fails them intermittently with "Failed to
remove directory" or "(os error 32)".

The sections below moved to topic pages. Each heading stays here as a pointer, so links still resolve.

## Source Patch Policy

Moved to [Windows sources, smoke tests and lane notes](windows-sources-and-smoke.md#source-patch-policy).

## The Windows lane as AGENTS.md carried it

Moved to [Windows sources, smoke tests and lane notes](windows-sources-and-smoke.md#the-windows-lane-as-agentsmd-carried-it).

## Several variants in one run

Moved to [Windows build matrix and commands](windows-build-matrix.md#several-variants-in-one-run).

## The build notes AGENTS.md carried

Moved to [Windows sources, smoke tests and lane notes](windows-sources-and-smoke.md#the-build-notes-agentsmd-carried).

## Component Build Matrix

Moved to [Windows build matrix and commands](windows-build-matrix.md#component-build-matrix).

## Prerequisites

Moved to [Windows build matrix and commands](windows-build-matrix.md#prerequisites).

## Build Commands

Moved to [Windows build matrix and commands](windows-build-matrix.md#build-commands).

## Running the Image

Moved to [Windows build matrix and commands](windows-build-matrix.md#running-the-image).

## Smoke Testing

Moved to [Windows sources, smoke tests and lane notes](windows-sources-and-smoke.md#smoke-testing).

## Windows Script Reference

Moved to [Windows script reference](windows-script-reference.md#windows-script-reference).

## Why the pin suite runs on a Windows runner, under the hub's Pester pin

Moved to [Windows script reference](windows-script-reference.md#why-the-pin-suite-runs-on-a-windows-runner-under-the-hubs-pester-pin).

## Reusable module: WindowsContainerBuild.Reuse

Moved to [Windows script reference](windows-script-reference.md#reusable-module-windowscontainerbuildreuse).

## Structural test AST helpers

Moved to [Windows script reference](windows-script-reference.md#structural-test-ast-helpers).

## Shared Windows behavior

Moved to [Windows sources, smoke tests and lane notes](windows-sources-and-smoke.md#shared-windows-behavior).

## Pinned Windows ONNX Runtime sources

Moved to [Windows sources, smoke tests and lane notes](windows-sources-and-smoke.md#pinned-windows-onnx-runtime-sources).
