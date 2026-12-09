<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Offline gitleaks in the consumer images

This page answers one question. Can the secret-scan gate run with networking off, on each architecture of the Linux images? It records what the sources do and what one local check showed. It does not build or pull an image, and it installs nothing. The owner's answers are in [decisions.md](decisions.md).

## Answer by architecture

| Architecture | Gitleaks in the image | Gate with networking off |
|---|---|---|
| amd64 | Pinned, on `PATH` | Runs, once the image carries the binary. Not run on an image yet. |
| arm64 | Pinned, on `PATH` | Runs on the same condition. Not run on an image yet. |
| riscv64 | None. Upstream publishes no riscv64 build. | Refused before any download. A source build is the only route; see [riscv64](#riscv64). |

Two images fall outside this answer. `:latest-slim` takes CPython, `uv` and `uvx` from the published image, plus the distro packages they need, so it has no gitleaks (`linux/Dockerfile.slim`). No Windows image carries gitleaks. On a Git Bash host the gate downloads the Windows zip, so it needs network unless a copy is on `PATH`.

## How the gate picks a binary

`linux/scripts/lint-secrets.sh` takes the first case that applies.

1. Gitleaks is on `PATH`. The gate scans with it and downloads nothing.
2. Gitleaks is not on `PATH`, and the host has a pinned asset. The gate downloads it into the user's cache and checks its SHA256 first.
3. The host has no pinned asset. That is riscv64, and any arch without one. The gate stops before any download.

Before it reads any result, `run-lint-gates.sh` runs a self-test. An empty tree must scan clean, and a planted token must be reported. A failed bootstrap therefore stops the gate. It cannot pass as a clean scan.

## How the image gets the binary

The torch stage runs `linux/scripts/06-packaging/install-lint-tools.sh`. The [image contract](consumer-image-contract.md#shellcheck-and-hadolint) describes the install. The script fails unless the binary reports the pin and flags a planted token. On riscv64 it installs nothing and prints a note.

## What was checked here

- The 8.30.1 release (read through the GitHub API) has linux x64, linux arm64, armv6, armv7 and x32 assets. It has no riscv64 asset.
- The three SHA256 pins in `tool-pins.env` match the release's checksums file.
- `linux/scripts/tests/test-lint-tools.sh`, with fake binaries and no network: 42 assertions passed.
- A riscv64 simulation: a stub `uname` on `PATH` reported `riscv64`, and no gitleaks was on `PATH`. `lint-secrets.sh` exited 1 with "no pinned asset for riscv64", before any download.
- `linux/scripts/tests/test-secret-scan.sh` was not run. It needs a real gitleaks, and the gate would bootstrap one into the user's cache on this host.
- The v8.30.1 source archive, read without a build: `go.mod`, the Go files, `.goreleaser.yml` and the upstream `Dockerfile`.
- No image was built or pulled.

## Findings

1. The contract said the riscv64 secret scan "still bootstraps online". It does not. The gate has no riscv64 asset, so it refuses online and offline alike. The contract line is corrected.
2. Several comments in `linux/scripts/01-core/tool-pins.env` say that no image installs the tool. The torch stage installs shellcheck on every arch, and gitleaks and hadolint on amd64 and arm64. Those comments are not changed here. Their owner should decide the wording.

## Still open

- The secret-scan gate with networking off, on amd64 and arm64. Proving it needs an image that carries the binary.
- Whether the image behind the backlog's observation carries gitleaks. That digest is not pulled here.
- riscv64: the Go pin, the cgo check of the 16 direct dependencies, the build cost and a probe run on riscv64.

## riscv64

The owner decided that riscv64 belongs in this evaluation. The facts below come from upstream's release configuration, from the gitleaks source at the pinned tag and from the family's build definitions. Nothing was built.

### Upstream

- The 8.30.1 release has no riscv64 asset (see the checks above).
- The release configuration (`.goreleaser.yml` in the source) lists the arches amd64, 386, arm and arm64. riscv64 is not one of them.

Upstream therefore publishes no riscv64 binary, and there is no upstream riscv64 file to pin.

### The family

- `tool-pins.env` pins no riscv64 gitleaks asset, and the gate refuses riscv64 before any download.
- The Linux Dockerfiles and version pins name no Go toolchain. A source build would need a new Go pin first.
- The family already builds riscv64 tools on the amd64 host. The web-lane tools' cross path compiles them there ([the contract](consumer-image-contract.md#building-the-web-lane-tools-from-source)).

### What a source build needs

- The tag `v8.30.1` points to commit `83d9cd684c87d95d656c1458ef04895a7f1cbd8e`. That commit is the identity to pin.
- The module declares `go 1.24.11`, so the Go toolchain must be at least that version.
- The archive has no `vendor` directory, so the build downloads modules. That needs network in the build stage only. A consumer at run time needs none.
- None of the 214 Go files imports `"C"` or sets a `#cgo` directive. The 16 direct dependencies are not checked for cgo. That check needs a Go toolchain and `go list -deps`.
- Upstream's own Dockerfile builds with `CGO_ENABLED=0`.
- With `CGO_ENABLED=0`, a Go cross-build for riscv64 would need no QEMU for the compile. Its run check still needs QEMU or a riscv64 host.

### Verdict

- An offline gitleaks on riscv64 is not available today.
- One route can provide it: a source build at the pinned commit, with a Go pin, and the output's SHA256 pinned beside the other gitleaks pins. Nothing here built it, and its cost is not measured.
- The other route, no secret scan on riscv64, needs no new pins.

## Owner question: riscv64 route

1. Leave riscv64 without the scan. Consumers run it on amd64 and arm64.
2. Build gitleaks from source for riscv64, as described above.
3. Pin a riscv64 binary from another party. No upstream publishes one, and none is known here, so the trust basis would be that party alone.

This page makes no choice between them.
