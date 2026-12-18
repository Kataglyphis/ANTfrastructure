<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Consumer upstream inventory: every local change to upstream code

Every patch, vendored fork, source rewrite and upstream-bug workaround that a consumer repository
carries against a project outside the family. Use it with the two chain inventories to pick what to
send upstream, and to see what a bump retires.

The chains have their own registers: [Linux](upstreamable-patches.md) and
[Windows](upstream-windows-patches.md). Family repositories under `third_party/` are not covered
here; the hub's chains are audited on those two pages. The audit was read-only: nothing was filed,
commented on or changed.

## How to read the inventory

The grades: A is ready to
file, B needs work first, C stays local, ✔ is fixed upstream and drops at the bump, W is withdrawn.
A dash means someone else has already reported it. The Upstream column says `open` when the defect is
on upstream's main branch and nothing is filed, a number when an issue exists, and `unverified` when
the sweep could not tell.

## The inventory

| # | Project | Change | Local | Upstream | Grade | Next |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | tract | `tract-linalg` builds VNNI templates as MASM under clang-cl | OxidANT `third_party/tract-linalg-0.23.8` | open on v0.23.11 and main | A | issue and one-line PR |
| 2 | burn | `burn-dispatch` drops the `burn-tch` backend | OxidANT `third_party/burn-dispatch-0.22.1` | #6009, in 0.23.0 pre-releases | ✔ | drop at 0.23.0 stable |
| 3 | llguidance | `instant` shim re-exports `web-time` | OxidANT `third_party/instant-0.1.13` | open on 1.10.1 and main | A | PR: `wasm` uses `web-time` |
| 4a | cargokit | `compileSdk` minor version breaks the parse | OmniAccelerANT `gradle/plugin.gradle` | open | A | PR |
| 4b | cargokit | default toolchain is rustup's active one | OmniAccelerANT `builder.dart`, `rustup.dart` | open | A | PR or issue |
| 4c | cargokit | `CARGOKIT_PREBUILT_DIR` copies a prebuilt library | OmniAccelerANT `cmake/cargokit.cmake` | absent | B | feature request |
| 4d | cargokit | `build_pod.sh` in POSIX `sh` | OmniAccelerANT `build_pod.sh` | open | C | keep; a lint finding |
| 4e | cargokit | Gradle 9 `ExecOperations` and `buildDirectory` | OmniAccelerANT `gradle/plugin.gradle` | #11 | ✔ | re-sync the vendored copy |
| 4f | cargokit | `windows-arm64` target | OmniAccelerANT `target.dart` | irondash #99 | ✔ | re-sync the vendored copy |
| 4g | cargokit | release builds use `panic=unwind` | OmniAccelerANT `builder.dart` | — | C | keep |
| 5 | ONNX Runtime | DirectML `MatMul` by a 1-D vector rewritten | ModelANT `scripts/onnx_compat.py` | open | A | repro issue, with the Windows patch |
| 6 | ONNX Runtime quantizer | tied embedding shares the int8 `lm_head` | ModelANT `scripts/export_genai.py` | open | B | optional feature request |
| 7 | opencv-python | `scikit-build<1.0` build constraint | OrchestrANT `pyproject.toml` | #1298 open | — | watch #1298 |
| 8 | mlflow | `pyarrow>=26` override | OrchestrANT `pyproject.toml` | fixed in 3.18.1 | ✔ | drop, re-lock |
| 9 | corrosion | commit pin past v0.6.1 | BeschleunigerBallett `third_party/CMakeLists.txt` | on master, unreleased | ✔ | move to the next tag |
| 10 | nlohmann/json | GCC TU-local warnings waived on the module | AccelerANTgine `Src/CMakeLists.txt` | open | B | capture, report |
| 11 | abseil-cpp or LLVM | Abseil not `SYSTEM` under clang-cl | AccelerANTgine, BeschleunigerBallett `third_party/CMakeLists.txt` | open, cause unknown | B | reduce, then pick the project |
| 12 | abseil-cpp | `-Wno-error=nullability-extension` | AccelerANTgine `Src/CMakeLists.txt` | — | C | keep |
| 13 | fmt in spdlog | spdlog LTO off for `-Wstringop-overflow` | BeschleunigerBallett `third_party/CMakeLists.txt` | unverified | B | search fmt's tracker |
| 14 | esp-who | example rewrites; BSP pinned to 5.0.2 | OmniAccelerANT `build-eye-demo.sh` | unverified | B | check master's BSP spec |
| 15 | GenieX | tool-call shim; temperature and repeat workarounds | OrchestrANT benchmarks | shim fixed; rest unverified | B | re-probe, file two issues |

## What to send first

