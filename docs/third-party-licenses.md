# Third-Party Software & Licenses

The images this project publishes bundle open-source and proprietary
components. This page lists the major ones, their versions and their licenses.

The project's own code is MIT: see the [`LICENSE`](../LICENSE) file, the
`SPDX-License-Identifier: MIT` header on every source file and the
`org.opencontainers.image.licenses="MIT"` label on the published images. Each
upstream component below keeps its own terms.

The Linux source MIGraphX backend also stages pybind11's original distribution
notice under `share/licenses/migraphx-source-build/pybind11/LICENSE`. Staging
binds the selected Python package version and configured CMake origin before
checking the original notice hash. The original-text fixture and its source
metadata move with a reviewed pybind11 pin; this checks one notice's provenance,
not the complete linked binary's licence closure.

## GCC runtime original texts

Every native, cross and Canadian-cross invocation of `build-gcc.sh` preserves
`COPYING3` and `COPYING.RUNTIME` at
`${PREFIX}/share/licenses/gcc-runtime/` before deleting its build directory.
The selected sources must be nonempty regular files matching the same
members of that invocation's source archive. Missing, rewritten or linked inputs,
invalid output paths and raw extraction, hashing, installation or metadata failures
abort before cleanup can report success. Existing ordinary notice files may be
refreshed; linked destinations and linked output files refuse.

`source.sha512` names the original tarball and its measured SHA512;
`source.url` retains its canonical release URL. These records do not replace the
builder's existing checksum and optional signature verification. The source archive
is not shipped by this step. Preserve corresponding sources and modifications
separately where required.

This stages two original texts, not the complete GCC, static/header or native
dependency licence closure. Consumers must still associate the selected runtimes,
carry the texts into their packages and verify the actual finished payloads.

## GStreamer original source texts

The Linux GStreamer setup retains selected original texts under
`${GSTREAMER_PREFIX}/share/licenses/gstreamer-source-build/` before deleting its
monorepo checkout. `monorepo/` contains the release's root `LICENSE`, six selected
subprojects' `COPYING` files, its Rust wrap and static-linking guidance. The texts
have different exact byte values; a generic LGPL copy does not replace them.

`rust-monorepo/` records the wrapped cross-build source, while `rust-standalone/`
records the native standalone source. Each retains the three root Rust license
files, GTK4's own MPL text and both Cargo manifests. The GTK4 package's version
comes from its workspace manifest; the GStreamer release tag is a separate value.

The adjacent `original-notices.json` policy binds the selected release, both
source commits and every original SHA256. `stage-original-notices.py` requires the
actual checkout, matching release tag and unchanged original notice bytes. Missing,
empty, linked, rewritten or oversized inputs, reused or linked outputs, and failed
staging abort the setup, including conditional callers. Preserve both companions
when copying setup, together with `01-core/source_originals.py`. The Dockerfile retains the GStreamer directory and a narrow mount for that shared file companion.

Each output keeps `source-record.json` with original-file hashes, source URL,
commit and the tracked `source.patch`. Reviewed original context files remain
separate from `working-context/`, which retains the actual build's wrap/manifests.
This permits existing Cargo workspace exclusions while checking the actual GTK4
package identity, version and license expression. Updating `GSTREAMER_VERSION` requires
reviewing the new commits and exact original files before updating that policy.
The record does not verify a signature, include untracked or complete corresponding
sources, map every installed binary, or collect all wrapped/native/Cargo licences.
Use the existing Cargo collector for the actual selected dependency graph and
verify original texts in finished packages separately.

## Transport image source originals into a consumer

`06-packaging/stage-image-source-originals.py` validates selected GCC and/or
GStreamer original trees from an image before writing a fresh consumer directory:

```bash
python3 linux/scripts/06-packaging/stage-image-source-originals.py \
  --gcc-prefix /opt/gcc-16.2.0 --gcc-version 16.2.0 \
  --gstreamer-prefix /opt/gstreamer --gstreamer-version 1.29.2 \
  --destination /bundle/licenses/image-source-originals
```

Supply each selected prefix together with its version. GCC uses the reviewed
`gcc-runtime-originals.json` policy for both original notices, the official archive
SHA512 and canonical source URL. GStreamer reuses its producer's canonical policy,
requiring the monorepo and exactly one Rust tree. Original hashes, record identity,
working manifests, GTK4 package identity and tracked patch hashes must agree.
Missing, unexpected, linked, hardlinked, empty or oversized selected inputs refuse;
a patch may be empty and remains bounded at 8 MiB. Existing destinations refuse.
All selected inputs are validated before creating the output directory.

The output retains exact input bytes under component directories and writes
`source-originals.json` with their hashes and sizes. Copy the entry, GCC policy,
GStreamer producer and policy, and shared `01-core/source_originals.py` in their
hub layout. Synthetic tests share the real-Git fixture and cover both producer and
transport failures.

This transport does not authenticate producer records, associate selected binaries
with source, preserve complete corresponding sources or collect all native and
Cargo dependencies. The consumer selects components for its actual payload and
checks every selected original in its finished artifact. Use the shared exact-byte
package verifier for raw originals; the text licence verifier normalizes text.
`verify-image-source-originals.py` validates that staged record, every selected
file's hash/size and the exact staged tree, then compares the selected raw bytes
and the record itself with the finished artifact. Supply `--originals DIR` and
`--prefix INSTALLED/ORIGINALS/PATH`; `--appimage-arch ARCH` uses the shared native
extractor without 7-Zip. The generic byte reader handles directory, TAR, DEB,
ZIP/MSIX/wheel, MSI and Flatpak inputs; Flatpak shares the licence reader's private
OSTree import/checkout and requires both existing host tools. Import is not install.

The generic byte reader still rejects empty source files by default. Its explicit
`--allow-empty EXACT_MEMBER` applies only to selected exact names; duplicate or
unselected allowances refuse. The native binary AppImage wrapper accepts the
prefix option `--allow-empty-source` for its one selected member. The source-original
checker emits these permissions only for recorded empty GStreamer `source.patch`
files; other selected originals must remain nonempty. Missing or changed empty
members still fail, and child-verifier failures remain fatal with their status.

Keep the source-original checker beside its stager, both Python package verifiers
and their shared native AppImage/platform companions. Synthetic ZIP/TAR/DEB and
controlled AppImage/Flatpak transports prove selected bytes and failures, not an
actual application build. The existing conditional Flatpak test also exercises a
real bundle when both tools are installed. A passed transport or finished-file
receipt never certifies complete binary, licence or corresponding-source closure.

## Maintaining this list

Everything between the `generated:deps-table` markers is **generated**. Editing
it by hand is lost on the next `sync_versions.py --write`; the two sections after
the end marker are hand-written. The sources are:

| File | Holds |
|---|---|
| [`deps/deps.json`](deps/deps.json) | every component: name, licence, URL, and which image it is in |
| [`../linux/scripts/01-core/versions.env`](../linux/scripts/01-core/versions.env) | the version, so the list can never disagree with the build |
| [`../linux/scripts/01-core/tool-pins.env`](../linux/scripts/01-core/tool-pins.env) | separately resolved documentation and host-tool versions |

Regenerate after any change:

```bash
python3 docs/scripts/sync_versions.py --write     # this page + the website pages
python3 docs/scripts/generate_sbom.py --write     # docs/deps/sbom-curated.spdx.json
```

### Adding a component

Add one object to the right `subsections[].entries[]` array in `deps.json`:

```json5
{
  "name": "libfoo",                       // shown in the table
  "var": "LIBFOO_VERSION",                // key in versions.env -- preferred
  // "version_fixed": "Ubuntu apt",       // ...only when there is no pin
  "url": "https://github.com/example/libfoo",
  "license": "LGPLv2.1+",                 // free text, for humans
  "spdx": "LGPL-2.1-or-later"             // REQUIRED -- machine-readable
}
```

**`spdx` is not optional.** A licence *name* cannot be turned into an
obligation; an SPDX id can. If the id is new, add it to
[`scripts/license_obligations.py`](scripts/license_obligations.py) with what it
requires, or the gate fails with the id it could not map.

### If it is copyleft, it also needs a source pointer

GPL, LGPL, MPL and AGPL require the corresponding source to accompany the
binary. The gate refuses a copyleft component without one:

```json5
"source": {
  "kind": "upstream-tag",
  "url": "https://git.example.org/libfoo.git",
  "ref_var": "LIBFOO_VERSION",            // resolved from versions.env, so it cannot drift
  // "ref": "default branch",             // ...when there is no pin
  "build_flags": "--enable-gpl",          // ONLY when flags decide the licence
  "patches": ["path/to/0001-fix.patch"],  // if this repo patches it
  "note": "Anything a reader needs to know."
}
```

`build_flags` matters more than it looks: FFmpeg is LGPL by default and becomes
**GPLv3** because this project builds it `--enable-gpl --enable-version3`. The
flags are the reason for the obligation, so they are recorded next to it.

### If this repo patches it

Add `"modified"` as well. Apache-2.0 §4(b) and the GPL family both require
stating that a redistributed component was changed:

```json5
"modified": {
  "patches": ["windows/scripts/patches/gstreamer/001-ges-commit-rename.patch"],
  "note": "The Windows build patches a GES symbol rename."
}
```

### What the gate checks

`preflight.sh` slugs `version-snapshot` and `sbom` run in CI (`linux-x64.yml`;
`sbom.yml` re-checks the curated SBOM weekly) and in `make preflight`. The
pre-commit hook runs neither. Together they fail when:

- an entry has no `spdx`;
- an `spdx` id has no obligation mapping;
- a copyleft component has no `source` block;
- the rendered pages or the curated SBOM have drifted from `deps.json`;
- the webserver Dockerfile stops overlaying the generated page onto the path the
  site actually requests.

Run them yourself before committing:

```bash
PREFLIGHT_ONLY=version-snapshot,sbom bash linux/scripts/preflight.sh
```

### What this list is NOT

It is the **curated** half: components this project chooses and builds. It does
not enumerate transitive dependencies — the apt closure, cargo crates, Python
wheels. Those come from an image scan; see [`sbom.md`](sbom.md) for how the two
halves fit together and why neither is sufficient alone.

### Checking delivered package licences

`linux/scripts/verify_package_license.py` checks the **complete supplied text** in
the named members of a built package. Rules are explicit; repeat `--require` for
each project or third-party text the consumer has verified against its actual
payload:

```bash
python3 third_party/ANTfrastructure/linux/scripts/verify_package_license.py \
  out/app.deb --require 'opt/app/LICENSE=LICENSE'
```

The same command accepts directories, tar archives, ZIP/MSIX/APK and wheel files,
and Debian packages (`dpkg-deb`); MSI and AppImage require `7z`. Flatpak packages
are read using `flatpak` and `ostree` in a disposable local repository, without
installation. On a matching Linux architecture, `linux/scripts/06-packaging/verify-native-appimage-license.sh`
can instead extract the declared license from an AppImage without `7z` or FUSE;
it rejects a foreign architecture. An NSIS setup (`.exe`) is read with `7z -tNsis`. Its paths are
relative to `$INSTDIR`. `$PLUGINSDIR` and other `$` entries never match. A path held twice, in any
case, fails. Only the selected files are extracted, and exactly those must come back.
MSI paths are cabinet file identifiers, not installed paths;
for multiple embedded cabinets the Python verifier requires `cabinet.cab::file-id`.
Repeated rules extract all selected files in each cabinet together into temporary
storage. Selected members must be unique, safe MSI file identifiers no larger
than 16 MiB; ambiguous or aliased entries fail.
Gzip-compressed notice members such
as Flutter `NOTICES.Z` are checked after decompression. The test suite plants
missing, altered, empty and corrupt inputs. This checks only the rules supplied:
it does not discover linked libraries, prove provenance, or establish
that all legal obligations have been satisfied. Compare an inventory of the actual
shipped dependencies and their exact source/build provenance before declaring the
third-party notices complete; an unrelated wheel's notices do not prove a separately
built native library's coverage.

