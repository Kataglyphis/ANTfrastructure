<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The C++ headers

What the family's C++ programs share: small headers, each with its own namespace below
`antfrastructure`. [Each header](#each-header) says what it gives. The consumers build without
exceptions, so a call that can fail returns nothing instead of throwing.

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
- A header here includes its neighbours by bare name, so take the folder and copy no single file.

## Each header

`ort_plugin_eps.hpp` registers an execution provider of its own library with ONNX Runtime. Use the API table and
environment that own the sessions; lifecycle and errors are in
[the consumer image contract](../../docs/consumer-image-contract.md#amds-plugin-migraphx-ep).

`install_paths.hpp` tells a C++ program where its files are. It finds the program's own
folder and the install root beside it. The consumer names the marker folder, such as `Resources`.
That root comes before the working directory. It also gives the per-user cache and log folders:
`%LOCALAPPDATA%` on Windows, XDG elsewhere. A relative XDG value counts as unset. The consumer passes
its app name. `module_directory` gives the folder of the library that holds an address.

`utf8_path.hpp` turns a path into UTF-8 text or bytes, for a log line, GLib or a Rust bridge.
On Windows `path::string()` gives the ANSI code page instead, and without exceptions MSVC aborts on
a name that page cannot hold. `path_from_utf8` is the way back and never throws. `narrow_path`
gives the ANSI name only when it exists, for an API that takes `char` only.

`usable_cpus.hpp` counts the CPUs a thread rule may use, as `shared/contracts/usable-cpus.json`
defines them. It reads the affinity mask and, on Linux, every cgroup v2 quota up to the root.

`file_read.hpp` reads a file without throwing or hanging. It refuses a directory, a device and,
on Windows, a name such as `con` that opens the console. `read_text` and `read_bytes` give the exact
bytes.

`log_level.hpp` is a log's threshold policy. It names the levels `trace`, `debug`, `info`, `warning`,
`error` and `off`, and it parses them ignoring case. Its defaults are warning in a release build and trace
otherwise, and a valid environment value overrides them. It holds no logger: each consumer wires its own
backend, spdlog in both C++ repos.

`environment.hpp` reads and sets environment variables alike on every platform. An empty value removes
one, as on Windows, and `ScopedVariable` restores it at the end of a scope. Read a path with
`install_paths.hpp` instead.

`temp_files.hpp` is for tests. A `TempFile` or `TempFolder` has a name of its own and goes with its scope,
so two suites on one host never share a file.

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
