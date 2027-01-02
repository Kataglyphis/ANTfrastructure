# 2027-01-02 — Test shares that take equally long, and shaders that compile side by side

- `ctest-run.sh --share K/N` splits a suite by the seconds in `scripts/nightly-tests.txt`. BeschleunigerBallett ran every
  second test in each of two jobs, and one job had 147 minutes of tests, the other 65.
- With `--jobs`, a fresh build tree starts its slowest tests first.
- `slang-compile.sh` runs one `slangc` a core. It compiled 300 entry points one after another, for three minutes of every
  build. `SLANG_COMPILE_JOBS` sets another number. The log keeps the manifest's order.
