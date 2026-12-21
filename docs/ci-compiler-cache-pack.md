<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Packing the compiler cache in CI

How a CI lane's sccache directory becomes smaller before GitHub stores it. A lane needs no input for
this: `compiler-cache-restore`, `compiler-cache-save` and `container-ci-windows.yml` call the action
`compiler-cache-pack`. For the caches themselves, see
[build-cache-tiers.md](build-cache-tiers.md#keeping-the-compiler-cache-across-ci-runs).

## Why

A repository has 10 GB of Actions cache. sccache compresses each object on its own, so `actions/cache`
finds nothing left to compress, and a part that ten objects share is stored ten times.

## What it does

1. Before the save, `pack.py` writes the directory as one zstd stream. The objects go in uncompressed, so
   zstd finds what they share, up to 1 GiB apart.
2. After the restore it compresses each object again and rebuilds its entry, with the old time stamp.
   sccache evicts by age, so a new time stamp would cost the wrong entries.
3. Every other file, such as cargo's, goes through unchanged.

Measured on four cores, with every entry compared afterwards:

| Cache | Entries | Stream | Pack | Unpack |
|---|---|---|---|---|
| OmniAccelerANT, Linux | 1,355 MB | 734 MB | 11 s | 15 s |
| OxidANT, Windows, a part | 600 MB | 376 MB | 8 s | 9 s |
| AccelerANTgine, Linux | 181 MB | 142 MB | 2 s | 3 s |
| BeschleunigerBallett, Linux | 1,887 MB | 1,747 MB | 14 s | 21 s |

A cache is worth this time: with one, AccelerANTgine's clang job fell from 25.1 to 14.4 min, and its four
builds from 14.7 to 3.9 min.

## What to know

- A stream above 80 % of the entries is thrown away, and the cache is saved as it is. Every restore would
  pay for the unpacking. C++20 module files are such a case.
- `SCCACHE_CACHE_SIZE` counts the entries, GitHub's quota counts the stream. A cap may therefore exceed
  the lane's share of the quota.
- The action never fails a job. Without Python 3.14, whose standard library has zstd, the cache is saved as
  it is. A stream that cannot be read leaves an empty cache and a warning, so the build starts cold.

## Tests

- `linux/scripts/tests/test-compiler-cache-pack.sh`: the round trip, damaged streams, and that all three
  callers unpack after the restore and pack before the save.
- `actions-selftest.yml`: eight compiles with a real sccache on a runner, which must all hit after a pack
  and an unpack.
