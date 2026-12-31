#!/usr/bin/env python3
"""Refresh the versions.env keys Renovate does not own, with the *_SHA256/*_COMMIT pins a bump drags along.

After --write: sync_versions.py --write, verify-arg-consistency.sh, preflight.sh (AGENTS.md § Version Bumping).
"""
from __future__ import annotations

import argparse
import re
import sys
from collections.abc import Callable, Sequence
from pathlib import Path
from typing import Any

type Spec = Callable[[str], tuple[str, dict[str, str]]]

# Run as a script this file is __main__; alias it so the spec modules do not import a second copy.
if __name__ == "__main__":
    sys.modules.setdefault("bump_versions", sys.modules[__name__])

from bump_approve import approved, print_owner_decided, selection
from bump_audit import audit_sha_pairs
from bump_fetch import (  # noqa: F401  re-exported: tests and the spec modules reach these as bv.<name>
    _EMPTY_SHA256,
    _GITHUB_HOSTS,
    PRERELEASE_RX,
    UA,
    FetchError,
    _headers,
    _nuget_pkg_latest,
    _stream_digests,
    _urlopen,
    _vkey,
    artifact_exists,
    asset_sha256,
    gh_archive_sha256,
    gh_asset_digest,
    gh_latest,
    http_bytes,
    http_json,
    http_text,
    ls_remote_branch_commit,
    ls_remote_tag_commit,
    ls_remote_tags,
    manifest_digest,
    nvidia_redist_latest,
    sha256_of_gz_stream,
    sha256_of_url,
    sha256_of_url_checked,
    url_present,
)
from bump_images import (  # noqa: F401  re-exported: tests and the spec modules reach these as bv.<name>
    _CUDA_WINDOWS_ARM64_COMPONENTS,
    _DEEPSTREAM_OSS_DEPS,
    _DEEPSTREAM_TRT_DEBS,
    _ROCM_TARBALL_BASE,
    TENSORRT_WINDOWS_ZIP_SHA_KEYS,
    _asset_pins,
    cargo_qa_pins,
    cuda_network_installer_sha256,
    cuda_windows_arm64_pins,
    cudnn_windows_arm64_sha256,
    deepstream_oss_pins,
    deepstream_pins,
    deepstream_trt_pins,
    gitleaks_pins,
    gstreamer_git_wrap,
    gstreamer_wrap_pin,
    hailo_protobuf_version,
    lavapipe_pins,
    mold_pins,
    nvidia_apt_packages,
    ort_dawn_row,
    oxidant_locked,
    rocm_windows_tarball_url,
    spec_cargo_audit,
    spec_cargo_deny,
    spec_cargo_mutants,
    spec_cargo_tarpaulin,
    spec_cuda,
    spec_cudnn,
    spec_cxxbridge,
    spec_dav1d,
    spec_deepstream,
    spec_deepstream_trt,
    spec_ffmpeg_tag_commit,
    spec_flutter_riscv64_main,
    spec_flutter_rust_bridge,
    spec_geniex,
    spec_gitleaks,
    spec_googletest,
    spec_hailo_cppzmq,
    spec_hailo_libzmq,
    spec_hailo_protobuf,
    spec_hailort,
    spec_lavapipe,
    spec_libvpl,
    spec_libvpx_meson_commit,
    spec_llama_cpp_hip,
    spec_mold,
    spec_nv_codec_headers_commit,
    spec_openvino_commit,
    spec_ort_dnnl,
    spec_ort_emsdk,
    spec_ort_webgpu_dawn,
    spec_ort_webgpu_dxc,
    spec_pytorch_cuda_index,
    spec_rocm_windows,
    spec_slang,
    spec_sqlite3_wasm,
    spec_tappas,
    spec_tensorflow_c,
    spec_tensorrt,
    spec_wasm_bindgen,
    spec_wasm_pack,
    spec_webdavclient,
    spec_x264_meson,
    spec_x265,
    sqlite3_wasm_pin,
    tensorrt_windows_zip_url,
    wasm_bindgen_pins,
    web_lane_pins,
    x265_pin,
)
from bump_specs_esp import spec_espflash, spec_espup
from bump_specs_web import spec_executorch, spec_wllama
from bump_specs_windows import (  # noqa: F401  re-exported: tests and the spec modules reach these as bv.<name>
    _VULKAN_WINDOWS_VERSIONS,
    nsis_version_from_tag,
    nsis_zip_sha256,
    scoop_asset_sha256,
    scoop_manifest_assets,
    scoop_pins,
    spec_nsis,
    spec_openssl_windows,
    spec_scoop,
    spec_vulkan,
    spec_windows_ltsc,
    spec_wix,
    spec_wix_firewall,
    spec_wix_ui,
    vulkan_rt_windows_version,
    vulkan_rt_windows_zip_sha256,
    vulkan_rt_zip_url,
)
from bump_tools import (  # noqa: F401  re-exported: tests and the spec modules reach these as bv.<name>
    _same_major_node,
    android_cmdline_tools_builds,
    android_ndk_stable_versions,
    binaryen_assets,
    binaryen_release,
    flet_manifest_extras,
    flet_release_date,
    held_note,
    litecore_version_from_litert,
    node_pins,
    playwright_firefox_revision,
    qairt_version_from_litert,
    spec_abseil,
    spec_actionlint,
    spec_amf_headers,
    spec_android_ndk,
    spec_android_sdk,
    spec_appimagetool,
    spec_binaryen,
    spec_cargo_c,
    spec_chrome_for_testing,
    spec_cmake,
    spec_crane,
    spec_flet_python_build,
    spec_flutter,
    spec_garage,
    spec_genai_extensions_commit,
    spec_genai_llguidance_commit,
    spec_git,
    spec_gstreamer,
    spec_hadolint,
    spec_litecore,
    spec_llvm_commit,
    spec_node,
    spec_nuget,
    spec_ollama,
    spec_onnxruntime_genai_windows_commit,
    spec_onnxruntime_windows_commit,
    spec_osv_scanner,
    spec_pandoc,
    spec_pester,
    spec_playwright_firefox,
    spec_psscriptanalyzer,
    spec_pwsh,
    spec_python,
    spec_qnn_sdk,
    spec_renovate_node,
    spec_rust,
    spec_rustup,
    spec_sccache,
    spec_shellcheck,
    spec_slang_commit,
    spec_temurin_jdk_windows,
    spec_tvm_commit,
    spec_ubuntu_digest,
    spec_uv,
    spec_windows_digest,
    temurin_jdk_zip_url,
)

