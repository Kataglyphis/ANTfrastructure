<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# GCC header units

GCC 16 can import a prebuilt header unit in place of a textual `#include` in a C++23 module.
`linux/scripts/gcc_header_unit_launcher.py` sets that up with no source edits. It needs Linux.

## What it is

The launcher runs as `CMAKE_CXX_COMPILER_LAUNCHER`. For a module compile it builds each header in a map once per flag set. It then gives the compile a copy of its module mapper that names those headers. GCC turns each textual `#include` of a listed header into an import. Every other command runs unchanged.

## Why

A module interface that `#include`s `<vulkan/vulkan.hpp>` merges that header into every module it imports, transitively. Measured with GCC 16.2:

- The merge costs about 0.7 GB, plus 0.115 GB per imported module.
- A renderer module interface was killed at 6383 MB under a 6 GB cap.
- With header units it peaked at 2307 MB. Twelve of the 13 test units that import the renderer compiled at 2.0 to 2.4 GB.

## Use

1. Write the map as a JSON list. Each entry has exactly `name`, `path` and `kind`:

   ```json
   [{"name": "vulkan/vulkan.h", "path": "/opt/vulkan/include/vulkan/vulkan.h", "kind": "c++-system-header"}]
   ```

   `name` is the spelling in the header-unit compile. `path` is the absolute path GCC resolves for the textual include. `kind` is `c++-system-header` or `c++-user-header`. List a header after the headers it includes.

2. Call the CMake function after `enable_language(CXX)` and before the first target:

   ```cmake
   kataglyphis_enable_gcc_header_units(
     HEADER_MAP cmake/header-units.json
     DROP_DEFINE_PREFIXES RELATIVE_
     DROP_FLAG_PREFIXES -flto -fno-lto)
   ```

   It stops the configure when no C++ language is enabled yet, because the compiler is not known then. It does nothing unless the compiler is GNU. The function is listed in [cmake/README.md](../cmake/README.md).

3. Run the launcher by hand with the same options:

   ```text
   python3 linux/scripts/gcc_header_unit_launcher.py --root DIR --map FILE.json [--drop-define-prefix PREFIX]... [--drop-flag-prefix PREFIX]... [--drop-include-prefix DIR]... [--canonical-flag FROM=TO]... -- [LAUNCHER] g++ ARGS...
   ```

Give each value with `=`, as in `--drop-flag-prefix=-flto`: a value that starts with `-` reads as a flag otherwise. A `-D` macro whose name starts with a define prefix leaves the header-unit flags. A flag that starts with a flag prefix leaves them too, and so does an include directory (`-I`, `-isystem`, `-iquote` or `-idirafter`) that starts with an include prefix, such as the googletest directories of the test units. A canonical flag is replaced in the header-unit flags: `-fPIE=-fPIC` lets executables and libraries share units. The module compile keeps its own flags. Every option also leaves the key. Use them only for settings that no listed header depends on, such as per-target paths, `-flto`, or a test framework's include directories.

The root holds `<key>/built.txt`, one `<header> <gcm>` line per unit, and `<key>/headers.txt`, the map and each header's SHA-256 when the units were built. It also holds `rss.log`, with one line per module compile: peak MB, exit code and source name.

## Pitfalls

- The map `path` must be the path GCC resolves. A symlink or another spelling matches nothing, and the include merges again with no error. Check `rss.log` after a change.
- Every TU that includes a mapped header needs one flag set, apart from dropped macros, flags, include directories and canonical flags. Otherwise GCC reports `has CRC mismatch` on import.
- A flag prefix drops every flag it starts: `-flto` also drops `-flto=auto`. Name flags in full. A broad prefix such as `-f` drops flags that the headers may need.
- Header units compile with `-w`. The project's `-Werror` must not fail on SDK headers. The module and TU compiles keep their own warnings.
- A unit compiles with only the units listed before it, so list a header after the headers it includes.
- A change of the map or of a listed header rebuilds the units. A change in a file that a listed header includes does not: remove the root.
- The root and the header paths must not contain whitespace. The mapper file is whitespace-separated.
- A header with an implementation section, such as VMA with `VMA_IMPLEMENTATION`, must not be in the map. A header unit carries no implementation: the importing TU compiles none of its functions, and the link fails with undefined references. Compile the implementation in a target without module scanning.
- The macros of a header unit reach the textual code around them in the importing TU. GCC 16.2 then reports the SDK's C-style casts as `-Werror=old-style-cast` where that code expands them, as in VMA's implementation. The declarations compile clean.
- A waiter on another build's lock gives up after four hours.

## What it does not do

- Clang. A clang command passes through unchanged, and the CMake function does nothing for it.
- Cross-prefixed compilers such as `x86_64-linux-gnu-g++`. They do not match and run unchanged.
- Link anything. The header-unit objects stay in the root.
- Share units between roots, or lock across roots.
- Run on Windows: it needs `wait4`.
