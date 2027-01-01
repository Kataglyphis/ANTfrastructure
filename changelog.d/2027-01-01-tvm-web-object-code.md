# 2027-01-01 — TVM's web models link again

- `compile-tvm-web.py` failed in the new image with `Invalid record`, and the image gate stopped the release. TVM handed its
  code to Emscripten as bitcode, and Emscripten's clang is older than the LLVM inside TVM. TVM now writes object code.