REPO_ROOT = Path(__file__).resolve().parents[2]
VERSIONS_ENV = REPO_ROOT / "linux/scripts/01-core/versions.env"

# Set under --write: the checksum downloads (some GBs) only run when the result is written.
WRITE_MODE = False


# versions.env access
def pin_files() -> list[Path]:
    """versions.env, then tool-pins.env beside it (CON59: host-tool pins no image build reads)."""
    return [p for p in (VERSIONS_ENV, VERSIONS_ENV.with_name("tool-pins.env")) if p.exists()]


def read_env() -> dict[str, str]:
    vals = {}
    for path in pin_files():
        for line in path.read_text(encoding="utf-8").splitlines():
            m = re.match(r"^([A-Z][A-Z0-9_]*)=(.*)$", line)
            if m:
                vals[m.group(1)] = m.group(2).strip().strip('"')
    return vals


def read_holds() -> set[str]:
    """Keys whose contiguous leading comment block holds 'bump:hold', which blocks every automated write."""
    holds: set[str] = set()
    # A blank line between marker and KEY= silently disarms a hold, so fail on any marker that never attaches.
    orphaned: list[tuple[str, int]] = []
    for path in pin_files():
        block_held = False
        pending_marker_lines: list[int] = []
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith("#"):
                if "bump:hold" in line:
                    block_held = True
                    pending_marker_lines.append(lineno)
                continue
            m = re.match(r"^([A-Z][A-Z0-9_]*)=", line)
            if m and block_held:
                holds.add(m.group(1))
                pending_marker_lines.clear()
            elif pending_marker_lines:
                # A blank or stray line ended the block before any key.
                orphaned.extend((path.name, ln) for ln in pending_marker_lines)
                pending_marker_lines.clear()
            block_held = False
        orphaned.extend((path.name, ln) for ln in pending_marker_lines)  # marker at EOF with no key
    if orphaned:
        for name, ln in orphaned:
            print(
                f"ERROR: {name}:{ln}: 'bump:hold' marker is NOT attached "
                "to any KEY= line (a blank/stray line broke the comment block) "
                "— the hold is silently DISARMED. Re-join the comment block.",
                file=sys.stderr,
            )
        raise SystemExit(2)
    return holds


def renovate_owned() -> set[str]:
    """Keys under a `# renovate:` hint, whose detection Renovate owns and the coverage audit counts as classified."""
    out: set[str] = set()
    for path in pin_files():
        lines = path.read_text(encoding="utf-8").splitlines()
        for i, line in enumerate(lines):
            if not line.startswith("# renovate:"):
                continue
            j = i + 1
            while j < len(lines) and not lines[j].strip():
                j += 1
            if j < len(lines) and lines[j].strip() == "# noforward":
                j += 1
            m = re.match(r"([A-Z0-9_]+)=", lines[j]) if j < len(lines) else None
            if m:
                out.add(m.group(1))
    return out


def write_env_values(updates: dict[str, str]) -> list[str]:
    """Rewrite KEY=value lines in place, byte for byte otherwise; held keys are dropped as a last defense."""
    for held in read_holds() & set(updates):
        updates.pop(held)
    changed = []
    # Each key is rewritten in the file that holds it.
    for path in pin_files():
        text = path.read_text(encoding="utf-8", newline="")
        before = text
        for key, value in updates.items():
            new_text, n = re.subn(
                rf"^({re.escape(key)})=.*$", rf"\g<1>={value}", text, count=1, flags=re.MULTILINE
            )
            if n and new_text != text:
                changed.append(key)
                text = new_text
        if text != before:
            path.write_text(text, encoding="utf-8", newline="")
    return changed


# Report-only latest lookups (high-risk stack pins)
def _r(
    repo: str, strip_v: bool = True, pattern: str | None = None, prefix: str = ""
) -> Spec:
    def fn(cur: str) -> tuple[str, dict[str, str]]:
        pat = pattern
        if pat is None and prefix:
            pat = rf"^{re.escape(prefix)}\d+(?:[._-]\d+)*$"
        tag = gh_latest(repo, pattern=pat)
        v = tag.removeprefix(prefix)
        return (v.lstrip("v") if strip_v else v), {}
    return fn


