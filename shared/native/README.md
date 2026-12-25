<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The C++ headers

What the family's C++ programs share: small headers without a library to link, each with its own
namespace below `antfrastructure`. [Shared tool configuration](../config/README.md#changing-a-config)
says what each one gives and how a consumer copies it. The consumers build without exceptions, so a
call that can fail returns nothing instead of throwing.

The other files here serve the hub's own GPU probes. [`windows/`](windows/README.md) selects a
DirectML adapter.

## Tests

Each shared header has a driver, `tests/<name>_test.cpp`, which exits 0 when every case holds. It runs twice:

- **Linux.** A suite such as `linux/scripts/tests/test-install-paths.sh` compiles it as C++17 with fatal
  warnings. `test-utf8-path.sh` does so in C++23 as well.
- **Windows.** `windows/scripts/tests/NativeHeaders.Drivers.Tests.ps1` compiles every driver with
  `clang-cl` in the consumers' standard, so the `_WIN32` halves run too. A driver without a row there
  fails the suite. A host without Visual Studio's C++ tools skips it with a notice; a GitHub runner
  must have them.

A new case goes into the driver, once for both systems. A consumer tests only what its own code adds.
