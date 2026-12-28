# WH8 owner-review packet — not submission text

## Owner gate

This directory contains a diff and factual review notes, not text to paste into
Meson. Meson's `AGENTS.md` prohibits automated posting and AI-written commit or
PR descriptions. The owner must understand and explain the change, write the
submission text personally, and handle all maintainer interaction. No upstream
post has been made.

## Target and patch

| Item | Value |
|---|---|
| Upstream | `mesonbuild/meson` |
| Development base checked | `master` at `0b86e8fc56c2b94aaec76f910da58b4e8909353b` |
| Repository pin checked | tag `1.13.1` at `e23266bd72b9b7e722ca0af59d6b6bd05e9177af` (`PY_MESON_VERSION=1.13.1`) |
| Diff | [`0001-meson-clang-cl-compiler-cache.patch`](0001-meson-clang-cl-compiler-cache.patch) |
| Intended target | Owner-selected current `master`; rebase and recheck before submission |

## Facts to review

- `ClangClCCompiler` and `ClangClCPPCompiler` currently pass an empty launcher
  list to their base constructors. The diff passes the detected cache launcher
  instead, for both C and C++.
- The clang-cl detection branch currently calls `cls(compiler, ...)` without the
  cache prefix. The diff supplies that prefix and shares the existing MSVC
  ccache-version guard rather than duplicating it.
- The added unittest checks both language subtests. It requires the selected
  cache in `get_exelist()` and excludes it from `get_exelist(ccache=False)`.
- A source search found no other direct constructor call sites; detection uses
  the shared `cls(...)` path changed here. This is a static call-site check, not
  a full-suite result.

## Evidence recorded

- `git apply --check` passed on both named bases. The tracked diff matches the
  tested candidate byte-for-byte.
- Host targeted unittest: test-only controls failed both C and C++ subtests with
  `'ccache' not found in 'clang-cl'`; the full diff passed on both bases. Tools
  were clang-cl 22.1.3 and ccache 4.9.1; sccache was absent. Receipts:
  `logs/upstream-packets-20261227/wh8-main-test-only-red.log`,
  `wh8-pin-test-only-red.log`, `wh8-main-unittest.log`,
  `wh8-pin-unittest.log`, and `wh8-host-tools.log`.
- Container targeted unittest: test-only controls failed both subtests with
  `'sccache' not found in 'clang-cl'`; the full diff passed on both bases.
  Tools were clang-cl 23.1.7 and sccache 0.21.0 in image digest
  `cef765e88c318a242fb2a326f05506d479b9361cbfbe5b156d79e670bfcdbb94`.
  Receipt: `logs/upstream-packets-20261227/wh8-container-packet-probe.log`.
- Read-only all-state GitHub PR and issue searches returned 21 unique lexical
  matches. Review covered 21/21 matches, their retrieved comments, relevant
  diffs, and linked cache work. No exact equivalent request, fix, rejection, or
  deferral was found. Receipts are under
  `logs/upstream-packets-20261227/duplicate-pr-issue-audit/`, especially
  `meson-search.log`, `meson-wh8-match-inventory.json`, and `meson-followups/`.
- Open issue #10423 concerns automatic ccache for MSVC `cl.exe`. Closed issue
  #5428 and merged PR #9428 are broad sccache prior art. Issue #10029 and commit
  `c3ea8d5a` concern `/Z7` debug format. PR #9361 concerns wrapper-aware name
  detection. PR #11049 concerns genvslite. None carries this ClangCl launcher
  fix. Do not claim that WH8 fixes or duplicates those items.
- PR #10149 was closed without merging. Current `get_exelist(ccache=False)`,
  `exelist_no_ccache`, and sanity-check paths already avoid caches during
  compiler checks. This does not replace a real configure/compile measurement.
- The searches were lexical and bounded to the recorded audit time. Differently
  worded prior art is not categorically excluded. Large diffs were reviewed
  through parsed inventories and relevant hunks, not line-by-line in full.

## Not established

- The repository pins are clang-cl 23.1.8 and sccache 0.23.0. The available
  container images reported 23.1.7 and 0.21.0, so no pinned-tool receipt exists.
- No real project compile/cache-hit A/B or full `run_tests.py` run has completed.
  Meson's contributing guide requires full CI before submission.
- These tests prove compiler-launcher wiring only. They do not prove a cache hit,
  unchanged generated objects, or suitability of the design to maintainers.

## Manual owner recipe

1. Read Meson's current `AGENTS.md` and contributing guide. Confirm that you can
   explain the launcher flow, the ccache version guard, and the regression test
   without this packet.
2. In a fresh clone, choose the current target, apply the diff, inspect it, and
   rerun duplicate searches, apply checks, targeted tests, a real compile/cache
   A/B with the pinned tools, and the required full test run.
3. Write the commit message and PR description yourself, without AI-generated
   text. Submit and discuss the change personally only after reviewing the new
   evidence and deciding that the design is appropriate.