SAFE: list[tuple[str, Spec, str]] = [
    # Keys whose bump also moves a paired *_SHA256, which a Renovate datasource cannot compute.
    ("PWSH_VERSION", spec_pwsh, "windows base (full — pwsh is layer 1) + linux package pwsh layer"),
    ("PSSCRIPTANALYZER_VERSION", spec_psscriptanalyzer, "linux package pwsh layer"),
    ("PESTER_VERSION", spec_pester, "linux package pwsh layer"),
    ("GIT_VERSION", spec_git, "windows base scoop layer"),
    ("NUGET_VERSION", spec_nuget, "windows base scoop layer + toolchain run"),
    ("UV_VERSION", spec_uv, "linux base uv layer + tail + windows base scoop layer"),
    ("RUSTUP_VERSION", spec_rustup, "linux toolchain rust layer + package stage's foreign-arch reinstall (its rustup-init.sh SHA256 rides along)"),
    ("SCCACHE_WINDOWS_VERSION", spec_sccache, "windows base; C/C++ cache entries miss once"),
    ("GARAGE_VERSION", spec_garage, "host only: garage.service, which linux/host-config/install-garage.sh moves; no image reads it"),
    ("NODE_VERSION", spec_node, "linux base node layer + tail (same-major only)"),
    ("CMAKE_VERSION", spec_cmake, "linux base + windows scoop layer"),
    ("OLLAMA_VERSION", spec_ollama, "llm-stack image only"),
    ("GENIEX_VERSION", spec_geniex, "linux arm64 wrapper image (Dockerfile.torch final stage)"),
    ("PANDOC_VERSION", spec_pandoc, "documentation image only"),
    ("BINARYEN_VERSION", spec_binaryen, "none (host-side bootstrap)"),
    ("CHROME_FOR_TESTING_VERSION", spec_chrome_for_testing, "linux package chrome layer (amd64, arm64)"),
    ("HADOLINT_VERSION", spec_hadolint, "torch stage (amd64, arm64) + host-side lint bootstrap"),
    ("ACTIONLINT_VERSION", spec_actionlint, "none (host-side lint bootstrap)"),
    ("SHELLCHECK_VERSION", spec_shellcheck, "torch stage (every arch) + host-side lint bootstrap; linux+windows"),
    ("GITLEAKS_VERSION", spec_gitleaks, "none (host-side secret-scan bootstrap; linux+windows)"),
    ("OSV_SCANNER_VERSION", spec_osv_scanner, "none (security-audit.sh bootstrap)"),
    ("CRANE_VERSION", spec_crane, "none (the chain's stage uploads, lib-stage-uploads.sh)"),
    ("SLANG_VERSION", spec_slang, "linux package slang layer (amd64, arm64) + android slang-source (riscv64)"),
    ("GOOGLETEST_VERSION", spec_googletest, "linux package googletest source layer"),
    ("WLLAMA_VERSION", spec_wllama, "linux media llama-web (its commit, npm SHA256 and Dawn bindings ride along; executorch-web takes those bindings too)"),
    ("EXECUTORCH_VERSION", spec_executorch, "linux media executorch-web (its commit and PyTorch's ride along)"),
    ("ESPUP_VERSION", spec_espup, "linux package esp32-toolchain layer (amd64, arm64)"),
    ("ESPFLASH_VERSION", spec_espflash, "linux package esp32-toolchain layer (amd64, arm64)"),
    ("MOLD_LINUX_VERSION", spec_mold, "none (opt-in linker, fetched on demand)"),
    ("RENOVATE_NODE_VERSION", spec_renovate_node, "none (renovate-local.sh bootstrap; same-major minimum, exact cache)"),
    ("CARGO_AUDIT_VERSION", spec_cargo_audit, "linux package image cargo QA layer"),
    ("CARGO_DENY_VERSION", spec_cargo_deny, "linux package image cargo QA layer"),
    ("CARGO_TARPAULIN_VERSION", spec_cargo_tarpaulin, "linux package image cargo QA layer"),
    ("CARGO_MUTANTS_VERSION", spec_cargo_mutants, "linux package image cargo QA layer (amd64)"),
    ("WASM_PACK_VERSION", spec_wasm_pack, "linux package image web-lane layer"),
    ("CXXBRIDGE_CMD_VERSION", spec_cxxbridge, "linux package image web-lane layer + windows base rust layer (follows OxidANT's lock)"),
    ("WASM_BINDGEN_VERSION", spec_wasm_bindgen, "linux package pinned-dev-tools layer (follows OxidANT's lock)"),
    ("LAVAPIPE_VERSION", spec_lavapipe, "windows lavapipe ICD (amd64 + arm64)"),
    ("FLUTTER_VERSION", spec_flutter, "linux sdk flutter layer"),
    # Commits of tags Renovate moves: the sweep runs after Renovate in the same call.
    ("LLVM_COMMIT", spec_llvm_commit, "linux toolchain LLVM source build (with LLVM_RELEASE)"),
    ("SLANG_SOURCE_COMMIT", spec_slang_commit, "linux android slang-source riscv64 build (with SLANG_VERSION)"),
    ("TVM_COMMIT", spec_tvm_commit, "linux sdk + windows TVM source builds (with TVM_REF)"),
    # Held by bump:hold in versions.env (owner decision): each row derives its pin from the ORT release it follows, and writes once its hold is lifted.
    ("ONNXRUNTIME_WINDOWS_SOURCE_COMMIT", spec_onnxruntime_windows_commit, "windows ORT source build (with ONNXRUNTIME_VERSION)"),
    ("ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT", spec_onnxruntime_genai_windows_commit, "windows GenAI source build (with ONNXRUNTIME_GENAI_VERSION)"),
    ("ONNXRUNTIME_GENAI_EXTENSIONS_COMMIT", spec_genai_extensions_commit, "linux and android GenAI source builds (with ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT)"),
    ("ONNXRUNTIME_GENAI_LLGUIDANCE_COMMIT", spec_genai_llguidance_commit, "linux and android GenAI source builds (with ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT)"),
    ("ORT_WEBGPU_WINDOWS_DAWN_VERSION", spec_ort_webgpu_dawn, "windows rocm WebGPU EP spike (with ONNXRUNTIME_VERSION; its SHA256 rides along)"),
    ("ORT_DNNL_WINDOWS_VERSION", spec_ort_dnnl, "windows ORT DNNL EP (with ONNXRUNTIME_VERSION; its commit rides along)"),
    ("ORT_EMSDK_VERSION", spec_ort_emsdk, "linux media ORT Web emsdk (with ONNXRUNTIME_VERSION; its commit, release, node, SHA256s and source commits ride along)"),
    ("FLET_PYTHON_BUILD_DATE", spec_flet_python_build, "flet build's python-build release: its manifest, packing scripts and dart bridge move with it (with FLET_BUILD_VERSION)"),
    ("PLAYWRIGHT_FIREFOX_REVISION", spec_playwright_firefox, "Playwright's Firefox for the installer's Linux zips (with PY_PLAYWRIGHT_VERSION; both zip SHA256s ride along)"),
    ("OPENVINO_COMMIT", spec_openvino_commit, "linux media amd64 OpenVINO source build (with OPENVINO_VERSION)"),
    ("LIBVPX_MESON_COMMIT", spec_libvpx_meson_commit, "windows GStreamer media branch (with GSTREAMER_VERSION)"),
    ("FFMPEG_TAG_COMMIT", spec_ffmpeg_tag_commit, "linux media + windows media-core FFmpeg source builds (with FFMPEG_VERSION)"),
    ("NV_CODEC_HEADERS_COMMIT", spec_nv_codec_headers_commit, "linux nvidia media + windows media-core FFmpeg (with NV_CODEC_HEADERS_REF)"),
    ("ANDROID_NDK_VERSION", spec_android_ndk, "linux android stage (every android library)"),
    ("ANDROID_SDK_VERSION", spec_android_sdk, "linux android stage (sdkmanager bootstrap) + package stage android layer"),
    ("TEMURIN_JDK_WINDOWS_VERSION", spec_temurin_jdk_windows, "windows media-litert LiteRT-LM build (same major only)"),
    ("LITECORE_VERSION", spec_litecore, "linux android litert stage"),
    ("QNN_SDK_VERSION", spec_qnn_sdk, "linux media arm64 (onnxruntime, genai, tvm, app wheelhouse)"),
    ("WIX_VERSION", spec_wix, "windows base scoop layer"),
    ("WIX_UI_EXT_VERSION", spec_wix_ui, "windows base scoop layer"),
    ("WIX_FIREWALL_EXT_VERSION", spec_wix_firewall, "windows final stage"),
    ("NSIS_VERSION", spec_nsis, "windows final stage"),
    *[(pin["version"], spec_scoop(pin["version"]), "windows base scoop layer")
      for pin in scoop_pins() if pin["version"] not in ("UV_VERSION", "NUGET_VERSION")],
    ("OPENSSL_WINDOWS_VERSION", spec_openssl_windows, "windows base scoop layer (both installers through the asset mirror)"),
    ("PYTHON_VERSION", spec_python, "linux+windows toolchain CPython builds (same-minor only)"),
    ("VULKAN_VERSION", spec_vulkan, "linux base/sdk + windows scoop layer (+ both windows loader layers when VULKAN_RT_WINDOWS_VERSION moves)"),
    ("GSTREAMER_VERSION", spec_gstreamer, "linux media gstreamer stage (+ android universal)"),
    ("UBUNTU_DIGEST", spec_ubuntu_digest, "linux base (full chain)"),
    ("WINDOWS_BASE_DIGEST", spec_windows_digest, "windows base (full chain)"),
]


