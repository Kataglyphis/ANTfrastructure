# Windows source-build patches: patch or inline

The Windows container builds ONNX Runtime, ONNX-GenAI, OpenCV, FFmpeg, LiteRT, LiteRT-LM, TVM,
IREE, HailoRT, GStreamer and its own patched clang/LLVM, plus MIGraphX on the rocm lane. It builds them
**from source with clang-cl / lld-link**. clang-cl is stricter than MSVC in a number of
spots these upstreams rely on MSVC leniency for, so each source tree needs a few edits before it
compiles. Those edits live in two forms:

1. **Static `.patch` files** in this directory — applied by `Invoke-SourcePatch` (git-apply with a
   `patch.exe` fallback, `--ignore-whitespace`). Used where the target file + hunk are **stable across
   the pinned upstream version** and the change is expressible as a unified diff. These are the
   reviewable, upstreamable artifacts.
2. **Inline patches** in the `Build-*.ps1` scripts / `WindowsSourceBuild.Common.psm1` — applied by
   `Invoke-InlineRegexPatch` (regex, guarded), `Edit-SourceFile` (arbitrary scriptblock transform),
   or `Add-FileBlockOnce` (idempotent graft). Used where a static `.patch` would **silently rot**: it
   targets a floating dep SHA, an ExternalProject-fetched tree or an installed toolset header. Also where the
   edit is **not a textual diff** (a binary byte-filter or a whole-file replacement), or where a
   **per-file conditional** is needed. Every inline patch is guarded and **warns-not-throws** on an
   anchor miss, so an upstream fix or version bump degrades to a NOTE rather than a hard failure.

This page holds only the policy: which form a change takes. Every change, static or inline,
has a record in [the patch register](../../../docs/patch-register.md), which renders the Windows
tables on [`docs/upstream-windows-patches.md`](../../../docs/upstream-windows-patches.md)'s pages.
A new file in this directory without a record fails the `patch-register` gate. The ready-to-send
patches are under [`windows/upstream/`](../../upstream/README.md); do not post any of them
without the owner saying so.

Where a `.patch` could drift, the build applies it **first** and falls back to the drift-tolerant
inline form in a `try/catch`. `008-cuda-plugin-clangcl-force-include` and `003-dml-clangcl-compat` in
`Build-OnnxFromSource.ps1` work this way: a clean diff for review, a robust net for CI.

## Regenerating a `.patch`

To regenerate a `.patch` against its pinned tag: shallow-clone the upstream at its pinned version
with `core.autocrlf=false`, apply the edit, and write the patch with `git diff`. Do not hand-edit
the result. A placeholder `index 0000000..0000000` line makes GNU patch treat the target as a new
file ("which already exists!"). A hunk with less trailing than leading context is anchored at
end of file. `git apply` forgives both, which once kept four patches dead without an error. Tarball sources are not git repos, so `Invoke-SourcePatch` applies their patches with
GNU patch (Git for Windows' `usr\bin\patch.exe` in the image).

## Verifying the patches still apply (before a version bump)

`windows/scripts/tests/Test-PatchesApplyClean.ps1` automates the whole-catalogue check: for every
`.patch` here it parses the `+++ b/<path>` headers, blobless-sparse-clones the pinned upstream, and
runs the exact `git apply --check -p1 --ignore-whitespace` the build uses on a git source, then GNU
patch's `--dry-run` it uses on a tarball — no container rebuild. It takes Git for Windows' GNU patch,
not the first `patch.exe` on `PATH`: Strawberry Perl's patch 2.5.9, first on the dev host's
`PATH`, asserts on every patch (`Assertation failed!`). Run
it after bumping a version in `versions.env`; any `FAIL` means that patch must be regenerated against
the new tree.

```pwsh
pwsh -File windows/scripts/tests/Test-PatchesApplyClean.ps1
# override a pin without editing the script:
pwsh -File windows/scripts/tests/Test-PatchesApplyClean.ps1 -Versions @{ ONNXRUNTIME = 'v1.28.0' }
```

The script reads the pinned refs from `versions.env`; its defaults are only the fallback
when that file is absent. A new patch directory needs a `Get-PatchRepoMap` entry and its
source pin in `Get-PatchRefs`, or the check reports FAIL for it. Local accounting fixtures
check every current static patch's mapping, source-pin selection and explicit override
precedence before any clone; they do not prove upstream application. CI runs the real check as the `patch-drift` job of
`.github/workflows/windows-x64.yml`. It runs in the hub's nightly run of `develop`.

ONNX first tries the Microsoft release. Only after a failed clone does it fetch the pinned
commit from our mirror (`ONNXRUNTIME_MIRROR_REPO`), then from the ROCm fork.
Every transport requires the configured commit
and `VERSION_NUMBER` before a clone enters the cache; a successful but wrong primary identity
fails immediately. Sparse checkout, Git apply and GNU patch dry runs remain mandatory.
If a clone still cannot be obtained, a confirmed HTTP 404 is reported as `NOT CHECKED` to
distinguish unavailability from a reachable clone failure. Both statuses leave this required
gate red: the diagnostic is not patch-application evidence. CON280 stays open until our mirror
exists. Local fixtures cover identity, fallback and verdict accounting; the real
upstream check supplies separate network and patch-application evidence.
