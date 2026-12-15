<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Windows failures: scripts, CI and fetches

Part of [Failure modes](failure-modes.md): the script, CI and fetch notes.

## `flutter pub get` fails `Rename failed … os error 3` in the final RUN

**Symptom.** The `final` stage stops in the flet client install (`Install-FletClient.ps1`). The RUN log shows `Rename failed, path = 'C:\flet-client-pub\_temp\dir…' (OS Error: The system cannot find the path specified, errno = 3)`, then `Failed to update packages.` and `flutter pub get --enforce-lockfile failed (exit 66)`. The RUN ends with `[bk:final] buildctl failed (exit 1)`.

**Cause.** `windows/Dockerfile` mounted `C:\flet-client-pub` as a cache mount and pointed `PUB_CACHE` at it. pub writes into `_temp` and renames each entry into the cache. On the mount, the state an earlier RUN left behind breaks that create-then-rename with `os error 3`, the same loss as [the disk-level note](windows-build-resources.md) records. Not established: which earlier RUN left the `_temp` tree.

**Fix.** The mount is gone. `PUB_CACHE` is `C:\temp\flet-pub`, the RUN's own scratch, the same move the IREE build made for its FetchContent. The cost: pub downloads its packages on every build; the lock pins the versions. Tests: `FletClient.Install.Tests.ps1` asserts the mount is absent and `PUB_CACHE` names the scratch path. Mutation entries: `flet-build.dockerfile-flet-pub-cache-mount-back` and `flet-build.dockerfile-flet-pub-cache-dir-back`. Not covered: whether the download time is acceptable for the warm lane. The next chain run past the final stage is the proof.

## `Cannot process argument transformation on parameter 'ReleaseDir'` after the flet build

**Symptom.** After flutter's Windows and web builds, the final RUN stops with `Install-FletClient.ps1: Cannot process argument transformation on parameter 'ReleaseDir'. Cannot convert value to type System.String.` The RUN then fails with `did not complete successfully: exit code: 1`. The MSB8029 warnings come before it in the same RUN.

**Cause.** `Invoke-FletFlutter` and `Invoke-FletTrim` let the tools' stdout reach their caller. `Build-FletClient` returned those lines together with the Release path, so `$releaseDir` became an array. A `[string]` parameter refuses a multi-element array: a standalone repro gave three items without a sink and one with it. The pub failure above hid this, because it stopped the RUN before the build.