REPORT: list[tuple[str, Spec]] = [
    # What a datasource cannot do: paired extras, artifact gating, and the held Flutter-main row's note.
    ("LITERT_LM_VERSION", _r("google-ai-edge/LiteRT-LM")),
    ("FLUTTER_RISCV64_MAIN_COMMIT", spec_flutter_riscv64_main),
    # TF stopped publishing the libtensorflow C tarball, so gate on the artifact, not the tag.
    ("TENSORFLOW_C_VERSION", spec_tensorflow_c),
    # These drag hashes a datasource cannot compute, refreshed under --write-all.
    ("ABSEIL_VERSION", spec_abseil),
    ("CUDA_VERSION", spec_cuda),
    ("CUDNN_VERSION", spec_cudnn),
    # Report-only until its consumer reads the SHA keys.
    ("APPIMAGETOOL_VERSION", spec_appimagetool),
    # Windows rocm lane's FFmpeg AMF headers; the header asset's SHA moves with the tag.
    ("AMF_HEADERS_VERSION", spec_amf_headers),
    # Windows rocm lane's llama.cpp: ggml-hip's source pin, the CPU + Vulkan zips' SHAs and the LICENSE move with the build.
    ("LLAMA_CPP_HIP_BUILD", spec_llama_cpp_hip),
    # Windows rocm lane's WebGPU ORT runtime: DXC's zip; the dated asset name and its SHA move with the tag.
    ("ORT_WEBGPU_WINDOWS_DXC_VERSION", spec_ort_webgpu_dxc),
    # Consumer-coupled: a consumer locks the frb crate and the sqlite3 Dart package to these.
    ("FLUTTER_RUST_BRIDGE_VERSION", spec_flutter_rust_bridge),
    ("SQLITE3_WASM_VERSION", spec_sqlite3_wasm),
    # Source builds whose tarball SHA moves with the version.
    ("X265_VERSION", spec_x265),
    ("LIBVPL_VERSION", spec_libvpl),
    ("DAV1D_VERSION", spec_dav1d),
    ("X264_MESON_BRANCH", spec_x264_meson),
    ("PYTORCH_CUDA_INDEX", spec_pytorch_cuda_index),
    ("WEBDAVCLIENT_REF", spec_webdavclient),
    ("DEEPSTREAM_VERSION", spec_deepstream),
    ("DEEPSTREAM_TENSORRT_VERSION", spec_deepstream_trt),
    ("HAILORT_VERSION", spec_hailort),
    ("HAILO_PROTOBUF_VERSION", spec_hailo_protobuf),
    ("TAPPAS_VERSION", spec_tappas),
    ("HAILO_LIBZMQ_VERSION", spec_hailo_libzmq),
    ("HAILO_CPPZMQ_VERSION", spec_hailo_cppzmq),
    ("ROCM_WINDOWS_RELEASE", spec_rocm_windows),
    # MCR's newest ltsc<year>; --approve alone moves it, with WINDOWS_BASE_DIGEST.
    ("WINDOWS_LTSC", spec_windows_ltsc),
    ("TENSORRT_VERSION", spec_tensorrt),
]


