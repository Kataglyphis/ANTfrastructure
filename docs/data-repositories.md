<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Data repositories: models and scenes outside the code

**Code repositories track code** (owner, 2026-10-17). Trained weights live in
[ModelANT](https://github.com/Kataglyphis/ModelANT), 3D scenes in
[AssetANT](https://github.com/Kataglyphis/AssetANT). A consumer pins each file by SHA-256 in a
lock and fetches it by checksum, so a clone carries no data, every file has one traceable
license, and swapping a model or a scene moves one lock line.

## What moved, and why

| Consumer | What left the tree | Why it mattered |
| --- | --- | --- |
| OxidANT, OmniAccelerANT | YOLO26/YOLOv10 (2026-10-14) | AGPL-3.0 weights in MIT and Apache repositories |
| OrchestrANT | `yolov26m.onnx`, 78 MiB (2026-10-17) | the same AGPL weights, shipped in every package |
| BeschleunigerBallett | 14 scenes, 518 of 633 MiB at HEAD (2026-10-17) | the code loads two of them, the packages install one |

**The history was rewritten on 2026-10-17** (owner, superseding OxidANT's decision D4): every
binary blob of 500 KB or more that no branch held left the history of all ten family
repositories, so AssetANT's and ModelANT's releases are the data's only copies. Every commit was
kept, so each old id maps to one new one, and the gitlinks moved with them. The ten packs went
from about 1.9 GiB to 0.35 GiB (BeschleunigerBallett 1.24 GiB to 146 MiB, OmniAccelerANT
167 to 12 MiB, this hub 161 to 20 MiB). The history from before is kept offline in one git
bundle per repository; GitHub serves its old objects until its own garbage collection.

## A data repository

- **One directory per item** with its metadata: `models/<name>/model.json`,
  `assets/<name>/asset.json`. It records the upstream source, the license and how the license
  was established. AssetANT says `unknown` where nothing was found rather than guessing.
- **Scripts that rebuild the release bytes.** ModelANT exports from a pinned upstream commit
  and checkpoint, in `:latest` on its pinned CPython, torch and chain ONNX Runtime (CON112). AssetANT packs reproducibly: sorted entries, mtime 0, owner 0, `xz -9 -T1`.
  Debian 13 and Ubuntu 26.04 packed three of its assets to the same hashes.
- **One release per item version**, tag `<name>-v<N>`: the files, the metadata and
  `SHA256SUMS`. A consumer's lock then moves one line when one item changes.
- **Immutable releases are on** in both repositories (2026-10-17), so a published file can
  never be replaced. A changed item is `<name>-v<N+1>`.
- **The credit travels with the files**: a model's `LICENSE` and `NOTICE` are release files
  that packages ship beside it, and every AssetANT archive carries `ATTRIBUTION.txt`.

## Shared release finalization

`shared/python/release_data_item.py` owns the common release contract for both data repositories.
Its explicitly loaded `release_data_item_common.py` helper keeps `python3 -I` self-contained.
It handles immutable data-item tags, not the app-style `v<version>` workflow.
A local producer still owns its source pins, build, export and reproducible packing.
The producer also copies the checkout metadata and license texts into its flat artifact.
The shared finalizer checks those bytes instead of trusting the producer's manifest.

### Run a local check or finalize explicitly

Set `FULL_COMMIT` to the checkout's full commit and `DATA_ITEM_TAG` to its pushed tag.
This identity check needs no payload and runs before an expensive build:

```bash
python3 -I third_party/ANTfrastructure/shared/python/release_data_item.py \
  --kind model --root . --tag "${DATA_ITEM_TAG}" --revision "${FULL_COMMIT}" \
  --identity-only
```

Every invocation names one mode. No mode is selected by default, and none publishes implicitly.

| Mode | Payload | GitHub access | Result |
| --- | --- | --- | --- |
| `--identity-only` | none | none | Check the tag, metadata, revision syntax and checked-out HEAD. |
| `--local` | required | none | Check the complete payload and render notes internally. |
| `--notes-only` | required | none | Print the deterministic notes after every local check. |
| `--verify-existing` | required | read only | Require an existing release and verify all of it. |
| `--publish` | required | read and create | Verify an existing release, or create an absent one and verify it. |

`--finalize` aliases `--publish`. Online modes take `--repo OWNER/REPO` or `GH_REPO`.
They need an authenticated `gh`. Local modes cannot check the remote tag.
Online modes peel lightweight and annotated tags to the required revision.

Metadata, licenses, contracts and optional license sources come from Git objects at `FULL_COMMIT`.
Every source must be a regular, non-symlink blob at that revision. HEAD must still equal it.
Every Git query disables replacement objects. Reads use the exact blob OID returned by `ls-tree`.
Replace refs therefore cannot substitute metadata or other sources. Dirty or untracked files cannot satisfy a missing source.
Payload copies made from dirty or replaced files fail instead. Ignored build outputs do not matter.

### Check the exact payload

The tag must match `<name>-v[1-9][0-9]*`. Its item name must be a safe family name.
The metadata name must match it. An asset's integer `version` must equal `N`, and booleans do not count.
A detector has no metadata `version`. Every other model needs an integer `release` equal to `N`. A detector's `release`, when present, must equal it too.

| Item | Exact files besides `SHA256SUMS` |
| --- | --- |
| Detector | `spec.file`, `upstream.checkpoint.file`, `<name>.LICENSE`, `<name>.NOTICE`, `<name>.model.json`, `<name>.contract.tar.gz` |
| GenAI | `spec.file`, `<name>.LICENSE`, `<name>.NOTICE`, `<name>.model.json`, `<name>.contract.tar.gz`, `<package>_<release>_all.deb`, `<package>-<release>-x86_64.flatpak`, `<package>-<release>-aarch64.flatpak` |
| Embedding, text recognition | `spec.file`, `<name>.LICENSE`, `<name>.NOTICE`, `<name>.model.json`, `<name>.contract.tar.gz` |
| Asset | `<name>.tar.xz`, `<name>.asset.json` |

An embedding model and a model that reads scans ship as their archive alone.
GenAI package names come from `package.name` and `release`. Its transformed outputs gain no invented metadata hash.
A detector checkpoint must independently match `upstream.checkpoint.sha256`.
An asset archive must independently match `asset.json`'s `sha256`.
Copied metadata, LICENSE and NOTICE files must be byte-identical to the revision blobs.

The payload directory must be flat and nonempty. Every entry must be a safe-named, nonempty, regular, non-symlink file.
Local and published names share the same ASCII and Win32 rules. Unicode NFKC/casefold collisions fail.
Raw and NFKC tar forms are independently checked for separators, traversal, trailing dots or spaces, ADS colons,
controls, top-level identity and reserved devices. The denylist includes `CONIN$`, `CONOUT$`, `CLOCK$`,
and normalized COM/LPT digits. Raw names remain comparison keys. Parent-path collisions also fail.
Stable Unicode and safe compatibility names remain valid.
`SHA256SUMS` splits only on literal LF and rejects every other ASCII control. Rows use strict lowercase hashes.
It names every other payload file exactly once, with no missing or extra rows.
The finalizer independently hashes every listed file. Duplicate, malformed and mismatched rows fail.

Every contract file must match its revision blob. The archive also reuses `linux/scripts/verify_package_license.py`
for its declared project and fixture texts. Asset tars are inspected without extraction.
They allow only regular files and directories. Traversal, absolute paths, links and special entries fail.
One `<name>/` top level must contain `ATTRIBUTION.txt` with the metadata's license and attribution credit.
Revision `assets/<name>/licenses` files must survive as byte-identical `<name>/LICENSES` members, with no extras.

Preparation copies the candidate into a private, read-only immutable snapshot. It reruns every payload check.
The snapshot's checksums and notes must equal the original candidate's. Only snapshot paths reach creation and comparisons.
Downloaded releases also pass the full payload layer before their bytes are compared with that snapshot.
Every payload mode closes its snapshot explicitly before reporting success. Cleanup failure returns nonzero.
Operation exceptions are preserved, and destructors are only best-effort fallbacks. Tests inject errors at `Prepared.close`.

### Render deterministic notes

Model notes contain the summary, license, LICENSE and NOTICE pointers, and any license obligations.
Asset notes contain the summary, license, attribution, optional notes and tar extraction pointer.
Both end with the exact `SHA256SUMS` block inside the established fenced `SHA-256` section.
The renderer rejects notes over GitHub's 125000-character limit before any online call.
`--notes-only` renders the same text without GitHub.

### Verify existing releases without repair

Existing releases are read-only. Drafts and every mismatch fail.
Verification reads all release and asset pages and checks the exact tag and peeled revision.
It requires a non-draft release, the tag as title, the exact asset-name set and the exact downloaded bytes.
Those bytes must independently pass every checksum, pin, archive and metadata check.
Notes may differ only in line endings and trailing newlines.
There is no upload, clobber, delete, edit or repair path for an existing release.

For an absent publish, initial snapshot revalidation precedes the absence recheck and remote tag peel.
A final snapshot revalidation immediately precedes creation, without adding another full hash pass.
The create retains `--verify-tag --target REVISION`, explicit title and notes, and sorted files. It never uses `--clobber`.
`--verify-tag` proves existence, not an atomic target revision. GitHub has no atomic tag-SHA compare-and-swap.
A residual tag race remains. Full post-publish verification detects it without repair.

Every create `CalledProcessError` triggers a read-only absence and existence recheck. Anything found gets full verification.
The error includes both creation and recheck outcomes. Even a complete release after a late error keeps that operation failed.
A rerun can then verify it cleanly. No automatic retry, replacement or repair occurs.

### Call the reusable workflow

`.github/workflows/release-data-item.yml` accepts only `kind`, `artifact` and `revision` inputs.
The caller owns building and packing the named flat artifact. It also owns per-item, non-cancelling concurrency.
The first step fails unless `github.ref_type` is `tag`, before checkout. A branch and tag with one name cannot collide.
The workflow checks out that revision with submodules and disabled persisted credentials.
This selects the caller's pinned hub script. It downloads the named artifact and calls `--publish`.
The finalization step receives `GH_TOKEN`, `GH_REPO` and `github.ref_name`.
Top-level permissions are empty. Only the finalization job gets `contents: write`.
The runner, actions and timeout are pinned. The YAML contains no direct release command.

`bash linux/scripts/tests/test-release-data-item.sh` uses disposable fixtures and a fail-closed `gh` shim.
It covers all three formats, hostile payloads and archives, notes, remote races and the workflow contract.
Real isolated commands and disposable Git repositories cover dirty sources, symlink blobs and replacement refs.
It does not build real data items or contact GitHub.
The adjacent [mutation fragment](scripts/mutations.d/shared__python__release_data_item.py.json) proves the checks can fail.

## The lock

One line per file, `#` for comments, whitespace-separated:

```text
# sha256                                                          file                    url
225f612fc879d604b79a569648f274672090070a07dcbdef469796df956f8392  deim_dfine_n_coco.onnx  https://github.com/Kataglyphis/ModelANT/releases/download/deim_dfine_n_coco-v1/deim_dfine_n_coco.onnx
```

## The hub's fetcher

`linux/scripts/lib/fetch-data-lock.py --lock FILE [--dest DIR] [--extract] [--only NAME]... [--skip-suffix=END]
[--cache DIR]` is stdlib Python, so every lane on both systems runs the same code;
`cmake/KataglyphisFetchData.cmake`'s `kataglyphis_fetch_data(LOCK <file> [DEST <dir>] [EXTRACT]
[ONLY <name>...])` runs it at configure or in `cmake -P`, and stops on any failure.

- **The cache is keyed by the hash**: `<sha256>-<file>` in `--cache`, else
  `KATAGLYPHIS_MODEL_CACHE` (`KATAGLYPHIS_ASSET_CACHE` with `--extract`), else
  `kataglyphis-models` or `kataglyphis-assets` under `%LOCALAPPDATA%` or `~/.cache`. A bare
  `<sha256>` entry, as the first model fetchers wrote it, still serves.
- **Every cached copy, every download and every target is hashed**; a mismatch fails and leaves
  neither the target nor a part behind, and so does a refused rename (a Windows bind mount
  answered one with `WinError 3`). An http(s) download gets three attempts; a failed one
  names the cache path an offline copy goes to.
- **It writes by one rename**, a file `0644` whatever the umask, and one fetch holds a cache at a
  time (`<cache>/.lock`). It exits 1 on a failed fetch and 2 on bad arguments.
- **`--extract`** takes each file as `<name>.tar.xz` (or `.tar.gz`, `.tgz`) that unpacks to
  `<name>/` and nothing else. The scene lands with its stamp by one rename, its files touched to
  now, since archives are packed with mtime 0. A scene directory without a stamp stops the fetch:
  it never overwrites what it did not write.

`tests/test-fetch-data-lock.sh` and the `data-lock.*` mutations prove it. Read in `:latest` on
2026-10-19 over the real locks: OxidANT's `fetch-models.sh` and OrchestrANT's `fetch_models.py`
wrote the same three files, `0644`, as the hub's fetcher, and BeschleunigerBallett's
`FetchAssets.cmake` the same 44 scene files and stamps, which the hub's fetcher then read as up
to date.

| Consumer | Lock | Runs the hub's fetcher from |
| --- | --- | --- |
| OxidANT | `resources/models/models.lock` | `scripts/linux/fetch-models.sh` and `scripts/windows/Get-Models.ps1`, each one call of `fetch-data-lock.py` (64c9768) |
| OmniAccelerANT | OxidANT's | OxidANT's two, from `bundle-runtime-closure.sh`, `ci/lane-native-linux.sh`, `observant/package-observant.sh` and `Package-ObservANT.ps1` |
| OrchestrANT | `resources/models/models.lock` | `ci_packaging.sh`, `Build-WindowsArm64.ps1`, and `Invoke-PythonCiBuild.ps1` through `python-ci.psd1`'s `DataLocks` (10de713, 93eb0d1) |
| BeschleunigerBallett | `Resources/assets.lock` | `cmake/FetchAssets.cmake`: `kataglyphis_fetch_data(LOCK Resources/assets.lock DEST Resources/Models EXTRACT ONLY crytek-sponza Dinosaurs)`, at every configure or as `cmake -P` (b82a5aa1) |
| AccelerANTgine | `models/models.lock` | `ci-build-and-test.sh`, `ci-profile-bench.sh` and `ci-release.sh`; a developer runs it by hand, as `models/README.md` says |

**A fetched scene directory holds a stamp with two fields**: the archive's hash and the number
of files it extracted. A matching hash alone is not enough. On 2026-10-17 a rebase deleted the
tracked scene files and kept the ignored stamp, and a hash-only check reported "up to date"
over an empty directory. Checking out a commit that still tracked the scenes does the same.

**A package fetches before it bundles.** OrchestrANT's `ci_packaging.sh` and both Windows
build scripts run the fetcher before the hub copies `packaging/app.json`'s `data`. BeschleunigerBallett's
configure fetches before the install rules run.

## Names from the lock

A script that packages a model asks the lock for the file name and does not repeat it, so a new model changes one line.
`fetch-data-lock.py --lock FILE --list` prints the names and fetches nothing. `--suffix .onnx` prints the one with this ending,
and `--first` takes the first of several.

PowerShell has a reader of its own. A caller in a Windows container has no Bash, and a test job may lack the fetcher's Python.
`Get-DataLockFile` (`WindowsDataLock.Common`) returns names:

| Call | Result |
| --- | --- |
| `Get-DataLockFile -Lock FILE` | every file that the lock pins |
| with `-Suffix .onnx` | the one file with this ending; none or several throw |
| with `-Suffix .onnx -First` | the first of several |
| with `-Suffix .onnx -Companion .LICENSE, .NOTICE` | the model and its texts; a text that the lock does not pin throws |

A row that the fetcher refuses throws here too.

## Checking packaged files

`shared/python/verify_locked_files.py --root PACKAGE --directory DIR --lock FILE` proves that an unpacked
package or a runner holds the locked bytes. It downloads nothing.

- It checks every file that the lock pins. `--file NAME`, once per file, checks only those.
- A lock that pins a `.onnx` without its `.LICENSE` and `.NOTICE` fails, so no model ships without its texts.
- Every file must be a regular file. No directory from `PACKAGE` down may be a link.
- `--before-staging` takes the place of `--lock` and checks only those directories, which may still be missing.
  Run it before you copy files into a runner that something else prepared.

## What stays in a code repository

ModelANT also owns `contracts/inference-v1.json` and the licensed two-cats test fixture.
Its deterministic contract archive accompanies model releases. AccelerANTgine and
OxidANT pin a source-only ModelANT submodule for their production preprocessing tests:
the same RGB/RGBA, stride, offset, resize, letterbox and NCHW cases run in Python, C++
and Rust. Model weights continue to come from the data lock; the contract pin adds no
weight download to these small tests. ModelANT's README owns the numerical export checks.

- Test fixtures a suite reads, small and next to it: OxidANT's `two_cats.jpg` (83 KiB) and
  BeschleunigerBallett's `GltfTest`, `ShadowTest` and `VikingRoom`. Tests must run offline.
- Icons, branding and a README's images, compressed: OxidANT's hero image went from a 7.5 MiB
  GIF to a 2.1 MiB WebP on 2026-10-17.
- Shaders, which are code, and a website's own content (ANThology's images and fonts).

## Keeping data out of the code repositories

A file in git stays in every clone's history even after it is deleted, so the rule is
enforced at the commit that adds it. The `large-files` gate
(`linux/scripts/verify_large_files.py`) fails on any tracked data file over 500 KiB that
`large-files.allow` does not freeze: a file with a NUL byte in its first 8000 bytes (git's
own binary test), or a document, media, model, scene or archive format whatever its bytes,
because a PDF can open without a NUL and `.obj`/`.gltf` scenes are text. Lockfiles and
generated source are text and pass. `third_party/` is graded by its own repository.

- **Where it runs**: the hub's preflight and pre-commit hook, and every consumer's
  `run-lint-gates.sh --ratchets`, against `<consumer root>/large-files.allow`.
- **The freeze** is `<path> | <KiB> | <reason>`, one row per file the repo must track (a
  runtime the app loads, a document the site serves that has no other home). The size is the
  blob's as git stores it, so a `core.autocrlf` checkout reads the same as Linux. A frozen file
  that grows, shrinks, moves or goes fails until its row is updated: each new version is
  another copy in history, so it should be a conscious edit.
- **Everything else** moves to ModelANT or AssetANT and is fetched by lock, as above. A
  history that already holds such files is cleaned by a rewrite, and existing checkouts
  follow with `git-adopt-rewritten-history.sh`
  ([adopting-in-a-new-project.md § *After a history rewrite*](adopting-in-a-new-project.md#after-a-history-rewrite)).
