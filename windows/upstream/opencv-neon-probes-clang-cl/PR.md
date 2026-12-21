# cmake/checks: accept clang-cl in the NEON dotprod and fp16 probes

| | |
|---|---|
| Target | `opencv/opencv` `5.x` — filed as the draft [opencv#31836](https://github.com/opencv/opencv/pull/31836) |
| Patch | [`0001-cmake-checks-accept-clang-cl-in-the-NEON-dotprod-and.patch`](0001-cmake-checks-accept-clang-cl-in-the-NEON-dotprod-and.patch) |
| Gates | no CLA/DCO · **title needs 🤖🤖🤖** if filed as an automated agent |
| Related | [#25052](https://github.com/opencv/opencv/issues/25052) |

The commit message is the description. This one re-opens a case that was
switched off deliberately, so it needs a maintainer to agree with the reasoning:
#25052 is about MSVC's `arm_neon.h`, and this only enables clang.

## Checked

- **Branch:** `5.x`, the version we build. The patch file here was cut on `4.x`; the draft carries the `5.x` one.
- Both probes compile and link with clang-cl targeting
  `aarch64-pc-windows-msvc` (LLVM 23.1.0), and NEON_DOTPROD/NEON_FP16 then show
  up in the dispatch list. Measured on 5.0.0; the probe sources are identical.
- **Not** verified with MSVC, which this leaves disabled.
- A plain aarch64 clang build is unaffected — `_M_ARM64` is not defined there.
- `cpu_neon_bf16.cpp` already enables its `_MSC_VER && _M_ARM64` branch; not
  touched.
- No open PR for it (`gh search prs`, `cpu_neon_dotprod`, 2026-09-02).