MANUAL = [
    # beeware's CPython Android deps: each tag moves by hand, with its ABI digests (bump:hold).
    "CPYTHON_ANDROID_DEP_BZIP2_TAG", "CPYTHON_ANDROID_DEP_LIBFFI_TAG", "CPYTHON_ANDROID_DEP_OPENSSL_TAG",
    "CPYTHON_ANDROID_DEP_SQLITE_TAG", "CPYTHON_ANDROID_DEP_XZ_TAG", "CPYTHON_ANDROID_DEP_ZSTD_TAG",
    # Moves with ACL_VERSION by hand; the build refuses any other commit.
    "ACL_COMMIT",
    # Moves with the three patches on top of it (upstream-patches-ml.md 143 to 145).
    "LLAMA_CPP_SPACEMIT_COMMIT",
    # Moved by hand with the two Flet client locks (bump:hold in versions.env).
    "ANTHOLOGY_COMMIT",
    # The hub's sccache build, which Linux installs for its emcc patches (shared/upstream/sccache).
    "SCCACHE_SOURCE_REPO", "SCCACHE_SOURCE_REV", "SCCACHE_BUILD_ID", "SCCACHE_DOWNLOAD_BASE",
    "SCCACHE_LINUX_DOWNLOAD_BASE", "SCCACHE_LINUX_VERSION", "SCCACHE_LINUX_X86_64_SHA256",
    "SCCACHE_LINUX_AARCH64_SHA256", "SCCACHE_LINUX_RISCV64_SHA256",
    # Garage's release host; the installer checks each download against the pinned digest.
    "GARAGE_DOWNLOAD_BASE",
    # Slaved to LiteRT's vendored protobuf (bump:hold and recipe in versions.env); no feed of its own.
    "LITERT_TFLITE_PROTOC_VERSION",
    # No reliable programmatic source, platform choices, or deliberate pins.
    "TENSORRT_LINUX_CUDA", "MIGRAPHX_VERSION",
    # Source package/API versions are re-derived with MIGraphX requirements, not bumped independently.
    "MIGRAPHX_ROCM_CMAKE_VERSION", "MIGRAPHX_CK_HOST_VERSION",
    "MIGRAPHX_ROCMLIR_VERSION", "MIGRAPHX_ROCMLIR_DIALECT_API_VERSION",
    # Windows rocm lane: slaved to MIGRAPHX_WINDOWS_COMMIT's requirements.txt, re-derived with it.
    "MIGRAPHX_WINDOWS_ABSEIL_VERSION", "MIGRAPHX_WINDOWS_PROTOBUF_VERSION",
    "MIGRAPHX_WINDOWS_MSGPACK_VERSION", "MIGRAPHX_WINDOWS_SQLITE_VERSION", "MIGRAPHX_WINDOWS_SQLITE_YEAR",
    "ANDROID_COMPILE_SDK",
    "ANDROID_BUILD_TOOLS", "ANDROID_EXTRA_COMPILE_SDK", "ANDROID_EXTRA_BUILD_TOOLS",
    "ANDROID_CMAKE_VERSION", "ANDROID_API_LEVEL",
    "UBUNTU_VERSION", "UBUNTU_CODENAME", "WINDOWS_SDK_BUILD",
    "VISUAL_STUDIO_VERSION", "RUST_NIGHTLY_TOOLCHAIN",
    # The uv that writes flet-build.requirements.txt: a hand pin; the lock step refuses any other uv (CON305).
    "FLET_LOCK_UV_VERSION",
    "OPENCV_VERSION", "FFMPEG_VERSION",
    # The libvpx release GStreamer's vpx.wrap ports at LIBVPX_MESON_COMMIT, moved with GSTREAMER_VERSION.
    "LIBVPX_VERSION",
    # Deliberate pins and non-versions
    "PY_SETUPTOOLS_LT82_VERSION",  # deliberate <82 compat pin — pairs with PY_SETUPTOOLS_VERSION
    "PY_PYBIND11_LT3_VERSION",  # deliberate <3 pin for pyhailort — pairs with PY_PYBIND11_VERSION
    "TORCH_ROCM_CMAKE_VERSION",  # deliberate <4.5 pin for torch 2.15's mixed HIP frontend
    "FLATPAK_RUNTIME_VERSION",     # freedesktop runtime BRANCH (26.08), not a package version
    # The owner picks ESP-IDF's release (bump:hold in tool-pins.env); ESP_IDF_COMMIT follows it.
    "ESP_IDF_VERSION",
    # No feed at all: per-arch overrides, a version embedded in a patch.
    "CMAKE_VERSION_RISCV64", "NODE_VERSION_RISCV64",
    "CMAKE_POLICY_VERSION_MINIMUM",
    "ANDROID_AGP_VERSION", "ANDROID_GRADLE_VERSION",
    # A bump must re-prove an arm64 app boot under the image's ndk_translation (CON50).
    "ANDROID_EMULATOR_VERSION", "ANDROID_EMULATOR_BUILD", "ANDROID_EMULATOR_API", "ANDROID_EMULATOR_SYSIMG_REVISION",
    # Windows-lane pins: bumped via the Windows backlog, not this tool
    "LLVM_WINDOWS_VERSION", "NASM_WINDOWS_VERSION",
    "NINJA_WINDOWS_VERSION",
    # The PYTORCH_VERSION/TORCHVISION_VERSION tags' commits, moved by hand with them.
    "TORCH_ROCM_WINDOWS_PYTORCH_COMMIT", "TORCH_ROCM_WINDOWS_TORCHVISION_COMMIT",
    # No feed or published hashes: re-measured by hand with ROCM_WINDOWS_RELEASE.
    "TORCH_ROCM_WINDOWS_ROCM_URL", "TORCH_ROCM_WINDOWS_ROCM_SHA256",
    "TORCH_ROCM_WINDOWS_SDK_CORE_URL", "TORCH_ROCM_WINDOWS_SDK_CORE_SHA256",
    "TORCH_ROCM_WINDOWS_SDK_LIBRARIES_URL", "TORCH_ROCM_WINDOWS_SDK_LIBRARIES_SHA256",
    "TORCH_ROCM_WINDOWS_SDK_DEVICE_URL", "TORCH_ROCM_WINDOWS_SDK_DEVICE_SHA256",
    "TORCH_ROCM_WINDOWS_SDK_DEVICE_GFX1200_URL", "TORCH_ROCM_WINDOWS_SDK_DEVICE_GFX1200_SHA256",
    "TORCH_ROCM_WINDOWS_SDK_DEVICE_GFX1036_URL", "TORCH_ROCM_WINDOWS_SDK_DEVICE_GFX1036_SHA256",
    # The oldest wslc the Windows drivers are proven on: raised by hand after a proof, never to the newest release.
    "WSLC_MIN_VERSION",
    # The source-built ai-edge-litert's accelerator carrier: URL + PyPI's digest, and the DLL's own (recipe in versions.env).
    "LITERT_WINDOWS_ACCELERATOR_WHEEL_URL", "LITERT_WINDOWS_ACCELERATOR_WHEEL_SHA256", "LITERT_WINDOWS_WEBGPU_ACCELERATOR_SHA256",
    # LITERT_VERSION's commit and its .bazelversion's bazel, moved with it; Build-LitertWheelBazel.ps1 throws on a mismatch.
    "LITERT_WINDOWS_SOURCE_COMMIT", "LITERT_BAZEL_WINDOWS_VERSION", "LITERT_BAZEL_WINDOWS_AMD64_SHA256",
    # The CUDA line and apt repo NVIDIA builds TensorRT 10 for; spec_deepstream_trt reads them, nothing publishes a successor.
    "DEEPSTREAM_TENSORRT_CUDA", "DEEPSTREAM_TENSORRT_REPO",
    # The SBSA container the arm64 route's three Tegra libraries come from, by digest; the staging script re-reads their hashes.
    "DEEPSTREAM_SBSA_IMAGE",
]


