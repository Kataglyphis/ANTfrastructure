# `:latest-slim`: the image for lanes that need no toolchain

`:latest` is about 38 GB unpacked, and a pull needs about twice that on disk. A hosted
`ubuntu-26.04` runner has 72 GB, so a docs or pure-Python job that pulls it can run out of disk.
`:latest-slim` carries only what such a lane runs.

## What it is

- Ubuntu at the chain's `UBUNTU_VERSION` and `UBUNTU_DIGEST`.
- The image's own CPython (`PYTHON_VERSION`, GIL build) at `/opt/python`, staged by
  `python-relocate.py`, as an app bundle stages it ([`python-app-bundles.md`](python-app-bundles.md#the-relocated-image-cpython)).
- `uv` and `uvx`, the same files as in `:latest`.
- `git`, `curl`, `make`, `unzip`, `xz-utils` and CA certificates from the distro.
- The user `kataglyphis` (uid 1001), `WORKDIR` and `VOLUME` `/workspace`, as in `:latest`.

It has no compiler, no Rust, no Flutter, no Node, no Chrome, no GPU stack and no `/opt/venv`.
A rustdoc, dartdoc or browser lane stays on `:latest`; Flutter stays out by owner decision.

## How it is built

`linux/scripts/build-slim-image.sh` (`build-addon-image.sh --addon slim`) pins the published `:latest` index by digest and builds
`linux/Dockerfile.slim` once per arch, from that arch's child of the index.

1. The `source` stage runs in that child. `python-relocate.py stage` and `check` copy and prove the
   CPython. `slim-closure.py` runs `ldd` over every ELF of the copy and of `uv`. It lists the package
   of each distro library, and copies each library under `/opt` or `/usr/local` into
   `/opt/python/lib`. A library that is not found, or that no package owns, fails the build.
2. The `slim` stage installs that package list on a fresh Ubuntu. It copies the tree, and puts
   `/opt/python/lib` first in `ld.so.conf` (`000-kataglyphis-python.conf`).
3. The `slim-smoke` target must pass before the `slim` target is tagged.

Each per-arch image records its parent digest (`org.kataglyphis.parent-digest`). `--push` pushes
each arch and then the `:latest-slim` index. It refuses an index that would lose an arch the published
one carries.

In the chain it is opt-in: `CROSS_SLIM_IMAGE=1` runs the script with `--push` after the
manifest lane promoted `:latest`. A variant chain and a `--no-push` chain skip it.

## The contract

The `slim-smoke` gate (`06-packaging/smoke-slim-image.sh`) checks each row as uid 1001. The gate fails
when any row fails or when no row ran.

| Row | Promise |
|---|---|
| `runtime-user` | runs as uid 1001 |
| `python-pin` | `python3` is `PYTHON_VERSION` |
| `python-prefix` | its `sys.base_prefix` is `/opt/python` |
| `python-modules` | `ssl` (with CA certificates), `sqlite3`, `ctypes`, `zlib`, `lzma`, `bz2`, `decimal`, `hashlib`, `uuid` and `venv` import |
| `uv-pin` | `uv` is `UV_VERSION` |
| `uv-venv` | `uv venv` makes a working venv offline |
| `ldd-closure` | no ELF under `/opt/python`, and not `uv`, misses a library |
| `workspace-writable` | `/workspace` takes a new file |
| `no-toolchain` | no `gcc`, `cc`, `c++`, `clang`, `rustc`, `cargo` or `nvcc` on `PATH` |
| `git` | `git` runs |

`tests/test-slim-image.sh` drives the closure tool and the smoke against stubs.

## Tag

`:latest-slim` is one index for every arch, `:latest-slim-<arch>` the per-arch images. `slim`
fills the variant slot, so the tags parse like `:latest-nvidia`. Unlike a GPU variant it adds
nothing: it is a subset of `:latest`, built only from the published `:latest`
([`overview.md` § Tag naming](overview.md#tag-naming)).

## Not yet

- A local amd64 build is 192 MB compressed and 808 MB unpacked; no chain has built it yet.
- No lane uses it. `verify_ci_image_refs.py` accepts only the canonical tags, so a lane switches
  after the first publish, together with a canonical key for it.
