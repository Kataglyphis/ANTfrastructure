<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Delegated one-shot image reclamation

[The recurring delegated maintenance](windows-stevedore-and-docker.md#delegated-maintenance-and-new-hosts)
needs no per-tag approval after installation. An exceptional one-shot plan is different. It names
exact reviewed image identities and needs a separate Apply approval. This page owns that exception.

## One-shot invariants

- The owner reviews every identity and every Apply in that turn. Apply needs an elevated Owner
  PowerShell 7. Owner is a role, not a separate SID.
- A plan selects only exact `Tag + Manifest + Config` tuples. Tag comparison ignores only a leading
  `docker.io/`. Removal keeps the raw inventory tag.
- An absent tag skips. Changed IDs, duplicate normalized matches and kept-container references
  refuse the run. Only stopped disposable referrers join the plan and are removed before the images.
- The plan never widens the [recurring selector](windows-stevedore-and-docker.md#what-stays-protected).
  Final, parent, merged and unrelated tags remain protected unless their exact reviewed tuple is in
  the plan.
- A plan registers the conditional `ReclaimBuildStorageOneShot` task. Its reader ACE is GR without
  TASK_EXECUTE. Recurring tasks keep GRGX. Only the one-shot worker may run the first ladder step.
- The recurring client and worker refuse an installed plan with `-RecurringOnly`, including a direct
  Scheduler start. The automatic build disk gate uses this switch. Clear a completed plan before builds.
- One preview authorizes one Apply. The worker revalidates and consumes the approval and preview under
  the maintenance lock. Latest-receipt publication shares that lock.
- Schema 3 refuses older manifests and any missing, malformed, changed or manifest-disagreeing payload
  before inventory or removal. Fixed actions, files and tag selectors never come from a writable checkout.

## Plan and installation

A plan is JSON schema 1 with a nonempty `images` array. Each entry carries `tag`, `manifest` and
`config`. Manifest and config are full `sha256:` IDs. The installer refuses malformed IDs, duplicate
tags or normalized aliases and more than 64 entries.

```json
{
  "schema": 1,
  "images": [
    {
      "tag": "local/kataglyphis:bk-windows-media-core-onnx-nvidia",
      "manifest": "sha256:REVIEWED_MANIFEST_ID",
      "config": "sha256:REVIEWED_CONFIG_ID"
    }
  ]
}
```

Preview the exact installation in an ordinary shell, then apply the reviewed bundle once from
Administrator PowerShell 7:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Install-StevedoreMaintenance.ps1 -Replace -OneShotPlanPath .\logs\one-shot-images.json
pwsh -NoProfile -File .\windows\scripts\host\Install-StevedoreMaintenance.ps1 -Apply -Replace -OneShotPlanPath .\logs\one-shot-images.json -ExpectedBundleSha256 YOUR_REVIEWED_BUNDLE_SHA256
```

Use the `bundle_sha256` returned by the preview as `YOUR_REVIEWED_BUNDLE_SHA256`. The installer hashes
the plan into the source bundle. It installs protected `one-shot-images.json` and records the same
identities in schema-3 `installed.json`. Every worker start rechecks both hashes and their agreement.
`-Replace` archives an idle earlier installation before the upgrade.

Clear a completed plan with the same elevated installer but without `-OneShotPlanPath`:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Install-StevedoreMaintenance.ps1 -Apply -Replace -ExpectedBundleSha256 YOUR_REVIEWED_BUNDLE_SHA256
```

This returns the host to recurring-only cleanup and removes the conditional third task. A later image
that reuses a pinned tag with new IDs otherwise refuses the run.

## Preview and Apply

Start with the ordinary read-only preview. It lists the exact selected identities, the projected
ladder and `run_id`. A report-only preview carries no one-shot approval hash.

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1
```

Review the identities and receipt. Then copy `run_id` into `-OneShotPreviewRunId` and
`one_shot_preview_approval_sha256` into `-OneShotApprovalSha256`. Run Apply separately from an
elevated Owner PowerShell 7:

```pwsh
pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1 -Apply `
  -OneShotApprovalSha256 YOUR_REVIEWED_PREVIEW_APPROVAL_SHA256 `
  -OneShotPreviewRunId YOUR_REVIEWED_RUN_ID -WaitSeconds 1800
```

The canonical `one_shot_approval_sha256` stays fixed in the conditional task action. The Apply hash is
instead specific to the reviewed preview and its run ID. A missing, malformed or different value
refuses the client before startup.

An Apply needs a completed `latest-preview.json` with `state=preview`, `report_only=true`,
`raw_exit=0`, the same canonical hash and the approved run ID. Its start must not predate the plan
installation. Before `task.Run`, the elevated client writes protected
`logs\one-shot-approval-<run_id>.json`. It seals both hashes, the run ID and the raw preview file's
SHA256. The artifact must postdate the preview and installation. Its lifetime is ten minutes; the
worker rejects a longer lifetime. The ordinary reader cannot replace it.

The worker requires this artifact even for an elevated direct Scheduler start. Under the maintenance
lock it revalidates both files. It moves the artifact to `owner-approval.json` and the preview to
`approval-preview.json` in the run directory. It records the approved hash, run ID and
`one_shot_approval_consumed=true`. A consumed artifact cannot authorize another Apply. A retry needs
a new preview and a new elevated approval. An unconsumed valid artifact is reused idempotently;
expiry or substitution refuses the run.

## Selection and receipts

The one-shot step precedes the [recurring ladder](windows-stevedore-and-docker.md#the-reclaim-ladder).
Missing pinned tags skip idempotently. Only disposable referrers of a selected image join its plan;
unrelated disposable containers stay for leftovers. Kept references refuse the run. An applied
one-shot refreshes the husk list so leftovers see the new state. Every later step replans from fresh
storage.

Each run directory holds the transcript, native output, snapshots and `result.json`. A consumed
one-shot also holds `owner-approval.json` and `approval-preview.json`. Accept a result only for the
returned task-instance GUID. Its run must start after submission. Both raw exits must be zero, and
preservation must be verified. Exit 2 from the client means submitted but not finished; read `-Status`
and never submit a second run.

Accept a new host with a real non-elevated preview and recurring Apply. Accept a one-shot only with a
refused non-admin direct start and a separately approved elevated Apply. Keep both consumed receipts.
The tests use fake daemons and tasks; they do not prove another machine's ACLs, UAC or reclaimed bytes.

Revocation uses the [recurring maintenance runbook](windows-stevedore-and-docker.md#revocation). It
unregisters two tasks, or three while a plan is installed, and archives the protected directory. It
touches no container, image or store.
