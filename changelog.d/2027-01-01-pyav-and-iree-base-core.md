# 2027-01-01 — The image has PyAV and iree-base-core again

- PyAV builds from its PyPI sdist with a pinned checksum, as on Windows: since 19.1 the Git tag lacks the generated
  Cython sources. Its library is no longer empty: lld dropped the code that GCC had left in link-time form. A PyAV that does not build now stops the media stage; before, only the final gate saw it, hours later
  ([docs](../docs/pyav.md)).
- The amd64 image ships `iree-base-core`, the pure-Python package IREE's compiler requires since 3.15.
