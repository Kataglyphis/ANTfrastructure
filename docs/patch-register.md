<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The local-patch register: one record per upstream change

Every place either chain changes, works around or pins away from upstream code has one record in
`docs/patches/*.json`. The register tables on the project pages are generated from those records,
and a preflight gate fails when a patch file has no record or a table is stale. This page owns the
schema, the vocabulary, the gate and the checklist to run before filing anything upstream.

The tables live on the project pages, one generated block per upstream group:

- Linux: [toolchain](upstream-patches-toolchain.md), [GStreamer](upstream-patches-gstreamer.md),
  [media](upstream-patches-media.md), [ML libraries](upstream-patches-ml.md), [ML evidence](upstream-patches-ml-evidence.md),
  [ONNX Runtime](upstream-patches-onnxruntime.md). The Linux
  hub is [upstreamable-patches.md](upstreamable-patches.md).
- Windows: [ONNX Runtime](upstream-windows-onnxruntime.md), [GStreamer/meson media](upstream-windows-media.md),
  [FFmpeg and codecs](upstream-windows-media-ffmpeg.md), [media evidence](upstream-windows-media-evidence.md),
  [LiteRT](upstream-windows-litert.md), [OpenCV and IREE](upstream-windows-opencv-iree.md),
  [native libraries](upstream-windows-native.md),
  [host and tools](upstream-windows-host.md). The Windows hub is
  [upstream-windows-patches.md](upstream-windows-patches.md).

