<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures: arm64, riscv64 and cross builds

Part of [Failure modes](failure-modes.md): the arm64, riscv64 and cross-build notes.

## The arm64 final RUN cannot find `C:\opt\OrchestrANT\.venv\Scripts\python.exe`

**Symptom.** On the arm64 chain, the `final` stage stops in the flet client install: `Invoke-FletTrim` reports that the term `C:\opt\OrchestrANT\.venv\Scripts\python.exe` is not recognized.

**Cause.** `windows/Dockerfile` ran the trim with the OrchestrANT venv's python. The torch stage creates that venv, and the cross lane drops the torch stage, so on arm64 `final` builds on media and the venv does not exist.

**Fix.** The trim runs with `$env:PYTHON_BUILD_BIN\python.exe`, the host CPython that the toolchain stage puts on every lane. The trim script needs only the standard library.

**Tests.** `FletClient.Install.Tests.ps1` asserts the call, that the Dockerfile names no OrchestrANT venv, and that the toolchain stage still sets `PYTHON_BUILD_BIN`. Mutant `flet-build.dockerfile-trim-python-venv-back`.

**Not covered.** A real arm64 `final` build; the next arm64 chain proves it.

## AArch64 cross compile aborts with `error: fixup value out of range`

**Symptom.** A cross TU aborts with `error: fixup value out of range`, or with
`error: value evaluated as <N> is out of range.` — no source location, no fixup kind, no
instruction. Appeared with clang-cl 23.1.0; 22.1.8 compiled the same tree. Observed in OpenCV's
CPU-dispatch TUs and in the bundled protobuf.

**Cause — ONE defect, reaching two passes that both pick an encoding from an ESTIMATE of block
offsets and are then contradicted by the assembler.** Under async EH (`/EHa`, which OpenCV passes)
`AsmPrinter` emits a NOP after an `EH_LABEL` whose next instruction can fault, but
`getInstSizeInBytes` reports `EH_LABEL` as a zero-size meta-instruction. So every MIR-level
block-size estimate is 4 bytes short per label. `AArch64CompressJumpTables` then picks a 1-byte
jump-table entry for a span that does not fit (1), and `BranchRelaxation` leaves a branch that
cannot reach its target (2).

