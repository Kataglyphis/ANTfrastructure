<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The Python lane uses every core and keeps its cache

Four parts of `python-ci-linux.yml` and its drivers decide how long a Python app waits for its tests and packages.

## Cython modules build side by side

The shared `kataglyphis_wheel.py` builds one extension per CPU at once. setuptools alone builds them one after another.
`build_ext --parallel N` still sets another number.

| OrchestrANT's 116 modules, clang-cl, 2027-01-01 | Time |
|---|---|
| one at a time | 107 s |
| 4 at once, as on GitHub's runner | 33 s |
| 32 threads | 27 s, with Cython's own run |

On Windows the compiler is set to clang-cl once, before the threads start. Set in each extension, one thread would reset
it to `cl.exe` while another compiles.

## A compiler cache between runs

Two switches belong together:

1. The app's `ci_tests.sh` and `ci_packaging.sh` export `PYTHON_BUILD_COMPILER_CACHE=on`, `CC` and `CXX`
   ([the rules](python-ci.md#compiler-caching-during-packaging)). The test syncs then compile through the cache too, and
   pytest still sees the plain compilers.
2. The workflow names a `compiler-cache-key`. The lane restores `<key>-<arch>` before the tests and mounts it for the tests
   and the packaging. Without a key the cache ends with the container.

The lane saves on pushes and scheduled runs of the default branch. It may not delete old entries, so the caller runs
`compiler-cache-prune` in a job of its own ([why](build-cache-tiers.md#keeping-the-compiler-cache-across-ci-runs)).

What it can save, measured on OrchestrANT's Rust module: 140 s of 300 s are the dependencies, which the cache holds. The
other 160 s are the last crate with `lto = "fat"`, which every run optimises again.

## Tests on several workers

A project that lists `pytest-xdist` beside pytest gets one worker per CPU, 8 at most. `PYTEST_WORKERS` sets another number.
`pytest bench/` stays on one worker, because it measures time.

| OrchestrANT's suite, Windows, 32 threads, 2027-01-01 | Time |
|---|---|
| no workers | 151 s |
| 4 workers | 75 s |
| 8 workers | 39 s |
| 16 workers | 40 s |

Run a suite with `-n 4` a few times before you add the package. Tests that share a port or a file fail only there.

## Packages use gzip level 6

`dpkg-deb` packs with level 9 unless told otherwise. That took more than twice as long as level 6 for about 3 % less. The
`.tar.gz` always used 6. Both stay gzip, because an older `dpkg` reads nothing newer.
