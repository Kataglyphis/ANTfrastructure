# 2027-01-02 — A cancelled run no longer costs the compiler cache

- `compiler-cache-save` deleted a key's old entry first and saved the new one after that. In a cancelled job the container
  builds on, the save failed, and both entries were gone: OmniAccelerANT's next Linux build would have taken about 75
  minutes instead of 30. A cancelled job now leaves the stored cache alone.
- `auto` also saves when a lane is started by hand on the default branch. Lanes that only run by hand never renewed their
  cache: OxidANT's arm64 build had no hit in 1,445 compiles.