# Hand-pinned wheel stores: each <prefix>*_URL with a *_SHA256 beside it is that wheel's version, moved with the SHA.
WHEEL_URL_GROUPS = {
    "PYTEST_WINDOWS_ARM64_": "PYTHON_VERSION's cpXY win_arm64 pytest closure at the versions OrchestrANT's x64 lock runs (CON67)",
    "TORCH_WINDOWS_ARM64_": "cp313 win_arm64 torch stack, held apart from PYTORCH_VERSION while torchvision ships no newer win_arm64 wheel",
}


def wheel_url_keys(env: dict[str, str]) -> set[str]:
    return {k for k in env if k.endswith("_URL") and k.startswith(tuple(WHEEL_URL_GROUPS))
            and k.removesuffix("_URL") + "_SHA256" in env}


def derived_keys() -> dict[str, str]:
    """Version keys a spec writes as extras of its owning key, read from the tables those specs walk."""
    out = {ver: "CUDA_VERSION" for ver, _, _ in _CUDA_WINDOWS_ARM64_COMPONENTS}
    out.update({key: "DEEPSTREAM_VERSION" for ver, commit, _ in _DEEPSTREAM_OSS_DEPS for key in (ver, commit)})
    return out


def _parse_args() -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="report only (default)")
    ap.add_argument("--write", action="store_true", help="bump the safe set + refresh checksums")
    ap.add_argument(
        "--write-all", action="store_true",
        help="ALSO write the report-tier keys (ONNX/LiteRT/TVM/media deps, GPU "
             "stack listings). These carry source patches and multi-hour build "
             "entanglement — expect to fix breakage per library. Deliberate use only.",
    )
    ap.add_argument("--only", default="", help="comma-separated safe keys to restrict --write to; with --write-all, report keys too")
    ap.add_argument("--approve", default="", help="comma-separated keys the owner approves for this call: past "
                    "an OWNER_DECIDED lock, or a report-tier key written by --write")
    ap.add_argument(
        "--audit-sha-pairs", action="store_true",
        help="Audit that every *_SHA256/*_SHA512 key in versions.env is either "
             "refreshed by a bump spec here, bump:hold-annotated, or explicitly "
             "allowlisted. Catches the scattered-pair hazard: a NEW version+SHA "
             "pair added OUTSIDE this script's refresh registry gets its version "
             "bumped while the far-away SHA silently freezes (backlog F6).")
    ap.add_argument(
        "--audit-unclassified", action="store_true",
        help="Offline: fail when a pin-file key is in no tier, derivation, wheel group, "
             "renovate annotation or the non-version filter (the --check self-audit, as a gate).")
    ap.add_argument(
        "--audit-coverage", action="store_true",
        help="Offline: print who updates each pin (one renovate-local.sh run, --write-all, or a hand edit), the "
             "hand-moved pins whose owner one run moves, and pins outside the pin files; fail on a pin with no "
             "class or a stale FOLLOWS/STANDALONE row (bump_coverage.py).")
    ap.add_argument("--coverage-json", default="", help="with --audit-coverage: also write the per-key table here")
    ap.add_argument("--coverage-brief", action="store_true",
                    help="with --audit-coverage: counts, drift and outside pins only, as renovate-local.sh prints them")
    return ap.parse_args()