**Fix.** Both helpers end in `| Out-Host`, which [the native-output invariant](windows-build-invariants.md#a-functions-native-output-becomes-part-of-its-return-value) requires. The output still reaches the RUN log.

**Tests.** `FletClient.Install.Tests.ps1`, Describe `Build-FletClient with tools that print`: the real helpers run against stand-ins that print, and the test asserts that one path comes back. The older tests mock both helpers, so they never saw the leak. Mutation entries `flet-build.client-flutter-stdout-leaks-back` and `flet-build.client-trim-stdout-leaks-back` both bite.

**Not covered.** The real flutter output. The MSB8029 warnings: the build directory sits in the container's temp path, and the build still exited 0. Value-returning helpers in other `windows/scripts/` files that run native tools without a sink.

## `No match was found` for Pester or PSScriptAnalyzer in Windows CI

**Symptom.** A PowerShell quality or submodule-pin job stops during
`Install-Module` with `No match was found`; lint or Pester assertions never run.

**Cause.** PowerShell Gallery temporarily returned an empty module lookup. The
requested pinned versions still exist, and another job can succeed on the same
pin while this job fails.

**Fix.** The shared `WindowsCi.ModuleBootstrap.psm1` accepts an already installed
matching version, retries Gallery installation with terminating errors, and
verifies the version after each attempt. A final failure stays red; rerun the
job after checking the Gallery when the retry budget is exhausted.

## `fatal: remote helper 'https' aborted session` during Windows CI checkout

**Symptom.** The short-path Windows clone walks through
`third_party/ANTfrastructure/third_party/DocumANTation/.../third_party/ANTfrastructure`
until Git reports `fatal: remote helper 'https' aborted session`; the container
build never starts.

**Cause.** The clone treated the `submodules: true` input as `--recursive`.
That descends into a cyclic documentation subtree and eventually exceeds Git's
internal gitdir limit.

**Fix.** The shared short-path clone now distinguishes `true` (direct entries)
from `recursive` (nested entries). Use `recursive` only for lanes that need
nested source trees, and exclude irrelevant cyclic submodules when recursion is
required. The reusable Windows Python CI workflow exposes the same choice
through its `submodules` input. See [the action contract](../.github/actions/README.md#clone-into-short-path)
and [Python CI setup](python-ci.md#the-windows-build-driver).

## Rust smoke test: "rustup could not choose a version of cargo/rustc"

**Symptom.** Rust smoke test fails: "rustup could not choose a version of cargo/rustc"

**Cause.** A **toolchain-less** rustup (proxy shims in `CARGO_BIN` that resolve no toolchain) — e.g. `rustup-init --default-toolchain none`, or an image from before the Cargokit fix

**Fix.** rustup WITH a default toolchain (`RUST_VERSION`) IS the sole provider (`Install-RustToolchain.ps1`); `CARGO_BIN` on the rustup path is by design. Fix with `rustup default $env:RUST_VERSION`; never add a second provider (no scoop rust) ([`windows-build-invariants.md`](windows-build-invariants.md#rust-rustup-with-a-default-toolchain-is-the-sole-provider)).

## Windows base: scoop cannot install a pinned tool, 404 on the installer

**Symptom.** `Dockerfile.base` dies in the scoop layer, ~14 minutes in (i.e. after the Visual
Studio Build Tools layer), with `The remote server returned an error: (404) Not Found.` naming an
installer URL, then `Where-Object: Cannot bind argument to parameter 'AppName' because it is an
empty string` — scoop's own follow-on error, not the cause. Both halves of this hit
twenty minutes apart.

**Cause.** The pin names a version whose WINDOWS artifact does not exist. Two distinct ways in:

- **The upstream reshaped the artifact.** LLVM changed its Windows packaging at 23.1.0 from `.exe`
  to `.msi`, and the scoop `main/llvm` manifest followed within the hour. `scoop install app@<ver>`
  synthesises its URL from the CURRENT manifest's autoupdate template, so the still-valid 22.1.8
  pin began asking for `LLVM-22.1.8-win64.msi`, which was never published. Measured:
  `LLVM-22.1.8-win64.exe` 206 / `.msi` 404; `LLVM-23.1.0-win64.exe` 404 / `.msi` 206. **A pin can
  go uninstallable without the pinned version changing.**
- **The upstream versions per platform and the key is shared.** LunarG publishes the Vulkan SDK per
  platform and Windows lags: `https://vulkan.lunarg.com/sdk/latest.json` read
  `{"linux":"1.4.357.1","mac":"1.4.357.1","windows":"1.4.357.0"}`. `VULKAN_VERSION` feeds the linux
  base/sdk AND the windows scoop layer, and the bump tool resolved it from `latest/linux.txt`.

**Fix.** Check the artifact, not the version number:
```bash
curl -sS -o NUL -w '%{http_code}' -L --max-time 30 -r 0-0 <installer-url>   # 206 = there, 404 = not
curl -s https://raw.githubusercontent.com/ScoopInstaller/Main/master/bucket/<app>.json | grep -A2 autoupdate
```
`spec_vulkan` in `bump_versions.py` now reads `latest.json` and pins the OLDEST platform this repo
installs — a shared key can only carry a version that exists on every lane consuming it — and
prints the disagreement. `Build-Buildkit.ps1`'s Vulkan preseed probes the installer URL before any
solve and throws on 404 ONLY (403/5xx/timeouts stay fail-open, so a LunarG outage cannot block a
build the container could still complete). Note the preseed had ALREADY warned "host download
failed (exit 22)" and fallen through by design; a 404 is a wrong pin, not an outage.

## A source build produces UNPATCHED sources and says `SKIP: ... (already applied)`

**Symptom.** `Invoke-SourcePatch` reports `SKIP: <patch> (already applied)` for every
patch on a fresh source tree, the build succeeds, and the artefact behaves as though
no patch was ever applied. No error anywhere.

**Cause.** `Invoke-SourcePatch` falls back to `patch.exe` when the source tree is not
a git repo, and it passed the patch file as a POSITIONAL argument until fixed.
To GNU `patch` a bare path is the file *to be patched*, not the patch — so it read an
empty patch from stdin, changed nothing and **exited 0**. The helper's reverse-check
reads exit 0 as "already applied" and skips. Measured against a file containing only
the word `placeholder`: both the forward and the reverse dry-run returned 0 and
printed nothing. With `-i` the same call returns 1 and prints `Hunk #1 FAILED`.

Only non-git trees were affected. OpenCV and opencv_contrib are git clones and take
the `git apply` path, where the positional form is correct — which is why this sat
undiscovered until the LLVM release tarball became the first non-git consumer.

**Fix.** Already applied: the three `patch.exe` scriptblocks in
`WindowsSourceBuild.Patches.psm1` now pass `-i $PatchFile`.

**The transferable lesson.** This was caught only because
`Build-LlvmFromSource.ps1` asserts on the PATCHED CONTENT afterwards
(`if ($text -notmatch 'eh-asynch') { throw ... }`), not on the patch step's exit
code. A source build whose patch silently vanishing would matter should check the
result, not the return value — otherwise you ship a compiler that reports the right
version, passes the provenance gate, and still has the bug you patched out.

## A build script dies with `The term ... is not recognized`, in the container only

**Symptom.** A build script dies with `FATAL ERROR: The term 'Resolve-BuildMachineMsvcTool' is not
recognized as a name of a cmdlet, function, script file, or executable program.` — well into a
compile stage, on the build host only. The same script runs fine on a dev box.

**Cause.** The function exists and is exported by its owning module, but the script reaches that
module INDIRECTLY through `WindowsSourceBuild.Common`'s re-export list, and the name was never
added there. Module-internal use never needs an export entry; a direct script call does. On a dev
box the whole modules directory is on disk and earlier imports pollute the session, so nothing
fails. `Export-ModuleMember` also silently ignores names with no matching function, so the reverse
mistake is equally quiet. This class has cost two incidents (#113/verify12, and #134 two hours into
arm64 run 37).

**Fix.** Exporting is TWO edits: `Export-ModuleMember` in the owning module AND the re-export list
in `WindowsSourceBuild.Common.psm1`. `Modules.ScriptCallClosure.Tests.ps1` proves in a fresh pwsh —
importing only what the script itself imports — that every module function a build script CALLS
resolves; `Modules.ReExport.Tests.ps1` checks the other direction. Neither replaces the other, and
the check takes seconds where the build takes hours.

## `Test-Elevated` is not recognized during host lavapipe setup

**Symptom.** A Windows consumer finishes its container build and verified lavapipe
downloads, then its host Vulkan test fails with `The term 'Test-Elevated' is not recognized`.

**Cause.** `Install-LavapipeHost.ps1` imported `WindowsContainerImage.Common.psm1`,
whose own import of `WindowsScripts.Shared.psm1` was private to the module. The host
script could not call the shared elevation predicate.

**Fix.** The host entry imports `WindowsScripts.Shared.psm1` directly without `-Force`;
it keeps elevated-only ICD registration. `Lavapipe.HostVisibility.Tests.ps1` checks the
host import AST and probes the shared export in a cold PowerShell process; removing
the direct import makes its mutation check fail.

## A Windows portable bundle fails because `Bundle` is missing

**Symptom.** Packaging finishes its licence checks, then the build fails with
`The property 'Bundle' cannot be found on this object`.

**Cause.** A successful `New-PortableBundle` package checker wrote its proof line to
the success stream. PowerShell returned that string together with the bundle object.

**Fix.** Route the package-check callback through `Out-Host`, as the CMake runner
already does. Keep checker failures fatal. `CrossBundle.PackageCheck.Tests.ps1` rejects
output contamination and swallowed failures; separate licence suites check package bytes.

## A bundle mutation baseline fails before applying its edit

**Symptom.** Linux preflight reports an unmutated baseline failure from Windows
path assertions or a fake `cmake.cmd` install.

**Cause.** The callback mutation selected the whole Windows-specific bundle suite.

**Fix.** Use the cold, host-portable `CrossBundle.PackageCheck.Tests.ps1` with the
shared install fixture. Both output and rejection mutants must fail there on Linux
and Windows. Keep the native batch cases in full Windows discovery.

## CodeQL `database create` hangs for hours at near-zero CPU

**Symptom.** A Windows `-CodeQL` run (`Invoke-BuildCodeQL`) sits in `database create` for hours
with seconds of CPU. The phase watchdog now kills it and names the phase
(`CodeQL database create did not finish within … min`). Inside the container, a `cargo metadata`
started by CodeQL's Rust extractor, or a traced build step, waits beside an `sccache.exe` that
has no arguments.

**Cause.** The image sets `SCCACHE_IDLE_TIMEOUT=0`, so sccache's server never exits. A client
started under the CodeQL tracer spawns the server, the server keeps the client's output pipe
open, and the caller waits for an end-of-file that never comes. Killing the server releases one
call, and the next call starts a new server and blocks again (OmniAccelerANT). A
cache hit would also hide the compile from the extractor.

**Fix.** `Invoke-BuildCodeQL` now turns sccache off for the traced build:
`Disable-SccacheForTrace` clears `RUSTC_WRAPPER`, `CC_WRAPPER`, `CXX_WRAPPER` and both CMake
launcher variables and sets `KATAGLYPHIS_NO_SCCACHE=1`, which `Initialize-BuildCacheEnvironment`
and `Get-SccacheStatsText` honour. A consumer that wires sccache itself must honour the marker
too, including a preset's `COMPILER_CACHE=sccache` (pass `-DCOMPILER_CACHE=`).

## A Windows chain stops in seconds at `[bk:publish-gate:bk-windows-…]`

**Symptom.** Right after its preflight, before the stage you expected, `Build-Buildkit.ps1` fails
in a stage labelled `publish-gate:<tag>` with `LEAK [Process] SCCACHE_WEBDAV_ENDPOINT=…` in the
log and `<tag> was not built by this run and failed the publish gate … Rebuild it`.

**Cause.** The run inherits a parent image it did not build (its `-Stages` leaves out the stage
that produces it), and that image predates the fix, so its config ENV still carries the
endpoint. Every stage built on it would inherit it, up to the published image.

**Fix.** Put the producing stage in `-Stages` (after that fix: `toolchain` and everything after
it) and start a fresh driver process; never resume a run that was started before the fix:
[`windows-build-resources.md` § An image this run did not build](windows-build-resources.md#an-image-this-run-did-not-build).

## A declaration that masks its command's exit status

`local x="$(cmd)"` returns **`local`'s** status, not `cmd`'s. Under `set -e` the
failure is invisible and `x` silently holds `""`.

Live example, fixed — `_gst_monorepo_install`
(`03-media/build/gstreamer/common/build-gstreamer-monorepo.sh`):

```sh
local gst_stage="$(mktemp -d "/tmp/gst-stage.XXXXXX")"
```

`/tmp` is a tmpfs on every `Dockerfile.media` RUN, so a full tmpfs makes `mktemp`
fail. With `gst_stage` empty the whole staging design inverts:

| line | intended | with an empty value |
| --- | --- | --- |
| `meson install --destdir "${gst_stage}"` | stage into a temp tree | `--destdir ''` → installs into the **live root**, running target post-install scripts there |
| `[ -d "${gst_stage}${GSTREAMER_PREFIX}" ]` | is anything staged? | `[ -d /opt/gstreamer ]` → always true |
| `[ -d "${gst_stage}/usr/local" ]` | as above | `[ -d /usr/local ]` → always true |
| `rm -rf "${gst_stage}"` | drop the staging tree | `rm -rf ''` → no-op |

The sting: the only line reaching the build log is the same
`WARNING: GStreamer cross-install had errors` a healthy cross run prints, so the
broken run is **indistinguishable in the log**.

**The gate.** `verify_masked_assignments.py` (preflight slug `masked-decls`)
fails on any NEW `local`/`export`/`declare`/`readonly` declaration containing a
command substitution; the pre-existing sites (54 when frozen) are
listed in `masked-assignments.allow`, keyed by file+variable so a site does not re-flag
when something above it moves. Fixing one means deleting its line.

Two reasons shellcheck alone was not enough: SC2155 does **not** fire on
`local x="${y:-$(cmd)}"` (verified), and `lint-shell.sh` gates at `-S error`,
where a warning can never fail the build.

**The fix shape:**

```sh
local x
x="$(cmd)" || return 1
```

## A half-fetched dependency that every retry inherits

`ONNX Runtime CPU build failed after 3 attempts` on media-riscv64,
with the same CMake error each time:

```
add_subdirectory: The source directory
  .../_deps/dawn-src/third_party/spirv-headers/src
does not contain a CMakeLists.txt file.
```

Dawn's dependency fetch was interrupted, leaving the directory present but
EMPTY. `_deps` is in the image layer, not a cache mount, so a fresh run recovers
— but the three retries inside one RUN all inherited the ruin, so the retry
bought nothing. amd64 and arm64 passed the identical build; only the riscv64 run
hit the transient failure.

`30-build-native.sh` now drops any `*-src/third_party/*/src` that carries no
`CMakeLists.txt` before each attempt. A retry that inherits the state that broke
the previous attempt is not a retry.

## `GitLab is currently unable to handle this request due to load` clones Eigen

The Windows media-litert and media-core hailo branches failed with
`Failed to clone repository` after `Had to git clone more than once: 3 times`.
Eigen lives only on GitLab, and GitLab shed load for minutes. CMake's
`ExternalProject` retries three times within a second.

`Build-LitertFromSource.ps1` now clones the commit tflite's `eigen.cmake` pins
through `Invoke-GitClone -MaxAttempts 8` (about three minutes of backoff) and
passes `FETCHCONTENT_SOURCE_DIR_EIGEN` to both configure passes. HailoRT's
externals take the same budget. A longer outage still fails the build; resume
the chain from the media stage.

## A smoke check fails and names no finding

`[FAIL] ORT TensorRT EP finds every TensorRT DLL it loads in TENSORRT_ROOT\current\bin : missing from the shipped TensorRT runtime: `,
with nothing after the colon, on a complete TensorRT runtime. An `if`/`else` that yields no output assigns
PowerShell's empty result; bound to `Assert-Test -Finding`, that becomes `$null`, and `@($null).Count` is 1.
`Assert-Test` treats a `$null` finding list as empty, and a finding list built from `if`/`else` is wrapped in
`@()` around the whole statement. `Smoke.FindingVerdict.Tests.ps1` and `lib.smoke-finding-empty-if-result` hold it.
