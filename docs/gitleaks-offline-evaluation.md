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
| riscv64 | None. Upstream publishes no riscv64 build. | Refused before any download. |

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
- No image was built or pulled.

## Findings

1. The contract said the riscv64 secret scan "still bootstraps online". It does not. The gate has no riscv64 asset, so it refuses online and offline alike. The contract line is corrected.
2. Several comments in `linux/scripts/01-core/tool-pins.env` say that no image installs the tool. The torch stage installs shellcheck on every arch, and gitleaks and hadolint on amd64 and arm64. Those comments are not changed here. Their owner should decide the wording.

## Still open

- The secret-scan gate with networking off, on amd64 and arm64. Proving it needs an image that carries the binary.
- Whether the image behind the backlog's observation carries gitleaks. That digest is not pulled here.

## Owner question: riscv64

The riscv64 image has no secret scan today. Three options close the gap.

1. Leave riscv64 without the scan. Consumers run it on amd64 and arm64.
2. Build gitleaks from source in the riscv64 stage. The build time is not measured.
3. Pin a riscv64 build from a source the owner trusts. No upstream publishes one, so its SHA256 rests on that source alone.

This page makes no choice between them.
