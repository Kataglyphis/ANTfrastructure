# 2027-01-02 — A new cargo tool no longer empties the Rust caches

- sccache counts every `CARGO_*` variable into the key of a Rust object, and our scripts export `versions.env` with pins
  such as `CARGO_C_VERSION`. Its step from 0.10.28 to 0.10.29 made all 1,176 Rust objects of OmniAccelerANT miss, and its
  next two pull requests took 75 and 86 minutes instead of 34. `sccache-launcher.sh` takes these pins out of the environment.
- Every Rust cache misses once more when a repository moves to this commit.
