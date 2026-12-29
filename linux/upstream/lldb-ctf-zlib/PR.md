# lldb: link zlib into the CTF symbol file plugin

| | |
|---|---|
| Target | `llvm/llvm-project` `main`; filed, see [the index](../README.md) |
| Base | `9db3dfde0781`, 2026-12-28 |
| Patch | [`0001-lldb-ctf-zlib.patch`](0001-lldb-ctf-zlib.patch), a plain diff |
| Gates | the owner writes the commit message and the description, and says that a tool helped |

Facts for the text:

- `SymbolFileCTF.cpp` includes `<zlib.h>` under `LLVM_ENABLE_ZLIB`, but its `CMakeLists.txt` does not name `ZLIB::ZLIB`.
- The plugin gets zlib's include path only through static LLVM libraries. With `LLVM_LINK_LLVM_DYLIB=ON` it gets none,
  and a zlib outside the compiler's default path is not found: `fatal error: zlib.h: No such file or directory`.
- `Plugins/Process/gdb-remote/CMakeLists.txt` already does what the diff does here.

## Checked

`main` at the base commit, x86-64 Linux, `clang;lldb`, zlib in its own directory:

| Build | zlib's include path | `SymbolFileCTF.cpp` |
|---|---|---|
| static LLVM libraries | present | compiles |
| `LLVM_LINK_LLVM_DYLIB=ON` | missing; `GDBRemoteCommunication.cpp` has it | fails |
| the same with the diff | present | compiles |

- The default `zlib.h` was replaced by one with an `#error`, so the test shows which header the compiler takes.
- Not checked: the finished `liblldb` and a CTF file read with it.
- No pull request found for it (GitHub search, `SymbolFileCTF zlib`).

After the release that has it: drop `llvm_cross_stage_zlib_headers` (28 and 163).