def _lookup(key: str, spec: Spec, cur: str) -> tuple[bool, str, dict[str, str]]:
    """(failed, latest, extras) for one key; a failure is printed and counted, never aborts the sweep."""
    try:
        latest, extras = spec(cur)
    except Exception as e:  # noqa: BLE001 — report and move on, never abort the sweep
        print(f"{key:32} {cur:22} {'?':22} lookup failed: {e}")
        return True, "", {}
    return False, latest, extras


def _record(key: str, latest: str, extras: dict[str, str], updates: dict[str, str]) -> None:
    updates[key] = latest
    updates.update(extras)
    for ek, ev in extras.items():
        print(f"  {ek:30} -> {ev}")


def _safe_row(
    key: str, cur: str, latest: str, extras: dict[str, str], impact: str,
    holds: set[str], updates: dict[str, str], write: bool,
) -> None:
    if latest == cur and write and extras:
        print(f"{key:32} {cur:22} {latest:22} up to date; refreshing {', '.join(sorted(extras))}")
        _record(key, latest, extras, updates)
    elif latest == cur:
        print(f"{key:32} {cur:22} {latest:22} up to date")
    elif key in holds:
        print(f"{key:32} {cur:22} {latest:22} HELD (bump:hold in versions.env)")
    else:
        print(f"{key:32} {cur:22} {latest:22} BUMP - rebuilds: {impact}")
        if write:
            _record(key, latest, extras, updates)


def _report_row(
    key: str, cur: str, latest: str, extras: dict[str, str], env: dict[str, str],
    holds: set[str], updates: dict[str, str], write_all: bool,
) -> None:
    if not latest:
        print(f"{key:32} {cur:22} {'?':22} lookup returned nothing")
        return
    if latest.lstrip("v") == cur.lstrip("v"):
        print(f"{key:32} {cur:22} {latest:22} up to date")
        return
    if key in holds:
        print(f"{key:32} {cur:22} {latest:22} HELD (bump:hold in versions.env){held_note(key, cur, latest, env)}")
        return
    marker = "BUMP (--write-all)" if write_all else "BUMP (approved)" if approved(key) else "NEWER AVAILABLE"
    print(f"{key:32} {cur:22} {latest:22} {marker}")
    if key == "LITERT_LM_VERSION":
        print("  NOTE: re-derive shared/upstream/litert-lm/ (sources.lock, tokenizers-cpp.Cargo.lock) at the new tag")
    if write_all or (WRITE_MODE and approved(key)):
        # Extras land with the version, or the download gate refuses the stale hash mid-build.
        _record(key, latest, extras, updates)