Windows consumers can import `windows/scripts/modules/WindowsMsiLicense.Common.psm1`
and call `Assert-MsiPackageLicense` with the actual MSI, license filename and
expected text. It reads the MSI File table using Windows Installer COM, requires
one unique match and checks the resulting cabinet ID through the same Python
verifier and 7-Zip. For an MSI, `Assert-PackageLicense` maps either that ID or
an ID from WiX to its embedded cabinet using the File and Media tables; external
or ambiguous cabinets fail. `Assert-PackageLicense` also checks other supported formats.
For multiple texts, `Assert-PackageLicenses` takes paired `Pattern` and
`LicensePath` arrays, and `Assert-MsiPackageLicenses` takes paired `FileName`
and `LicensePath` arrays. Counts must match and each MSI filename must resolve
uniquely; all rules are checked together.
These checks do not inventory native or transitive dependencies.

When the installed location matters, map each bundle-relative path with
`Get-MsiInstalledFileId -Path <msi> -RelativePath <paths> -RootDirectoryId <id>`.
It reads the MSI directory, component and file tables once, applies the same unique
installed-path checks for each path, and returns IDs in input order for
`Assert-PackageLicenses`. Missing, ambiguous or unsafe paths fail. Set
`RootDirectoryName` as well when the expected install-folder name is known. This
maps paths; the separate package licence verifier must still compare the text bytes.

For a binary that has already been proven against its source, import
`windows/scripts/modules/WindowsPackageBinary.Common.psm1` and call
`Assert-PackageBinary -Path <package> -Member <member> -SourcePath <file>`.
Parallel `-Member` and `-SourcePath` arrays check several files together, staging
each MSI cabinet once; the arrays must have the same nonzero length.
The member is an exact ZIP/MSIX/wheel archive path, or an MSI File-table ID; for MSI
the helper uses `Get-MsiCabinetPattern` to select its embedded cabinet. WiX
callers can obtain the ID with `Get-WixSourceFileId`. The verifier streams SHA-256
and file length, rejects missing, duplicate, aliased or changed members, and does
not normalize binary bytes. It stages the selected MSI cabinet in temporary disk
space and requires 7-Zip. This proves equality with the supplied source only; it
neither proves that source's wheel provenance nor discovers additional files.
The standalone `linux/scripts/verify_package_binary.py` accepts repeated exact
`--require MEMBER=SOURCE` rules for extracted directories, TAR, DEB, ZIP, MSIX,
wheels, MSI and NSIS setups (installed paths, read as above). MSI rules use `cabinet.cab::file-id`; the selected files must be
regular and match streaming SHA256 and size. Duplicate, case-conflicting and
ambiguous selected paths fail. TAR permits one conventional leading `./`, but
not duplicate aliases. DEB reads the real dpkg payload stream and requires the
native reader to succeed even when all selected bytes were already produced.
Keep `verify_package_license.py` beside it for shared cabinet and dpkg transport.

On a matching native Linux architecture,
`linux/scripts/06-packaging/verify-native-appimage-binary.sh` extracts one exact
entry and passes its bytes to that binary verifier. It shares architecture,
path, extraction and cleanup checks with the native licence reader, retaining
raw extraction failures and requiring no 7-Zip. Copies carry
`appimage-verification.sh`, `../01-core/platform.sh` and both Python verifiers.
For a helper changed by normal ELF assembly, compare against the selected
post-assembly file and retain its separate link to the original producer:

```bash
python3 linux/scripts/verify_package_binary.py app.tar.gz --require 'app/native-helper=stage/app/native-helper'
python3 linux/scripts/verify_package_binary.py app.deb --require 'opt/app/native-helper=stage/app/native-helper'
bash linux/scripts/06-packaging/verify-native-appimage-binary.sh app.AppImage x64 usr/lib/app/native-helper stage/app/native-helper
```

These checks establish selected regular-file byte equality. They do not prove
producer authenticity, executable permissions, loader behavior, integrity of
unselected archive members or complete native dependency licence obligations.

`WindowsOrtLicense.Common.psm1` provides `Copy-OrtWheelLicenses` and
`Assert-OrtWheelLicensesInPackage`: the former requires the actual DLL's SHA256
to match exactly one wheel's DLL before copying its original `LICENSE` and
`ThirdPartyNotices.txt`; the latter checks those texts in an archive or MSI.
Copies also require `WindowsOrtProvenance.Common.psm1`,
`WindowsMsiLicense.Common.psm1`, `WindowsPythonWheel.Common.psm1` and their companions. Missing or ambiguous
matches and missing, empty or duplicate texts fail. Optional `-ProviderDll` and
`-DirectMlDll` arguments also match the selected provider and DirectML bytes
against that same wheel; other shipped dependencies need separate proof.
The shared Windows Python app packager applies the same check when its runtime
contains ONNX Runtime: it compares the installed texts to the matched wheel and
checks their real runtime paths in ZIP, MSI and MSIX. Apps without that runtime
do not require an ORT wheel.

`linux/scripts/06-packaging/stage-cargo-licenses.py` collects original texts for
the target-filtered normal Cargo dependency graph after the locked dependencies
are available offline; copies must carry `cargo_license_tree.py` beside it. Invoke it with `--workspace`, `--root-package`, `--target`,
`--policy` and a new `--output-dir`. Its version-1 JSON policy maps
`packages["name@version"].files` to `root` (`package` or `workspace`), `path`,
`sha256` and `provenance`; an SPDX `AND` expression also needs an explicitly
reviewed matching `reviewed_expression`. Missing, empty, symlinked or
hash-mismatched sources fail, and a notice alone cannot stand in for a license.
A `package` text keeps its path under `<name@version>/package/`; a `workspace` text
lands as `<name@version>/workspace/<file name>`, so two workspace texts of one
package need distinct names (a Windows installer path must stay under 260 characters).
The optional `--graph-scope tree-normal-build` runs live `cargo tree` for the
specified root and target and includes normal and build edges; pass exactly the
same feature flags as the build. Every selected name and version must resolve to
one metadata source. The manifest records both the selected IDs and the
conservative metadata graph, feature flags, Cargo version, compiler host,
package sources and file hashes. Resolve the graph on each relevant build host;
cross-target selection on another host does not establish the native host graph.
The optional `--metadata` input is for test fixtures or analysis and cannot be
used with tree selection or feature flags. Neither the Cargo graph
nor this collector proves what was actually linked, covers native dependencies,
or resolves corresponding-source obligations.

Two optional graph gates fail before anything is staged; without them the stager
behaves as before. `--forbid-package PATTERN`, repeatable, is a case-sensitive glob
(`wgpu*`) over the selected graph's package names, and each match fails with its
shortest path from the root over the scope's edges
(`app@1.0.0 -> crate@1.2.0 -> wgpu@0.20.0`). `--max-runtime-packages N` counts what
live `cargo tree --edges normal` lists for the root, target and feature flags, the
root and proc macros included and build dependencies not, and fails above N with the
count; it refuses `--metadata`. The conservative metadata graph holds more than that:
for OxidANT's `kataglyphis_cxx_bridge` at `398021a` it staged 129 packages on aarch64
Linux and 130 on x86_64 Linux and Windows, against a normal tree of 55 on all three
(2026-11-19). Neither gate sees native libraries.

The native ONNX Runtime finalizer now copies `LICENSE` and
`ThirdPartyNotices.txt` from the checkout it actually builds to the corresponding
output's `licenses/` directory, before the source tree is removed. A consumer
must copy that directory with the corresponding native binary; this does not
assert coverage of other shipped components or retrofit already-published images.

For an existing Linux image with wheels, `linux/scripts/06-packaging/stage-ort-wheel-licenses.py`
accepts `--wheel-dir`, one or more `--library` paths, `--destination` and a
target-compatible `--strip` executable. It requires every selected library to
match the same unique wheel, either byte-for-byte or after stripping its wheel
copy, before staging both original texts. `--require-unstripped` enforces exact
wheel bytes and hashes them without a scratch copy or invoking `--strip`; the
argument remains required for CLI compatibility. Copies of the script require
`ort_census_probe.py` beside it. Verify the staged texts in each final package;
the caller must still identify every library actually shipped and its other
dependencies.

For a disposable native bundle whose core matches a wheel only after target stripping,
`stage-ort-wheel-licenses.py --restore-unstripped` can restore that wheel's original
ELF bytes. Supply every `--library` inside `--destination`; linked roots/files,
escaping parents and duplicate destinations refuse before any output. All libraries
and original texts must first match one wheel. The shell API is
`stage_ort_wheel_originals BUNDLE`; it retains the separate image plugin untouched.
It validates a complete same-directory temporary and unchanged input before replacing
each file. Copy or replacement failure is fatal and cleans unpublished temporaries;
there is no whole-bundle rollback, concurrent-writer protocol or build authentication.
A failed bundle remains unaccepted. Re-run strict finished-package checks with
`--require-unstripped`; this staging operation does not establish GPU inference.

`linux/scripts/06-packaging/ort-wheel-licenses.sh` shares bundle library
selection and archive or native AppImage verification. Its relative layout
includes `stage-ort-wheel-licenses.py`, `ort_census_probe.py`,
`verify-native-appimage-license.sh`, `../01-core/platform.sh` and
`../verify_package_license.py`. Set `ORT_CHAIN_WHEEL_DIR` for a different wheel
store or `STRIP` for the target architecture's strip tool. Already staged texts
must still match exactly on repeated runs.

`linux/scripts/06-packaging/verify-ort-appimage-payload.sh` extracts the finished
native GPU AppImage's ONNX Runtime files and original texts, then matches them to
one wheel. NVIDIA's files must match exactly and unstripped. On AMD the image strips its CPU
core, so the core must match the wheel's after `strip --strip-all`. It checks the selected NVIDIA or AMD
provider, rejects unsupported architectures and scans the whole payload for host
GPU SDK libraries. Its path and alias rules live in
`linux/scripts/06-packaging/ort-package-proof.sh`, which consumers source to check
their tarball and DEB trees without a second copy. Run it after AppImage generation:
the generator can alter ELF files after an install-tree check has passed. It does
not prove GPU execution or account for other dependencies.
Some NVIDIA bundles ship only the bare `libonnxruntime.so` that ort dlopens. They pass
`--nvidia-core libonnxruntime.so` first. The versioned soname stays the default. No other name is
accepted.

AMD package consumers can pass a fourth provenance-file path to both
`ort_package_stage_amdgpu_licenses` and `ort_package_verify_amdgpu`. It binds the image's
original `provenance.txt` separately from the complete license tree; linked or changed
files and paths outside the package refuse. Original source metadata does not establish
linkage, licence completeness or GPU inference.

### A plugin EP's own texts

No wheel carries a plugin EP, so its notices come from its image root. Each root sits under
`/usr/local/lib` (`onnxruntime-ep-amdgpu`, `onnxruntime-ep-qnn`, `onnxruntime-ep-tensorrt`) and holds the
module in `lib/`. Beside it, `licenses/` holds the texts of the plugin and of everything its build linked.
`provenance.txt` names the source it was built from. The media stage refuses a root without the last two.
`ort-runtime-bundle.sh` copies both into a package and proves the copy:

```bash
source third_party/ANTfrastructure/linux/scripts/06-packaging/ort-runtime-bundle.sh
stage_plugin_ep_notices "$(ort_amdgpu_ep_root)" "$bundle/licenses/onnxruntime-ep-amdgpu"
verify_plugin_ep_notices "$(ort_amdgpu_ep_root)" "$extracted/opt/app/licenses/onnxruntime-ep-amdgpu"
```

- The stage writes `DIR/licenses/` and `DIR/provenance.txt`, the root's own layout, and then runs
  the verify. Name `DIR` after the root, as above.
- It refuses before writing when the root has no licence text or a link under `licenses/`. A missing,
  empty or linked `provenance.txt` refuses too. It never reuses an existing `DIR`. A failed `mkdir` or
  copy keeps its own status.
- The verify takes a staged bundle or an extracted package. `DIR` holds those two entries and nothing
  else, with no link. Every text is the root's byte for byte.
- `ort_amdgpu_ep_root` is `ORT_AMDGPU_EP_ROOT`, or the image's prefix when that is unset or empty.

