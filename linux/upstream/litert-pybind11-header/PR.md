# Fetch `pybind11_lib.h` for the CMake Python wheel

| | |
|---|---|
| Target | `google-ai-edge/LiteRT` `main`, as a GitHub PR |
| Base | `65252ed814`, 2026-12-18 |
| Patch | [`0001-Fetch-pybind11_lib.h-for-the-CMake-Python-wheel.patch`](0001-Fetch-pybind11_lib.h-for-the-CMake-Python-wheel.patch) |
| Gates | Google CLA |
| Status | posted as draft, [#13371](https://github.com/google-ai-edge/LiteRT/pull/13371); CLA signed |

The commit message is the description. Nothing to add.

## Checked

- Missing on `v2.5.0` and on `main` at the base.
- The header at `tensorflow/tensorflow@v2.21.0`, the tag the list fetches from, hashes to the value
  in `third_party/tensorflow_shim.bzl`.
- Our in-tree copy, `linux/scripts/patches/litert/002-tensorflow-headers-pybind11-lib.patch`, adds
  the same line. With it, the chain's `litert` target builds
  `ai_edge_litert-2.5.0-cp315-cp315-linux_x86_64.whl` on amd64.
- No issue or PR mentions `pybind11_lib` (`gh search`, 2026-12-18).
- Not checked: arm64, other Python versions, and whether any upstream CI job builds the CMake wheel.

## Submit

```sh
gh repo fork google-ai-edge/LiteRT --clone
cd LiteRT && git checkout -b cmake-pybind11-lib-header
git am /path/to/0001-*.patch
```

When upstream merges it and our `LITERT_VERSION` moves past it, delete patch 002.
