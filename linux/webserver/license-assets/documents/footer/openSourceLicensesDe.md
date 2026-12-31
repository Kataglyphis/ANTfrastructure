# Open-Source-Lizenzen

Die Container-Images dieses Projekts enthalten mehrere Open-Source- und
proprietäre Softwarekomponenten. Diese Seite listet die wichtigsten
Komponenten, ihre Versionen, Quellen und Lizenzen auf.

Der eigene Code des Projekts steht unter der MIT-Lizenz. Für jede
vorgelagerte Komponente gelten die jeweiligen Lizenzbedingungen.

---


## Linux Images (`ghcr.io/kataglyphis/kataglyphis_beschleuniger`)

### Base Layer (`Dockerfile.base`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ubuntu | 26.04 | [ubuntu.com](https://ubuntu.com/) | GPLv2 / various (individual packages) |
| CMake | 4.5.2 | [cmake.org](https://cmake.org/) | BSD 3-Clause |
| Node.js | 26.15.1 | [nodejs.org](https://nodejs.org/) | MIT |
| uv | 0.14.0 | [github.com/astral-sh/uv](https://github.com/astral-sh/uv) | Apache 2.0 / MIT |
| Vulkan SDK | 1.4.370.0 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache 2.0 |

### Compiler Toolchain (`Dockerfile.toolchain`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| GCC (host + cross) | 16.2.0 | [gcc.gnu.org](https://gcc.gnu.org/) | GPLv3+ with GCC Runtime Library Exception |
| LLVM / Clang | 23.1.8 | [llvm.org](https://llvm.org/) | Apache 2.0 with LLVM Exceptions |
| Python | 3.15.3 | [python.org](https://python.org/) | PSF License |
| Rust toolchain | latest stable | [rust-lang.org](https://rust-lang.org/) | MIT / Apache 2.0 |

### SDK Layer (`Dockerfile.sdk`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Apache TVM | v0.27.0 | [tvm.apache.org](https://tvm.apache.org/) | Apache 2.0 |

### Media Layer (`Dockerfile.media`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| ONNX Runtime | v1.32.0 | [github.com/microsoft/onnxruntime](https://github.com/microsoft/onnxruntime) | MIT; parts Apache 2.0, BSD, MPL-2.0 |
| oneDNN (libdnnl.so.3 beside the DNNL EP; amd64) | ONNX Runtime cmake/deps.txt | [github.com/uxlfoundation/oneDNN](https://github.com/uxlfoundation/oneDNN) | Apache 2.0; LICENSE and THIRD-PARTY-PROGRAMS ship in /usr/local/lib/onnxruntime-cpu/licenses/oneDNN and in the wheel's onnxruntime/licenses/oneDNN |
| llguidance (static in GenAI) | ONNX Runtime GenAI deps.txt 94fa3912 | [github.com/microsoft/llguidance](https://github.com/microsoft/llguidance) | MIT |
| ONNX Runtime GenAI | v0.20.0 | [github.com/microsoft/onnxruntime-genai](https://github.com/microsoft/onnxruntime-genai) | MIT; parts MPL-2.0, IJG, libpng |
| LiteRT (TensorFlow Lite) | v2.5.1 | [www.tensorflow.org/lite](https://www.tensorflow.org/lite) | Apache 2.0 |
| LiteRT.js (@litertjs/*) | 2.6.0 | [github.com/google-ai-edge/LiteRT](https://github.com/google-ai-edge/LiteRT) | Apache 2.0 |
| LiteRT-LM web (@litert-lm/core) | 0.21.0 | [github.com/google-ai-edge/LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) | Apache 2.0 |
| MediaPipe GenAI (@mediapipe/tasks-genai) | 0.10.30 | [github.com/google-ai-edge/mediapipe](https://github.com/google-ai-edge/mediapipe) | Apache 2.0 |
| Qualcomm AI Runtime (QAIRT) Community SDK (arm64: the plugin QNN EP's backends) | 2.53.0.261127 | [softwarecenter.qualcomm.com](https://softwarecenter.qualcomm.com/) | Qualcomm AI Runtime Community License (object-code distribution as part of a product only) |
| ONNX Runtime plugin EP for Qualcomm QNN (libonnxruntime_providers_qnn.so, /usr/local/lib/onnxruntime-ep-qnn; arm64) | 2.9.0 | [github.com/onnxruntime/onnxruntime-qnn](https://github.com/onnxruntime/onnxruntime-qnn) | MIT; its ThirdPartyNotices.txt ships in /usr/local/lib/onnxruntime-ep-qnn/licenses |
| ONNX Runtime plugin EP for NVIDIA TensorRT (libonnxruntime_ep_tensorrt.so, /usr/local/lib/onnxruntime-ep-tensorrt; the only TensorRT EP, nvidia lanes) | 8b41c41d6d40fbfff475048c787aa98820237f2a | [github.com/onnxruntime/onnxruntime-ep-tensorrt](https://github.com/onnxruntime/onnxruntime-ep-tensorrt) | MIT; the texts of everything linked into it ship in /usr/local/lib/onnxruntime-ep-tensorrt/licenses |
| OpenVINO (/opt/openvino, built from source with the CPU, GPU and NPU plugins; amd64) | 2026.5.1 | [github.com/openvinotoolkit/openvino](https://github.com/openvinotoolkit/openvino) | Apache 2.0; its third-party texts ship in /opt/openvino/licenses |
| ONNX Runtime plugin EP for Intel OpenVINO (libonnxruntime_providers_openvino_plugin.so, /usr/local/lib/onnxruntime-ep-openvino; amd64) | 1.9.0 | [github.com/onnxruntime/onnxruntime-ep-openvino](https://github.com/onnxruntime/onnxruntime-ep-openvino) | MIT; the texts of everything linked into it ship in /usr/local/lib/onnxruntime-ep-openvino/licenses |
| SpacemiT's ONNX Runtime plugin EP (/usr/local/lib/onnxruntime-ep-spacemit; riscv64) | 0d2b4f00c76037bc94d0fe1eb2eefaf14f5cb3ed | [github.com/spacemit-com/spacemit-ep](https://github.com/spacemit-com/spacemit-ep) | MIT, Apache 2.0, BSL 1.0; texts beside it |
| SpacemiT's libspert.so.1 0.7.6 (same folder, no published source; riscv64) | — | [github.com/spacemit-com/spine-runtime](https://github.com/spacemit-com/spine-runtime) | MIT, with mimalloc |
| Intel libvpl dispatcher (FFmpeg --enable-libvpl, static; Linux amd64) | 2.18.0 | [github.com/intel/libvpl](https://github.com/intel/libvpl) | MIT |
| Intel NPU user-mode driver and compiler (intel-level-zero-npu, intel-driver-compiler-npu; amd64) | 1.39.1 | [github.com/intel/linux-npu-driver](https://github.com/intel/linux-npu-driver) | MIT (driver); Apache 2.0 (compiler) |
| ONNX Runtime plugin EP for AMD GPUs (libmigraphx-ep.so, /usr/local/lib/onnxruntime-ep-amdgpu; the only MIGraphX EP, rocm variant) | 58afd43bc4c2ddc7582712e1d75cbfd4c3bb03fc | [github.com/onnxruntime/onnxruntime-ep-amdgpu](https://github.com/onnxruntime/onnxruntime-ep-amdgpu) | MIT, Apache 2.0, BSD-3-Clause, BSL-1.0; texts in /usr/local/lib/onnxruntime-ep-amdgpu/licenses |
| OpenCV | 5.1.0 | [opencv.org](https://opencv.org/) | Apache 2.0; parts BSD, MIT, Intel IPP and others |
| GStreamer | 1.29.2 | [gstreamer.freedesktop.org](https://gstreamer.freedesktop.org/) | LGPLv2+; parts LGPLv2, LGPLv2.1, BSD, MIT, ISC, Apache 2.0 |
| GStreamer Rust plugins (gst-plugins-rs) | 1.29.2 | [gitlab.freedesktop.org/gstreamer/gst-plugins-rs](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs) | MPL-2.0; crates MIT, Apache 2.0 and others |
| librice / rice-proto (webrtcbin2) | v0.4.3 | [github.com/ystreet/librice](https://github.com/ystreet/librice) | Apache 2.0 |
| FFmpeg | n9.1 | [ffmpeg.org](https://ffmpeg.org/) | GPLv3+ (built with --enable-gpl --enable-version3); parts IJG, MIT, ISC, BSD |
| FFmpeg codec libraries (x264, x265, libvpx, aom, dav1d, SVT-AV1, opus, LAME, vorbis, libass, twolame) | Ubuntu apt | [ffmpeg.org/legal.html](https://ffmpeg.org/legal.html) | GPL / LGPL / various |
| VVdeC (VVC/H.266 decoder) | v3.3.0 | [github.com/fraunhoferhhi/vvdec](https://github.com/fraunhoferhhi/vvdec) | BSD-3-Clause-Clear |
| ArmNN (arm64) | v26.12 | [github.com/ARM-software/armnn](https://github.com/ARM-software/armnn) | MIT |
| Arm Compute Library (arm64) | v53.3.3 | [github.com/ARM-software/ComputeLibrary](https://github.com/ARM-software/ComputeLibrary) | MIT |
| llama.cpp (/opt/llama-cpp, for SpacemiT's AI cores; riscv64) | cf8334daa97a30a5ec5bae9c16469afbf5999e58 | [github.com/ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | MIT; texts in /opt/llama-cpp/licenses |
| libcamera | v0.8.0 | [libcamera.org](https://libcamera.org/) | LGPLv2.1+ |
| Abseil | 20260817.0 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |
| FreeType | 2.15.0 | [freetype.org](https://freetype.org/) | GPLv2 / FTL |
| nv-codec-headers | n13.1.15.0 | [git.videolan.org/git/ffmpeg/nv-codec-headers.git](https://git.videolan.org/git/ffmpeg/nv-codec-headers.git) | MIT |
| GObject-Introspection | 1.86.0 | [gitlab.gnome.org/GNOME/gobject-introspection](https://gitlab.gnome.org/GNOME/gobject-introspection) | LGPLv2+ |
| IREE | v3.15.0 | [iree.dev](https://iree.dev/) | Apache 2.0 with LLVM Exception |
| Dawn, Abseil, SPIRV-Tools, SPIRV-Headers (in IREE) | IREE's pins | [dawn.googlesource.com/dawn](https://dawn.googlesource.com/dawn) | BSD 3-Clause / Apache 2.0 / MIT |
| llama.cpp for the browser (wllama) | 4.1.0 | [github.com/ngxson/wllama](https://github.com/ngxson/wllama) | MIT |
| ExecuTorch (browser) | v1.7.0 | [github.com/pytorch/executorch](https://github.com/pytorch/executorch) | BSD 3-Clause |
| XNNPACK, cpuinfo, pthreadpool, FP16, FXdiv, FlatBuffers, pocketfft (in ExecuTorch) | ExecuTorch's pins | [github.com/google/XNNPACK](https://github.com/google/XNNPACK) | BSD / MIT / Apache 2.0 |
| Eigen (in ExecuTorch) | ExecuTorch's pin | [gitlab.com/libeigen/eigen](https://gitlab.com/libeigen/eigen) | MPL 2.0 |
| emdawnwebgpu | v20260317.182325 | [github.com/google/dawn](https://github.com/google/dawn) | BSD 3-Clause |
| PyAV | 19.1.0 | [github.com/PyAV-Org/PyAV](https://github.com/PyAV-Org/PyAV) | BSD 3-Clause |

### Android Layer (`Dockerfile.android`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Android SDK | 17093898 | [developer.android.com/studio](https://developer.android.com/studio) | Apache 2.0 / Google ToS |
| Android NDK | 30.0.16248370 | [developer.android.com/ndk](https://developer.android.com/ndk) | Apache 2.0 |
| Android Build Tools | 36.0.0 | [developer.android.com/studio/releases/build-tools](https://developer.android.com/studio/releases/build-tools) | Apache 2.0 |
| Android CMake | 4.1.2 | [cmake.org](https://cmake.org/) | BSD 3-Clause |
| Android builds of LiteRT / ONNX Runtime / OpenCV / GStreamer | same versions as Media Layer | [developer.android.com/ndk](https://developer.android.com/ndk) | Apache 2.0 / MIT / LGPLv2+ (per component) |
| Samsung Exynos AI LiteCore headers (LiteRT android build) | 1.2.0 | [soc-developer.semiconductor.samsung.com/global/development/ai-litecore](https://soc-developer.semiconductor.samsung.com/global/development/ai-litecore) | Exynos AI LiteCore License (headers compiled against; no library shipped) |

### Optional GPU — NVIDIA (`Dockerfile.nvidia`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| CUDA Toolkit | 13.5.1 | [developer.nvidia.com/cuda-toolkit](https://developer.nvidia.com/cuda-toolkit) | NVIDIA EULA |
| cuDNN | 9.29.0.40 | [developer.nvidia.com/cudnn](https://developer.nvidia.com/cudnn) | NVIDIA cuDNN EULA |
| TensorRT | 11.5.0.63 | [developer.nvidia.com/tensorrt](https://developer.nvidia.com/tensorrt) | NVIDIA TensorRT EULA |

### Optional — NVIDIA DeepStream (nvidia variant, ENABLE_DEEPSTREAM=true only) (`Dockerfile.media`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| DeepStream runtime (NVIDIA's prebuilt deepstream-binaries-x86 .deb: nvvideoconvert, nvv4l2decoder, the tiler, libnvbufsurface and the nvds libraries) | 9.2.0 | [github.com/NVIDIA/DeepStream/releases/tag/v9.1.0](https://github.com/NVIDIA/DeepStream/releases/tag/v9.1.0) | NVIDIA SDK License Agreement + DeepStream supplement (LicenseAgreement.pdf, shipped in the tree) |
| DeepStream sources (gst-plugins, gst-utils, utils; built against /opt/gstreamer) | 9.2.0 | [github.com/NVIDIA/DeepStream](https://github.com/NVIDIA/DeepStream) | Apache 2.0 |
| TensorRT 10 (DeepStream's private copy beside TENSORRT_VERSION) | 10.16.1.11 | [developer.nvidia.com/tensorrt](https://developer.nvidia.com/tensorrt) | NVIDIA TensorRT EULA |
| civetweb (nvds_rest_server) | v1.16 | [github.com/civetweb/civetweb](https://github.com/civetweb/civetweb) | MIT |
| prometheus-cpp (nvds_rest_server) | v1.2.4 | [github.com/jupp0r/prometheus-cpp](https://github.com/jupp0r/prometheus-cpp) | MIT |
| opentelemetry-cpp (nvds_rest_server) | v1.23.0 | [github.com/open-telemetry/opentelemetry-cpp](https://github.com/open-telemetry/opentelemetry-cpp) | Apache 2.0 |

### Optional GPU — AMD (`Dockerfile.amd`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| ROCm | 10.2 | [rocm.docs.amd.com](https://rocm.docs.amd.com/) | Apache 2.0 / MIT (varies by component) |
| MIGraphX | 2.19.0 | [github.com/ROCm/AMDMIGraphX](https://github.com/ROCm/AMDMIGraphX) | MIT |
| pybind11 (MIGraphX source-build Python headers) | 3.1.0 | [github.com/pybind/pybind11](https://github.com/pybind/pybind11) | BSD 3-Clause |
| rocm-cmake (MIGraphX source-build tools) | 0.14.0 | [github.com/ROCm/rocm-cmake](https://github.com/ROCm/rocm-cmake) | MIT |
| Composable Kernel host code generator (MIGraphX source dependency) | 1.0.0 | [github.com/ROCm/composable_kernel](https://github.com/ROCm/composable_kernel) | MIT |
| msgpack-c (MIGraphX source headers) | 3.3.0 | [github.com/msgpack/msgpack-c](https://github.com/msgpack/msgpack-c) | Boost 1.0 (including bundled Boost Predef/Preprocessor) |
| abseil-cpp (MIGraphX source parser dependency) | 20250512.0 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |
| Protocol Buffers + utf8_range (MIGraphX source parsers) | 30.0 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (bundled utf8_range) |
| rocmlirTriton (prepared source; binary closure review remains open) | 2.0.0 | [github.com/ROCm/rocmlirTriton](https://github.com/ROCm/rocmlirTriton) | Apache 2.0 with LLVM exception / MIT / legacy NCSA (primary texts) |

### Optional Accelerator — Hailo (`Dockerfile.torch`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| HailoRT (libhailort, hailortcli) | 5.5.0 | [github.com/hailo-ai/hailort](https://github.com/hailo-ai/hailort) | MIT |
| HailoRT hailonet GStreamer element | 5.5.0 | [github.com/hailo-ai/hailort](https://github.com/hailo-ai/hailort) | LGPLv2.1+ |
| pybind11 2.x (headers compiled into pyhailort) | 2.13.6 | [github.com/pybind/pybind11](https://github.com/pybind/pybind11) | BSD 3-Clause |
| protobuf (HailoRT build external) | 21.12 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD-3-Clause |
| TAPPAS | 5.5.0 | [github.com/hailo-ai/tappas](https://github.com/hailo-ai/tappas) | LGPL-2.1-or-later |
| libzmq (TAPPAS zmq elements) | 4.3.5 | [github.com/zeromq/libzmq](https://github.com/zeromq/libzmq) | MPL-2.0 |
| TAPPAS build externals (header-only: xtensor, xtl, cxxopts, pybind11, rapidjson, Catch2) | commit-pinned in build-hailort.sh | [github.com/hailo-ai/tappas](https://github.com/hailo-ai/tappas) | BSD-3-Clause / MIT / BSL-1.0 (per project) |
| cppzmq (TAPPAS zmq elements) | 4.11.0 | [github.com/zeromq/cppzmq](https://github.com/zeromq/cppzmq) | MIT |

### Frameworks (`Dockerfile.torch`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| PyTorch | v2.16.0 | [pytorch.org](https://pytorch.org/) | BSD-3-Clause |
| TorchVision | v0.29.2 | [github.com/pytorch/vision](https://github.com/pytorch/vision) | BSD-3-Clause |
| Flutter SDK | 3.50.4 | [flutter.dev](https://flutter.dev/) | BSD 3-Clause |
| Flutter SDK (riscv64, main) | d2ed487e5b1552fb14459160f83229151411779a | [github.com/flutter/flutter](https://github.com/flutter/flutter) | BSD 3-Clause |
| flet-cli (`flet-build`, amd64) | 1.2.3 | [github.com/flet-dev/flet](https://github.com/flet-dev/flet) | Apache 2.0 |
| Flet desktop and web client (built from client/) | 1.2.3 | [github.com/flet-dev/flet](https://github.com/flet-dev/flet) | Apache 2.0 (Flet); its pub.dev packages BSD 3-Clause, MIT, Apache 2.0, BSD 2-Clause, MPL-2.0 (dbus, nm, upower), OFL 1.1 (Font Awesome) |
| GTK 3 (libgtk-3-0t64, the Flet client's toolkit; bundles copy it with the libraries it needs) | 26.04 | [www.gtk.org](https://www.gtk.org/) | LGPLv2.1+ |
| CPython for Android (:latest-android) | 3.15.3 | [github.com/python/cpython](https://github.com/python/cpython) | PSF License (CPython); MIT (python-build); bundled OpenSSL Apache 2.0 |
| bzip2 (CPython for Android build) | bzip2-1.0.8-3 | [sourceware.org/bzip2](https://sourceware.org/bzip2/) | bzip2 license |
| libffi (CPython for Android build) | libffi-3.4.4-3 | [sourceware.org/libffi](https://sourceware.org/libffi/) | MIT |
| SQLite (CPython for Android build) | sqlite-3.53.4-0 | [www.sqlite.org](https://www.sqlite.org/) | Public domain (the SQLite blessing; no text to ship) |
| xz / liblzma (CPython for Android build) | xz-5.4.6-1 | [tukaani.org/xz](https://tukaani.org/xz/) | 0BSD (liblzma; the xz tools are not built) |
| OpenSSL (CPython for Android build) | openssl-3.5.10-0 | [www.openssl.org](https://www.openssl.org/) | Apache-2.0 |
| Zstandard (CPython for Android build) | zstd-1.6.0-0 | [github.com/facebook/zstd](https://github.com/facebook/zstd) | BSD-3-Clause (or GPL-2.0) |
| dart-bridge for Android (amd64 image) | 1.12.0 | [github.com/flet-dev/dart-bridge](https://github.com/flet-dev/dart-bridge) | MIT |

### Test runtimes (`Dockerfile.package`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Chrome for Testing (amd64, arm64) | 159.0.8154.112 | [googlechromelabs.github.io/chrome-for-testing](https://googlechromelabs.github.io/chrome-for-testing/) | Google Chrome Terms of Service (the zip's ABOUT names chrome://terms); Chromium's notices at chrome://credits |
| chromedriver (amd64, arm64) | 159.0.8154.112 | [googlechromelabs.github.io/chrome-for-testing](https://googlechromelabs.github.io/chrome-for-testing/) | BSD 3-Clause (LICENSE.chromedriver and THIRD_PARTY_NOTICES.chromedriver in the zip) |
| Android Emulator (amd64) | 37.2.12 | [developer.android.com/studio/run/emulator](https://developer.android.com/studio/run/emulator) | Android SDK License; Apache 2.0 (LICENSE), a QEMU derivative (GPLv2), per-component NOTICE.csv |
| Android 15 (API 35) system image, Google APIs x86_64 (amd64) | 9 | [developer.android.com/studio/run/managing-avds](https://developer.android.com/studio/run/managing-avds) | Android SDK License; AOSP components under their own licences (NOTICE.txt in the image), the kernel GPLv2 |
| Slang (`slangc`; riscv64 built from source) | 2026.24.2 | [github.com/shader-slang/slang](https://github.com/shader-slang/slang) | Apache 2.0 with LLVM exception |
| googletest source (`GOOGLETEST_SOURCE_DIR`) | 1.18.0 | [github.com/google/googletest](https://github.com/google/googletest) | BSD 3-Clause |
| espup (`/opt/esp32`, amd64, arm64) | v0.19.0 | [github.com/esp-rs/espup](https://github.com/esp-rs/espup) | MIT or Apache 2.0 |
| espflash (`/opt/esp32/bin`, amd64, arm64) | v4.7.0 | [github.com/esp-rs/espflash](https://github.com/esp-rs/espflash) | MIT or Apache 2.0 |
| Xtensa Rust, the `esp` toolchain, with its LLVM and GCC (`/opt/esp32/rustup`) | 1.100.0.0 | [github.com/esp-rs/rust-build](https://github.com/esp-rs/rust-build) | Rust under Apache 2.0 (or MIT); LLVM Apache 2.0 with LLVM exception; GCC GPL 3.0 with the GCC runtime exception |
| ESP-IDF and its esp32s3 tools (`/opt/esp-idf`, `/opt/esp-idf-tools`) | v5.5.6 | [github.com/espressif/esp-idf](https://github.com/espressif/esp-idf) | Apache 2.0; the GCC and OpenOCD tools GPL |
| ESP-WHO (`/opt/esp-who`) | b6ac2be404f65027ff3a2bc231a946d2d475ba91 | [github.com/espressif/esp-who](https://github.com/espressif/esp-who) | MIT |
| cargo-expand | 1.0.132 | [github.com/dtolnay/cargo-expand](https://github.com/dtolnay/cargo-expand) | MIT or Apache 2.0 |
| Emscripten and Clang (`/opt/emscripten`) | 4.0.23 | [emscripten.org](https://emscripten.org/) | MIT / NCSA; Clang Apache 2.0 with LLVM exception |
| Binaryen | f4138bbbeb9ab350ae0ca93f7a63f59c444576c6 | [github.com/WebAssembly/binaryen](https://github.com/WebAssembly/binaryen) | Apache 2.0 |
| wasm-bindgen | 0.2.132 | [github.com/wasm-bindgen/wasm-bindgen](https://github.com/wasm-bindgen/wasm-bindgen) | MIT or Apache 2.0 |
| cxxbridge (crate cxxbridge-cmd) | 1.0.206 | [github.com/dtolnay/cxx](https://github.com/dtolnay/cxx) | MIT or Apache 2.0 |
| squashfs-tools (`unsquashfs`, `appimage-inspect`) | Ubuntu apt | [github.com/plougher/squashfs-tools](https://github.com/plougher/squashfs-tools) | GPLv2+ |
| libsecret (`libsecret-1-0`) | Ubuntu apt | [gitlab.gnome.org/GNOME/libsecret](https://gitlab.gnome.org/GNOME/libsecret) | LGPLv2.1+ |
| mingw-w64 GCC (`gcc-mingw-w64-x86-64`, amd64) | Ubuntu apt | [www.mingw-w64.org](https://www.mingw-w64.org/) | GCC: GPLv3+ with the GCC runtime exception; mingw-w64 runtime: ZPL 2.1 and public domain |

### Runtime (`Dockerfile.torch`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| gersemi | locked in quality/gersemi/uv.lock | [github.com/BlankSpruce/gersemi](https://github.com/BlankSpruce/gersemi) | MPL 2.0 |
| ShellCheck | v0.12.0 | [github.com/koalaman/shellcheck](https://github.com/koalaman/shellcheck) | GPLv3+ |
| hadolint (amd64, arm64) | v2.20.0 | [github.com/hadolint/hadolint](https://github.com/hadolint/hadolint) | GPLv3 |
| gitleaks (amd64, arm64) | 8.30.1 | [github.com/gitleaks/gitleaks](https://github.com/gitleaks/gitleaks) | MIT |
| OrchestrANT | develop | [github.com/Kataglyphis/OrchestrANT](https://github.com/Kataglyphis/OrchestrANT) | MIT |
| NumPy | 2.6.0 | [numpy.org](https://numpy.org/) | BSD 3-Clause |
| auditwheel (`/opt/venv`) | 6.8.2 | [github.com/pypa/auditwheel](https://github.com/pypa/auditwheel) | MIT |
| brotli (`/opt/venv`, fontTools' WOFF2 codec) | 1.2.1 | [github.com/google/brotli](https://github.com/google/brotli) | MIT |
| patchelf (`/opt/venv`, auditwheel's dependency) | 0.19.3.0 | [github.com/NixOS/patchelf](https://github.com/NixOS/patchelf) | GPLv3+ |
| Playwright for Python (`/opt/venv`, amd64, arm64) | 1.66.1 | [github.com/microsoft/playwright-python](https://github.com/microsoft/playwright-python) | Apache 2.0 |
| Playwright's Firefox build (`/opt/ms-playwright`, amd64, arm64) | 1589 | [github.com/microsoft/playwright/tree/main/browser_patches/firefox](https://github.com/microsoft/playwright/tree/main/browser_patches/firefox) | MPL 2.0, with Playwright's patches |
| GenieX CLI (Linux arm64 CPU build) | 0.14.0 | [github.com/qualcomm/GenieX](https://github.com/qualcomm/GenieX) | BSD 3-Clause |

### LLM Stack (`llm-stack/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ollama | 0.40.26 | [github.com/ollama/ollama](https://github.com/ollama/ollama) | MIT |

### Build Tooling (build-time only, not in runtime images)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| dartdoc (on-demand API documentation tool) | 10.0.0 | [github.com/dart-lang/dartdoc](https://github.com/dart-lang/dartdoc) | BSD 3-Clause |
| ccache | Ubuntu apt | [ccache.dev](https://ccache.dev/) | GPLv3+ |
| sccache | Ubuntu apt | [github.com/mozilla/sccache](https://github.com/mozilla/sccache) | Apache 2.0 |
| Meson | latest (PyPI) | [mesonbuild.com](https://mesonbuild.com/) | Apache 2.0 |
| Ninja | latest (PyPI) | [ninja-build.org](https://ninja-build.org/) | Apache 2.0 |
| cargo-c (C-ABI build of gst-plugins-rs) | latest (crates.io) | [github.com/lu-zero/cargo-c](https://github.com/lu-zero/cargo-c) | MIT / Apache 2.0 |
| cerbero (GStreamer Android build system) | git default branch | [gitlab.freedesktop.org/gstreamer/cerbero](https://gitlab.freedesktop.org/gstreamer/cerbero) | LGPLv2.1+ |


## Webserver Image (`ghcr.io/kataglyphis/kataglyphis_beschleuniger:webserver`)

### Packages

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ubuntu | 26.04 | [ubuntu.com](https://ubuntu.com/) | GPLv2 / various |
| nginx | latest (apt) | [nginx.org](https://nginx.org/) | BSD 2-Clause |


## Windows Image (`ghcr.io/kataglyphis/kataglyphis_beschleuniger:winamd64`)

### Base Toolchain

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Windows Server Core | 2025 | [www.microsoft.com](https://www.microsoft.com/) | Microsoft EULA |
| Visual Studio Build Tools | 18 | [visualstudio.microsoft.com](https://visualstudio.microsoft.com/) | Microsoft EULA |
| Python (source-built, ClangCL) | 3.15.3 | [python.org](https://python.org/) | PSF License |
| CPython bundled externals (OpenSSL, SQLite, libffi, xz, bzip2, zlib, tcl/tk, expat, mpdecimal) | bundled with Python | [github.com/python/cpython-source-deps](https://github.com/python/cpython-source-deps) | various (Apache 2.0, MIT, PD, …) |
| CMake | 4.5.2 | [cmake.org](https://cmake.org/) | BSD 3-Clause |
| Vulkan SDK | 1.4.370.0 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache 2.0 |
| Rust toolchain | latest stable | [rust-lang.org](https://rust-lang.org/) | MIT / Apache 2.0 |
| WiX Toolset | latest | [wixtoolset.org](https://wixtoolset.org/) | MS-RL |
| Flutter SDK | 3.50.4 | [flutter.dev](https://flutter.dev/) | BSD 3-Clause |

### GPU Layer

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| CUDA | 13.5.1 | [developer.nvidia.com/cuda-toolkit](https://developer.nvidia.com/cuda-toolkit) | NVIDIA EULA |
| cuDNN | 9.29.0.40 | [developer.nvidia.com/cudnn](https://developer.nvidia.com/cudnn) | NVIDIA cuDNN EULA |
| TensorRT | 11.5.0.63 | [developer.nvidia.com/tensorrt](https://developer.nvidia.com/tensorrt) | NVIDIA TensorRT EULA |
| ONNX Runtime plugin EP for NVIDIA TensorRT (onnxruntime_ep_tensorrt.dll, C:\runtime\lib\onnxruntime-ep-tensorrt; nvidia variant, amd64) | 8b41c41d6d40fbfff475048c787aa98820237f2a | [github.com/onnxruntime/onnxruntime-ep-tensorrt](https://github.com/onnxruntime/onnxruntime-ep-tensorrt) | MIT; the texts of everything linked into it ship in C:\runtime\lib\onnxruntime-ep-tensorrt\licenses |
| Protocol Buffers + utf8_range (static, in onnxruntime_ep_tensorrt.dll) | 21.12 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (the bundled utf8_range) |
| ONNX (static, in onnxruntime_ep_tensorrt.dll) | e709452ef2bbc1d113faf678c24e6d3467696e83 | [github.com/onnx/onnx](https://github.com/onnx/onnx) | Apache 2.0 |
| Microsoft GSL (header-only, in onnxruntime_ep_tensorrt.dll) | 4.0.0 | [github.com/microsoft/GSL](https://github.com/microsoft/GSL) | MIT |
| FlatBuffers (static, in onnxruntime_ep_tensorrt.dll) | 23.5.26 | [github.com/google/flatbuffers](https://github.com/google/flatbuffers) | Apache 2.0 |
| AMD ROCm for Windows (TheRock tarball, C:\TheRock\build; rocm variant only) | 10.2.0 | [github.com/ROCm/TheRock](https://github.com/ROCm/TheRock) | per component: MIT (rocBLAS, hipBLASLt, MIOpen, rocFFT, rocRAND, rocSPARSE, hipcc, ...), BSD (rocSOLVER, hipCUB), Apache-2.0 (rocThrust, LLVM WITH LLVM-exception); the notices in share\doc ship with the tree. The HIP and OpenCL runtime DLLs carry no licence file and link AMD's prebuilt PAL: redistribution in a PUBLIC image is an owner decision |
| Khronos Vulkan loader (LunarG VulkanRT Components: vulkan-1.dll in System32 on the rocm variant; the pinned copy and its licence in C:\vulkan-loader, on PATH in the default and nvidia images; the arm64 bundle's copy and licence in C:\runtime\lavapipe) | 1.4.370.0 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache 2.0 (Khronos Vulkan-Loader) with MIT components (cJSON, Dave Gamble; joseph werle); VulkanRT-License.txt ships in C:\vulkan-loader |
| Mesa lavapipe (the CPU Vulkan ICD: lvp_icd.x86_64/aarch64.json + vulkan_lvp.dll in C:\runtime\lavapipe; mmozeiko/build-mesa, SHA256-pinned) | 26.3.3 | [github.com/mmozeiko/build-mesa](https://github.com/mmozeiko/build-mesa) | MIT (Mesa 3D; the 7z carries no licence text, so this release repository and mesa3d.org are the pointer) |
| PyTorch + TorchVision for ROCm (built from upstream source against TheRock's ROCm 10.2.0 SDK, kernels for gfx1201, gfx1200 and gfx1036, on AMD's rocm[libraries] runtime; rocm variant only) | torch 2.15.0+rocm10.2.0 and torchvision 0.29.2+rocm10.2.0 from the v2.15.0 / v0.29.2 tags (commits pinned as TORCH_ROCM_WINDOWS_*_COMMIT), with AMD's rocm-sdk runtime and device wheels for gfx1201, gfx1200 and gfx1036 (URL + SHA256 pinned as TORCH_ROCM_WINDOWS_*) | [github.com/pytorch/pytorch](https://github.com/pytorch/pytorch) | BSD 3-Clause (PyTorch, TorchVision); the bundled ROCm runtime as above (MIT/BSD/Apache-2.0 plus the HIP runtime without a licence file) |
| LiteRT Python (ai-edge-litert wheel: libLiteRt.dll, libLiteRtWebGpuAccelerator.dll and the _pywrap_* extensions, in the torch app venv on every amd64 variant: built from source for PYTHON_VERSION, CON91) | LITERT_VERSION from source for PYTHON_VERSION's cpXY (CON91); its libLiteRtWebGpuAccelerator.dll from the same-version PyPI wheel, pinned as LITERT_WINDOWS_WEBGPU_ACCELERATOR_SHA256 | [github.com/google-ai-edge/LiteRT](https://github.com/google-ai-edge/LiteRT) | Apache 2.0 (the wheel's METADATA, and since 2.3.0 LiteRT's LICENSE in its dist-info; no NOTICE text). libLiteRtWebGpuAccelerator.dll is a closed Google binary: LiteRT's Apache-2.0 wrapper around ML Drift, which LiteRT's WORKSPACE declares with no public URL; it imports only system DLLs, so Dawn/Tint (BSD 3-Clause) are linked in statically |

### Media Layer

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| GStreamer | 1.29.2 | [gstreamer.freedesktop.org](https://gstreamer.freedesktop.org/) | LGPLv2+; parts LGPLv2, LGPLv2.1, BSD, MIT, ISC, Apache 2.0 |
| libvpx (GStreamer meson port) | 1.16.0 | [www.webmproject.org/code](https://www.webmproject.org/code/) | BSD-3-Clause, ISC |
| SVT-JPEG-XS (GStreamer svtjpegxs plugin, amd64) | 0.9.0, per GStreamer's wrap file | [github.com/OpenVisualCloud/SVT-JPEG-XS](https://github.com/OpenVisualCloud/SVT-JPEG-XS) | BSD-2-Clause Plus Patent |
| GStreamer meson subprojects (glib, orc, libnice, x264, openh264, …) | per wrap files | [gstreamer.freedesktop.org](https://gstreamer.freedesktop.org/) | LGPLv2+ / GPL (x264) / BSD (openh264) |
| GStreamer Rust plugins rswebrtc and rsrtp (gst-plugins-rs net/webrtc, net/rtp) | 1.29.2 | [gitlab.freedesktop.org/gstreamer/gst-plugins-rs](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs) | MPL-2.0; crates MIT, Apache 2.0 and others |
| Rust crates linked into gstrswebrtc.dll and gstrsrtp.dll (gstreamer-rs, gtk-rs-core, tokio, rustls, ring, …) | pinned by gst-plugins-rs's Cargo.lock at the GStreamer tag | [gitlab.freedesktop.org/gstreamer/gst-plugins-rs](https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs) | MIT / Apache 2.0 / ISC / BSD / Unicode-3.0 / CDLA-Permissive-2.0 (per crate, 337 crates on 2026-10-05) |
| ONNX Runtime | v1.32.0 | [github.com/microsoft/onnxruntime](https://github.com/microsoft/onnxruntime) | MIT; parts Apache 2.0, BSD, MPL-2.0 |
| XNNPACK + pthreadpool + FP16 + FXdiv (static in onnxruntime.dll for its XNNPACK EP; amd64) | pinned by ONNX Runtime's cmake/deps.txt | [github.com/google/XNNPACK](https://github.com/google/XNNPACK) | BSD 3-Clause (XNNPACK) + BSD 2-Clause (pthreadpool) + MIT (FP16, FXdiv) |
| oneDNN (dnnl.dll for the DNNL EP, beside onnxruntime.dll and in the wheel's capi; amd64) | v3.0.1 | [github.com/uxlfoundation/oneDNN](https://github.com/uxlfoundation/oneDNN) | Apache 2.0; its LICENSE and THIRD-PARTY-PROGRAMS (Xbyak and others) ship in %ONNX_ROOT%\licenses\onednn and the wheel's ThirdPartyNotices.txt |
| llguidance (static in GenAI) | ONNX Runtime GenAI deps.txt 94fa3912 | [github.com/microsoft/llguidance](https://github.com/microsoft/llguidance) | MIT |
| ONNX Runtime GenAI | v0.20.0 | [github.com/microsoft/onnxruntime-genai](https://github.com/microsoft/onnxruntime-genai) | MIT; parts MPL-2.0, IJG, libpng |
| OpenCV | 5.1.0 | [opencv.org](https://opencv.org/) | Apache 2.0; parts BSD, MIT, Intel IPP and others |
| FFmpeg | n9.1 | [ffmpeg.org](https://ffmpeg.org/) | GPLv3+ (built with --enable-gpl --enable-version3); parts IJG, MIT, ISC, BSD |
| LiteRT (TensorFlow Lite) | v2.5.1 | [www.tensorflow.org/lite](https://www.tensorflow.org/lite) | Apache 2.0 |
| LiteRT-LM | 0.21.0 | [github.com/google-ai-edge/LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) | Apache 2.0 |
| Apache TVM | v0.27.0 | [tvm.apache.org](https://tvm.apache.org/) | Apache 2.0 |
| AMD AMF SDK headers (FFmpeg --enable-amf; rocm variant only) | v1.5.3 | [github.com/GPUOpen-LibrariesAndSDKs/AMF](https://github.com/GPUOpen-LibrariesAndSDKs/AMF) | MIT |
| Intel libvpl dispatcher (FFmpeg --enable-libvpl, static; Windows amd64) | 2.18.0 | [github.com/intel/libvpl](https://github.com/intel/libvpl) | MIT |
| Vulkan SDK headers + glslc (FFmpeg --enable-vulkan; rocm variant only) | 1.4.370.0 | [vulkan.lunarg.com](https://vulkan.lunarg.com/) | Apache-2.0 OR MIT (Vulkan-Headers; no election recorded, so both are listed) and MIT (SPIRV-Headers); glslc is build-time only |

### ONNX Runtime WebGPU EP (rocm variant only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Dawn WebGPU + Tint (statically linked into the chain onnxruntime.dll and onnxruntime_pybind11_state.pyd: C:\runtime\lib\onnxruntime-source and every chain onnxruntime wheel) | v20261013.193955 | [github.com/google/dawn](https://github.com/google/dawn) | BSD 3-Clause (Dawn/Tint; the text ships in the wheel's onnxruntime\ThirdPartyNotices.txt as ORT's own 'dawn' entry) + Apache 2.0 (SPIRV-Tools: Dawn configures it, and the header-only SPIRV-Headers, whenever DAWN_USE_BUILT_DXC is ON; listed until a link map shows the D3D12-only, SPIR-V-off build leaves it out). jinja2 and markupsafe (BSD 3-Clause) run at build time only, as Dawn's code generator, and are not shipped |
| DirectX Shader Compiler for the ORT WebGPU EP (dxcompiler.dll beside the chain onnxruntime.dll and in onnxruntime\capi of every chain wheel) | v1.10.2611 | [github.com/microsoft/DirectXShaderCompiler](https://github.com/microsoft/DirectXShaderCompiler) | NCSA (LLVM) + Microsoft Software License Terms (LICENSE-MS.txt, read as applying until reviewed); all three texts ship in C:\runtime\lib\onnxruntime-source\licenses\directx-shader-compiler and are appended to the wheel's onnxruntime\ThirdPartyNotices.txt |

### llama.cpp HIP and Vulkan (rocm variant only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| llama.cpp HIP (ggml-hip.dll built from the pinned tag's source against TheRock, linking the image's HIP runtime; llama-server.exe and the other tools from the same tag's official Windows CPU zip) | 13852 | [github.com/ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | MIT; the zip carries no llama.cpp licence text, so LICENSE is fetched at the pinned tag (sha256-pinned) and ships in C:\runtime\opt\llama.cpp-hip\licenses\llama.cpp |
| llama.cpp (official prebuilt Windows Vulkan release of the same build: ggml-vulkan.dll, llama-server.exe and the other tools) | 13852 | [github.com/ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | MIT; the zip carries no llama.cpp licence text, so the same tag's LICENSE (sha256-pinned) ships in C:\runtime\opt\llama.cpp-vulkan\licenses\llama.cpp |
| LLVM OpenMP runtime (libomp.dll, bundled in both llama.cpp zips: CPU and Vulkan) | as bundled in the pinned llama.cpp zips (sha256-pinned; the two copies are byte-identical) | [github.com/llvm/llvm-project/tree/main/openmp](https://github.com/llvm/llvm-project/tree/main/openmp) | Apache 2.0 with LLVM Exceptions (older code also under the legacy NCSA/MIT terms); LICENSE-LLVM-OpenMP ships beside each copy, in C:\runtime\opt\llama.cpp-hip and C:\runtime\opt\llama.cpp-vulkan |

### MIGraphX + ORT plugin EP (rocm variant only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| AMD MIGraphX (source-built against TheRock, C:\runtime\lib\migraphx) | 2.19.0 | [github.com/ROCm/AMDMIGraphX](https://github.com/ROCm/AMDMIGraphX) | MIT; the texts of everything linked into it ship in C:\runtime\lib\migraphx\licenses |
| abseil-cpp (static, in MIGraphX through protobuf) | 20250512.0 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |
| Protocol Buffers + utf8_range (static, in migraphx_onnx.dll) | 30.0 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (the bundled utf8_range) |
| msgpack-c (header-only, in migraphx.dll) | 3.3.0 | [github.com/msgpack/msgpack-c](https://github.com/msgpack/msgpack-c) | Boost 1.0 (its bundled Boost Predef/Preprocessor too) |
| SQLite amalgamation (static, in migraphx.dll) | 3500400 | [www.sqlite.org](https://www.sqlite.org/) | Public domain (the SQLite blessing; no text to ship) |
| nlohmann/json (header-only, in migraphx.dll; TheRock's copy) | as shipped in TheRock | [github.com/nlohmann/json](https://github.com/nlohmann/json) | MIT (TheRock ships no licence file for it, so the header's own copyright + SPDX notice is staged instead) |
| ONNX Runtime plugin EP for AMD GPUs (migraphx-ep.dll, C:\runtime\lib\onnxruntime-ep-amdgpu) | 58afd43bc4c2ddc7582712e1d75cbfd4c3bb03fc | [github.com/onnxruntime/onnxruntime-ep-amdgpu](https://github.com/onnxruntime/onnxruntime-ep-amdgpu) | MIT, Apache 2.0, BSD-3-Clause, BSL-1.0; texts in C:\runtime\lib\onnxruntime-ep-amdgpu\licenses |
| fmt (static, in migraphx-ep.dll) | 12.1.0 | [github.com/fmtlib/fmt](https://github.com/fmtlib/fmt) | MIT |
| Microsoft GSL (header-only, in migraphx-ep.dll) | 4.2.1 | [github.com/microsoft/GSL](https://github.com/microsoft/GSL) | MIT |
| range-v3 (header-only, in migraphx-ep.dll) | 0.12.0 | [github.com/ericniebler/range-v3](https://github.com/ericniebler/range-v3) | Boost 1.0 (its LICENSE.txt also carries the libc++ and SGI/HP notices of adapted code) |
| ONNX (static, in migraphx-ep.dll) | 1.21.0 | [github.com/onnx/onnx](https://github.com/onnx/onnx) | Apache 2.0 |
| FlatBuffers (static, in migraphx-ep.dll) | 25.12.19 | [github.com/google/flatbuffers](https://github.com/google/flatbuffers) | Apache 2.0 |
| Protocol Buffers + utf8_range (static, in migraphx-ep.dll) | 34.1 | [github.com/protocolbuffers/protobuf](https://github.com/protocolbuffers/protobuf) | BSD 3-Clause + MIT (the bundled utf8_range) |
| abseil-cpp (static, in migraphx-ep.dll through protobuf) | 20250512.1 | [github.com/abseil/abseil-cpp](https://github.com/abseil/abseil-cpp) | Apache 2.0 |

### Build Tooling (build-time only)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Scoop package manager | latest | [scoop.sh](https://scoop.sh/) | Unlicense / MIT |
| Scoop-installed tools (7-Zip, innounp, LLVM, ninja, NASM, CMake, Vulkan SDK, cppcheck, nano, uv, NuGet, zlib, pkg-config, ripgrep, make, gawk, OpenSSL) | pinned in versions.env, each download SHA256-checked (windows/scripts/host/scoop-pins.json); OpenSSL's installers come through the asset mirror | [scoop.sh](https://scoop.sh/) | various (GPL, Apache 2.0, BSD, zlib) |
| NSIS (C:\nsis: the final stage's pinned makensis, first on PATH; a setup built with it carries the stub of its compressor) | 3.13 | [nsis.sourceforge.io](https://nsis.sourceforge.io/) | zlib (NSIS and its zlib stub) + bzip2 1.0.6 (the bzip2 stub) + CPL-1.0 (the LZMA stub); COPYING ships in C:\nsis |
| sccache (Windows lane) | 0.23.0 | [github.com/mozilla/sccache](https://github.com/mozilla/sccache) | Apache 2.0 |
| vcpkg | master | [github.com/microsoft/vcpkg](https://github.com/microsoft/vcpkg) | MIT |
| vcpkg packages (zlib, protobuf — linked into builds) | vcpkg baseline | [github.com/microsoft/vcpkg](https://github.com/microsoft/vcpkg) | Zlib / BSD 3-Clause |


## Documentation Image (`pandoc_all`)

### Document Toolchain (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ubuntu | 26.04 | [ubuntu.com](https://ubuntu.com/) | GPLv2 / various (individual packages) |
| Pandoc | 3.15 | [github.com/jgm/pandoc](https://github.com/jgm/pandoc) | GPLv2+ |
| TeX Live (texlive-full) | Ubuntu apt | [tug.org/texlive](https://tug.org/texlive/) | Collection; per package LPPL / GPL / X11 / modified BSD |
| Latin Modern fonts (lmodern) | Ubuntu apt | [www.gust.org.pl/projects/e-foundry/latin-modern](http://www.gust.org.pl/projects/e-foundry/latin-modern) | GUST Font License (LPPL-style) |
| Ghostscript | Ubuntu apt | [www.ghostscript.com](https://www.ghostscript.com/) | AGPLv3+ |
| ImageMagick | Ubuntu apt | [imagemagick.org](https://imagemagick.org/) | ImageMagick License (Apache 2.0-style) |

### Python (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Python | Ubuntu apt (python3-full) | [python.org](https://python.org/) | PSF License |
| uv | 0.14.0 | [github.com/astral-sh/uv](https://github.com/astral-sh/uv) | Apache 2.0 / MIT |
| Pygments | pinned by uv.lock | [pygments.org](https://pygments.org/) | BSD 2-Clause |

### Base Utilities (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| GNU C Library locales (locales) | Ubuntu apt | [www.gnu.org/software/libc](https://www.gnu.org/software/libc/) | LGPLv2.1+ |
| curl | Ubuntu apt | [curl.se](https://curl.se/) | curl (MIT/X-style) |
| GNU Wget | Ubuntu apt | [www.gnu.org/software/wget](https://www.gnu.org/software/wget/) | GPLv3+ |
| ca-certificates | Ubuntu apt | [packages.ubuntu.com/ca-certificates](https://packages.ubuntu.com/ca-certificates) | MPL-2.0 (CA bundle) / GPLv2+ (packaging) |
| less | Ubuntu apt | [www.greenwoodsoftware.com/less](https://www.greenwoodsoftware.com/less/) | GPLv3+ or Less License |
| sudo | Ubuntu apt | [www.sudo.ws](https://www.sudo.ws/) | ISC (with BSD-2/3-Clause parts) |

### Vendored LaTeX Themes (`third_party/DocumANTation/Dockerfile`)

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| awesome-beamer (fork of LukasPietzschmann/awesome-beamer) | git submodule | [github.com/Kataglyphis/awesome-beamer](https://github.com/Kataglyphis/awesome-beamer) | BSD 3-Clause |
| smile (fork of LukasPietzschmann/smile) | git submodule | [github.com/Kataglyphis/smile](https://github.com/Kataglyphis/smile) | BSD 3-Clause |


## Host Build Infrastructure (runs on the build host)

### Container Engines & Builders

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| nerdctl (Linux builds & container runs) | host install | [github.com/containerd/nerdctl](https://github.com/containerd/nerdctl) | Apache 2.0 |
| containerd | host install | [containerd.io](https://containerd.io/) | Apache 2.0 |
| BuildKit (buildkitd) | host install | [github.com/moby/buildkit](https://github.com/moby/buildkit) | Apache 2.0 |
| crane | v0.22.1 | [github.com/google/go-containerregistry](https://github.com/google/go-containerregistry) | Apache 2.0 |
| Stevedore (Windows builds — bundled docker.exe) | host install | [github.com/slonopotamus/stevedore](https://github.com/slonopotamus/stevedore) | Apache 2.0 |
| GenieX (on-device LLM/VLM runtime for Snapdragon; WSL2 client + Windows host server) | host install (GenieX CLI v0.6.1) | [github.com/qualcomm/GenieX](https://github.com/qualcomm/GenieX) | BSD 3-Clause |

### Host Quality Tools

| Software | Version | Repository | License |
| --- | --- | --- | --- |
| Ruff | 0.17.8 | [github.com/astral-sh/ruff](https://github.com/astral-sh/ruff) | MIT |
| ty | 1.5.0 | [github.com/astral-sh/ty](https://github.com/astral-sh/ty) | MIT |
| Ansible | pinned in linux/ansible/requirements.txt | [github.com/ansible-community/ansible-build-data](https://github.com/ansible-community/ansible-build-data) | GPL-3.0-or-later |
| ansible-lint | pinned in linux/ansible/requirements-lint.txt | [github.com/ansible/ansible-lint](https://github.com/ansible/ansible-lint) | GPL-3.0-or-later |
| markdown-it-py (quality analysis) | locked in quality/uv.lock | [github.com/executablebooks/markdown-it-py](https://github.com/executablebooks/markdown-it-py) | MIT |
| Playwright (Flutter browser smoke and quality analysis) | locked in quality/uv.lock | [github.com/microsoft/playwright-python](https://github.com/microsoft/playwright-python) | Apache 2.0 |
| greenlet (Playwright dependency) | locked in quality/uv.lock | [github.com/python-greenlet/greenlet](https://github.com/python-greenlet/greenlet) | MIT and PSF 2.0 |
| pyee (Playwright dependency) | locked in quality/uv.lock | [github.com/jfhbrook/pyee](https://github.com/jfhbrook/pyee) | MIT |
| typing-extensions (Playwright dependency) | locked in quality/uv.lock | [github.com/python/typing_extensions](https://github.com/python/typing_extensions) | PSF 2.0 |
| pytest (quality analysis) | locked in quality/uv.lock | [github.com/pytest-dev/pytest](https://github.com/pytest-dev/pytest) | MIT |
| PyYAML (quality analysis) | locked in quality/uv.lock | [github.com/yaml/pyyaml](https://github.com/yaml/pyyaml) | MIT |


---

## What these licences require

Every obligation below is triggered by at least one component actually shipped in an image on this page. This is a structured reading of the licence texts, not legal advice.

- **keep-notice** — Reproduce the upstream copyright notice with the distributed binary.
- **include-text** — Ship the full licence text alongside the binary.
- **state-changes** — Mark modified files as changed, and say what was changed.
- **notice-file** — Propagate the upstream NOTICE file if one exists.
- **offer-source** — Provide the complete corresponding source, or a written offer valid for three years. Publishing the binary without either is the obligation most often missed.
- **allow-relink** — Let the recipient replace the library and relink. Shipping it as a shared object, as this project does, satisfies the mechanism; the notice and text are still required.
- **network-source** — AGPL section 13: users interacting with the software OVER A NETWORK must be offered its source. This reaches further than the GPL and is worth checking against how the component is actually exposed.
- **same-licence** — Derivative works of this component must carry the same licence.
- **eula-review** — Proprietary terms. Redistribution is NOT automatically granted -- the vendor EULA decides whether this component may ship in a published image at all. This is a legal question, not a documentation one.


---

## Corresponding source

The components below are copyleft-licensed, so their source must accompany the binaries. Each entry names the exact upstream and the revision this project builds, any patches applied on top, and — where the build configuration is what determines the licence — the flags used.

If a link ever fails to resolve, the obligation stands: request the corresponding source and it will be provided.

### Ubuntu — Linux Images

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### GCC (host + cross) — Linux Images

- **Licence:** GPL-3.0-or-later WITH GCC-exception-3.1
- **Source:** <https://ftp.gnu.org/gnu/gcc/>
- **Revision:** 16.2.0
- Built unmodified from the GNU release tarball. The Runtime Library Exception covers programs COMPILED with GCC; it does not cover shipping GCC itself, which the runtime image does.

### ONNX Runtime — Linux Images

- **Licence:** MIT AND Apache-2.0 AND BSD-3-Clause AND BSD-2-Clause AND MPL-2.0 AND BSL-1.0 AND LicenseRef-Giesen-float16 AND Apache-2.0 WITH LLVM-exception
- **Source:** <https://github.com/microsoft/onnxruntime>
- **Revision:** v1.32.0
- cmake/deps.txt pins Eigen (MPL-2.0).

### ONNX Runtime GenAI — Linux Images

- **Licence:** MIT AND MPL-2.0 AND BSL-1.0 AND IJG AND libpng-2.0 AND Zlib AND HPND AND (Unlicense OR MIT-0)
- **Source:** <https://github.com/microsoft/onnxruntime-genai>
- **Revision:** v0.20.0
- UniLib (MPL-2.0) lies in onnxruntime-extensions, pinned in cmake/deps.txt.

### GStreamer — Linux Images

- **Licence:** LGPL-2.0-or-later AND LGPL-2.1-or-later AND LGPL-2.1-only AND LGPL-2.0-only AND BSD-2-Clause AND BSD-3-Clause AND MIT AND ISC AND Apache-2.0 AND LicenseRef-Ooura-Bessel
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gstreamer>
- **Revision:** 1.29.2

### GStreamer Rust plugins (gst-plugins-rs) — Linux Images

- **Licence:** MPL-2.0 AND MIT AND Apache-2.0 AND ISC AND CDLA-Permissive-2.0 AND Unicode-3.0 AND Unicode-DFS-2016 AND BSD-2-Clause-Views AND BSD-2-Clause AND BSD-3-Clause
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gst-plugins-rs>
- **Revision:** 1.29.2

### FFmpeg — Linux Images

- **Licence:** GPL-3.0-or-later AND IJG-short AND MIT AND ISC AND BSD-2-Clause AND BSD-3-Clause AND BSD-1-Clause AND Zlib AND BSL-1.0 AND LicenseRef-SoX
- **Source:** <https://git.ffmpeg.org/ffmpeg.git>
- **Revision:** n9.1
- **Build configuration:** `--enable-gpl --enable-version3 --enable-libx264 --enable-libx265`
- Those flags are what make the shipped binary GPLv3, rather than FFmpeg's default LGPL.

### FFmpeg codec libraries (x264, x265, libvpx, aom, dav1d, SVT-AV1, opus, LAME, vorbis, libass, twolame) — Linux Images

- **Licence:** GPL-2.0-or-later AND LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### libcamera — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://git.libcamera.org/libcamera/libcamera.git>
- **Revision:** v0.8.0

### FreeType — Linux Images

- **Licence:** GPL-2.0-or-later OR FTL
- **Source:** <https://download.savannah.gnu.org/releases/freetype/>
- **Revision:** 2.15.0
- Dual-licensed. This project elects the FTL, which needs only notice and text; the source pointer is provided anyway.

### GObject-Introspection — Linux Images

- **Licence:** LGPL-2.0-or-later
- **Source:** <https://gitlab.gnome.org/GNOME/gobject-introspection>
- **Revision:** 1.86.0

### Eigen (in ExecuTorch) — Linux Images

- **Licence:** MPL-2.0
- **Source:** <https://gitlab.com/libeigen/eigen>
- **Revision:** —

### Android builds of LiteRT / ONNX Runtime / OpenCV / GStreamer — Linux Images

- **Licence:** Apache-2.0 AND MIT AND LGPL-2.0-or-later
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gstreamer>
- **Revision:** same refs as the Media Layer rows above

### HailoRT hailonet GStreamer element — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://github.com/hailo-ai/hailort>
- **Revision:** 5.5.0

### TAPPAS — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://github.com/hailo-ai/tappas>
- **Revision:** 5.5.0

### libzmq (TAPPAS zmq elements) — Linux Images

- **Licence:** MPL-2.0
- **Source:** <https://github.com/zeromq/libzmq>
- **Revision:** 4.3.5

### Flet desktop and web client (built from client/) — Linux Images

- **Licence:** Apache-2.0 AND BSD-3-Clause AND MIT AND BSD-2-Clause AND MPL-2.0 AND OFL-1.1
- **Source:** <https://pub.dev/>
- **Revision:** —
- Packages and versions: linux/scripts/06-packaging/flet-client.pubspec.lock (riscv64: flet-client.riscv64.pubspec.lock) and /opt/flet-client/pubspec.lock. MPL-2.0 sources: https://pub.dev/packages/dbus, /nm and /upower, unmodified.

### GTK 3 (libgtk-3-0t64, the Flet client's toolkit; bundles copy it with the libraries it needs) — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu package libgtk-3-0t64. Source: `apt-get source libgtk-3-0t64` on the matching release. Bundles copy it with the licence texts its copyright names (docs/python-app-bundles.md).

### Android Emulator (amd64) — Linux Images

- **Licence:** Apache-2.0 AND GPL-2.0-only AND LicenseRef-Proprietary-EULA
- **Source:** <https://android.googlesource.com/platform/external/qemu>
- **Revision:** emu-master-dev
- NOTICE.csv in the emulator directory names the source of every bundled component.

### Android 15 (API 35) system image, Google APIs x86_64 (amd64) — Linux Images

- **Licence:** Apache-2.0 AND GPL-2.0-only AND LicenseRef-Proprietary-EULA
- **Source:** <https://android.googlesource.com/platform/manifest>
- **Revision:** android15-release
- NOTICE.txt beside system.img maps each file to its licence; the goldfish kernel is in android.googlesource.com/kernel/common.

### Xtensa Rust, the `esp` toolchain, with its LLVM and GCC (`/opt/esp32/rustup`) — Linux Images

- **Licence:** Apache-2.0 AND Apache-2.0 WITH LLVM-exception AND GPL-3.0-or-later WITH GCC-exception-3.1
- **Source:** <https://github.com/esp-rs/rust-build>
- **Revision:** 1.100.0.0
- The release names its Rust, LLVM and GCC sources; the GCC is espressif/crosstool-NG at the esp-gcc tag espup installs.

### ESP-IDF and its esp32s3 tools (`/opt/esp-idf`, `/opt/esp-idf-tools`) — Linux Images

- **Licence:** Apache-2.0 AND GPL-3.0-or-later WITH GCC-exception-3.1 AND GPL-2.0-or-later
- **Source:** <https://github.com/espressif/esp-idf>
- **Revision:** v5.5.6
- tools/tools.json at the tag names each tool's version; GCC is espressif/crosstool-NG and OpenOCD espressif/openocd-esp32 at those versions.

### squashfs-tools (`unsquashfs`, `appimage-inspect`) — Linux Images

- **Licence:** GPL-2.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### libsecret (`libsecret-1-0`) — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### mingw-w64 GCC (`gcc-mingw-w64-x86-64`, amd64) — Linux Images

- **Licence:** GPL-3.0-or-later WITH GCC-exception-3.1 AND ZPL-2.1
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### gersemi — Linux Images

- **Licence:** MPL-2.0
- **Source:** <https://github.com/BlankSpruce/gersemi>
- **Revision:** locked in quality/gersemi/uv.lock

### ShellCheck — Linux Images

- **Licence:** GPL-3.0-or-later
- **Source:** <https://github.com/koalaman/shellcheck>
- **Revision:** v0.12.0

### hadolint (amd64, arm64) — Linux Images

- **Licence:** GPL-3.0-only
- **Source:** <https://github.com/hadolint/hadolint>
- **Revision:** v2.20.0

### patchelf (`/opt/venv`, auditwheel's dependency) — Linux Images

- **Licence:** GPL-3.0-or-later
- **Source:** <https://pypi.org/project/patchelf/>
- **Revision:** 0.19.3.0
- The PyPI sdist of the pinned version carries the patchelf source its wheel is built from.

### Playwright's Firefox build (`/opt/ms-playwright`, amd64, arm64) — Linux Images

- **Licence:** MPL-2.0
- **Source:** <https://github.com/microsoft/playwright>
- **Revision:** 1.66.1
- browser_patches/firefox/UPSTREAM_CONFIG.sh at the release tag names the Firefox commit; the directory holds Playwright's patches on it.

### ccache — Linux Images

- **Licence:** GPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### cerbero (GStreamer Android build system) — Linux Images

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://gitlab.freedesktop.org/gstreamer/cerbero>
- **Revision:** default branch
- Build-time only; never shipped in a runtime image.

### Ubuntu — Webserver Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### CPython bundled externals (OpenSSL, SQLite, libffi, xz, bzip2, zlib, tcl/tk, expat, mpdecimal) — Windows Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://github.com/python/cpython-source-deps>
- **Revision:** as bundled by the pinned CPython
- Redistributed unmodified as part of the CPython build.

### GStreamer — Windows Image

- **Licence, source and revision:** as [GStreamer — Linux Images](#gstreamer--linux-images)
- **Patches applied:** `windows/scripts/patches/gstreamer/003-onnxinference-wide-model-path.patch`

### GStreamer meson subprojects (glib, orc, libnice, x264, openh264, …) — Windows Image

- **Licence:** LGPL-2.0-or-later AND GPL-2.0-or-later AND BSD-2-Clause
- **Source:** <https://gitlab.freedesktop.org/gstreamer/gstreamer/-/tree/main/subprojects>
- **Revision:** the release's wrap files
- x264 is GPL and makes this set copyleft.

### GStreamer Rust plugins rswebrtc and rsrtp (gst-plugins-rs net/webrtc, net/rtp) — Windows Image

- **Licence, source and revision:** as [GStreamer Rust plugins (gst-plugins-rs) — Linux Images](#gstreamer-rust-plugins-gst-plugins-rs--linux-images)
- Built from the gstreamer-<version> tag (GitHub mirror) by Build-GstreamerFromSource.ps1 phase 8b, with upstream's Cargo.lock (--locked) and the three patches of windows/scripts/patches/gst-plugins-rs.

### ONNX Runtime — Windows Image

- **Licence, source and revision:** as [ONNX Runtime — Linux Images](#onnx-runtime--linux-images)
- cmake/deps.txt pins Eigen (MPL-2.0).

### ONNX Runtime GenAI — Windows Image

- **Licence, source and revision:** as [ONNX Runtime GenAI — Linux Images](#onnx-runtime-genai--linux-images)
- UniLib (MPL-2.0) lies in onnxruntime-extensions, pinned in cmake/deps.txt.

### FFmpeg — Windows Image

- **Licence, source, revision and build configuration:** as [FFmpeg — Linux Images](#ffmpeg--linux-images)
- **Patches applied:** `windows/scripts/patches/ffmpeg/001-allow-msys-builds.patch`

### Scoop-installed tools (7-Zip, innounp, LLVM, ninja, NASM, CMake, Vulkan SDK, cppcheck, nano, uv, NuGet, zlib, pkg-config, ripgrep, make, gawk, OpenSSL) — Windows Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://scoop.sh/>
- **Revision:** —
- Build-time tooling installed from upstream publishers; each carries its own source location. sccache is the exception -- see its own row, it is installed from the official release zip.

### NSIS (C:\nsis: the final stage's pinned makensis, first on PATH; a setup built with it carries the stub of its compressor) — Windows Image

- **Licence:** Zlib AND bzip2-1.0.6 AND CPL-1.0
- **Source:** <https://sourceforge.net/projects/nsis/files/NSIS%203/>
- **Revision:** 3.13
- Redistributed unmodified; nsis-<version>-src.tar.bz2 sits beside the zip. CPL-1.0 is why kataglyphis_cpack_common selects the zlib compressor.

### Ubuntu — Documentation Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### Pandoc — Documentation Image

- **Licence:** GPL-2.0-or-later
- **Source:** <https://github.com/jgm/pandoc>
- **Revision:** 3.15

### TeX Live (texlive-full) — Documentation Image

- **Licence:** LicenseRef-Distro-Bundle
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### Ghostscript — Documentation Image

- **Licence:** AGPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive. AGPL section 13 also reaches network-exposed use -- check how this component is exposed.

### GNU C Library locales (locales) — Documentation Image

- **Licence:** LGPL-2.1-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### GNU Wget — Documentation Image

- **Licence:** GPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### ca-certificates — Documentation Image

- **Licence:** MPL-2.0 AND GPL-2.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### less — Documentation Image

- **Licence:** GPL-3.0-or-later
- **Source:** <https://archive.ubuntu.com/ubuntu/>
- **Revision:** —
- Unmodified Ubuntu binary package. Source: `apt-get source <pkg>` on the matching release, or the Ubuntu source archive.

### Ansible — Host Build Infrastructure (runs on the build host)

- **Licence:** GPL-3.0-or-later
- **Source:** <https://github.com/ansible-community/ansible-build-data>
- **Revision:** pinned in linux/ansible/requirements.txt

### ansible-lint — Host Build Infrastructure (runs on the build host)

- **Licence:** GPL-3.0-or-later
- **Source:** <https://github.com/ansible/ansible-lint>
- **Revision:** pinned in linux/ansible/requirements-lint.txt


## Modified components

This project patches the following upstreams before redistributing them. Both the Apache-2.0 and the GPL families require that modification be stated.

- **MIGraphX — Linux Images** — The prepared Linux source build preserves negative zero-padding semantics and selects the pinned interpreter, paired Python config and extension ABI. Patches: `linux/scripts/patches/migraphx/001-preserve-zero-pad-maxpool.patch`, `linux/scripts/patches/migraphx/002-select-pinned-python.patch`.
- **GStreamer — Windows Image** — The Windows build fixes onnxinference's model path, and carries upstream GStreamer commit 17d22abe89 in gst-plugins-bad's ext/dtls/gstdtlsconnection.c (an empty BIO read signals retry, not EOF) until GSTREAMER_VERSION moves past 1.29.2. Patches: `windows/scripts/patches/gstreamer/003-onnxinference-wide-model-path.patch`.
- **FFmpeg — Windows Image** — The Windows build patches configure to allow MSYS2 builds. Patches: `windows/scripts/patches/ffmpeg/001-allow-msys-builds.patch`.

Each patch is in this repository at the path shown, and travels with the corresponding source above.


---

## Flutter Web Frontend

Das Web-Frontend verwendet das Flutter SDK und mehrere Dart/Flutter-Pakete.
Die vollständigen Lizenztexte sind in der Anwendung unter
`/assets/NOTICES` gebündelt (automatisch vom Flutter-Build generiert).