1. tract 1 and llguidance 3: one-line fixes on main, and 3 clears an advisory.
2. ONNX Runtime 5: a wrong result with no error. File the repro with the Windows chain's patch, the
   [DML MatMul row](upstream-windows-onnxruntime.md#microsoftonnxruntime).
3. cargokit 4a, 4b and 4d, after a re-sync from upstream picks up 4e and 4f.
4. GenieX 15: re-probe the two server defects on the current release, then file both.

## 1. tract: guard the AVX-512 VNNI block

OxidANT vendors `tract-linalg` and patches one line of `build.rs`. With `CC=clang-cl` on
`x86_64-pc-windows-msvc`, the script renders the VNNI templates in MASM syntax and then compiles them
through clang-cl, which fails on `_text`. The fix is `if !use_masm() && assembler_supports_avx512vnni()`.
The `AVX512_BF16` block below it on main already has that guard, which makes the PR easy to argue.
OrchestrANT reaches the same copy through its OxidANT submodule. `PATCHED.md` in the vendored
directory holds the issue text. Until a release carries the fix, every tract bump needs a re-vendor,
because tract pins `tract-linalg` exactly.

## 2. burn: drop the libtorch backend

OxidANT vendors `burn-dispatch` without the optional `burn-tch` backend. Its `tch` chain locks old
`zstd` crates with two RustSec advisories into `Cargo.lock`, although no member enables it. Upstream
removed the backend in #6009, and the 0.23.0 pre-releases carry that. When 0.23.0 stable ships, move
the Burn family to it and delete the directory, its patch entry, the `.gitattributes` rule and the
Renovate exclusion.

## 3. llguidance: replace instant with web-time

OxidANT replaces `instant` 0.1 with a shim that re-exports `web_time::Instant` and `Duration`.
llguidance's `wasm` feature pulls `instant`, which is unmaintained (RUSTSEC-2024-0384). llguidance
uses only `instant::Instant`, so a PR that switches the `wasm` feature to `web-time` is small. Drop
the shim at the release that carries it. This is separate from the chains' `Cargo.lock` bump, the
[Linux entry 111](upstream-patches-onnxruntime.md#110-and-111-genai-and-llguidance).

## 4. cargokit, the vendored Flutter Rust builder

OmniAccelerANT vendors cargokit under `rust_builder/cargokit/` and marks each local change in the
code. The original irondash repository is archived; flutter_rust_bridge takes cargokit from
<https://github.com/fzyzcjy/cargokit>, which is the live upstream.

- 4a. Android API 37 reports `android-37.0`, and `substring(8) as int` fails on it.
- 4b. The toolchain defaults to `stable` and ignores `rust-toolchain.toml` and `RUSTUP_TOOLCHAIN`.
  Upstream #9 resolves aliases but keeps that default.
- 4c. `CARGOKIT_PREBUILT_DIR` copies a cross-built library instead of running cargo. It is CMake
  only, so a feature request needs Gradle and pod parity.
- 4d. The podspec runs `build_pod.sh` with `sh`, and the script uses a bash array. On macOS `sh` is
  Bash, and for us this was a lint finding, not an observed build break.
- 4e and 4f are fixed upstream: re-sync the vendored copy, then re-apply 4a to 4d and 4g.
- 4g. Release builds set `CARGO_PROFILE_RELEASE_PANIC=unwind`: family policy, which could become an
  option.

## 5. ONNX Runtime: DirectML MatMul by a 1-D vector

ModelANT's export rewrites `MatMul(matrix, 1-D vector)` as Unsqueeze, MatMul and Squeeze, because
the DirectML EP computes it wrongly. D-FINE's box integral came out as garbage on AMD GPUs at every
optimisation level, so no detections survived. No matching onnxruntime or DirectML issue exists. Build
a one-node repro that compares the CPU and DML results, record the GPU, driver and ORT versions, and
file it with the `ep:DML` label. The DirectML EP is in sustained engineering, so the rewrite stays
either way. The Windows chain patches the same defect in ORT itself.

## 6. ONNX Runtime quantizer: tied embedding

ModelANT's `tie_embedding` points the embedding Gather at the int8 copy of the tied `lm_head` weight
after `quantize_dynamic`, and drops the 113 MB fp32 table. It also removes stale float `value_info`
records, which only this rewrite creates. Tied-weight sharing in the quantizer, or an int8 option in
the GenAI model builder, would be an optional feature request.

## 7. opencv-python: scikit-build 1.0

OrchestrANT's riscv64 lane builds opencv-python from git, and its `setup.py` uses `skbuild`'s
`CMaker`, which scikit-build 1.0 removed. A third party reported it as #1298, still open. Watch it.
Separately, the git source has no ref, so it builds whatever `master` is; pin a tag.

## 8. mlflow: pyarrow cap

OrchestrANT overrides mlflow's old `pyarrow<26` cap. The locked mlflow 3.18.1 allows `pyarrow<27`,
so the override is stale. Remove it, run `uv lock` and confirm that pyarrow 26 still resolves.

## 9. corrosion: unreleased fixes

BeschleunigerBallett pins corrosion to a master commit for the `CARGO_HOME` and `cxxbridge-cmd`
fixes, which v0.6.1 lacks. Move to the first tag after v0.6.1, or ask upstream for a release.

## 10. nlohmann/json: GCC TU-local warnings

CMake builds an imported module's BMI with the importer's flags, so nlohmann's module raises GCC's
TU-local exposure warnings under `-Werror`. AccelerANTgine waives the two warnings for GNU. Capture
the exact warnings and the GCC version from a census log, then report which entities are TU-local.

## 11. abseil-cpp under clang-cl as SYSTEM

Abseil is a `SYSTEM` dependency except under clang-cl, where `SYSTEM` makes clang-cl misparse
`absl/functional/function_ref.h`. The cause is unknown and may be clang-cl's `/external:I` handling.
Reproduce it with a one-file include under `/external:I`, then decide between LLVM and Abseil.

## 12. abseil-cpp: nullability extension

AccelerANTgine waives clang's `-Wnullability-extension` on the Abseil BMI. Abseil's annotations
are intentional, so keep the waiver and file nothing.

## 13. fmt in spdlog: GCC LTO stringop-overflow

BeschleunigerBallett turns LTO off for spdlog, because the bundled fmt's `format.h` raises
`-Wstringop-overflow` at the LTO link. This is usually a GCC false positive. Search fmt's tracker for
that header and warning, at the bundled fmt version, before filing anything.

## 14. esp-who: example rewrites

OmniAccelerANT's ESP32 demo rewrites the pinned esp-who example to use the terminal app, feed
detections to the Rust protocol and link the Rust static library. All of that is local integration.
One part may be upstream's: the example's `idf_component.yml` asks for any BSP, which resolves to BSP
6.0.0, whose Kconfig breaks the example's own `sdkconfig` defaults. The script pins BSP 5.0.2. Check
master's file; if it still asks for any version, report it.

## 15. GenieX: benchmark workarounds

OrchestrANT's benchmarks work around three GenieX behaviours:

1. A tool-call shim translates Qwen's templates into OpenAI `tool_calls` for servers before v0.6.0.
   Newer servers parse the template, so retire the shim when no bench host runs an older one.
2. `temperature: 0` is treated as unset, so the default sampler runs; the client sends `top_k: 1`.
3. An identical request sent twice takes a cache path that changes the reply. The client sends a
   throwaway request between repeats.

Items 2 and 3 are server defects that silently change benchmark results. Re-probe both on the
current release with the recorded probes, then file each.

## Not patches

These were found and are not local changes to upstream code:

- OxidANT's `cargo audit` and `cargo deny` ignores are dependency holds; the basisu one names its
  upstream issue.
- OrchestrANT's riscv64 torch and torchvision git sources are unmodified upstream tags.
- Flutter template comments that cite upstream issues are stock template text.
- OmniAccelerANT's vendored gstwebrtc-api bundle is unchanged since it was added.
- The C++ submodules of AccelerANTgine and BeschleunigerBallett point at official upstream URLs and
  have clean trees.

## Verification

The verification pass checked each row below against upstream's current code. The verdicts: send
means open and not filed, filed means add our evidence there, unclear names the capture that
decides, fixed means drop ours at the bump, and skip names the local fix. The hub's own records use
[the register's status words](patch-register.md#status) instead.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [1](#1-tract-guard-the-avx-512-vnni-block) | send | The AVX-512 VNNI block in `linalg/build.rs` still lacks the `!use_masm()` guard the BF16 block below it has, on `main` and v0.23.11. A one-line PR ends our re-vendoring. | [tract `build.rs:486`](https://github.com/sonos/tract/blob/af22eac/linalg/build.rs#L486) |
| [3](#3-llguidance-replace-instant-with-web-time) | send | The `wasm` feature still depends on the unmaintained `instant` 0.1.13 (RUSTSEC-2024-0384) and uses only `Instant`; `web-time` is already in the lockfile. A small swap ends our shim crate. | [`Cargo.toml:28`](https://github.com/guidance-ai/llguidance/blob/4109929/parser/Cargo.toml#L28), [`lib.rs:84`](https://github.com/guidance-ai/llguidance/blob/4109929/parser/src/lib.rs#L84) |
| [4a](#4-cargokit-the-vendored-flutter-rust-builder) | send | The fork still parses `compileSdkVersion` with `substring(8)`, which breaks on `android-37.0`. Other projects patch it locally; no PR exists, and the fork merges outside PRs. | [`plugin.gradle:170`](https://github.com/fzyzcjy/cargokit/blob/6f7144d192/gradle/plugin.gradle#L170), [dart-vodozemac#66](https://github.com/famedly/dart-vodozemac/issues/66) |
| [4b](#4-cargokit-the-vendored-flutter-rust-builder) | send | Without the option the fork still uses `stable` and overrides `rust-toolchain.toml` and `RUSTUP_TOOLCHAIN`. A small PR fits the merged toolchain PR #9, at little gain to us. | [`builder.dart:147`](https://github.com/fzyzcjy/cargokit/blob/6f7144d192/build_tool/lib/src/builder.dart#L147), [cargokit#9](https://github.com/fzyzcjy/cargokit/pull/9) |
| [4c](#4-cargokit-the-vendored-flutter-rust-builder) | skip | `CARGOKIT_PREBUILT_DIR` is a new feature for our cross build; upstream would want Gradle and Pod parity and already has URL-based precompiled binaries. | [`options.dart:114`](https://github.com/fzyzcjy/cargokit/blob/6f7144d192/build_tool/lib/src/options.dart#L114) |
| [4d](#4-cargokit-the-vendored-flutter-rust-builder) | skip | Still `#!/bin/sh` with Bash arrays, but macOS `sh` is Bash. For us it was a lint finding, not an observed build break; low value. | [`build_pod.sh:1`](https://github.com/fzyzcjy/cargokit/blob/6f7144d192/build_pod.sh#L1) |
| [6](#6-onnx-runtime-quantizer-tied-embedding) | skip | The GenAI builder now shares tied embeddings itself (int4). Our int8 rewrite after `quantize_dynamic` is a small stable special case, not worth a feature request. | [`base.py:1231`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/src/python/py/models/builders/base.py#L1231) |
| [10](#10-nlohmannjson-gcc-tu-local-warnings) | unclear | Upstream fixed TU-local errors under GCC in PRs #5164 and #5797, and our submodule pin has both. A GCC build without the two waivers shows whether nlohmann or only Abseil still triggers it. | [json#5797](https://github.com/nlohmann/json/pull/5797), [json#5164](https://github.com/nlohmann/json/pull/5164) |
| [11](#11-abseil-cpp-under-clang-cl-as-system) | unclear | No Abseil or LLVM issue, and the cause is unknown (maybe duplicate search paths, llvm#105738). Reduce it with `/external:I` and Abseil 20260817.0. | [llvm-project#105738](https://github.com/llvm/llvm-project/issues/105738) |
| [13](#13-fmt-in-spdlog-gcc-lto-stringop-overflow) | skip | The warning comes from `memcpy` in `write2digits` under GCC LTO; fmt has called such reports GCC false positives (#3838, #4125), and LTO off costs us nothing. | [fmt#4125](https://github.com/fmtlib/fmt/issues/4125), [fmt#3838](https://github.com/fmtlib/fmt/issues/3838) |
| [14](#14-esp-who-example-rewrites) | fixed | esp-who `master` pins BSP 6.0.0 in its lockfiles and updated `sdkconfig.bsp` in the same commit. Our pin is older, so raise `ESP_WHO_COMMIT` instead of rewriting; not built. | [esp-who commit](https://github.com/espressif/esp-who/commit/fd4566e26f) |
| [15b](#15-geniex-benchmark-workarounds) | fixed | GenieX honours explicitly set sampler values, temperature 0 included, since PR #1693, in v0.12.0. Drop the `top_k` 1 workaround after a re-probe on v0.13.0. | [GenieX#1693](https://github.com/qualcomm/GenieX/pull/1693), [`geniex.h:541`](https://github.com/qualcomm/GenieX/blob/dbdbc43/sdk/include/geniex.h#L541), [`chat_test.go:300`](https://github.com/qualcomm/GenieX/blob/dbdbc43/cli/server/handler/chat_test.go#L300) |
| [15c](#15-geniex-benchmark-workarounds) | unclear | The llama.cpp half is fixed by PR #1567 from v0.10.0; the QAIRT half is unproven, and #1708 shows open prefix-cache drift. Re-probe both lanes on v0.13.0 without the spacer. | [GenieX#1567](https://github.com/qualcomm/GenieX/pull/1567), [GenieX#1554](https://github.com/qualcomm/GenieX/issues/1554), [GenieX#1708](https://github.com/qualcomm/GenieX/issues/1708) |