A native AMD package uses the AMD pair above instead. It reads the same layout and adds the module
and containment checks. [linux-build-basics.md](linux-build-basics.md#onnx-runtime-providers-and-host-sdk-paths)
says which helper a package calls. `python-app-bundle.sh` stages these texts for a ROCm bundle. Neither helper proves what the module
links; the texts are what its build recorded.

### GPU runtime provenance

A shipped image keeps no dpkg record of CUDA, cuDNN, TensorRT or ROCm. The package stage copies the
trees into a fresh base. The artifact it copies from still has the GPU layer's dpkg database. So
`copy-media-payloads.sh` runs
[`gpu-runtime-provenance.py`](../linux/scripts/06-packaging/gpu-runtime-provenance.py) after the
last copy, once per enabled stack. It writes `/usr/share/doc/kataglyphis-gpu-runtime/<nvidia|amd>/`:

- `packages.tsv`: each installed vendor package, by maintainer domain or name. It holds the
  version, architecture, source package and maintainer.
- `libraries.tsv`: each shared object those packages own that the image ships, with its SHA256.
  `pristine` is `no` when a build step changed the file after dpkg, as the MIGraphX build does.
  `shipped` is `replaced` when the image holds other bytes there, as a cross build's sbsa runtime does.
- `notices.tsv` and `notices/<package>/`: a copy of each licence, EULA, notice and copyright file
  the packages own, with its hash.
- `debs.tsv`: the SHA256 of each package's `.deb`. The GPU layer records it while the vendor's
  index is still there. Both GPU Dockerfiles run
  [`gpu_vendor_debs.py`](../linux/scripts/06-packaging/gpu_vendor_debs.py) before they drop the repos,
  bound alone. It takes the hash from the signed index that apt checked the download against. A
  package dpkg installed from a staged file, such as the TensorRT local repo, takes that file's hash.
  A package with neither fails the RUN. So do two indexes that disagree.

Links are read under the artifact, so an alternatives link names the artifact's file. The generator
fails without an installed vendor package, a library shipped as packaged or a notice text. It also
fails when a package has no `.deb` hash. The
smoke gate's `gpu_provenance_verdict` (`check-gpu-runtime.sh`) re-reads the record in the image:

- an enabled stack without its record, or a record without a package or notice, fails;
- a package without its `.deb` SHA256 fails;
- a notice copy, or a library recorded as shipped, that differs from its hash fails;
- at least one recorded library must still match;
- a record of a stack the image does not enable fails.

What it does not cover. Files a cross build stages outside dpkg, such as the sbsa runtime, are not
in the record. The record says what
the packages hold. It does not say which text applies to which binary. It grants no right to
redistribute.

### GenAI's own texts

The GenAI root carries `licenses/onnxruntime-genai/`. In `:latest` that root is `/usr/local/lib/onnxruntime-genai`;
`:winamd64` has its own GenAI install. The directory holds:

- GenAI's `LICENSE` and `ThirdPartyNotices.txt`, from the source it was built from.
- `llguidance-LICENSE`, from the pinned llguidance.
- `llguidance-crates/`, the texts of the Rust crates llguidance links in.

Both lanes stage `llguidance-crates/` with `stage-cargo-licenses.py` (above). It reads llguidance's patched, pinned
`Cargo.lock` for the cargo target of the build. The policy is `shared/upstream/llguidance/crate-license-policy.json`.
It reviews the one `AND` expression (`unicode-ident`). `llguidance-crates/manifest.json` names each crate, its
version and its source. It also holds the hash of every text. A consumer copies that directory with the GenAI
library. It can then check each text against the manifest.

- The stager runs `cargo fetch --locked` first: the build downloads only what it compiles, and `cargo metadata`
  reads every locked crate. Linux fetches into a scratch `CARGO_HOME`, so the image layer gets no registry.
- A crate without a licence text, or with an `AND` expression the policy does not review, stops the GenAI stage.
  The Linux artifact gate fails a root that has `llguidance-LICENSE` but no `llguidance-crates/manifest.json`.
- The graph is the conservative target-filtered normal graph, so it may list a crate the link drops. It is not
  proof of linkage, and a lock bump that adds an `AND` crate needs a policy entry.
- Android's GenAI (`build-genai-android.sh`) patches, checks and stages through the Linux functions in
  `lib/llguidance-lock.sh`. `Dockerfile.android`'s `android-genai-inputs` stage carries them, the upstream
  directory and the stager, so each library stage mounts one narrow input.

### GenieX's own texts

The arm64 wrapper ships GenieX's CPU build, pinned as `GENIEX_VERSION` in `versions.env`. The release tarball
holds no licence or notice file. The installer fetches both at the pinned tag and checks each against its pin.
It installs them beside the binary and in `/usr/local/share/doc/geniex/`. The texts are:

- `LICENSE`: BSD 3-Clause, copyright Qualcomm Technologies, Inc. and/or its subsidiaries.
- `NOTICE`: the third-party libraries GenieX uses. Most are MIT, Apache 2.0 or BSD. llama.cpp and ggml are MIT.

The NOTICE links `third-party/llama.cpp/LICENSE`, but that path is a submodule at the tag, so the text lives
upstream in llama.cpp at the commit the tag pins. The image ships the llama.cpp and ggml libraries from
`llama_cpp/`, so their MIT notices are owed too. Which other NOTICE libraries the CPU build links is not checked yet.

A binary redistribution must carry these notices and texts (`keep-notice`, `include-text`). The CPU tarball
holds no Qualcomm QAIRT files, so the `eula-review` question does not arise for it. GenieX's own two texts
meet `include-text`. The llama.cpp and ggml texts are not staged yet.

<!-- generated:deps-table:start -->

## Linux Images (`ghcr.io/kataglyphis/kataglyphis_beschleuniger`)

### Base Layer (`Dockerfile.base`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ubuntu | 26.04 | [ubuntu.com](https://ubuntu.com/) | GPLv2 / various (individual packages) |
| CMake | 4.5.1 | [cmake.org](https://cmake.org/) | BSD 3-Clause |
| Node.js | 26.14.0 | [nodejs.org](https://nodejs.org/) | MIT |
| uv | 0.13.13 | [github.com/astral-sh/uv](https://github.com/astral-sh/uv) | Apache 2.0 / MIT |
| Vulkan SDK | 1.4.363.1 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache 2.0 |

### Compiler Toolchain (`Dockerfile.toolchain`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| GCC (host + cross) | 16.2.0 | [gcc.gnu.org](https://gcc.gnu.org/) | GPLv3+ with GCC Runtime Library Exception |
| LLVM / Clang | 23.1.7 | [llvm.org](https://llvm.org/) | Apache 2.0 with LLVM Exceptions |
| Python | 3.15.2 | [python.org](https://python.org/) | PSF License |
| Rust toolchain | latest stable | [rust-lang.org](https://rust-lang.org/) | MIT / Apache 2.0 |

### SDK Layer (`Dockerfile.sdk`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Apache TVM | v0.27.0 | [tvm.apache.org](https://tvm.apache.org/) | Apache 2.0 |

### Media Layer (`Dockerfile.media`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| ONNX Runtime | v1.31.1 | [github.com/microsoft/onnxruntime](https://github.com/microsoft/onnxruntime) | MIT |
| oneDNN (libdnnl.so.3 beside the DNNL EP; amd64) | ONNX Runtime cmake/deps.txt | [github.com/uxlfoundation/oneDNN](https://github.com/uxlfoundation/oneDNN) | Apache 2.0; LICENSE and THIRD-PARTY-PROGRAMS ship in /usr/local/lib/onnxruntime-cpu/licenses/oneDNN and in the wheel's onnxruntime/licenses/oneDNN |
| llguidance (static in GenAI) | ONNX Runtime GenAI deps.txt 94fa3912 | [github.com/microsoft/llguidance](https://github.com/microsoft/llguidance) | MIT |
| ONNX Runtime GenAI | v0.19.0 | [github.com/microsoft/onnxruntime-genai](https://github.com/microsoft/onnxruntime-genai) | MIT |
| LiteRT (TensorFlow Lite) | v2.5.0 | [www.tensorflow.org/lite](https://www.tensorflow.org/lite) | Apache 2.0 |
| Qualcomm AI Runtime (QAIRT) Community SDK (arm64: the plugin QNN EP's backends) | 2.52.1.261105 | [softwarecenter.qualcomm.com](https://softwarecenter.qualcomm.com/) | Qualcomm AI Runtime Community License (object-code distribution as part of a product only) |
| ONNX Runtime plugin EP for Qualcomm QNN (libonnxruntime_providers_qnn.so, /usr/local/lib/onnxruntime-ep-qnn; arm64) | 2.7.0 | [github.com/onnxruntime/onnxruntime-qnn](https://github.com/onnxruntime/onnxruntime-qnn) | MIT; its ThirdPartyNotices.txt ships in /usr/local/lib/onnxruntime-ep-qnn/licenses |
| ONNX Runtime plugin EP for NVIDIA TensorRT (libonnxruntime_ep_tensorrt.so, /usr/local/lib/onnxruntime-ep-tensorrt; the only TensorRT EP, nvidia lanes) | 6403f3cefe22c78313df90eca6b01fde54afa1ed | [github.com/onnxruntime/onnxruntime-ep-tensorrt](https://github.com/onnxruntime/onnxruntime-ep-tensorrt) | MIT; the texts of everything linked into it ship in /usr/local/lib/onnxruntime-ep-tensorrt/licenses |
| OpenVINO (/opt/openvino, built from source with the CPU, GPU and NPU plugins; amd64) | 2026.5.0 | [github.com/openvinotoolkit/openvino](https://github.com/openvinotoolkit/openvino) | Apache 2.0; its third-party texts ship in /opt/openvino/licenses |
| ONNX Runtime plugin EP for Intel OpenVINO (libonnxruntime_providers_openvino_plugin.so, /usr/local/lib/onnxruntime-ep-openvino; amd64) | 1.9.0 | [github.com/onnxruntime/onnxruntime-ep-openvino](https://github.com/onnxruntime/onnxruntime-ep-openvino) | MIT; the texts of everything linked into it ship in /usr/local/lib/onnxruntime-ep-openvino/licenses |
| Intel libvpl dispatcher (FFmpeg --enable-libvpl, static; Linux amd64) | 2.17.0 | [github.com/intel/libvpl](https://github.com/intel/libvpl) | MIT |
| Intel NPU user-mode driver and compiler (intel-level-zero-npu, intel-driver-compiler-npu; amd64) | 1.39.1 | [github.com/intel/linux-npu-driver](https://github.com/intel/linux-npu-driver) | MIT (driver); Apache 2.0 (compiler) |
| ONNX Runtime plugin EP for AMD GPUs (libmigraphx-ep.so, /usr/local/lib/onnxruntime-ep-amdgpu; the only MIGraphX EP, rocm variant) | 58afd43bc4c2ddc7582712e1d75cbfd4c3bb03fc | [github.com/onnxruntime/onnxruntime-ep-amdgpu](https://github.com/onnxruntime/onnxruntime-ep-amdgpu) | MIT; the texts of everything linked into it ship in /usr/local/lib/onnxruntime-ep-amdgpu/licenses |
| OpenCV | 5.1.0 | [opencv.org](https://opencv.org/) | Apache 2.0 |
| GStreamer | 1.29.2 | [gstreamer.freedesktop.org](https://gstreamer.freedesktop.org/) | LGPLv2+ |
| GStreamer Rust plugins (gst-plugins-rs) | 1.29.2 | [gitlab.freedesktop.org/gstreamer/gst-plugins-rs](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs) | MPL-2.0 |
| librice / rice-proto (webrtcbin2) | v0.4.3 | [github.com/ystreet/librice](https://github.com/ystreet/librice) | Apache 2.0 |
| FFmpeg | n9.1 | [ffmpeg.org](https://ffmpeg.org/) | GPLv3+ (built with --enable-gpl --enable-version3) |
| FFmpeg codec libraries (x264, x265, libvpx, aom, dav1d, SVT-AV1, opus, LAME, vorbis, libass, twolame) | Ubuntu apt | [ffmpeg.org/legal.html](https://ffmpeg.org/legal.html) | GPL / LGPL / various |
| VVdeC (VVC/H.266 decoder) | v3.3.0 | [github.com/fraunhoferhhi/vvdec](https://github.com/fraunhoferhhi/vvdec) | BSD-3-Clause-Clear |
| ArmNN (arm64) | v26.12 | [github.com/ARM-software/armnn](https://github.com/ARM-software/armnn) | MIT |
| Arm Compute Library (arm64) | v53.3.3 | [github.com/ARM-software/ComputeLibrary](https://github.com/ARM-software/ComputeLibrary) | MIT |
| libcamera | v0.8.0 | [libcamera.org](https://libcamera.org/) | LGPLv2.1+ |
| Abseil | 20260817.0 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |
| FreeType | 2.15.0 | [freetype.org](https://freetype.org/) | GPLv2 / FTL |
| nv-codec-headers | n13.1.15.0 | [git.videolan.org/git/ffmpeg/nv-codec-headers.git](https://git.videolan.org/git/ffmpeg/nv-codec-headers.git) | MIT |
| GObject-Introspection | 1.86.0 | [gitlab.gnome.org/GNOME/gobject-introspection](https://gitlab.gnome.org/GNOME/gobject-introspection) | LGPLv2+ |
| IREE | v3.14.0 | [iree.dev](https://iree.dev/) | Apache 2.0 with LLVM Exception |
| PyAV | 19.0.2 | [github.com/PyAV-Org/PyAV](https://github.com/PyAV-Org/PyAV) | BSD 3-Clause |

### Android Layer (`Dockerfile.android`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Android SDK | 17093898 | [developer.android.com/studio](https://developer.android.com/studio) | Apache 2.0 / Google ToS |
| Android NDK | 30.0.16248370 | [developer.android.com/ndk](https://developer.android.com/ndk) | Apache 2.0 |
| Android Build Tools | 36.0.0 | [developer.android.com/studio/releases/build-tools](https://developer.android.com/studio/releases/build-tools) | Apache 2.0 |
| Android CMake | 4.1.2 | [cmake.org](https://cmake.org/) | BSD 3-Clause |
| Android builds of LiteRT / ONNX Runtime / OpenCV / GStreamer | same versions as Media Layer | [developer.android.com/ndk](https://developer.android.com/ndk) | Apache 2.0 / MIT / LGPLv2+ (per component) |
| Samsung Exynos AI LiteCore headers (LiteRT android build) | 1.2.0 | [soc-developer.semiconductor.samsung.com/global/development/ai-litecore](https://soc-developer.semiconductor.samsung.com/global/development/ai-litecore) | Exynos AI LiteCore License (headers compiled against; no library shipped) |

### Optional GPU — NVIDIA (`Dockerfile.nvidia`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| CUDA Toolkit | 13.5.0 | [developer.nvidia.com/cuda-toolkit](https://developer.nvidia.com/cuda-toolkit) | NVIDIA EULA |
| cuDNN | 9.29.0.40 | [developer.nvidia.com/cudnn](https://developer.nvidia.com/cudnn) | NVIDIA cuDNN EULA |
| TensorRT | 11.5.0.63 | [developer.nvidia.com/tensorrt](https://developer.nvidia.com/tensorrt) | NVIDIA TensorRT EULA |

### Optional — NVIDIA DeepStream (nvidia variant, ENABLE_DEEPSTREAM=true only) (`Dockerfile.media`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| DeepStream runtime (NVIDIA's prebuilt deepstream-binaries-x86 .deb: nvvideoconvert, nvv4l2decoder, the tiler, libnvbufsurface and the nvds libraries) | 9.1.0 | [github.com/NVIDIA/DeepStream/releases/tag/v9.1.0](https://github.com/NVIDIA/DeepStream/releases/tag/v9.1.0) | NVIDIA SDK License Agreement + DeepStream supplement (LicenseAgreement.pdf, shipped in the tree) |
| DeepStream sources (gst-plugins, gst-utils, utils; built against /opt/gstreamer) | 9.1.0 | [github.com/NVIDIA/DeepStream](https://github.com/NVIDIA/DeepStream) | Apache 2.0 |
| TensorRT 10 (DeepStream's private copy beside TENSORRT_VERSION) | 10.16.1.11 | [developer.nvidia.com/tensorrt](https://developer.nvidia.com/tensorrt) | NVIDIA TensorRT EULA |
| civetweb (nvds_rest_server) | v1.16 | [github.com/civetweb/civetweb](https://github.com/civetweb/civetweb) | MIT |
| prometheus-cpp (nvds_rest_server) | v1.2.4 | [github.com/jupp0r/prometheus-cpp](https://github.com/jupp0r/prometheus-cpp) | MIT |
| opentelemetry-cpp (nvds_rest_server) | v1.23.0 | [github.com/open-telemetry/opentelemetry-cpp](https://github.com/open-telemetry/opentelemetry-cpp) | Apache 2.0 |

### Optional GPU — AMD (`Dockerfile.amd`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| ROCm | 10.2 | [rocm.docs.amd.com](https://rocm.docs.amd.com/) | Apache 2.0 / MIT (varies by component) |
| MIGraphX | 2.19.0 | [github.com/ROCm/AMDMIGraphX](https://github.com/ROCm/AMDMIGraphX) | MIT |
| pybind11 (MIGraphX source-build Python headers) | 3.1.0 | [github.com/pybind/pybind11](https://github.com/pybind/pybind11) | BSD 3-Clause |
| rocm-cmake (MIGraphX source-build tools) | 0.14.0 | [github.com/ROCm/rocm-cmake](https://github.com/ROCm/rocm-cmake) | MIT |
| Composable Kernel host code generator (MIGraphX source dependency) | 1.0.0 | [github.com/ROCm/composable_kernel](https://github.com/ROCm/composable_kernel) | MIT |
| msgpack-c (MIGraphX source headers) | 3.3.0 | [github.com/msgpack/msgpack-c](https://github.com/msgpack/msgpack-c) | Boost 1.0 (including bundled Boost Predef/Preprocessor) |
| abseil-cpp (MIGraphX source parser dependency) | 20250512.0 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |
| Protocol Buffers + utf8_range (MIGraphX source parsers) | 30.0 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (bundled utf8_range) |
| rocmlirTriton (prepared source; binary closure review remains open) | 2.0.0 | [github.com/ROCm/rocmlirTriton](https://github.com/ROCm/rocmlirTriton) | Apache 2.0 with LLVM exception / MIT / legacy NCSA (primary texts) |

### Optional Accelerator — Hailo (`Dockerfile.torch`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| HailoRT (libhailort, hailortcli) | 5.5.0 | [github.com/hailo-ai/hailort](https://github.com/hailo-ai/hailort) | MIT |
| HailoRT hailonet GStreamer element | 5.5.0 | [github.com/hailo-ai/hailort](https://github.com/hailo-ai/hailort) | LGPLv2.1+ |
| protobuf (HailoRT build external) | 21.12 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD-3-Clause |
| TAPPAS | 5.5.0 | [github.com/hailo-ai/tappas](https://github.com/hailo-ai/tappas) | LGPL-2.1-or-later |
| libzmq (TAPPAS zmq elements) | 4.3.5 | [github.com/zeromq/libzmq](https://github.com/zeromq/libzmq) | MPL-2.0 |
| TAPPAS build externals (header-only: xtensor, xtl, cxxopts, pybind11, rapidjson, Catch2) | commit-pinned in build-hailort.sh | [github.com/hailo-ai/tappas](https://github.com/hailo-ai/tappas) | BSD-3-Clause / MIT / BSL-1.0 (per project) |
| cppzmq (TAPPAS zmq elements) | 4.11.0 | [github.com/zeromq/cppzmq](https://github.com/zeromq/cppzmq) | MIT |

### Frameworks (`Dockerfile.torch`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| PyTorch | v2.15.0 | [pytorch.org](https://pytorch.org/) | BSD-3-Clause |
| TorchVision | v0.29.2 | [github.com/pytorch/vision](https://github.com/pytorch/vision) | BSD-3-Clause |
| Flutter SDK | 3.50.2 | [flutter.dev](https://flutter.dev/) | BSD 3-Clause |
| flet-cli (`flet-build`, amd64) | 1.1.4 | [github.com/flet-dev/flet](https://github.com/flet-dev/flet) | Apache 2.0 |
| Flet desktop and web client (built from client/, amd64 and arm64) | 1.1.4 | [github.com/flet-dev/flet](https://github.com/flet-dev/flet) | Apache 2.0 (Flet); its pub.dev packages BSD 3-Clause, MIT, Apache 2.0, BSD 2-Clause, MPL-2.0 (dbus, nm, upower) |
| GTK 3 (libgtk-3-0t64, the Flet client's toolkit; bundles copy it with the libraries it needs) | 26.04 | [www.gtk.org](https://www.gtk.org/) | LGPLv2.1+ |
| Flet's CPython for Android (amd64 image) | 3.14.10 | [github.com/flet-dev/python-build](https://github.com/flet-dev/python-build) | PSF License (CPython); MIT (python-build); bundled OpenSSL Apache 2.0 |
| bzip2 (CPython for Android build) | bzip2-1.0.8-2 | [sourceware.org/bzip2](https://sourceware.org/bzip2/) | bzip2 license |
| libffi (CPython for Android build) | libffi-3.4.4-3 | [sourceware.org/libffi](https://sourceware.org/libffi/) | MIT |
| SQLite (CPython for Android build) | sqlite-3.45.3-3 | [www.sqlite.org](https://www.sqlite.org/) | Public domain (the SQLite blessing; no text to ship) |
| xz / liblzma (CPython for Android build) | xz-5.4.6-1 | [tukaani.org/xz](https://tukaani.org/xz/) | 0BSD (liblzma; the xz tools are not built) |
| OpenSSL (CPython for Android build) | openssl-3.0.15-4 | [www.openssl.org](https://www.openssl.org/) | Apache-2.0 |
| dart-bridge for Android (amd64 image) | 1.11.0 | [github.com/flet-dev/dart-bridge](https://github.com/flet-dev/dart-bridge) | MIT |
| python-build-standalone CPython (flet-build's host Python, amd64) | 20261026 | [github.com/astral-sh/python-build-standalone](https://github.com/astral-sh/python-build-standalone) | PSF License (CPython) |

### Test runtimes (`Dockerfile.package`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Chrome for Testing (amd64, arm64) | 158.0.8127.107 | [googlechromelabs.github.io/chrome-for-testing](https://googlechromelabs.github.io/chrome-for-testing/) | Google Chrome Terms of Service (the zip's ABOUT names chrome://terms); Chromium's notices at chrome://credits |
| chromedriver (amd64, arm64) | 158.0.8127.107 | [googlechromelabs.github.io/chrome-for-testing](https://googlechromelabs.github.io/chrome-for-testing/) | BSD 3-Clause (LICENSE.chromedriver and THIRD_PARTY_NOTICES.chromedriver in the zip) |
| Android Emulator (amd64) | 37.2.12 | [developer.android.com/studio/run/emulator](https://developer.android.com/studio/run/emulator) | Android SDK License; Apache 2.0 (LICENSE), a QEMU derivative (GPLv2), per-component NOTICE.csv |
| Android 15 (API 35) system image, Google APIs x86_64 (amd64) | 9 | [developer.android.com/studio/run/managing-avds](https://developer.android.com/studio/run/managing-avds) | Android SDK License; AOSP components under their own licences (NOTICE.txt in the image), the kernel GPLv2 |
| Slang (`slangc`; riscv64 built from source) | 2026.23.1 | [github.com/shader-slang/slang](https://github.com/shader-slang/slang) | Apache 2.0 with LLVM exception |
| googletest source (`GOOGLETEST_SOURCE_DIR`) | 1.18.0 | [github.com/google/googletest](https://github.com/google/googletest) | BSD 3-Clause |
| espup (`/opt/esp32`, amd64, arm64) | v0.19.0 | [github.com/esp-rs/espup](https://github.com/esp-rs/espup) | MIT or Apache 2.0 |
| espflash (`/opt/esp32/bin`, amd64, arm64) | v4.6.0 | [github.com/esp-rs/espflash](https://github.com/esp-rs/espflash) | MIT or Apache 2.0 |
| Xtensa Rust, the `esp` toolchain, with its LLVM and GCC (`/opt/esp32/rustup`) | 1.100.0.0 | [github.com/esp-rs/rust-build](https://github.com/esp-rs/rust-build) | Rust under Apache 2.0 (or MIT); LLVM Apache 2.0 with LLVM exception; GCC GPL 3.0 with the GCC runtime exception |
| ESP-IDF and its esp32s3 tools (`/opt/esp-idf`, `/opt/esp-idf-tools`) | v5.5.6 | [github.com/espressif/esp-idf](https://github.com/espressif/esp-idf) | Apache 2.0; the GCC and OpenOCD tools GPL |
| ESP-WHO (`/opt/esp-who`) | b6ac2be404f65027ff3a2bc231a946d2d475ba91 | [github.com/espressif/esp-who](https://github.com/espressif/esp-who) | MIT |
| cargo-expand | 1.0.129 | [github.com/dtolnay/cargo-expand](https://github.com/dtolnay/cargo-expand) | MIT or Apache 2.0 |
| cxxbridge (crate cxxbridge-cmd) | 1.0.205 | [github.com/dtolnay/cxx](https://github.com/dtolnay/cxx) | MIT or Apache 2.0 |
| squashfs-tools (`unsquashfs`, `appimage-inspect`) | Ubuntu apt | [github.com/plougher/squashfs-tools](https://github.com/plougher/squashfs-tools) | GPLv2+ |
| libsecret (`libsecret-1-0`) | Ubuntu apt | [gitlab.gnome.org/GNOME/libsecret](https://gitlab.gnome.org/GNOME/libsecret) | LGPLv2.1+ |
| mingw-w64 GCC (`gcc-mingw-w64-x86-64`, amd64) | Ubuntu apt | [www.mingw-w64.org](https://www.mingw-w64.org/) | GCC: GPLv3+ with the GCC runtime exception; mingw-w64 runtime: ZPL 2.1 and public domain |

### Runtime (`Dockerfile.torch`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| OrchestrANT | develop | [github.com/Kataglyphis/OrchestrANT](https://github.com/Kataglyphis/OrchestrANT) | MIT |
| NumPy | 2.5.5 | [numpy.org](https://numpy.org/) | BSD 3-Clause |
| auditwheel (`/opt/venv`) | 6.8.2 | [github.com/pypa/auditwheel](https://github.com/pypa/auditwheel) | MIT |
| brotli (`/opt/venv`, fontTools' WOFF2 codec) | 1.2.1 | [github.com/google/brotli](https://github.com/google/brotli) | MIT |
| patchelf (`/opt/venv`, auditwheel's dependency) | 0.19.3.0 | [github.com/NixOS/patchelf](https://github.com/NixOS/patchelf) | GPLv3+ |
| Playwright for Python (`/opt/venv`, amd64, arm64) | 1.65.3 | [github.com/microsoft/playwright-python](https://github.com/microsoft/playwright-python) | Apache 2.0 |
| Playwright's Firefox build (`/opt/ms-playwright`, amd64, arm64) | 1572 | [github.com/microsoft/playwright/tree/main/browser_patches/firefox](https://github.com/microsoft/playwright/tree/main/browser_patches/firefox) | MPL 2.0, with Playwright's patches |
| GenieX CLI (Linux arm64 CPU build) | 0.12.2 | [github.com/qualcomm/GenieX](https://github.com/qualcomm/GenieX) | BSD 3-Clause |

### LLM Stack (`llm-stack/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ollama | 0.40.21 | [github.com/ollama/ollama](https://github.com/ollama/ollama) | MIT |

### Build Tooling (build-time only, not in runtime images)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| dartdoc (on-demand API documentation tool) | 9.0.11 | [github.com/dart-lang/dartdoc](https://github.com/dart-lang/dartdoc) | BSD 3-Clause |
| Emscripten / emsdk (ONNX Runtime WASM build) | 4.0.23 | [emscripten.org](https://emscripten.org/) | MIT / NCSA |
| ccache | Ubuntu apt | [ccache.dev](https://ccache.dev/) | GPLv3+ |
| sccache | Ubuntu apt | [github.com/mozilla/sccache](https://github.com/mozilla/sccache) | Apache 2.0 |
| Meson | latest (PyPI) | [mesonbuild.com](https://mesonbuild.com/) | Apache 2.0 |
| Ninja | latest (PyPI) | [ninja-build.org](https://ninja-build.org/) | Apache 2.0 |
| cargo-c (C-ABI build of gst-plugins-rs) | latest (crates.io) | [github.com/lu-zero/cargo-c](https://github.com/lu-zero/cargo-c) | MIT / Apache 2.0 |
| cerbero (GStreamer Android build system) | git default branch | [gitlab.freedesktop.org/gstreamer/cerbero](https://gitlab.freedesktop.org/gstreamer/cerbero) | LGPLv2.1+ |


## Webserver Image (`ghcr.io/kataglyphis/kataglyphis_beschleuniger:webserver`)

### Packages

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ubuntu | 26.04 | [ubuntu.com](https://ubuntu.com/) | GPLv2 / various |
| nginx | latest (apt) | [nginx.org](https://nginx.org/) | BSD 2-Clause |


## Windows Image (`ghcr.io/kataglyphis/kataglyphis_beschleuniger:winamd64`)

### Base Toolchain

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Windows Server Core | 2025 | [www.microsoft.com](https://www.microsoft.com/) | Microsoft EULA |
| Visual Studio Build Tools | 18 | [visualstudio.microsoft.com](https://visualstudio.microsoft.com/) | Microsoft EULA |
| Python (source-built, ClangCL) | 3.15.2 | [python.org](https://python.org/) | PSF License |
| CPython bundled externals (OpenSSL, SQLite, libffi, xz, bzip2, zlib, tcl/tk, expat, mpdecimal) | bundled with Python | [github.com/python/cpython-source-deps](https://github.com/python/cpython-source-deps) | various (Apache 2.0, MIT, PD, …) |
| CMake | 4.5.1 | [cmake.org](https://cmake.org/) | BSD 3-Clause |
| Vulkan SDK | 1.4.363.1 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache 2.0 |
| Rust toolchain | latest stable | [rust-lang.org](https://rust-lang.org/) | MIT / Apache 2.0 |
| WiX Toolset | latest | [wixtoolset.org](https://wixtoolset.org/) | MS-RL |
| Flutter SDK | 3.50.2 | [flutter.dev](https://flutter.dev/) | BSD 3-Clause |

### GPU Layer

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| CUDA | 13.5.0 | [developer.nvidia.com/cuda-toolkit](https://developer.nvidia.com/cuda-toolkit) | NVIDIA EULA |
| cuDNN | 9.29.0.40 | [developer.nvidia.com/cudnn](https://developer.nvidia.com/cudnn) | NVIDIA cuDNN EULA |
| TensorRT | 11.5.0.63 | [developer.nvidia.com/tensorrt](https://developer.nvidia.com/tensorrt) | NVIDIA TensorRT EULA |
| ONNX Runtime plugin EP for NVIDIA TensorRT (onnxruntime_ep_tensorrt.dll, C:\runtime\lib\onnxruntime-ep-tensorrt; nvidia variant, amd64) | 6403f3cefe22c78313df90eca6b01fde54afa1ed | [github.com/onnxruntime/onnxruntime-ep-tensorrt](https://github.com/onnxruntime/onnxruntime-ep-tensorrt) | MIT; the texts of everything linked into it ship in C:\runtime\lib\onnxruntime-ep-tensorrt\licenses |
| Protocol Buffers + utf8_range (static, in onnxruntime_ep_tensorrt.dll) | 21.12 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (the bundled utf8_range) |
| ONNX (static, in onnxruntime_ep_tensorrt.dll) | e709452ef2bbc1d113faf678c24e6d3467696e83 | [github.com/onnx/onnx](https://github.com/onnx/onnx) | Apache 2.0 |
| Microsoft GSL (header-only, in onnxruntime_ep_tensorrt.dll) | 4.0.0 | [github.com/microsoft/GSL](https://github.com/microsoft/GSL) | MIT |
| FlatBuffers (static, in onnxruntime_ep_tensorrt.dll) | 23.5.26 | [github.com/google/flatbuffers](https://github.com/google/flatbuffers) | Apache 2.0 |
| AMD ROCm for Windows (TheRock tarball, C:\TheRock\build; rocm variant only) | 10.2.0 | [github.com/ROCm/TheRock](https://github.com/ROCm/TheRock) | per component: MIT (rocBLAS, hipBLASLt, MIOpen, rocFFT, rocRAND, rocSPARSE, hipcc, ...), BSD (rocSOLVER, hipCUB), Apache-2.0 (rocThrust, LLVM WITH LLVM-exception); the notices in share\doc ship with the tree. The HIP and OpenCL runtime DLLs carry no licence file and link AMD's prebuilt PAL: redistribution in a PUBLIC image is an owner decision |
| Khronos Vulkan loader (LunarG VulkanRT Components: vulkan-1.dll in System32 on the rocm variant; the pinned copy and its licence in C:\vulkan-loader, on PATH in the default and nvidia images; the arm64 bundle's copy and licence in C:\runtime\lavapipe) | 1.4.363.0 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache 2.0 (Khronos Vulkan-Loader) with MIT components (cJSON, Dave Gamble; joseph werle); VulkanRT-License.txt ships in C:\vulkan-loader |
| Mesa lavapipe (the CPU Vulkan ICD: lvp_icd.x86_64/aarch64.json + vulkan_lvp.dll in C:\runtime\lavapipe; mmozeiko/build-mesa, SHA256-pinned) | 26.3.1 | [github.com/mmozeiko/build-mesa](https://github.com/mmozeiko/build-mesa) | MIT (Mesa 3D; the 7z carries no licence text, so this release repository and mesa3d.org are the pointer) |
| PyTorch + TorchVision for ROCm (built from upstream source against TheRock's ROCm 10.2.0 SDK, kernels for gfx1201, gfx1200 and gfx1036, on AMD's rocm[libraries] runtime; rocm variant only) | torch 2.15.0+rocm10.2.0 and torchvision 0.29.2+rocm10.2.0 from the v2.15.0 / v0.29.2 tags (commits pinned as TORCH_ROCM_WINDOWS_*_COMMIT), with AMD's rocm-sdk runtime and device wheels for gfx1201, gfx1200 and gfx1036 (URL + SHA256 pinned as TORCH_ROCM_WINDOWS_*) | [github.com/pytorch/pytorch](https://github.com/pytorch/pytorch) | BSD 3-Clause (PyTorch, TorchVision); the bundled ROCm runtime as above (MIT/BSD/Apache-2.0 plus the HIP runtime without a licence file) |
| LiteRT Python (ai-edge-litert wheel: libLiteRt.dll, libLiteRtWebGpuAccelerator.dll and the _pywrap_* extensions, in the torch app venv on every amd64 variant: built from source for PYTHON_VERSION, CON91) | LITERT_VERSION from source for PYTHON_VERSION's cpXY (CON91); its libLiteRtWebGpuAccelerator.dll from the same-version PyPI wheel, pinned as LITERT_WINDOWS_WEBGPU_ACCELERATOR_SHA256 | [github.com/google-ai-edge/LiteRT](https://github.com/google-ai-edge/LiteRT) | Apache 2.0 (the wheel's METADATA, and since 2.3.0 LiteRT's LICENSE in its dist-info; no NOTICE text). libLiteRtWebGpuAccelerator.dll is a closed Google binary: LiteRT's Apache-2.0 wrapper around ML Drift, which LiteRT's WORKSPACE declares with no public URL; it imports only system DLLs, so Dawn/Tint (BSD 3-Clause) are linked in statically |

### Media Layer

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| GStreamer | 1.29.2 | [gstreamer.freedesktop.org](https://gstreamer.freedesktop.org/) | LGPLv2+ |
| libvpx (GStreamer meson port) | 1.15.2 | [www.webmproject.org/code](https://www.webmproject.org/code/) | BSD-3-Clause |
| GStreamer meson subprojects (glib, orc, libnice, x264, openh264, …) | per wrap files | [gstreamer.freedesktop.org](https://gstreamer.freedesktop.org/) | LGPLv2+ / GPL (x264) / BSD (openh264) |
| GStreamer Rust plugins rswebrtc and rsrtp (gst-plugins-rs net/webrtc, net/rtp) | 1.29.2 | [gitlab.freedesktop.org/gstreamer/gst-plugins-rs](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs) | MPL-2.0 |
| Rust crates linked into gstrswebrtc.dll and gstrsrtp.dll (gstreamer-rs, gtk-rs-core, tokio, rustls, ring, …) | pinned by gst-plugins-rs's Cargo.lock at the GStreamer tag | [gitlab.freedesktop.org/gstreamer/gst-plugins-rs](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs) | MIT / Apache 2.0 / ISC / BSD / Unicode-3.0 / CDLA-Permissive-2.0 (per crate, 337 crates on 2026-10-05) |
| ONNX Runtime | v1.31.1 | [github.com/microsoft/onnxruntime](https://github.com/microsoft/onnxruntime) | MIT |
| XNNPACK + pthreadpool + FP16 + FXdiv (static in onnxruntime.dll for its XNNPACK EP; amd64) | pinned by ONNX Runtime's cmake/deps.txt | [github.com/google/XNNPACK](https://github.com/google/XNNPACK) | BSD 3-Clause (XNNPACK) + BSD 2-Clause (pthreadpool) + MIT (FP16, FXdiv) |
| oneDNN (dnnl.dll for the DNNL EP, beside onnxruntime.dll and in the wheel's capi; amd64) | v3.0.1 | [github.com/uxlfoundation/oneDNN](https://github.com/uxlfoundation/oneDNN) | Apache 2.0; its LICENSE and THIRD-PARTY-PROGRAMS (Xbyak and others) ship in %ONNX_ROOT%\licenses\onednn and the wheel's ThirdPartyNotices.txt |
| llguidance (static in GenAI) | ONNX Runtime GenAI deps.txt 94fa3912 | [github.com/microsoft/llguidance](https://github.com/microsoft/llguidance) | MIT |
| ONNX Runtime GenAI | v0.19.0 | [github.com/microsoft/onnxruntime-genai](https://github.com/microsoft/onnxruntime-genai) | MIT |
| OpenCV | 5.1.0 | [opencv.org](https://opencv.org/) | Apache 2.0 |
| FFmpeg | n9.1 | [ffmpeg.org](https://ffmpeg.org/) | GPLv3+ (built with --enable-gpl --enable-version3) |
| LiteRT (TensorFlow Lite) | v2.5.0 | [www.tensorflow.org/lite](https://www.tensorflow.org/lite) | Apache 2.0 |
| LiteRT-LM | 0.20.1 | [github.com/google-ai-edge/LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) | Apache 2.0 |
| Highway (LiteRT-LM's SIMD library; the Windows bazel build pins this version over LiteRT-LM's WORKSPACE) | 1.4.0 | [github.com/google/highway](https://github.com/google/highway) | Apache 2.0 (dual-licensed with BSD 3-Clause; Apache 2.0 taken) |
| Apache TVM | v0.27.0 | [tvm.apache.org](https://tvm.apache.org/) | Apache 2.0 |
| AMD AMF SDK headers (FFmpeg --enable-amf; rocm variant only) | v1.5.3 | [github.com/GPUOpen-LibrariesAndSDKs/AMF](https://github.com/GPUOpen-LibrariesAndSDKs/AMF) | MIT |
| Intel libvpl dispatcher (FFmpeg --enable-libvpl, static; Windows amd64) | 2.17.0 | [github.com/intel/libvpl](https://github.com/intel/libvpl) | MIT |
| Vulkan SDK headers + glslc (FFmpeg --enable-vulkan; rocm variant only) | 1.4.363.1 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache-2.0 OR MIT (Vulkan-Headers; no election recorded, so both are listed) and MIT (SPIRV-Headers); glslc is build-time only |

### LiteRT-LM GPU Backend

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| LiteRT-LM WebGPU accelerator + TopK sampler (built from source: ML Drift @1b18771f + LiteRT v2.4.1, linked into litert_lm_main.exe on every amd64 variant; rocm also ships libLiteRtWebGpuAccelerator.dll, libLiteRtTopKWebGpuSampler.dll and libLiteRt.dll) | 0.20.1 | [github.com/google-ai-edge/ml-drift](https://github.com/google-ai-edge/ml-drift) | Apache 2.0 (ML Drift, LiteRT and LiteRT-LM, all built from source at the commits LiteRT-LM's WORKSPACE pins) + BSD 3-Clause (statically linked protobuf; Dawn's headers) |
| Dawn WebGPU (prebuilt webgpu_dawn.dll, on every amd64 variant) | as prebuilt in LiteRT-LM (sha256-pinned) | [dawn.googlesource.com/dawn](https://dawn.googlesource.com/dawn) | BSD 3-Clause (Dawn/Tint) + Apache 2.0 (statically linked abseil, SPIRV-Tools) |
| DirectX Shader Compiler (dxcompiler.dll, dxil.dll; rocm variant only) | per LiteRT-LM WORKSPACE (sha256-pinned) | [github.com/microsoft/DirectXShaderCompiler](https://github.com/microsoft/DirectXShaderCompiler) | NCSA (LLVM; the package's ReleaseNotes apply it to every file but d3d12shader.h, which is MIT and not shipped) + Microsoft Software License Terms (LICENSE-MS.txt is in the zip without naming the files it covers, so it is read as applying until reviewed); all three texts ship in C:\runtime\lib\litert-lm\licenses |

### ONNX Runtime WebGPU EP (rocm variant only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Dawn WebGPU + Tint (statically linked into the chain onnxruntime.dll and onnxruntime_pybind11_state.pyd: C:\runtime\lib\onnxruntime-source and every chain onnxruntime wheel) | v20260916.214021 | [github.com/google/dawn](https://github.com/google/dawn) | BSD 3-Clause (Dawn/Tint; the text ships in the wheel's onnxruntime\ThirdPartyNotices.txt as ORT's own 'dawn' entry) + Apache 2.0 (SPIRV-Tools: Dawn configures it, and the header-only SPIRV-Headers, whenever DAWN_USE_BUILT_DXC is ON; listed until a link map shows the D3D12-only, SPIR-V-off build leaves it out). jinja2 and markupsafe (BSD 3-Clause) run at build time only, as Dawn's code generator, and are not shipped |
| DirectX Shader Compiler for the ORT WebGPU EP (dxcompiler.dll beside the chain onnxruntime.dll and in onnxruntime\capi of every chain wheel) | v1.10.2611 | [github.com/microsoft/DirectXShaderCompiler](https://github.com/microsoft/DirectXShaderCompiler) | NCSA (LLVM) + Microsoft Software License Terms (LICENSE-MS.txt, read as applying until reviewed, as for the LiteRT-LM copy); all three texts ship in C:\runtime\lib\onnxruntime-source\licenses\directx-shader-compiler and are appended to the wheel's onnxruntime\ThirdPartyNotices.txt |

### llama.cpp HIP and Vulkan (rocm variant only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| llama.cpp HIP (ggml-hip.dll built from the pinned tag's source against TheRock, linking the image's HIP runtime; llama-server.exe and the other tools from the same tag's official Windows CPU zip) | 13043 | [github.com/ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | MIT; the zip carries no llama.cpp licence text, so LICENSE is fetched at the pinned tag (sha256-pinned) and ships in C:\runtime\opt\llama.cpp-hip\licenses\llama.cpp |
| llama.cpp (official prebuilt Windows Vulkan release of the same build: ggml-vulkan.dll, llama-server.exe and the other tools) | 13043 | [github.com/ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | MIT; the zip carries no llama.cpp licence text, so the same tag's LICENSE (sha256-pinned) ships in C:\runtime\opt\llama.cpp-vulkan\licenses\llama.cpp |
| LLVM OpenMP runtime (libomp.dll, bundled in both llama.cpp zips: CPU and Vulkan) | as bundled in the pinned llama.cpp zips (sha256-pinned; the two copies are byte-identical) | [github.com/llvm/llvm-project/tree/main/openmp](https://github.com/llvm/llvm-project/tree/main/openmp) | Apache 2.0 with LLVM Exceptions (older code also under the legacy NCSA/MIT terms); LICENSE-LLVM-OpenMP ships beside each copy, in C:\runtime\opt\llama.cpp-hip and C:\runtime\opt\llama.cpp-vulkan |

### MIGraphX + ORT plugin EP (rocm variant only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| AMD MIGraphX (source-built against TheRock, C:\runtime\lib\migraphx) | 2.19.0 | [github.com/ROCm/AMDMIGraphX](https://github.com/ROCm/AMDMIGraphX) | MIT; the texts of everything linked into it ship in C:\runtime\lib\migraphx\licenses |
| abseil-cpp (static, in MIGraphX through protobuf) | 20250512.0 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |
| Protocol Buffers + utf8_range (static, in migraphx_onnx.dll) | 30.0 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (the bundled utf8_range) |
| msgpack-c (header-only, in migraphx.dll) | 3.3.0 | [github.com/msgpack/msgpack-c](https://github.com/msgpack/msgpack-c) | Boost 1.0 (its bundled Boost Predef/Preprocessor too) |
| SQLite amalgamation (static, in migraphx.dll) | 3500400 | [www.sqlite.org](https://www.sqlite.org/) | Public domain (the SQLite blessing; no text to ship) |
| nlohmann/json (header-only, in migraphx.dll; TheRock's copy) | as shipped in TheRock | [github.com/nlohmann/json](https://github.com/nlohmann/json) | MIT (TheRock ships no licence file for it, so the header's own copyright + SPDX notice is staged instead) |
| ONNX Runtime plugin EP for AMD GPUs (migraphx-ep.dll, C:\runtime\lib\onnxruntime-ep-amdgpu) | 58afd43bc4c2ddc7582712e1d75cbfd4c3bb03fc | [github.com/onnxruntime/onnxruntime-ep-amdgpu](https://github.com/onnxruntime/onnxruntime-ep-amdgpu) | MIT; the texts of everything linked into it ship in C:\runtime\lib\onnxruntime-ep-amdgpu\licenses |
| fmt (static, in migraphx-ep.dll) | 12.1.0 | [github.com/fmtlib/fmt](https://github.com/fmtlib/fmt) | MIT |
| Microsoft GSL (header-only, in migraphx-ep.dll) | 4.2.1 | [github.com/microsoft/GSL](https://github.com/microsoft/GSL) | MIT |
| range-v3 (header-only, in migraphx-ep.dll) | 0.12.0 | [github.com/ericniebler/range-v3](https://github.com/ericniebler/range-v3) | Boost 1.0 (its LICENSE.txt also carries the libc++ and SGI/HP notices of adapted code) |
| ONNX (static, in migraphx-ep.dll) | 1.21.0 | [github.com/onnx/onnx](https://github.com/onnx/onnx) | Apache 2.0 |
| FlatBuffers (static, in migraphx-ep.dll) | 25.12.19 | [github.com/google/flatbuffers](https://github.com/google/flatbuffers) | Apache 2.0 |
| Protocol Buffers + utf8_range (static, in migraphx-ep.dll) | 34.1 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (the bundled utf8_range) |
| abseil-cpp (static, in migraphx-ep.dll through protobuf) | 20250512.1 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |

### Build Tooling (build-time only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Scoop package manager | latest | [scoop.sh](https://scoop.sh/) | Unlicense / MIT |
| Scoop-installed tools (7-Zip, innounp, LLVM, ninja, NASM, CMake, Vulkan SDK, cppcheck, nano, uv, NuGet, zlib, pkg-config, ripgrep, make, gawk, OpenSSL) | pinned in versions.env, each download SHA256-checked (windows/scripts/host/scoop-pins.json); OpenSSL's installers come through the asset mirror | [scoop.sh](https://scoop.sh/) | various (GPL, Apache 2.0, BSD, zlib) |
| NSIS (C:\nsis: the final stage's pinned makensis, first on PATH; a setup built with it carries the stub of its compressor) | 3.13 | [nsis.sourceforge.io](https://nsis.sourceforge.io/) | zlib (NSIS and its zlib stub) + bzip2 1.0.6 (the bzip2 stub) + CPL-1.0 (the LZMA stub); COPYING ships in C:\nsis |
| sccache (Windows lane) | 0.21.0 | [github.com/mozilla/sccache](https://github.com/mozilla/sccache) | Apache 2.0 |
| vcpkg | master | [github.com/microsoft/vcpkg](https://github.com/microsoft/vcpkg) | MIT |
| vcpkg packages (zlib, protobuf — linked into builds) | vcpkg baseline | [github.com/microsoft/vcpkg](https://github.com/microsoft/vcpkg) | Zlib / BSD 3-Clause |


## Documentation Image (`pandoc_all`)

### Document Toolchain (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ubuntu | 26.04 | [ubuntu.com](https://ubuntu.com/) | GPLv2 / various (individual packages) |
| Pandoc | 3.14 | [github.com/jgm/pandoc](https://github.com/jgm/pandoc) | GPLv2+ |
| TeX Live (texlive-full) | Ubuntu apt | [tug.org/texlive](https://tug.org/texlive/) | Collection; per package LPPL / GPL / X11 / modified BSD |
| Latin Modern fonts (lmodern) | Ubuntu apt | [www.gust.org.pl/projects/e-foundry/latin-modern](http://www.gust.org.pl/projects/e-foundry/latin-modern) | GUST Font License (LPPL-style) |
| Ghostscript | Ubuntu apt | [www.ghostscript.com](https://www.ghostscript.com/) | AGPLv3+ |
| ImageMagick | Ubuntu apt | [imagemagick.org](https://imagemagick.org/) | ImageMagick License (Apache 2.0-style) |

### Python (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Python | Ubuntu apt (python3-full) | [python.org](https://python.org/) | PSF License |
| uv | 0.13.13 | [github.com/astral-sh/uv](https://github.com/astral-sh/uv) | Apache 2.0 / MIT |
| Pygments | pinned by uv.lock | [pygments.org](https://pygments.org/) | BSD 2-Clause |

### Base Utilities (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| GNU C Library locales (locales) | Ubuntu apt | [www.gnu.org/software/libc](https://www.gnu.org/software/libc/) | LGPLv2.1+ |
| curl | Ubuntu apt | [curl.se](https://curl.se/) | curl (MIT/X-style) |
| GNU Wget | Ubuntu apt | [www.gnu.org/software/wget](https://www.gnu.org/software/wget/) | GPLv3+ |
| ca-certificates | Ubuntu apt | [packages.ubuntu.com/ca-certificates](https://packages.ubuntu.com/ca-certificates) | MPL-2.0 (CA bundle) / GPLv2+ (packaging) |
| less | Ubuntu apt | [www.greenwoodsoftware.com/less](https://www.greenwoodsoftware.com/less/) | GPLv3+ or Less License |
| sudo | Ubuntu apt | [www.sudo.ws](https://www.sudo.ws/) | ISC (with BSD-2/3-Clause parts) |

### Vendored LaTeX Themes (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| awesome-beamer (fork of LukasPietzschmann/awesome-beamer) | git submodule | [github.com/Kataglyphis/awesome-beamer](https://github.com/Kataglyphis/awesome-beamer) | BSD 3-Clause |
| smile (fork of LukasPietzschmann/smile) | git submodule | [github.com/Kataglyphis/smile](https://github.com/Kataglyphis/smile) | BSD 3-Clause |


## Host Build Infrastructure (runs on the build host, not inside any image)

### Container Engines & Builders

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| nerdctl (Linux builds & container runs) | host install | [github.com/containerd/nerdctl](https://github.com/containerd/nerdctl) | Apache 2.0 |
| containerd | host install | [containerd.io](https://containerd.io/) | Apache 2.0 |
| BuildKit (buildkitd) | host install | [github.com/moby/buildkit](https://github.com/moby/buildkit) | Apache 2.0 |
| Stevedore (Windows builds — bundled docker.exe) | host install | [github.com/slonopotamus/stevedore](https://github.com/slonopotamus/stevedore) | Apache 2.0 |
| GenieX (on-device LLM/VLM runtime for Snapdragon; WSL2 client + Windows host server) | host install (GenieX CLI v0.6.1) | [github.com/qualcomm/GenieX](https://github.com/qualcomm/GenieX) | BSD 3-Clause |

### Host Quality Tools

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ruff | 0.17.7 | [github.com/astral-sh/ruff](https://github.com/astral-sh/ruff) | MIT |
| ty | 0.0.115 | [github.com/astral-sh/ty](https://github.com/astral-sh/ty) | MIT |
| gersemi | locked in quality/gersemi/uv.lock | [github.com/BlankSpruce/gersemi](https://github.com/BlankSpruce/gersemi) | MPL 2.0 |
| markdown-it-py (quality analysis) | locked in quality/uv.lock | [github.com/executablebooks/markdown-it-py](https://github.com/executablebooks/markdown-it-py) | MIT |
| Playwright (Flutter browser smoke and quality analysis) | locked in quality/uv.lock | [github.com/microsoft/playwright-python](https://github.com/microsoft/playwright-python) | Apache 2.0 |
| greenlet (Playwright dependency) | locked in quality/uv.lock | [github.com/python-greenlet/greenlet](https://github.com/python-greenlet/greenlet) | MIT and PSF 2.0 |
| pyee (Playwright dependency) | locked in quality/uv.lock | [github.com/jfhbrook/pyee](https://github.com/jfhbrook/pyee) | MIT |
| typing-extensions (Playwright dependency) | locked in quality/uv.lock | [github.com/python/typing_extensions](https://github.com/python/typing_extensions) | PSF 2.0 |
| pytest (quality analysis) | locked in quality/uv.lock | [github.com/pytest-dev/pytest](https://github.com/pytest-dev/pytest) | MIT |
| PyYAML (quality analysis) | locked in quality/uv.lock | [github.com/yaml/pyyaml](https://github.com/yaml/pyyaml) | MIT |


---

## What these licences require

Every obligation below is triggered by at least one component actually shipped in an image on this page. This is a structured reading of the licence texts, not legal advice.

- **keep-notice** — Reproduce the upstream copyright notice with the distributed binary.
- **include-text** — Ship the full licence text alongside the binary.
- **state-changes** — Mark modified files as changed, and say what was changed.
- **notice-file** — Propagate the upstream NOTICE file if one exists.
- **offer-source** — Provide the complete corresponding source, or a written offer valid for three years. Publishing the binary without either is the obligation most often missed.
- **allow-relink** — Let the recipient replace the library and relink. Shipping it as a shared object, as this project does, satisfies the mechanism; the notice and text are still required.
- **network-source** — AGPL section 13: users interacting with the software OVER A NETWORK must be offered its source. This reaches further than the GPL and is worth checking against how the component is actually exposed.
- **same-licence** — Derivative works of this component must carry the same licence.
- **eula-review** — Proprietary terms. Redistribution is NOT automatically granted -- the vendor EULA decides whether this component may ship in a published image at all. This is a legal question, not a documentation one.


---

## Corresponding source

The components below are copyleft-licensed, so their source must accompany the binaries. Each entry names the exact upstream and the revision this project builds, any patches applied on top, and — where the build configuration is what determines the licence — the flags used.

If a link ever fails to resolve, the obligation stands: request the corresponding source and it will be provided.

### Ubuntu — Linux Images

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### GCC (host + cross) — Linux Images

- **Licence:** GPL-3.0-or-later WITH GCC-exception-3.1
- **Source:** <https://ftp.gnu.org/gnu/gcc/>
- **Revision:** 16.2.0
- Built unmodified from the GNU release tarball. The Runtime Library Exception covers programs COMPILED with GCC; it does not cover shipping GCC itself, which the runtime image does.

### GStreamer — Linux Images

- **Licence:** LGPL-2.0-or-later
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gstreamer>
- **Revision:** 1.29.2

### GStreamer Rust plugins (gst-plugins-rs) — Linux Images

- **Licence:** MPL-2.0
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs>
- **Revision:** 1.29.2

### FFmpeg — Linux Images

- **Licence:** GPL-3.0-or-later
- **Source:** <https://git.ffmpeg.org/ffmpeg.git>
- **Revision:** n9.1
- **Build configuration:** `--enable-gpl --enable-version3 --enable-libx264 --enable-libx265`
- Those flags are what make the shipped binary GPLv3, rather than FFmpeg's default LGPL.

### FFmpeg codec libraries (x264, x265, libvpx, aom, dav1d, SVT-AV1, opus, LAME, vorbis, libass, twolame) — Linux Images

- **Licence:** GPL-2.0-or-later AND LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### libcamera — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://git.libcamera.org/libcamera/libcamera.git>
- **Revision:** v0.8.0

### FreeType — Linux Images

- **Licence:** GPL-2.0-or-later OR FTL
- **Source:** <https://download.savannah.gnu.org/releases/freetype/>
- **Revision:** 2.15.0
- Dual-licensed. This project elects the FTL, which needs only notice and text; the source pointer is provided anyway.

### GObject-Introspection — Linux Images

- **Licence:** LGPL-2.0-or-later
- **Source:** <https://gitlab.gnome.org/GNOME/gobject-introspection>
- **Revision:** 1.86.0

### Android builds of LiteRT / ONNX Runtime / OpenCV / GStreamer — Linux Images

- **Licence:** Apache-2.0 AND MIT AND LGPL-2.0-or-later
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gstreamer>
- **Revision:** same refs as the Media Layer rows above

### HailoRT hailonet GStreamer element — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://github.com/hailo-ai/hailort>
- **Revision:** 5.5.0

### TAPPAS — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://github.com/hailo-ai/tappas>
- **Revision:** 5.5.0

### libzmq (TAPPAS zmq elements) — Linux Images

- **Licence:** MPL-2.0
- **Source:** <https://github.com/zeromq/libzmq>
- **Revision:** 4.3.5

### Flet desktop and web client (built from client/, amd64 and arm64) — Linux Images

- **Licence:** Apache-2.0 AND BSD-3-Clause AND MIT AND BSD-2-Clause AND MPL-2.0
- **Source:** <https://pub.dev/>
- **Revision:** —
- Every package and version is in linux/scripts/06-packaging/flet-client.pubspec.lock and /opt/flet-client/pubspec.lock; the MPL-2.0 sources are https://pub.dev/packages/dbus, /nm and /upower at those versions, unmodified.

### GTK 3 (libgtk-3-0t64, the Flet client's toolkit; bundles copy it with the libraries it needs) — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu package libgtk-3-0t64. Source: `apt-get source libgtk-3-0t64` on the matching release. Bundles copy it with the licence texts its copyright names (docs/python-app-bundles.md).

### Android Emulator (amd64) — Linux Images

- **Licence:** Apache-2.0 AND GPL-2.0-only AND LicenseRef-Proprietary-EULA
- **Source:** <https://android.googlesource.com/platform/external/qemu>
- **Revision:** emu-master-dev
- NOTICE.csv in the emulator directory names the source of every bundled component.

### Android 15 (API 35) system image, Google APIs x86_64 (amd64) — Linux Images

- **Licence:** Apache-2.0 AND GPL-2.0-only AND LicenseRef-Proprietary-EULA
- **Source:** <https://android.googlesource.com/platform/manifest>
- **Revision:** android15-release
- NOTICE.txt beside system.img maps each file to its licence; the goldfish kernel is in android.googlesource.com/kernel/common.

### Xtensa Rust, the `esp` toolchain, with its LLVM and GCC (`/opt/esp32/rustup`) — Linux Images

- **Licence:** Apache-2.0 AND Apache-2.0 WITH LLVM-exception AND GPL-3.0-or-later WITH GCC-exception-3.1
- **Source:** <https://github.com/esp-rs/rust-build>
- **Revision:** 1.100.0.0
- The release names its Rust, LLVM and GCC sources; the GCC is espressif/crosstool-NG at the esp-gcc tag espup installs.

### ESP-IDF and its esp32s3 tools (`/opt/esp-idf`, `/opt/esp-idf-tools`) — Linux Images

- **Licence:** Apache-2.0 AND GPL-3.0-or-later WITH GCC-exception-3.1 AND GPL-2.0-or-later
- **Source:** <https://github.com/espressif/esp-idf>
- **Revision:** v5.5.6
- tools/tools.json at the tag names each tool's version; GCC is espressif/crosstool-NG and OpenOCD espressif/openocd-esp32 at those versions.

### squashfs-tools (`unsquashfs`, `appimage-inspect`) — Linux Images

- **Licence:** GPL-2.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### libsecret (`libsecret-1-0`) — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### mingw-w64 GCC (`gcc-mingw-w64-x86-64`, amd64) — Linux Images

- **Licence:** GPL-3.0-or-later WITH GCC-exception-3.1 AND ZPL-2.1
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### patchelf (`/opt/venv`, auditwheel's dependency) — Linux Images

- **Licence:** GPL-3.0-or-later
- **Source:** <https://pypi.org/project/patchelf/>
- **Revision:** 0.19.3.0
- The PyPI sdist of the pinned version carries the patchelf source its wheel is built from.

### Playwright's Firefox build (`/opt/ms-playwright`, amd64, arm64) — Linux Images

- **Licence:** MPL-2.0
- **Source:** <https://github.com/microsoft/playwright>
- **Revision:** 1.65.3
- browser_patches/firefox/UPSTREAM_CONFIG.sh at the release tag names the Firefox commit; the directory holds Playwright's patches on it.

### ccache — Linux Images

- **Licence:** GPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### cerbero (GStreamer Android build system) — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://gitlab.freedesktop.org/gstreamer/cerbero>
- **Revision:** default branch
- Build-time only; never shipped in a runtime image.

### Ubuntu — Webserver Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### CPython bundled externals (OpenSSL, SQLite, libffi, xz, bzip2, zlib, tcl/tk, expat, mpdecimal) — Windows Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://github.com/python/cpython-source-deps>
- **Revision:** as bundled by the pinned CPython
- Redistributed unmodified as part of the CPython build.

### GStreamer — Windows Image

- **Licence:** LGPL-2.0-or-later
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gstreamer>
- **Revision:** 1.29.2
- **Patches applied:** `windows/scripts/patches/gstreamer/001-ges-commit-rename.patch`

### GStreamer meson subprojects (glib, orc, libnice, x264, openh264, …) — Windows Image

- **Licence:** LGPL-2.0-or-later AND GPL-2.0-or-later AND BSD-2-Clause
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gstreamer/-/tree/main/subprojects>
- **Revision:** pinned by the GStreamer release's wrap files
- x264 is GPL, so its presence is what makes this subproject set copyleft.

### GStreamer Rust plugins rswebrtc and rsrtp (gst-plugins-rs net/webrtc, net/rtp) — Windows Image

- **Licence:** MPL-2.0
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs>
- **Revision:** 1.29.2
- Built unmodified from the gstreamer-<version> tag (GitHub mirror) by Build-GstreamerFromSource.ps1 phase 8b, with upstream's Cargo.lock (--locked).

### FFmpeg — Windows Image

- **Licence:** GPL-3.0-or-later
- **Source, revision and build configuration:** as [FFmpeg — Linux Images](#ffmpeg--linux-images)
- **Patches applied:** `windows/scripts/patches/ffmpeg/001-allow-msys-builds.patch`

### Scoop-installed tools (7-Zip, innounp, LLVM, ninja, NASM, CMake, Vulkan SDK, cppcheck, nano, uv, NuGet, zlib, pkg-config, ripgrep, make, gawk, OpenSSL) — Windows Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://scoop.sh/>
- **Revision:** —
- Build-time tooling installed from upstream publishers; each carries its own source location. sccache is the exception -- see its own row, it is installed from the official release zip.

### NSIS (C:\nsis: the final stage's pinned makensis, first on PATH; a setup built with it carries the stub of its compressor) — Windows Image

- **Licence:** Zlib AND bzip2-1.0.6 AND CPL-1.0
- **Source:** <https://sourceforge.net/projects/nsis/files/NSIS%203/>
- **Revision:** 3.13
- Redistributed unmodified; nsis-<version>-src.tar.bz2 sits beside the zip. CPL-1.0 is why kataglyphis_cpack_common selects the zlib compressor.

### Ubuntu — Documentation Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### Pandoc — Documentation Image

- **Licence:** GPL-2.0-or-later
- **Source:** <https://github.com/jgm/pandoc>
- **Revision:** 3.14

### TeX Live (texlive-full) — Documentation Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### Ghostscript — Documentation Image

- **Licence:** AGPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive. AGPL section 13 also reaches network-exposed use -- check how this component is exposed.

### GNU C Library locales (locales) — Documentation Image

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### GNU Wget — Documentation Image

- **Licence:** GPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### ca-certificates — Documentation Image

- **Licence:** MPL-2.0 AND GPL-2.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### less — Documentation Image

- **Licence:** GPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### gersemi — Host Build Infrastructure (runs on the build host, not inside any image)

- **Licence:** MPL-2.0
- **Source:** <https://github.com/BlankSpruce/gersemi>
- **Revision:** locked in quality/gersemi/uv.lock


## Modified components

This project patches the following upstreams before redistributing them. Both the Apache-2.0 and the GPL families require that modification be stated.

- **MIGraphX — Linux Images** — The prepared Linux source build preserves negative zero-padding semantics and selects the pinned interpreter, paired Python config and extension ABI. Patches: `linux/scripts/patches/migraphx/001-preserve-zero-pad-maxpool.patch`, `linux/scripts/patches/migraphx/002-select-pinned-python.patch`.
- **GStreamer — Windows Image** — The Windows build patches a GES symbol rename, and carries upstream GStreamer commit 17d22abe89 in gst-plugins-bad's ext/dtls/gstdtlsconnection.c (an empty BIO read signals retry, not EOF) until GSTREAMER_VERSION moves past 1.29.2. Patches: `windows/scripts/patches/gstreamer/001-ges-commit-rename.patch`.
- **FFmpeg — Windows Image** — The Windows build patches configure to allow MSYS2 builds. Patches: `windows/scripts/patches/ffmpeg/001-allow-msys-builds.patch`.

Each patch is in this repository at the path shown, and travels with the corresponding source above.

<!-- generated:deps-table:end -->

---

## License Summary by Category

| Category | Common Licenses |
|----------|----------------|
| Compilers & toolchains | GPLv3+, Apache 2.0, MIT, BSD |
| Media libraries | LGPLv2+, Apache 2.0, MIT |
| GPU toolkits | NVIDIA EULA, Apache 2.0, MIT |
| Android SDK/NDK | Apache 2.0, Google ToS |
| Runtime languages | MIT, PSF, Apache 2.0 |
| Windows platform | Microsoft EULA |
| Build tools | BSD, MIT, Apache 2.0 |

---

## The MSVC runtime notice

A Windows package carrying `msvcp140*.dll`, `vcruntime140*.dll`, `concrt140.dll`,
`vccorlib140.dll` or `vcomp140.dll` ships `licenses/msvc-runtime/Redist.txt`, copied from the
Visual Studio install's `Licenses/<lcid>/Redist.txt` (English first), and
`licenses/msvc-runtime/README.txt`, the end-user
notice in [`cmake/msvc-runtime-notice.txt`](../cmake/msvc-runtime-notice.txt). The owner accepts a
link to the full terms: `https://learn.microsoft.com/en-us/visualstudio/releases/2026/redistribution`,
because `aka.ms/vs/18/redistribution.lic`, the link inside Redist.txt, reached Bing's start page on
2026-11-05. The owner approved the wording on 2026-11-23 (CON228): it names the Visual Studio
license terms as the governing text, with Redist.txt as the file list. An MSI shows it on the licence
page the user accepts; a ZIP or MSIX only carries it, and whether a carried notice meets the terms'
"agree to terms" condition is not settled by Microsoft's text. Downloading the runtime at install time
instead of shipping it avoids that question.

- **CPack** (`cmake/CPackCommon.cmake`, `kataglyphis_install_msvc_runtime_notice`) installs both
  files when `InstallRequiredSystemLibraries` or `KATAGLYPHIS_PACKAGE_DLL_DIR` brings the runtime,
  and appends the notice to the WiX licence page.
- **`New-PortableBundle`** stages them for a runtime the DLL closure added, and checks every CPack
  MSI, ZIP and NSIS setup before copying it out.
- **Python apps**: `New-PythonAppBundle.ps1` stages them after the VC++ runtime closure;
  `New-PythonAppPackage.ps1` checks the ZIP, MSI and MSIX.
- **The gate** (`Assert-PackageMsvcRuntimeNotice`, `WindowsMsvcRuntimeNotice.Common.psm1`) fails a
  finished package that carries the runtime without a `Redist.txt` byte-equal to the staged one. It
  reads the package's members, so it needs no staging step.
  `Get-NsisSetupFileNames` lists an NSIS setup's members. The gate does not judge the terms. It does
  not check a setup's licence page either.

### GPL parts beside the MSVC runtime (inventory)

What the consumers' latest Windows releases ship next to the MSVC runtime. Every `.dll`, `.exe` and
`.pyd` of each release ZIP was read. This is an inventory, not a legal judgement.

| Release | GPL binaries beside the MSVC runtime | GPL texts and sources it carries |
|---|---|---|
| AccelerANTgine v0.0.4, x64 GPU ZIPs | FFmpeg n9.0.2's six DLLs in `bin/`, GPLv3 or later, with x264 and x265 linked | FFmpeg's GPL text only; no x264 or x265 text, no source archive |
| AccelerANTgine v0.0.4, x64 CPU and arm64 ZIPs | none | none needed |
| BeschleunigerBallett v1.7.1, x64 and arm64 ZIPs | none | none needed |
| OrchestrANT v0.0.32 | the image's FFmpeg n9.0.2 under `cv2/bin`, with x264 linked | none for FFmpeg, x264 or x265 |
| OxidANT v2.3.4, OmniAccelerANT v2.2.1 | none | none needed |

OrchestrANT also carries two bundled GPL texts that are choices or exceptions: Pillow's FreeType
FTL/GPL choice and NumPy's GCC runtime exception. Only the ZIPs were opened, not the MSI, MSIX or
NSIS setups. What a release must carry is
[the FFmpeg source offer](consumer-image-contract.md#the-ffmpeg-source-offer).

### The NSIS setup's compressor

An NSIS setup carries the decompressor stub of the compressor it was built with. NSIS's LZMA stub is
CPL-1.0 code, and shipping it needs a source-availability notice that no package carries yet. So
`kataglyphis_cpack_common` sets `CPACK_NSIS_COMPRESSOR` to `zlib`, whose stub is zlib-licensed.
CPack's own default is `lzma`. The setups AccelerANTgine v0.0.3 and BeschleunigerBallett v1.6.0
shipped with it: 7-Zip lists them as `Method = LZMA:23`. Their next releases replace them.
`test-cmake-package-license.sh` checks the configured compressor; it does not open a built setup.

## Notes

- Ubuntu system packages carry diverse licenses (GPL, LGPL, Apache 2.0, MIT,
  BSD, zlib, Public Domain).  Check `/usr/share/doc/<pkg>/copyright` inside
  the image for exact terms.
- NVIDIA EULAs require acceptance before download/use.  The build fetches
  CUDA/cuDNN from NVIDIA; Windows downloads the TensorRT zip, Linux installs it from
  NVIDIA's CUDA apt repo.  `:latest-nvidia` carries CUDA, cuDNN, DeepStream's
  TensorRT 10 and, from the first build after 2026-10-20, TensorRT 11.
- TensorRT's `eula-review` is decided (owner, 2026-10-21): every published image carries
  only the runtime `.so` and `.dll` files its SLA names distributable, never headers, dev
  links, `trtexec`, Python bindings or SDK trees, and a gate fails one that does
  ([`linux-accelerator-images.md` § Redistribution](linux-accelerator-images.md#redistribution)).
  From the next chain: DeepStream's TensorRT 10 without its headers and dev links, and
  `:winamd64-nvidia` with the DLLs ORT's TensorRT EP loads instead of the zip's tree
  (`:winamd64` is CPU; the 2026-10-17 `:winamd64-nvidia` was built without a zip and carries none).
- "git master" versions are built from the latest development branch at the
  time the image was built.  For exact commit SHAs, inspect the build logs.
- Version numbers marked with <!-- generated:... --> are automatically kept
  in sync with `linux/scripts/01-core/versions.env` by `sync_versions.py`.

## Source-original notice invariants

Rules for the original licence and notice texts the image builds keep. Each item is one rule.

- GCC builds retain archive-matched original `COPYING3` and `COPYING.RUNTIME` with their source URL and SHA512 before cleanup. Staging failures abort. These selected texts do not prove complete native licence closure.
- GStreamer builds retain reviewed original monorepo and selected Rust notices before source cleanup. Copied setup entries carry `stage-original-notices.py`, `original-notices.json` and `01-core/source_originals.py`. Keep exact release/commit/byte checks and fatal native/cross handoffs. Selected texts do not prove binary linkage or complete licences.
- Image source-original transport validates every selected tree before fresh output allocation. Copied callers carry its GCC policy, the canonical GStreamer producer/policy and shared original-file companion. Keep exact bytes and limited-scope receipts. Transport does not prove binary linkage or finished-package acceptance.
- Finished image source-original checks retain the staged record and exact bytes in every selected format. Empty-source permissions name exact selected members. The source-original checker permits only recorded empty GStreamer patches. Share Flatpak import/checkout with the licence reader, retain native AppImage failure statuses and all required companions.
