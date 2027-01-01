# 2027-01-01 — The web engine gate passes on the new image

- `compile-tvm-web.py` failed in the new image with `Invalid record`, and the image gate stopped the release. TVM handed its
  code to Emscripten as bitcode, and Emscripten's clang is older than the LLVM inside TVM. TVM now writes object code.
- The gate found no relaxed SIMD in LiteRT's web modules, because `find` enters no link it was given and
  `litert-web/wasm` is one in the image. It follows that link now.
