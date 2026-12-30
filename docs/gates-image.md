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
- The gersemi venv from `quality/gersemi`.
- Ansible and ansible-lint in their own venv at `/opt/gates/ansible`, from `linux/ansible/requirements.lock`: the full
  `ansible` package with its collections, as on the fleet's control node. `ANSIBLE_PLAYBOOK` names its
  `ansible-playbook`, so a suite over real playbooks fails where that is missing and never skips. Both are
  GPL-3.0-or-later and run as separate programs. No other image carries them.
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
   at the same pin and through the same checksum as on a host. Ansible comes from its
   [lock](#the-ansible-lock) with `--require-hashes`, past the uv cache, because no gate installs it again.
2. The `gates-smoke` target must pass before the `gates` target is tagged.
3. The builder then runs `check-gates-image.sh` on the tagged image ([below](#the-in-image-gate-run)).

The wheels are hardlinked from the uv cache in the same layer, so the venv costs no second copy.

A bump of a lint pin in `tool-pins.env`, of `quality/uv.lock`, of `quality/gersemi/uv.lock` or of
`linux/ansible/requirements.lock` needs a new `:latest-gates`. `:latest` does not have to move for it.

### The Ansible lock

`linux/ansible/requirements.lock` pins every package behind `requirements.txt` and `requirements-lint.txt` there with its
hash. A version is written by hand only in those two files, and the control node still installs `requirements.txt`.
Renovate moves pin and lock together, three days after a release, and its lock file maintenance moves the packages behind
them; `renovate-local.sh` moves only what a new pin needs. By hand, change the pin and run the command in the lock's second
line in `linux/ansible`.

`check-playbooks.sh` uses the Ansible on `PATH` if it is at the pins. Otherwise it installs the lock into a temporary
venv, so a pull request that moves a pin is checked with the new release and not with the image's.

## The contract

The `gates-smoke` gate (`06-packaging/smoke-gates-image.sh`) checks each row as uid 1001. It reads
the pins from the `tool-pins.env` the build mounts. The gate fails when any row fails or when no
row ran.

| Row | Promise |
|---|---|
| `runtime-user` | runs as uid 1001 |
| `shellcheck-pin`, `actionlint-pin`, `hadolint-pin`, `gitleaks-pin`, `ruff-pin`, `ty-pin` | the tool is on `PATH` and reports its `tool-pins.env` version |
| `gersemi-pin` | `gersemi` is on `PATH` and reports the release `quality/gersemi` locks |
| `ansible-pin`, `ansible-lint-pin` | the tool is on `PATH` and reports the release `linux/ansible/requirements*.txt` pins |
| `ansible-playbook` | `ANSIBLE_PLAYBOOK` names the one on `PATH`, and it runs |
| `ansible-collections` | `ansible.posix`, `ansible.windows`, `community.general` and `community.windows` are found |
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
base. It skips `mutations` and `script-tests`, which are T2, and `cmake-presets` and
`powershell-lint`, which run PowerShell: without pwsh those gates run on the bare runner. A gate that needs a tool the image lacks then tries to download it
and fails. Only `pkg-names` degrades to a loud SKIP offline, by its own design.

After preflight the same offline copy runs `linux/ansible/scripts/check-playbooks.sh`: the syntax of every playbook,
ansible-lint, and the suites that run real playbooks.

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

A local amd64 build is 369 MB compressed and 1.36 GB unpacked. An engine that keeps both, as containerd does, needs
1.73 GB of disk; the slim parent is 192 MB and 808 MB on that count. Ansible is 46 MB compressed and 315 MB unpacked, most
of it the collections of the full package. Playwright's Python package, which the quality lock carries for the browser
suites, is 163 MB of the venv unpacked.

## Not yet

- The first publish, and its pull time on a hosted runner.
- No lane uses it. After the first publish the T1 jobs switch with `addon: gates`
  ([a CI lane in an add-on](addon-images.md#a-ci-lane-in-an-add-on)).
- `ansible.yml` still installs the lock on the bare runner. Once the tag is published:
  1. Add `prepare-linux-ci-host` with `addon: gates` after the checkout, and drop `setup-pinned-python`.
  2. Run `bash linux/ansible/scripts/check-playbooks.sh` through `run-in-linux-container` with `addon: gates`.
     Leave the promtool and amtool step on the runner: it starts containers of its own.
  3. It is done when that job is green, its log has no `installing requirements.lock` line, and no suite in it reports a skip.
- `linux/ansible/tests/test-backup-playbook.sh` stays a check by hand: it needs `age` and `rsync`, which the image lacks.