**This entry has now been wrong twice, in opposite directions. Both corrections are kept because
each wrong version was acted on.** First it said "one signature at two sites" with a shared
cause — refuted, and the investigation split. Later it said the two were *unrelated*,
that (2) was [llvm#202716](https://github.com/llvm/llvm-project/pull/202716) and that only a
toolchain move to LLVM `main` would retire `/Ob1` — **also wrong**. A census is recorded as settling it — 1,869 objects
green with BOTH workarounds off, on pinned 23.1.0 plus only the two `getInstSizeInBytes` patches,
a compiler containing no llvm#202716. But it was run by hand and **left no log**, so it is a
claim, not evidence. It was acted on anyway: #135 closed with the patched toolchain
as the default and both workarounds removed (below). Full evidence in
[`windows-backlog-archive-2026-08-26.md`](windows-backlog-archive-2026-08-26.md) § #135.

1. **Jump-table entry width** → `value evaluated as <N> is out of range`.
   `AArch64CompressJumpTables` selects 1-byte entries whenever `span>>2` fits in 8 bits. A
   ceiling of 255×4 = 1020 bytes. Every `N` measured here sits JUST past it: 256 (= 1024 B, four
   bytes over), then 258, 259, 260, 262, 272, 281, 284. Offender class: the bundled libprotobuf
   (descriptor.cc, generated_message_reflection.cc, wire_format.cc), which is known-fragile on
   windows-arm64. But **read that citation carefully**
   ([protobuf#24758](https://github.com/protocolbuffers/protobuf/issues/24758) is a LOOSER match
   than it looks: Ruby/upb, not `descriptor.cc`, and its symptom is
   `Failed to evaluate function length in SEH unwind info`, i.e.
   [llvm#47432](https://github.com/llvm/llvm-project/issues/47432). The same bug this page already
   warns about under `-align-all-*`, and NOT the jump-table overflow). It was closed as an LLVM
   bug with nothing to fix in protobuf, which is the useful precedent: **the offender library is
   the trigger, not the defect.**
   **Root cause, FOUND — FIXED by the patched toolchain (llvm#219275 +
   #219276, `BUILD_PATCHED_LLVM=1`, now the default).** `EH_LABEL` under `/EHa`
   emits a 4-byte nop counted as zero by `getInstSizeInBytes`. The pass is sound
   *given correct instruction sizes*. The workarounds (`+force-32bit-jump-tables`
   and per-TU `/Ob1`) have been REMOVED from `Build-OpencvFromSource.ps1`. The
   stock scoop clang-cl still has the bug. Use `-StockLlvm` only for patch
   debugging.
2. **Branch relaxation** → `fixup value out of range`. In `median_blur.dispatch.cpp`, `/O2`
   collapses the whole baseline median filter into ONE function — `cv::cpu_baseline::medianBlur`,
   8,465 instructions ≈ 33,860 bytes. And inside it

   ```asm
   tbnz  w9, #31, .LBB546_847
   ```

   has to reach a block ~32,916 bytes away (counted from the emitted listing, instructions × 4).
   `tbz`/`tbnz` carry a 14-bit displacement: ±32,768 bytes. **It misses by roughly 150 bytes** —
   a hair, not an order of magnitude. LLVM's `BranchRelaxation` pass exists to catch exactly this
   and rewrite the branch. It did not, because its layout estimate came out short.
   **Root cause: the same EH_LABEL undercount as (1)** — ~150 bytes is 37 labels at 4 bytes each.
   Retired by the same two patches on pinned 23.1.0. Measured with `/Ob1` off, this TU
   compiles clean.
   *Superseded claim, kept because it was acted on:* this once read "root cause FOUND, fixed
   upstream by [`c6e184686cd7`](https://github.com/llvm/llvm-project/pull/202716), only a toolchain
   move to `main` retires `/Ob1`". The census compiler contains no such commit, so #202716 is not
   the cause here. What the earlier `branch-relax-tbz.mir` revert actually showed was that the
   commit is load-bearing for *upstream's own test*. Never evidence about
   `median_blur.dispatch.cpp`.

**Fix — HISTORICAL (both removed; the patched toolchain above is the fix): two
settings, one per site, both cross-lane only.**

* **(1)** `-Xclang -target-feature -Xclang +force-32bit-jump-tables`, whole build. This
  **disables the compression pass** — `if (ST.force32BitJumpTables() && !MF->getFunction().hasMinSize()) return false;`
  (AArch64CompressJumpTables.cpp, 23.1.0). So every table keeps 4-byte entries:
  `.word .LBB0_2-.Ltmp0` / `ldrsw`, ±2 GB, instead of `.hword (.LBB0_2-.LBB0_2)>>2` / `ldrh`.
  Cost on a reproducer: 4522 → 4650 bytes of object, ~2.8 %, all of it jump-table DATA. Full
  `/O2` retained.
* **(2)** `/Ob1` on the two offending TUs — `median_blur.dispatch.cpp` and
  `multiview_calibration.cpp` — were appended to their `build.ninja` FLAGS lines by
  `Build-OpencvFromSource.ps1`. It does **not** lower the optimisation level: every kernel keeps
  `/O2`, vectorisation and unrolling. It stops the inliner from gluing file-static helpers into
  one oversized function. On `median_blur` the largest function drops 33,860 → 10,620 bytes, i.e.
  3.1× headroom under the ceiling instead of a 148-byte miss. `-mllvm -inline-threshold=100` and
  `=25` do NOT achieve this (measured, both still fail): those helpers have a single call site and
  are inlined regardless of threshold.

  **Get the list by census, not one rebuild at a time.** `NINJA_KEEP_GOING=1` (honoured by
  `Invoke-NinjaBuildWithRetry`) turns the stage into `ninja -k 0`, so one run compiles all 1,870
  objects and reports EVERY offender instead of stopping at the first. That is how the list above
  was closed at two. It matters again only if the patched toolchain is dropped: the ceiling is a
  property of what the inliner produces, so a new offender is one source change away. (No
  Dockerfile declares `NINJA_KEEP_GOING` as an ARG, so `-BuildArg NINJA_KEEP_GOING=1` is silently
  dropped.)

**`+force-32bit-jump-tables` and `-mllvm -aarch64-enable-compress-jump-tables=false` are the same
thing**. Byte-identical `.asm` from clang-cl 23.1.0, verified locally. An earlier
version of this page claimed the feature "keeps the pass enabled with its `adr` check intact"
while the `-mllvm` flag removes it, and used that difference to explain (2). Both halves were
wrong. With the pass off, the `adr` that materialises a table base is self-relative (`.Ltmp0:`
sits on the `adr` itself, displacement 0) and cannot go out of range. The target feature is
preferred only because it is a supported spelling where `-mllvm` is a debug knob.

**Do NOT** reach for these. Each one cost a run:

* **`-fno-jump-tables` for (2)**: no jump table is involved. It fails identically (measured).
* **`-align-all-*`** to nudge an estimate: the padding makes the function length unevaluable for
  the Windows SEH unwind writer and clang-cl dies with `Failed to evaluate function length in SEH
  unwind info` ([llvm#122707](https://github.com/llvm/llvm-project/issues/122707), a duplicate of
  [llvm#47432](https://github.com/llvm/llvm-project/issues/47432)).
* **`/Od` or `/O1`** to dodge a pass: they move the failure to the next TU (measured three times)
  and cost code quality on a lane whose point is a real build. A 148-byte miss flips on ANY
  perturbation, which is exactly why blunt flags keep appearing to "work".
* **`-max-jump-table-size`**: caps the entry COUNT while the ceiling is a BYTE SPAN. Accepted by
  the driver, no effect.

**Diagnose it in minutes, not in build-hours.** The message carries no location because it comes
from the MC layer, after codegen. `/FA` makes clang-cl assemble its own listing, which puts a
`file:line` and the offending instruction on the error:

```pwsh
clang-cl.exe --target=aarch64-pc-windows-msvc /O2 /c /FA /Fat.asm /Fot.obj t.cpp
```

**One trap on 23.1.0: that listing does not round-trip.** A catch funclet's block address prints
as `add x0, x0, .LBB0_903` with the `:lo12:` specifier MISSING, so LLVM's own assembler stops
there with `expected compatible register, symbol or integer in range [0, 4095]`. Before reaching
the fixup you are chasing. Direct object emission is unaffected (it gets the specifier right), so
repair the listing and assemble that instead:

```pwsh
(Get-Content t.asm) -replace '^\s*add\s+(x\d+),\s*(x\d+),\s*(\.L\S+)\s*$', "`tadd`t`$1, `$2, :lo12:`$3" | Set-Content t2.s
clang.exe --target=aarch64-pc-windows-msvc -c t2.s -o t2.obj    # the error now has a line number
```

That printing bug reproduces in 15 lines. One `try`/`catch` with a body big enough to push the
continuation block past 4 KB. And deserves its own upstream report.

Work against a LOCAL toolchain, not the container: it turns 4-minute lane runs into 2-second
experiments.

```pwsh
curl -sSfL -o llvm.tar.xz https://github.com/llvm/llvm-project/releases/download/llvmorg-<ver>/clang+llvm-<ver>-x86_64-pc-windows-msvc.tar.xz
tar -xf llvm.tar.xz
```

Then read the listing: `.byte`/`.hword`/`.word` says which jump-table width was chosen, `adr` vs
`adrp` says how a base is reached, and the instruction count between a branch and its target
label — ×4 for bytes — says whether relaxation failed and by how much.

**Deciding whether a new stock compiler can replace the patched toolchain.** Do not answer that from a lane
run, and do not answer it from a synthetic reproducer. A 148-byte miss flips on any perturbation,
so a hand-written test case proves nothing about these TUs.
[`Invoke-LlvmAarch64Layout.ps1`](../windows/scripts/diagnostics/Invoke-LlvmAarch64Layout.ps1) is
the A/B: it freezes the five real offenders as preprocessed `.i` files (`-Capture`, once per
OpenCV bump) and then compiles them with the workaround OFF against any candidate `clang-cl`.
Because a frozen `.i` has no `#include`s left, the run phase needs no OpenCV tree, no VsDevCmd and
no container. Only a compiler that can target `aarch64-pc-windows-msvc`.
Its plan builder separates token selection and workaround removal from each
compiler run. The run phase validates corpus hashes before it grades candidates.

It **gates every verdict on its own control arms**: the stock compiler must still reproduce the
abort with the workaround off, and must still compile clean with it on. If either fails the run
reports `INVALID` and exits 2, because a green candidate under a broken control is not evidence —
it is a stale corpus. A `FIXED` verdict is necessary and **not sufficient**: the frozen set is a
census taken at one commit, and the ceiling is a property of what the inliner produces, so
dropping the patched toolchain (`BUILD_PATCHED_LLVM=1`) still requires a full arm64 OpenCV build
over all ~1,870 objects. Its command-line surgery — in particular that
*both* spellings of the jump-table workaround are stripped, so the "off" arm is genuinely off — is
pinned by `windows/scripts/tests/Diagnostics.Llvm135Repro.Tests.ps1` against the real ninja
command line.

## RV1-FREETYPE: riscv64 OpenCV freetype/harfbuzz

RV1-FREETYPE — FIXED; the coming rebuild is the
final validator. History (investigation, still true):
riscv64 had no TARGET harfbuzz dev surface at configure time —
pass-2 (FROM gstreamer, libfreetype-dev pre-satisfied) got only
the RUNTIME libharfbuzz0b — so ocv_check_modules(HARFBUZZ
harfbuzz) resolved a HOST harfbuzz (find_library fall-through
under CMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH) → "file in wrong
format" at link. The ports dev package stays banned
(libharfbuzz-dev:riscv64 → Depends: libglib2.0-dev = RV1-GST-PC
poison), so install-deps.sh now stages a PIC STATIC target
harfbuzz (HB_HAVE_FREETYPE=ON, hb-ft glue included) at
/usr/<triplet> with a cmake-generated absolute-prefix
harfbuzz.pc whose freetype dep is promoted to Requires: pkg-config
then emits `-lharfbuzz -lfreetype`, so HARFBUZZ_LIBRARIES becomes
[libharfbuzz.a, target libfreetype.so] and the module link
(<objects> FREETYPE_LIBRARIES HARFBUZZ_LIBRARIES) still resolves
the archive's FT_* refs under -Wl,--no-undefined — a DSO BEFORE
the archive alone does NOT (proven by a local link experiment
objects+ft.so+hb.a fails; +ft.so after the archive
links clean). Determinism, both passes:
* our pkgconfig dir is prepended to PKG_CONFIG_PATH, which
outranks PKG_CONFIG_LIBDIR — pass-2 puts /opt/gstreamer
first in PKG_CONFIG_PATH and its meson-subproject harfbuzz
may export a competing harfbuzz.pc; ours must win;
* the pkgcfg_lib_* cache vars FindPkgConfig/ocv_check_modules
resolve libraries through are pre-seeded with absolute
TARGET paths, so no find_library ever runs, let alone falls
through to a host lib (OCV-FF1's determinism discipline,
pinned by file path instead of -L ordering).
Static harfbuzz keeps the runtime surface: the only new NEEDED
is libfreetype.so.6, which validate-media-runtime's
so-package-map already resolves to libfreetype6 (and the
gstreamer stack pulls it in on riscv64 today anyway). If
install-deps could NOT stage the static harfbuzz, keep the
module hard-OFF rather than let detection wander back to host
libs — absence then still surfaces as the wheel smoke's
riscv64-only opencv-freetype warning, and after a green rebuild
that warning's "expected on riscv64" status is STALE (parity
follow-up for the orchestrator).

## RVV changed what the optimizer can prove

media-riscv64 failed, after the RVA23 switch, in vvdec:

```
thirdparty/simde/x86/ssse3.h:370: error: 'r_.simde__m128i_private::i8'
may be used uninitialized [-Werror=maybe-uninitialized]   → vvdec_x86_simd
```

SIMDe emulates x86 intrinsics on non-x86, so a riscv64 cross build really does
compile that header. `-Wmaybe-uninitialized` is optimization-dependent, and
enabling vector plus Zba/Zbb changes what the optimizer can prove — a diagnostic
that did not fire before the ISA change now does, in upstream third-party code.

`install-vvdec.sh` keeps its two warning waivers independent. The captured diagnostic above supports
record 83 and PR495 only for `maybe-uninitialized`. Record 170 is local precautionary policy for
`unused-but-set-variable`: no effective-pin failure without that waiver is captured, so it is not evidence
of an upstream false positive. Keep both scoped to vvdec and record 161 independent; require separate clean
effective-pin build, artifact and decode-runtime A/B before narrowing either waiver
([owning evidence](upstream-patches-media.md#83-vvdec)).

Expect more optimization-dependent diagnostics as the vector baseline lands. Waive per component,
never tree-wide, and record the actual diagnostic and A/B here.

## `qemu: uncaught target signal 6 (Aborted)` in rustup on the arm64 package stage

The package stage reinstalls Rust natively for arm64 and riscv64 under qemu-user. rustup 1.29 aborts during a
download, in `rustup-init` or in `rustup component add rustfmt`, and three retries can all abort. Its default TLS
backend does it: in the arm64 wrapper, the rustls backend aborted 3 of 6 component installs and the curl backend
none of 18. `ensure_native_rust_toolchain` runs the installer with `RUSTUP_USE_CURL=1`. rustup warns that the curl
backend is deprecated; it still works in 1.29.3.

## `content digest sha256:…: not found` when the runtime lane pushes a wrapper

The wrapper built and passed its smoke, and the push fails in 2 s right after `nerdctl image convert --zstd --oci`.
nerdctl 2.4's in-place convert, with the source tag as the target, loses the source manifest when no other image
holds its content. The wrapper is built from an OCI layout, so nothing does, and the tag is left on a missing blob.
`_runtime_zstd_convert` converts to `<tag>-zstd`, tags that back and removes it. Rebuild the wrapper; the broken
local tag cannot be pushed.

## riscv64 OpenCV: `jpeglib.h: fatal error: jconfig.h: No such file or directory` in `3rdparty/libtiff`

OpenCV reports `Could NOT find TIFF` and builds its bundled libtiff, which reads the host's `jpeglib.h`. The
cause is the best-effort riscv64 deps install: after a libtiff security update, apt 3's solver printed
`libtiff-dev:riscv64 : Depends: libtiff6:riscv64 (= …) but it is not going to be installed`. Named together
with `libtiff6`, which also moves the amd64 copy in step, it resolves, and so does `--solver internal`.
`opencv/install-deps.sh` names `libtiff6` for riscv64.

## GCC warns in a SYSTEM header anyway: `-Wstringop-overflow` at the LTO link

**Symptom.** A third-party library added as SYSTEM still shows warnings from its headers, but only in an LTO
build: BeschleunigerBallett's profiling job logged 8 `spdlog/fmt/bundled/format.h:1209: -Wstringop-overflow=`
after spdlog became a SYSTEM subdirectory, while its GCC test job logged none.

**Cause.** SYSTEM silences the front end's diagnostics. `-Wstringop-overflow` and its kin come from GCC's middle
end, which at an LTO link runs again over the inlined code with no memory of which header it came from.

**Fix.** Build that library with `INTERPROCEDURAL_OPTIMIZATION OFF` (BeschleunigerBallett does for spdlog), or
count those warnings as the library's in a warning ratchet; do not drop SYSTEM.
