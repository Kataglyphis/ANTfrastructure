# WM28 owner-review packet — not submission text

## Owner gate

This is a diff and factual review checklist, not text to paste into GStreamer.
GStreamer's `AGENTS.md` prohibits automated GitLab posting and AI-written commit
or MR descriptions. The owner must understand and explain the recovery policy,
write the submission text personally, and handle maintainer interaction. No
upstream post has been made.

## Target and patch

| Item | Value |
|---|---|
| Upstream | `gstreamer/gst-plugins-rs` on GitLab |
| Development base checked | `main` at `6bcc343ad4a5f134878ac633742ea86f5b43535c` |
| Repository pin checked | `gstreamer-1.29.2` at `2859bf0fa0097651193ea4b80532d7ffe46b11e9` |
| Diff | [`0001-gst-plugins-rs-vp8-incomplete-frame.patch`](0001-gst-plugins-rs-vp8-incomplete-frame.patch) |
| Intended target | Owner-selected current `main`; rebase and recheck before submission |

## Facts to review

- The VP8 depayloader currently asserts when a new frame starts while
  `pending_frame` is nonempty. The diff logs a warning and clears that incomplete
  frame before starting the new one.
- The regression test pushes an unfinished keyframe and then a complete new
  keyframe. It checks that the second frame reaches the harness with the expected
  40-byte payload.
- The diff touches only `net/rtp/src/vp8/depay/imp.rs` and
  `net/rtp/src/vp8/tests.rs`. It contains no keyframe-wait/request policy and no
  basedepay flow-error change. WM50 and WM29 are independent records.
- Dropping and continuing is a recovery-policy choice, not the only possible
  response to an incomplete frame. Maintainer review of that choice is still
  required.

## Evidence recorded

- The tracked diff matches the tested candidate byte-for-byte, applies to both
  named bases, and passes `rustfmt --edition 2024 --check`.
- On current `main`, the test-only control panics at
  `assert!(state.pending_frame.is_empty())`; the full diff passes the targeted
  test. The full lib run has 428 passes and four failures. The unpatched `main`
  baseline has 427 passes and the same four failures:
  `mp4a::tests::mp4a_fragmented`, `mp4a::tests::mp4a_one_frame_per_packet`,
  `mp4g::tests::aac_hbr_fragmented`, and
  `mp4g::tests::aac_hbr_not_fragmented`. All four are MP4A/MP4G PTS assertions;
  no additional failure appears with this diff.
- On `gstreamer-1.29.2`, the test-only control fails for the intended assertion,
  the full diff passes the targeted test, and the complete lib suite passes:
  191 passed, 0 failed, 2 ignored. The clean pin baseline is 190 passed, 0
  failed, 2 ignored.
- Receipts: `logs/upstream-packets-20261227/all-packets-probe-v2.log` and
  `gst-clean-baseline-probe-v2.log`, using image digest
  `cef765e88c318a242fb2a326f05506d479b9361cbfbe5b156d79e670bfcdbb94`.
- Read-only searches covered open, closed and merged MRs, plus open and closed
  issues. They returned five unique matches for `pending_frame`, `rtpvp8depay2`,
  `incomplete frame`, and `VP8 panic`. Review covered 5/5 matches, including
  fetched diffs; none is equivalent or likely equivalent. Receipts are under
  `logs/upstream-packets-20261227/duplicate-pr-issue-audit/`, especially
  `gst-search.log`, `gst-wm28-match-inventory.json`, and `gst-followups/`.
- The matches concern fmp4mux, webrtcsink, aws-lc-sys, or OpenGL. They do not
  change VP8 incomplete-frame recovery.
- GitLab notes endpoints returned HTTP 401, so comments remain unreviewed. See
  `gst-followups/notes-auth-probe.txt` and `issue-notes-auth-probe.txt`. This is
  a discussion-coverage limitation, not proof that no related comment exists.

## Not established

- Current `main` does not have a green full-suite receipt: the four clean-baseline
  PTS failures remain. This packet does not fix or reclassify those failures.
- No network fuzzing, loopback smoke test, or runtime proof connects this panic
  repair to the earlier loss-stall symptom. Do not claim that symptom is fixed.
- The earlier local adversarial run proves WM28/WM50 test independence, not that
  either local patch is removable at the current pin.

## Manual owner recipe

1. Read GStreamer's current `AGENTS.md` and contribution rules. Confirm that you
   can explain why clearing the incomplete frame is the desired recovery policy
   and how the regression test distinguishes it from WM50.
2. In a fresh clone, choose the current target, apply and inspect the diff, rerun
   duplicate searches and formatting, and obtain a clean current-target full-suite
   run. Investigate the four baseline PTS failures separately rather than hiding
   them.
3. Write the commit message and MR description yourself, without AI-generated
   text. Submit and discuss the change personally only after reviewing the new
   evidence and the recovery-policy choice.