Why a fix is a `.patch` file or an inline edit is the patch policy's question:
[the Windows policy](windows-sources-and-smoke.md#source-patch-policy) and
[the catalogue](../windows/scripts/patches/README.md). Linux applies its patches through
`apply-patch.sh`, which fails loudly when one stops applying.

## A record

Each data file is a JSON list. Every field is required and none may be empty.

| Field | Holds |
| --- | --- |
| `id` | Linux keeps its inventory number, which build scripts cite. Windows ids carry the page: `WO` ONNX Runtime, `WM` media, `WL` LiteRT, `WN` native, `WH` host. |
| `group` | The generated block the row renders in. |
| `lane` | `linux`, `windows` or `shared`. A shared record renders once; the other lane's page links to it. |
| `repo` | The upstream, as `owner/name` or its path on GitLab or another host. |
| `change` | One line: what we change. |
| `paths` | The patch files, or anchors for an inline edit: `path`, `path:N`, `path:N-M` or `path::Symbol`. |
| `class` | `required`, `workaround`, `optimisation` or `policy`. |
| `importance` | One line: what breaks without the change. |
| `status` | `state`, the `refs` it rests on, each with its `upstream` state, and an optional `note`. |
| `retired_by` | The pin and version that retire it, as `<PIN_KEY> <when>`, or `n/a: <reason>`. |
| `next` | The next step. |
| `evidence` | Links to the detail sections that hold the proof. The first is the row's ID link. |

Prefer `path::Symbol` for an inline edit: a function or marker survives an edit above it, and a
line number does not.

### Classes

| Class | Meaning |
| --- | --- |
| required | It fixes a defect in upstream code. The build or a result breaks without it. |
| workaround | It sidesteps an upstream defect without fixing its code: a flag, a disabled feature, a shim. |
| optimisation | It exists for speed or cache hits. The build works without it, only slower. |
| policy | A local choice that upstream should not take: the ISA floor, hash pins, offline builds, one ORT. |

### Status

| State | Meaning |
| --- | --- |
| filed | An upstream issue or pull request exists, ours or someone else's that carries the fix. |
| draft-ready | A submission waits in `linux/upstream/`, `windows/upstream/`, `docs/upstream/` or `shared/upstream/`. |
| fixed-upstream | Upstream has the fix. The change goes at the bump that `retired_by` names. |
| not-filed | A real upstream defect with nothing filed. When the cause is unproven, `next` names the capture. |
| wont-file | Upstream means its behaviour, the cause is ours, or the change is too narrow to send. |
| withdrawn | Our premise was wrong. The change goes. |

A ref is `owner/repo#N` on GitHub, `gitlab:<path>!N` for a merge request, `gitlab:<path>#N` for a
GitLab issue, or `url:<https URL>` for a mailing list, Bugzilla or another tracker. Its `upstream`
is `open`, `draft`, `merged` or `closed`, as last checked.

## Changing a record

Edit the record, then write the tables:

```sh
python3 docs/scripts/patch_register.py --write
python3 docs/scripts/patch_register.py --write --page docs/upstream-windows-media.md
```

`--page` limits the rewrite to the pages named. Never edit a table between its
`generated:patch-register` markers by hand: the gate fails the next run. A new patch file needs its
record in the same commit. A retired change loses its record; its detail section may keep the
history.

## The gate (`patch-register`)

`docs/scripts/patch_register.py --check` runs in preflight and the commit hook. It fails when:

- a file under `linux/scripts/patches/`, `windows/scripts/patches/`, `shared/upstream/*/patches/` or
  `linux/scripts/03-media/build/onnxruntime/build/patches/` has no record. The catalogue
  `README.md` and `generate-patches.sh` are tools, not changes, and need none;
- a path does not exist, a line range runs past the file's end, or a `::Symbol` no longer occurs;
- a field is missing, empty or unknown, or a word is outside the vocabulary above;
- a `filed` record names no ref, a ref has an unknown shape or state, or `retired_by` names a pin
  that `versions.env` and `tool-pins.env` lack;
- an evidence link names a missing page or heading;
- a group has no block, a block has no records, a group renders twice, or two records share an id;
- a generated table differs from what the records render.

The gate reads records through `patch_records.py` and takes the `upstream` vocabulary from the
staleness job, so the gate registry counts both files as the gate's own. Tests:
`linux/scripts/tests/test-patch-register.sh`, with {derived:family:patch-register} mutants
(`patch-register.*`). The staleness job's are `patch-register.staleness-*`, run by its own suite.

What it does not cover:

- An inline edit is only as complete as the records. The gate cannot see a `sed` in a build script
  or a regex edit in a `Build-*.ps1` that nobody recorded; review adds those.
- A line range inside the file can still point at moved code. Only `::Symbol` anchors follow it.
- It does not ask upstream. A stored state goes stale when an issue closes or a pull request merges.
- It does not prove a verdict right, only that each record carries one.

## The nightly staleness job

The gate cannot see upstream move. `docs/scripts/upstream_staleness.py` can: it reads every record,
asks `gh api` for each GitHub ref, and compares the live state with the stored `upstream`. A pull
request reads as `merged`, `draft`, `open` or `closed`, an issue as `open` or `closed`, and a ref
upstream does not know as `missing`. Each ref is looked up once, however many records cite it.

The `upstream-staleness` job of the nightly workflow runs it every night, whether `develop` moved
or not. It keeps one hub issue, titled "Patch register: upstream states drifted", listing each
drifted record with both states. It opens the issue, updates its body, or closes it once every ref
matches again. It writes nothing outside the hub; upstream sees only GET requests.

```sh
python3 docs/scripts/upstream_staleness.py --dry-run
```

`--dry-run` prints the report and writes nothing. A failed lookup is listed and fails the job, so a
broken token never reads as "nothing drifted". Refs outside GitHub are counted, not checked: GitLab,
the FFmpeg forge, mailing lists and forums. A person checks those at the bump.

Tests: `linux/scripts/tests/test-upstream-staleness.sh` runs it against a fake `gh`; its mutants
are the gate's `patch-register.staleness-*` ([the gate](#the-gate-patch-register)).

## Before filing anything

Filing a defect upstream fixed weeks earlier costs a maintainer a triage cycle. Run these checks
before every submission, and file nothing without the owner's word:

```sh
# 1. Is the defect still on the branch you target? Check the development branch and every active
#    release branch, not only the pinned tag. We build OpenCV 5, so an OpenCV fix targets 5.x.
curl -fsSL https://raw.githubusercontent.com/<org>/<repo>/<branch>/<path>

# 2. Has somebody already sent it? Search for the symbol the fix touches, not only the file.
gh search prs --repo <org>/<repo> --state open '<symbol>'
gh api "repos/<org>/<repo>/commits?path=<file>&sha=<branch>"
#    GStreamer and cerbero live on GitLab, which gh cannot see:
curl -fsSL "https://gitlab.freedesktop.org/api/v4/projects/gstreamer%2Fgstreamer/merge_requests?state=opened&search=<term>"

# 3. Does the patch still apply? Re-diff it against the branch you target.
git apply --check -p1 --ignore-whitespace <the .patch>
```

A symbol search once found that two prepared ORT submissions duplicated someone else's open pull
request, which a file-name search had missed. If the defect is already fixed, the record becomes
`fixed-upstream` and the action is a version bump. `windows/scripts/tests/Test-PatchesApplyClean.ps1`
runs step 3 for every static Windows patch without a container rebuild.

The accounts: GCC Bugzilla and `gcc-patches@`, GitHub, `gitlab.freedesktop.org` for GStreamer and
cerbero, the libcamera mailing list, Arm's Gerrit, and Hailo's forum.
