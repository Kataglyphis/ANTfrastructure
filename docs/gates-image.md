# `:latest-gates`: the image for the T0 and T1 gates

The fast CI tier runs lint and policy gates, not builds. `:latest` carries every toolchain, and a
docs or gate job spends minutes pulling it. Today the hub's preflight job runs on the bare runner
instead and installs Python, uv and the lint tools on every run. `:latest-gates` carries only what
those gates call, so a gate job pulls one small image and downloads nothing else.

## What it is

- [`:latest-slim`](slim-image.md), unchanged: Ubuntu, the image's own CPython at `/opt/python`,
  `uv`, `git`, `curl`, `make`, `unzip` and `xz-utils`.
- `shellcheck`, `actionlint` and `hadolint` at their `tool-pins.env` pins, each checked against
  its sha256 there.
- `gitleaks` at `GITLEAKS_VERSION`, fetched and checked by the secret-scan gate's own bootstrap.
- The `quality` project's locked venv at `/opt/gates/venv`, first on `PATH`: `ruff`, `ty`,
  `pytest`, PyYAML, markdown-it-py, Sphinx and Playwright's Python package (no browser). Its
  `python3` is the slim CPython.
- The cmake-format venv from `quality/cmake-format`, patched for Python 3.15 as the
  `cmake-format` gate patches its own.
- `jq` from the distro.
- A uv cache at `/opt/gates/uv-cache` (`UV_CACHE_DIR`) that holds every wheel of `quality/uv.lock`,
  so `lint-python-types.sh`'s locked `uv sync` runs offline.

It has no `pwsh`, by owner decision: the suites that need it run on the bare runner. It has no
compiler, no Rust, no Node and no Chrome either; native and browser suites stay on `:latest` or the
bare runner.

## How it is built

`build-addon-image.sh --addon gates` pins the published `:latest-slim` index by digest and builds
`linux/Dockerfile.gates` once per arch, from that arch's child
([add-on builder](addon-images.md#how-it-is-built)).

1. The `gates` stage installs `jq` and runs `06-packaging/install-gates-tools.sh`. The installer
   calls the gates' own bootstraps: `lint_tool_ensure` for the three release binaries,
   `lint-secrets.sh` for gitleaks, `uv sync --locked` for both venvs, and one `uvx` run of ruff
   and ty at their pins, which `lint-python-types.sh` calls through `uvx`. A tool therefore comes in
   at the same pin and through the same checksum as on a host.
2. The `gates-smoke` target must pass before the `gates` target is tagged.
3. The builder then runs `check-gates-image.sh` on the tagged image ([below](#the-in-image-gate-run)).

The wheels are hardlinked from the uv cache in the same layer, so the venv costs no second copy.

A bump of a lint pin in `tool-pins.env`, of `quality/uv.lock` or of `quality/cmake-format/uv.lock`
needs a new `:latest-gates`. `:latest` does not have to move for it.

## The contract

The `gates-smoke` gate (`06-packaging/smoke-gates-image.sh`) checks each row as uid 1001. It reads
the pins from the `tool-pins.env` the build mounts. The gate fails when any row fails or when no
row ran.

| Row | Promise |
|---|---|
| `runtime-user` | runs as uid 1001 |
| `shellcheck-pin`, `actionlint-pin`, `hadolint-pin`, `gitleaks-pin`, `ruff-pin`, `ty-pin` | the tool is on `PATH` and reports its `tool-pins.env` version |
| `cmake-format` | `cmake-format` runs |
| `python-modules` | `python3` imports `markdown_it`, `pytest` and `yaml` |
| `jq`, `git` | they run |
| `uv-offline-sync` | `uv sync --locked` of the quality project succeeds with `UV_OFFLINE=1` |
| `no-pwsh` | no `pwsh` on `PATH` |
| `no-toolchain` | no `gcc`, `cc`, `c++`, `clang`, `rustc`, `cargo` or `nvcc` on `PATH` |

The slim and gates smokes share their row helpers (`smoke_row`, `smoke_rows_verdict`) in
`06-packaging/smoke-rows.sh`.

## The in-image gate run

The smoke proves that each tool is there. It cannot prove that the gates need nothing else.
`check-gates-image.sh [--platform P] <image>` runs `preflight.sh` inside the image with
`--network none` and `UV_OFFLINE=1`, over a fresh commit of the checkout's `HEAD` on an empty
base. It skips `mutations` and `script-tests`, which are T2, and `cmake-presets`, whose reader is
a PowerShell module: without pwsh that gate runs on the bare runner. A gate that needs a tool the image lacks then tries to download it
and fails. Only `pkg-names` degrades to a loud SKIP offline, by its own design.

The run uses `--user 0:0`: under rootless nerdctl, root in the container is the host user, the
only uid that can write the mounted copy.

`tests/test-gates-image.sh` drives the smoke on stubbed tools, the builder's plan and refusals,
and `check-gates-image.sh` on a stub nerdctl.

What these checks do not cover: that a gate's verdict inside the image equals its verdict on a
host. The in-image run is only as green as the commit it grades.

## Tag and arches

`:latest-gates` is one index, `:latest-gates-<arch>` the per-arch images. `gates` fills the
variant slot, as `slim` does ([tag naming](overview.md#tag-naming)).

The arches are amd64 and arm64. actionlint and gitleaks publish no riscv64 build, so the builder
refuses riscv64.

## Publishing

`CROSS_GATES_IMAGE=1` builds and pushes it in the chain, after the slim profile, once the
manifest lane has promoted `:latest`. It derives from the published `:latest-slim`, so it runs
after `CROSS_SLIM_IMAGE=1` in the same run. Both stay opt-in until their first publish.

## Size

A local amd64 build is 322 MB compressed and 1.36 GB unpacked; its slim parent is 192 MB and
808 MB. Playwright's Python package, which the quality lock carries for the browser suites, is
163 MB of the venv unpacked.

## Not yet

- The first publish, and its pull time on a hosted runner.
- No lane uses it. `verify_ci_image_refs.py` accepts only the canonical tags, so the T1 jobs switch
  after the first publish, together with a canonical key for it.
