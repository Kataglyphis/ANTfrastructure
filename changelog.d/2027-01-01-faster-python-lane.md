# 2027-01-01 — The Python lane uses every core and keeps its compiler cache

- `kataglyphis_wheel.py` builds a wheel's Cython modules side by side. OrchestrANT's 116 modules took 173 s per wheel on
  GitHub, twice per run, with one core busy. Here 4 at once took 33 s instead of 107 s. A consumer gets it with its next
  hub pin and the copy in `build_support/`.
- `python-ci-linux.yml` has a `compiler-cache-key`, and `ci_tests.sh` compiles its syncs through the cache when
  `PYTHON_BUILD_COMPILER_CACHE=on` ([how](../docs/python-lane-speed.md#a-compiler-cache-between-runs)).
- A project with `pytest-xdist` is tested on up to 8 workers. OrchestrANT's suite took 75 s on 4 instead of 151 s.
- The `.deb` packages use gzip level 6, as the `.tar.gz` always did. Level 9 took more than twice as long for about 3 %
  less.
