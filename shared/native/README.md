<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The C++ headers

What the family's C++ programs share: small headers, each with its own namespace below
`antfrastructure`. [Shared tool configuration](../config/README.md#the-c-headers) says what each
one gives. The consumers build without exceptions, so a call that can fail returns nothing instead of
throwing.

The other files here serve the hub's own GPU probes. [`windows/`](windows/README.md) selects a
DirectML adapter.

## Using them

Put the hub's `cmake/` on the [module path](../../cmake/README.md#consuming-them) and link one target:

```cmake
include(NativeHeaders)
target_link_libraries(my_engine PUBLIC kataglyphis_native_headers)
```

`#include "install_paths.hpp"` then reads the header from the submodule, so a new pin is the whole update.

- Link it `PUBLIC` when a public header or module interface of the target includes one of these headers.
- It is a system include folder. The consumer's warnings and lint rules leave the headers alone, and a
  header of the same name in the consumer's own folders comes first.
- A consumer may still hold copies, which its [manifest](../config/README.md#the-two-manifests) names.
  A header here may include a neighbour by bare name, so the copies lie in one folder.

## Tests

Each shared header has a driver, `tests/<name>_test.cpp`, which exits 0 when every case holds. It runs twice:

- **Linux.** A suite such as `linux/scripts/tests/test-install-paths.sh` compiles it as C++17 with fatal
  warnings. `test-utf8-path.sh` does so in C++23 as well.
- **Windows.** `windows/scripts/tests/NativeHeaders.Drivers.Tests.ps1` compiles every driver with Visual
  Studio's own `clang-cl` in the consumers' standard, so the `_WIN32` halves run too. The `clang-cl` on a
  GitHub runner's path is too old for that standard library. A driver without a row there fails the suite.
  A host without that compiler skips it with a notice; a GitHub runner must have it.

A new case goes into the driver, once for both systems. A consumer tests only what its own code adds.

No consumer's gate grades a header it reads from the submodule, so the hub does. The root
`quality-report.toml` binds the shared headers to the rule against
[throwing filesystem calls](../../docs/shell-and-container-gates.md#exception-free-filesystem-calls-cxx-throwing-filesystem).
`test-native-headers.sh` runs that gate, and it builds one program without exceptions from all shared
headers through the target.
