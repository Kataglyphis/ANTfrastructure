# WM29 owner-review packet — not submission text

## Owner gate

This is a diff and factual review checklist, not text to paste into GStreamer.
GStreamer's `AGENTS.md` prohibits automated GitLab posting and AI-written commit
or MR descriptions. The owner must understand and explain the flow-error path,
write the submission text personally, and handle maintainer interaction. No
upstream post has been made.

## Target and patch

| Item | Value |
|---|---|
| Upstream | `gstreamer/gst-plugins-rs` on GitLab |
| Development base checked | `main` at `6bcc343ad4a5f134878ac633742ea86f5b43535c` |
| Repository pin checked | `gstreamer-1.29.2` at `2859bf0fa0097651193ea4b80532d7ffe46b11e9` |
| Diff | [`0001-gst-plugins-rs-basedepay-push-error.patch`](0001-gst-plugins-rs-basedepay-push-error.patch) |
| Intended target | Owner-selected current `main`; rebase and recheck before submission |

## Facts to review

- `RtpBaseDepay2` logs a failed downstream buffer push and then continues toward
  `Ok(gst::FlowSuccess::Ok)`. The diff returns the original `Err(err)` instead.
- `RtpBasePay2` returns the error at the same point (`net/rtp/src/basepay/imp.rs`). The C class
  `GstRTPBaseDepayload` returns its push result too, and the callers already handle an `Err`.
- The regression test makes the harness peer answer a later push with EOS and
  checks that the depayloader returns `Err(gst::FlowError::Eos)` to its caller.
- The diff touches only `net/rtp/src/basedepay/imp.rs` and
  `net/rtp/src/vp8/tests.rs`. It contains no WM28 incomplete-frame recovery and
  no WM50 keyframe-wait/request policy.
- Returning every downstream flow error can affect caller behavior beyond EOS.
  The owner and maintainers should review that general contract, not only the
  local loopback symptom.

## Evidence recorded

- The tracked diff matches the tested candidate byte-for-byte, applies to both
  named bases, and passes `rustfmt --edition 2024 --check`.
- On both bases, the test-only control fails the final downstream-EOS assertion;
  the full diff passes the targeted test.
- On `gstreamer-1.29.2`, the complete lib suite passes: 191 passed, 0 failed,
  2 ignored. The clean pin baseline is 190 passed, 0 failed, 2 ignored.
- On current `main`, the full lib run has 428 passes and four failures. The
  unpatched baseline has 427 passes and exactly the same four failures:
  `mp4a::tests::mp4a_fragmented`, `mp4a::tests::mp4a_one_frame_per_packet`,
  `mp4g::tests::aac_hbr_fragmented`, and
  `mp4g::tests::aac_hbr_not_fragmented`. No additional failure appears with this
  diff.
- Receipts: `logs/upstream-packets-20261227/all-packets-probe-v2.log` and
  `gst-clean-baseline-probe-v2.log`, using image digest
  `cef765e88c318a242fb2a326f05506d479b9361cbfbe5b156d79e670bfcdbb94`.
- Read-only searches covered open, closed and merged MRs, plus open and closed
  issues. They returned 43 unique matches for `basedepay`, `FlowError`,
  `Failed pushing buffers`, `downstream EOS`, and `RtpBaseDepay2`. Review covered
  43/43 matches, including fetched diffs and MR !3455's complete 20-file
  inventory; none is equivalent or likely equivalent. Receipts are under
  `logs/upstream-packets-20261227/duplicate-pr-issue-audit/`, especially
  `gst-search.log`, `gst-wm29-match-inventory.json`, and `gst-followups/`.
- Issue #560 concerns legacy `rtpav1depay`. The matching MRs concern segment
  gating, timestamps, other elements, or new RED/ULPFEC modules. They do not
  propagate this `src_pad.push()` error.
- GitLab notes endpoints returned HTTP 401, so comments remain unreviewed. See
  `gst-followups/notes-auth-probe.txt` and `issue-notes-auth-probe.txt`. This is
  a discussion-coverage limitation, not proof that no related comment exists.

## Not established

- Current `main` does not have a green full-suite receipt: the four clean-baseline
  PTS failures remain. This packet does not fix or reclassify those failures.
- The unit test proves EOS propagation through this depayloader path. It does not
  prove the earlier complete VP8 loopback, decodebin3 multiqueue behavior, or
  application-level stream recovery.
- No maintainer has reviewed whether all flow errors should be returned at this
  point or whether any caller needs separate treatment.

## Manual owner recipe

1. Read GStreamer's current `AGENTS.md` and contribution rules. Confirm that you
   can explain the push/error path, why the state borrow is already released,
   and what the EOS harness assertion proves and does not prove.
2. In a fresh clone, choose the current target, apply and inspect the diff, rerun
   duplicate searches and formatting, and obtain a clean current-target full-suite
   run. Review the effect on every downstream flow error, not only EOS.
3. Write the commit message and MR description yourself, without AI-generated
   text. Submit and discuss the change personally only after reviewing the new
   evidence and the general flow-control contract.