def _sweep(
    entries: Sequence[Any], env: dict[str, str], holds: set[str], only: set[str],
    updates: dict[str, str], args: argparse.Namespace, *, report: bool,
) -> int:
    """One tier's loop (SAFE and REPORT differ only in row renderer and write switch); returns the lookup-failure count."""
    global WRITE_MODE
    failures = 0
    for entry in entries:
        key, spec = entry[0], entry[1]
        if only and key not in only:
            continue
        if report:
            # A report key fetches its extras only where they are written: --write-all, or --write with its approval.
            WRITE_MODE = args.write_all or (args.write and approved(key))
        cur = env.get(key, "")
        failed, latest, extras = _lookup(key, spec, cur)
        if failed:
            failures += 1
            continue
        if report:
            _report_row(key, cur, latest, extras, env, holds, updates, args.write_all)
        else:
            _safe_row(key, cur, latest, extras, entry[2], holds, updates, args.write)
    return failures


def _print_manual(env: dict[str, str]) -> None:
    print_owner_decided(env)
    print("\n-- manual (no reliable programmatic source / deliberate pins) --")
    for key in MANUAL:
        print(f"{key:32} {env.get(key, ''):22} {'-':22} check vendor release notes")
    wheels = wheel_url_keys(env)
    for prefix, why in WHEEL_URL_GROUPS.items():
        n = sum(k.startswith(prefix) for k in wheels)
        print(f"{prefix + '*_URL':32} {f'{n} wheels':22} {'-':22} {why}")


def unclassified_keys(env: dict[str, str]) -> list[str]:
    """Keys bump_coverage.classify places in no class: no updater, owner pin or non-version match."""
    import bump_coverage  # it imports this module, so only at call time

    return sorted(k for k, (cls, _) in bump_coverage.classify(env).items() if cls == "UNCLASSIFIED")


def _print_unclassified(env: dict[str, str]) -> None:
    unclassified = unclassified_keys(env)
    if unclassified:
        print("\n-- UNCLASSIFIED versions.env keys (add to SAFE/REPORT/MANUAL or the non-version filter) --")
        for k in unclassified:
            print(f"{k:32} {env.get(k, ''):22}")


def audit_unclassified() -> int:
    """Fail, offline, when a pin-file key is in no class; --check only prints the same list."""
    env = read_env()
    stray = unclassified_keys(env)
    if stray:
        print(f"UNCLASSIFIED versions.env keys ({len(stray)}): no tier, derivation, wheel group, renovate line or non-version match")
        for key in stray:
            print(f"  {key}")
        return 1
    print(f"unclassified audit: all {len(env)} pin-file keys are classified.")
    return 0


def _write_phase(updates: dict[str, str], lookup_failures: int) -> int | None:
    """Apply the write and print the ritual; returns an exit code, or None to fall through to the verdict."""
    if not updates:
        print("\nNothing to write — safe set already at latest.")
        if lookup_failures:
            print(
                f"WARNING: {lookup_failures} lookup(s) failed — 'already at latest' "
                "is unverified for those keys.",
                file=sys.stderr,
            )
            return 1
        return 0
    changed = write_env_values(updates)
    names = ", ".join(str(p.relative_to(REPO_ROOT)) for p in pin_files())
    print(f"\nWrote {len(changed)} key(s) to {names}.")
    print("Finish the ritual:")
    print("  python docs/scripts/sync_versions.py --write")
    print("  bash linux/scripts/01-core/verify-arg-consistency.sh")
    print("  bash linux/scripts/preflight.sh")
    print("  python docs/scripts/sync_ort_mirrors.py --write   # after a move of ONNX Runtime or GenAI")
    return None


def _lookup_verdict(lookup_failures: int) -> int:
    if lookup_failures:
        print(
            f"\nWARNING: {lookup_failures} lookup(s) failed — the report above is "
            "INCOMPLETE for those keys. Exiting nonzero so scripted callers notice.",
            file=sys.stderr,
        )
        return 1
    return 0


def main() -> int:
    args = _parse_args()
    if args.audit_sha_pairs:
        return audit_sha_pairs()
    if args.audit_unclassified:
        return audit_unclassified()
    if args.audit_coverage:
        import bump_coverage  # it imports this module, so only at call time

        return bump_coverage.audit_coverage(args.coverage_json, args.coverage_brief)
    if args.write_all:
        args.write = True
    global WRITE_MODE
    WRITE_MODE = args.write

    env = read_env()
    holds = read_holds()
    only, refused = selection(args, {k for k, _, _ in SAFE}, {k for k, _ in REPORT})
    if refused:
        print(f"ERROR: {refused}", file=sys.stderr)
        return 2

    updates: dict[str, str] = {}
    print(f"{'KEY':32} {'CURRENT':22} {'LATEST':22} NOTE")
    print("-" * 100)
    lookup_failures = _sweep(SAFE, env, holds, only, updates, args, report=False)
    tier_label = "WRITTEN under --write-all" if args.write_all else "bump by hand, one at a time"
    print(f"\n-- report tier ({tier_label} - patches/build entanglement) --")
    lookup_failures += _sweep(REPORT, env, holds, only, updates, args, report=True)
    _print_manual(env)
    _print_unclassified(env)

    if args.write:
        rc = _write_phase(updates, lookup_failures)
        if rc is not None:
            return rc
    return _lookup_verdict(lookup_failures)


if __name__ == "__main__":
    sys.exit(main())
