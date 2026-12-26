# clang-cl everywhere on Windows

Part of [Windows builds](windows-builds.md): which compiler, linker and assembler each Windows build
uses, and the smoke gate that proves no MSVC linker output ships. The cross lane itself:
[Windows cross builds](windows-cross-builds.md).

## The rule

Everything this repository compiles for Windows uses clang-cl, links with lld-link and archives with
llvm-lib, on both lanes. MSVC stays in the image for its headers, libraries and SDK, not as a tool.
Two MSVC tools remain, by owner decision: [§ The two MSVC tools left](#the-two-msvc-tools-left).
What else needs Visual Studio: [§ What still needs Visual Studio](#what-still-needs-visual-studio).
A build system that is not told otherwise picks MSVC's tool, so each one is told:

| Build | MSVC default it had | What names the LLVM tool | Test |
|---|---|---|---|
| cargo (every crate, build script and baked tool) | `link.exe` | `CARGO_TARGET_<triple>_LINKER=lld-link` in `Dockerfile.base` | `Build.BaseRustArgs.Tests.ps1` |
| meson Rust (`gst-ptp-helper`) | the `link.exe` of a bare `cl` | `rust_ld = 'lld-link'` in every machine file | `SourceBuild.SharedOperations.Tests.ps1` |
| meson archiver (GStreamer, dav1d, x264) | `lib.exe` | `AR=llvm-lib` | `SourceBuild.ClangToolchainRouting.Tests.ps1`, `SourceBuild.FfmpegCodecs.Tests.ps1` |
| setuptools (PyAV, torchvision) | `cl.exe`, `link.exe`, `lib.exe` from `PATH` | shims from `New-LlvmLinkerShim` first on `PATH` | `Build.GstreamerSccacheShim.Tests.ps1` |
| FFmpeg export lists (upstream's `makedef`) | `lib.exe`, `dumpbin.exe` | `AR=llvm-ar NM=llvm-nm` on `config.mak`'s `SLIB_CREATE_DEF_CMD`; a `grep` there fails the DLL whose list is empty | `SourceBuild.ClangToolchainRouting.Tests.ps1` |
| FFmpeg import libraries `makedef` left out | `lib.exe /def` | `llvm-lib /def`, with a `LIBRARY` line, since llvm-lib has no `/name` | `SourceBuild.ClangToolchainRouting.Tests.ps1` |
| vcpkg (zlib, both triplets) | `cl.exe`, `link.exe`, `lib.exe`, `rc.exe` | overlay triplets of the stock names from `Install-Vcpkg.ps1` | `Build.VcpkgClangTriplet.Tests.ps1` |
| scikit-build-core (tvm-ffi, a fresh TVM wheel tree) | `cl.exe`, which Ninja finds first | `CC`/`CXX=clang-cl`; CMake then takes lld-link and llvm-lib | `SourceBuild.TvmFfiVersion.Tests.ps1` |
| cross wheels (`Invoke-CrossWheelBuild`: consumer stages, the free-threaded twin, target sdists) | `cl.exe`, `link.exe` from VsDevCmd | `Enable-ClangClCrossShim`, which names the target; the wheel fails with a Rich header | `PythonWheel.CrossFreeThreaded.Tests.ps1` |
| CPython (`PCbuild`, ClangCL toolset) | VS's bundled clang-cl and lld-link | `LLVMInstallDir` and `LLVMToolsVersion` from the `clang-cl` on `PATH` | `SourceBuild.ClangToolchainRouting.Tests.ps1` |
| Flutter's Visual Studio generator (the Flet client) | `cl.exe`, `link.exe` of the generator's default toolset | a `Directory.Build.rsp` with `/p:PlatformToolset=ClangCL`, which a generated project cannot override, and the LLVM environment; three plugins carry [WN51 to WN53](upstream-windows-native.md#wn51), and `-Wno-error` keeps the template's `/WX` off upstream warnings; `flet.exe` and the plugins fail with a Rich header | `FletClient.Install.Tests.ps1` |
| clang-cl linking on its own (launcher, smoke probes) | `link.exe` | `CLANG_DEFAULT_LINKER=lld` in the patched LLVM | `Build.LlvmFromSource.Tests.ps1` |
| a sub-build that names no compiler (ORT's oneDNN ExternalProject, cc-rs, a consumer's CMake) | VsDevCmd's `cl.exe` and `link.exe` | `CC`/`CXX=clang-cl` and `CC_LD`/`CXX_LD=lld-link` in `Dockerfile.base`; `dnnl.dll` fails with a Rich header | `Build.BaseRustArgs.Tests.ps1`, `SourceBuild.OrtCpuEp.Tests.ps1` |

lld-link writes no Rich header and MSVC's `link.exe` always does, so `Assert-LldLinkedModule` fails a
setuptools module that carries one. `Assert-ClangDefaultLinker` checks the patched LLVM the same
way. Its clang-cl links a test program, and the build fails if the result has the header. `Test-RustLldLinker.ps1` and `Test-PyavClangToolchain.ps1` prove
the cargo and setuptools rows on the host. The smoke gate configures a CMake project that names no compiler
and fails unless CMake took clang-cl and lld-link and the binary has no Rich header.

## A build that names no compiler

A Windows build that names no compiler gets LLVM's: the image sets `CC` and `CXX` to `clang-cl`
and `CC_LD` and `CXX_LD` to `lld-link`. CMake then picks `lld-link` and `llvm-lib` from beside
clang-cl, meson and cc-rs follow `CC`, and cargo links with `lld-link`. The smoke gate configures a
CMake project with no compiler named and fails unless it gets clang-cl, lld-link and a binary
without MSVC's Rich header. MSVC stays for its headers, libraries and the Visual Studio generator,
which ignores `CC`. Which build names which tool: the table above.

## The image-wide Rich-header gate

Smoke section 26 reads the DOS stub of every `.exe`, `.dll` and `.pyd` outside `C:\Windows`. MSVC's
`link.exe` writes a Rich header there and lld-link never does. Each file with one must match an
entry in `windows/scripts/build/linker-prebuilt.psd1`, which names a prebuilt binary's origin:
a vendor installer, an SDK zip, a redistributable, a PyPI wheel. Any other is a file the chain
linked with MSVC, and the section fails and prints it.

- **A wheel the chain built is never prebuilt.** Every wheel in `C:\runtime\wheels`,
  `C:\runtime\wheels-free-threaded` and the two `C:\torch-rocm-wheels*` stores marks its installed
  files, read from the distribution's `RECORD`. Only an entry with `InOwnWheel = $true`, a
  redistributable such as DirectML or DXC that the wheel carries, may excuse one. The
  `*\site-packages\*` entry that covers PyPI's wheels does not.
- **An entry with `Arch` counts on that arch only.** amd64 copies the validation layer from
  LunarG's SDK; arm64 builds it, so the same path must be lld-linked there.
- **An unreadable PE fails too**, so a broken file never passes as one without a header.

`WindowsLinkerGate.Common.psm1` runs the check. `Get-RichHeaderCensus.ps1` lists what an image holds, and `Build.ImageLinkerGate.Tests.ps1` holds the
list to the PEs the chain links itself. The gate reads no static libraries, object files or
wheels that are not installed.

## Arm64 assembly with clang

Every arm64 kernel the chain assembles has a GNU-syntax source, and clang assembles it.
`Build-OnnxFromSource.ps1` writes one wrapper, `gnu-arm64-asm.ps1`. It preprocesses the GNU branch
(`clang -E -x assembler-with-cpp -U_MSC_VER`), drops the ELF-only `.type`/`.size` that COFF
rejects, and runs `clang -c`. Its `-march` holds every extension a kernel uses; it only decides
what assembles, not the encoding. Two rules call it:

- KleidiAI's `ASM_MARMASM` rule, set right after its `enable_language`.
- MLAS's arm64 loop in `onnxruntime_mlas.cmake`. ORT ran MSVC's `cl /P` and armasm64 on each
  `arm64/<k>.asm`; the edit assembles `aarch64/<k>.S`, the same kernel in GNU syntax, and fails
  configure when that file is missing.

Configure fails when a Ninja file still names armasm64, or when either rule lost the wrapper.
`Test-LlvmAssemblers.ps1` proved the route: all 146 KleidiAI kernels and all 21 MLAS arm64
kernels give the same code and exported symbols as the armasm64 route.

## The two MSVC tools left

The owner accepted these two exceptions. Each has a probe that reopens the question when a tool
moves.

- **ml64 assembles MLAS amd64.** llvm-ml fails 36 of its 37 `.asm` files on MASM dialect gaps:
  `.const` outside a section, typed `extern` and `ifdif` text items. Rerun
  `Test-LlvmAssemblers.ps1` after an LLVM or ORT bump. When its `mlas-amd64` line shows no
  `LLVM-FAILS`, route those files through llvm-ml.
- **cl is nvcc's host compiler.** Given clang-cl, nvcc stops with "Host compiler targets
  unsupported OS", and `-allow-unsupported-compiler` does not lift that check. clang's own CUDA
  frontend is no way out: the image's LLVM builds no NVPTX target. Rerun `Test-NvccClangCl.ps1`
  after a CUDA bump.

Neither tool links anything. The Rich-header gate fails any module they feed that MSVC's linker
wrote, on the nvidia image too.

## What still needs Visual Studio

The owner wants builds to need Visual Studio as little as possible: CMake and Ninja, no MSBuild.
Every CMake build already uses Ninja, and meson, cargo and Bazel call clang-cl themselves. Visual
Studio stays for the parts below, by owner decision (2026-12-18).

| What | Where | Why it stays |
|---|---|---|
| MSBuild: CPython | `Build-TargetCpython.ps1`, `cpython-Directory.Build.props` | `PCbuild\build.bat` is CPython's only supported Windows build. A CMake port such as `python-cmake-buildsystem` is a fork to maintain. |
| MSBuild: the Flet client | `Install-FletClient.ps1` | `flutter build windows` always uses CMake's Visual Studio generator. Changing that means forking the Flutter tool. |
| MSBuild smoke check | `Test-Container.ps1` section 16 | It guards the two builds above, so it goes when they do. |
| `cl.exe` for nvcc | `Get-NvccHostCompilerPath` | NVIDIA's rule: [§ The two MSVC tools left](#the-two-msvc-tools-left). |
| VsDevCmd's `INCLUDE` and `LIB` | `entrypoint.cmd`, `Enter-VsDevCmdEnvironment` | clang-cl has no C++ library of its own. It compiles against MSVC's STL and CRT and the Windows SDK, and VsDevCmd finds them. |

Two steps were weighed and left for later:

- **No VsDevCmd.** Set `INCLUDE` and `LIB` straight from the STL and SDK paths. The Build Tools
  stay installed, but no build runs Visual Studio's shell scripts.
- **No Visual Studio install.** `xwin` fetches the STL, CRT and SDK on its own. Three things block
  it: nvcc needs `cl.exe`, CPython and Flutter need MSBuild, and the images are published on GHCR,
  so the right to ship those Microsoft packages in them is unclear.
