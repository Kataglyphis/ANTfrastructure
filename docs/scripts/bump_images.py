#!/usr/bin/env python3
"""Spec lookups for bump_versions.py: the GPU-stack, media, NPU and QA-tool pins in versions.env."""
from __future__ import annotations

import base64
import gzip
import hashlib
import re
import subprocess
from collections.abc import Callable, Mapping, Sequence
from typing import Any

import bump_versions as bv  # tests patch names on bump_versions; every call reads them through it

SpecResult = tuple[str, dict[str, str]]
CudaRedistManifest = Mapping[str, Mapping[str, Mapping[str, str]]]
CudnnRedistManifest = Mapping[str, Mapping[str, Mapping[str, Mapping[str, str]]]]


# Install-Cuda.ps1's windows-arm64 redist set: key infix -> manifest component.
_CUDA_WINDOWS_ARM64_COMPONENTS = (
    ("CUDA_WINDOWS_ARM64_CUDART_VERSION", "CUDA_WINDOWS_ARM64_CUDART_SHA256", "cuda_cudart"),
    ("CUDA_WINDOWS_ARM64_CUBLAS_VERSION", "CUDA_WINDOWS_ARM64_CUBLAS_SHA256", "libcublas"),
    ("CUDA_WINDOWS_ARM64_CUFFT_VERSION", "CUDA_WINDOWS_ARM64_CUFFT_SHA256", "libcufft"),
    ("CUDA_WINDOWS_ARM64_CURAND_VERSION", "CUDA_WINDOWS_ARM64_CURAND_SHA256", "libcurand"),
    ("CUDA_WINDOWS_ARM64_NVJITLINK_VERSION", "CUDA_WINDOWS_ARM64_NVJITLINK_SHA256", "libnvjitlink"),
    ("CUDA_WINDOWS_ARM64_NPP_VERSION", "CUDA_WINDOWS_ARM64_NPP_SHA256", "libnpp"),
    ("CUDA_WINDOWS_ARM64_CUSOLVER_VERSION", "CUDA_WINDOWS_ARM64_CUSOLVER_SHA256", "libcusolver"),
    ("CUDA_WINDOWS_ARM64_CUSPARSE_VERSION", "CUDA_WINDOWS_ARM64_CUSPARSE_SHA256", "libcusparse"),
    ("CUDA_WINDOWS_ARM64_NVRTC_VERSION", "CUDA_WINDOWS_ARM64_NVRTC_SHA256", "cuda_nvrtc"),
    ("CUDA_WINDOWS_ARM64_CUPTI_VERSION", "CUDA_WINDOWS_ARM64_CUPTI_SHA256", "cuda_cupti"),
)


def cuda_windows_arm64_pins(manifest: CudaRedistManifest) -> dict[str, str]:
    """Each arm64 component's version and sha256 from a parsed redistrib_<CUDA_VERSION>.json."""
    pins = {}
    for ver_key, sha_key, comp in bv._CUDA_WINDOWS_ARM64_COMPONENTS:
        entry = manifest.get(comp, {}).get("windows-arm64")
        if not entry:
            raise RuntimeError(f"CUDA redist manifest has no windows-arm64 {comp}")
        m = re.search(rf"{re.escape(comp)}-windows-arm64-(\d+(?:\.\d+)+)-archive\.zip$", entry["relative_path"])
        if not m:
            raise RuntimeError(f"unexpected windows-arm64 {comp} path {entry['relative_path']}")
        pins[ver_key] = m.group(1)
        pins[sha_key] = entry["sha256"]
    return pins


def cuda_network_installer_sha256(v: str) -> str:
    """SHA256 of the network installer Install-Cuda.ps1 runs (13.4+), taken only once its MD5 is NVIDIA's own."""
    # NVIDIA publishes MD5 only; the full installer's digest pinned the wrong file on 2026-10-14.
    name = f"cuda_{v}_windows_x86_64_network.exe"
    base = f"https://developer.download.nvidia.com/compute/cuda/{v}"
    published = {}
    for line in bv.http_text(f"{base}/docs/sidebar/md5sum.txt").splitlines():
        parts = line.split()
        if len(parts) == 2:
            published[parts[1]] = parts[0].lower()
    if name not in published:
        raise RuntimeError(f"NVIDIA's md5sum.txt for CUDA {v} lists no {name}")
    blob = bv.http_bytes(f"{base}/network_installers/{name}")
    md5 = hashlib.md5(blob, usedforsecurity=False).hexdigest()
    if md5 != published[name]:
        raise RuntimeError(f"{name}: MD5 {md5} is not NVIDIA's {published[name]}")
    return hashlib.sha256(blob).hexdigest()


def spec_cuda(cur: str) -> SpecResult:
    """CUDA from the redist index; a changed version re-hashes the network installer Install-Cuda.ps1 downloads."""
    v = bv.nvidia_redist_latest("cuda")
    extras = {}
    if v and v != cur and bv.WRITE_MODE:
        extras["CUDA_INSTALLER_SHA256"] = bv.cuda_network_installer_sha256(v)
        extras.update(bv.cuda_windows_arm64_pins(
            bv.http_json(f"https://developer.download.nvidia.com/compute/cuda/redist/redistrib_{v}.json")))
    return v, extras


def spec_cudnn(cur: str) -> SpecResult:
    """cuDNN's full 4-part version and zip sha256 from the redist manifest, preferring CUDA_VERSION's major."""
    label = bv.nvidia_redist_latest("cudnn")
    if not label:
        return "", {}
    manifest = bv.http_json(
        f"https://developer.download.nvidia.com/compute/cudnn/redist/redistrib_{label}.json"
    )
    win = manifest.get("cudnn", {}).get("windows-x86_64", {})
    cuda_major = "cuda" + bv.read_env().get("CUDA_VERSION", "13").split(".")[0]
    entry = win.get(cuda_major) or (win[max(win)] if win else None)
    if not entry:
        return label, {}
    m = re.search(r"cudnn-windows-x86_64-(\d+(?:\.\d+)+)_cuda", entry.get("relative_path", ""))
    full_version = m.group(1) if m else label
    extras = {}
    if full_version != cur and bv.WRITE_MODE and entry.get("sha256"):
        extras["CUDNN_ZIP_SHA256"] = entry["sha256"]
        extras["CUDNN_WINDOWS_ARM64_ZIP_SHA256"] = bv.cudnn_windows_arm64_sha256(manifest, cuda_major)
    return full_version, extras


def cudnn_windows_arm64_sha256(manifest: CudnnRedistManifest, cuda_major: str) -> str:
    """The windows-arm64 cuDNN zip's sha256 for one CUDA major, from a parsed cuDNN redist manifest."""
    entry = manifest.get("cudnn", {}).get("windows-arm64", {}).get(cuda_major)
    if not entry or not entry.get("sha256"):
        raise RuntimeError(f"cuDNN manifest has no windows-arm64 {cuda_major} zip")
    if not entry.get("relative_path", "").endswith(f"_{cuda_major}-archive.zip"):
        raise RuntimeError(f"Install-Cuda.ps1 cannot name the windows-arm64 cuDNN zip {entry.get('relative_path')}")
    return entry["sha256"]


def spec_llama_cpp_hip(cur: str) -> SpecResult:
    """Newest llama.cpp bNNNN publishing both the win-cpu-x64 and win-vulkan-x64 zips; ggml-hip builds from that tag's source."""
    tags = sorted((t for t in bv.ls_remote_tags("ggml-org/llama.cpp") if re.fullmatch(r"b\d+", t)),
                  key=bv._vkey, reverse=True)
    for tag in tags[:30]:
        cpu = f"llama-{tag}-bin-win-cpu-x64.zip"
        vulkan = f"llama-{tag}-bin-win-vulkan-x64.zip"
        base = f"https://github.com/ggml-org/llama.cpp/releases/download/{tag}"
        if not (bv.artifact_exists(f"{base}/{cpu}") and bv.artifact_exists(f"{base}/{vulkan}")):
            continue
        v = tag[1:]
        extras = {}
        if v != cur and bv.WRITE_MODE:
            commit = extras["LLAMA_CPP_HIP_COMMIT"] = bv.ls_remote_tag_commit("ggml-org/llama.cpp", tag)
            extras["LLAMA_CPP_HIP_SOURCE_SHA256"] = bv.sha256_of_url(f"https://github.com/ggml-org/llama.cpp/archive/{commit}.tar.gz")
            extras["LLAMA_CPP_CPU_SHA256"] = bv.asset_sha256("ggml-org/llama.cpp", tag, cpu)
            extras["LLAMA_CPP_VULKAN_SHA256"] = bv.asset_sha256("ggml-org/llama.cpp", tag, vulkan)
            extras["LLAMA_CPP_HIP_LICENSE_SHA256"] = bv.sha256_of_url(
                f"https://raw.githubusercontent.com/ggml-org/llama.cpp/{tag}/LICENSE")
        return v, extras
    raise RuntimeError("none of the newest 30 ggml-org/llama.cpp builds publishes both a win-cpu-x64 and a win-vulkan-x64 zip")


def spec_ort_webgpu_dxc(cur: str) -> SpecResult:
    """DXC's newest release zip (dxcompiler.dll + dxil.dll); its dated name and SHA move with the tag."""
    rel = bv.http_json("https://api.github.com/repos/microsoft/DirectXShaderCompiler/releases/latest")
    tag = rel["tag_name"]
    zips = [a["name"] for a in rel.get("assets", []) if re.fullmatch(r"dxc_\d{4}_\d{2}_\d{2}\.zip", a["name"])]
    if len(zips) != 1:
        raise RuntimeError(f"DXC {tag}: expected one dxc_<date>.zip asset, found {zips}")
    extras = {}
    if tag != cur and bv.WRITE_MODE:
        extras["ORT_WEBGPU_WINDOWS_DXC_ASSET"] = zips[0]
        extras["ORT_WEBGPU_WINDOWS_DXC_SHA256"] = bv.asset_sha256("microsoft/DirectXShaderCompiler", tag, zips[0])
    return tag, extras


ORT_RAW = "https://raw.githubusercontent.com/microsoft/onnxruntime/{tag}/"


def ort_dawn_row(deps_txt: str) -> tuple[str, str]:
    """ORT's cmake/deps.txt `dawn;<url>;<sha1>` row: (archive URL, the SHA1 ORT verifies the archive with)."""
    rows = [line.split(";") for line in deps_txt.splitlines() if line.startswith("dawn;")]
    if len(rows) != 1 or len(rows[0]) != 3:
        raise RuntimeError(f"ORT's cmake/deps.txt has {len(rows)} dawn row(s), not one name;url;sha1 row")
    return rows[0][1], rows[0][2]


def spec_ort_webgpu_dawn(cur: str) -> SpecResult:
    """The Dawn tag ORT's deps.txt names at ONNXRUNTIME_VERSION; the archive's SHA256 moves with it, checked against deps.txt's SHA1 (CON305)."""
    url, sha1 = ort_dawn_row(bv.http_text(ORT_RAW.format(tag=bv.read_env()["ONNXRUNTIME_VERSION"]) + "cmake/deps.txt"))
    m = re.fullmatch(r"https://github\.com/google/dawn/archive/refs/tags/(v[0-9.]+)\.zip", url)
    if not m:
        raise RuntimeError(f"ORT's deps.txt dawn row names {url}, not a google/dawn tag archive")
    tag = m.group(1)
    extras = {}
    if tag != cur and bv.WRITE_MODE:
        extras["ORT_WEBGPU_WINDOWS_DAWN_SHA256"] = bv.sha256_of_url_checked(url, "sha1", sha1)
    return tag, extras


def spec_ort_dnnl(cur: str) -> SpecResult:
    """The oneDNN tag ORT's cmake/external/dnnl.cmake clones at ONNXRUNTIME_VERSION; that tag's commit moves with it (CON305)."""
    text = bv.http_text(ORT_RAW.format(tag=bv.read_env()["ONNXRUNTIME_VERSION"]) + "cmake/external/dnnl.cmake")
    clone = re.search(r"^set\(DNNL_URL (\S+)\)$", text, re.MULTILINE)
    if not clone or clone.group(1) != "https://github.com/oneapi-src/onednn.git":
        raise RuntimeError("ORT's cmake/external/dnnl.cmake does not clone https://github.com/oneapi-src/onednn.git")
    tag = re.search(r"^set\(DNNL_TAG (\S+)\)$", text, re.MULTILINE)
    if not tag:
        raise RuntimeError("ORT's cmake/external/dnnl.cmake names no DNNL_TAG")
    extras = {}
    if tag.group(1) != cur and bv.WRITE_MODE:
        extras["ORT_DNNL_WINDOWS_COMMIT"] = bv.ls_remote_tag_commit("oneapi-src/onednn", tag.group(1))
    return tag.group(1), extras


EMSDK_ARCHIVES = "https://storage.googleapis.com/webassembly/emscripten-releases-builds/"
EMSDK_GCS_OBJECT = "https://storage.googleapis.com/storage/v1/b/webassembly/o/emscripten-releases-builds%2F"


def ort_emsdk_node(manifest: dict[str, Any]) -> str:
    """The node release emsdk's linux SDK entry installs beside the release binaries."""
    uses = [u for s in manifest["sdks"] if s.get("version") == "releases-%releases-tag%" and s.get("os") == "linux"
            for u in s["uses"]]
    nodes = [m.group(1) for u in uses if (m := re.fullmatch(r"node-([0-9.]+)-64bit", u))]
    if len(nodes) != 1:
        raise RuntimeError(f"emsdk's linux SDK uses {uses}, not exactly one node-<version>-64bit")
    return nodes[0]


def spec_ort_emsdk(cur: str) -> SpecResult:
    """The --emsdk_version ORT's build.py installs at ONNXRUNTIME_VERSION; the emsdk commit, release, node and both archive SHA256s move with it."""
    ort = bv.read_env()["ONNXRUNTIME_VERSION"]
    args = bv.http_text(ORT_RAW.format(tag=ort) + "tools/ci_build/build_args.py")
    m = re.search(r'"--emsdk_version",\s*default="([0-9]+\.[0-9]+\.[0-9]+)"', args)
    if not m:
        raise RuntimeError("ORT's tools/ci_build/build_args.py names no --emsdk_version default")
    version, extras = m.group(1), {}
    if version == cur or not bv.WRITE_MODE:
        return version, extras
    commit = bv.http_json(f"https://api.github.com/repos/microsoft/onnxruntime/contents/cmake/external/emsdk?ref={ort}")["sha"]
    if commit != bv.ls_remote_tag_commit("emscripten-core/emsdk", version):
        raise RuntimeError(f"ORT {ort}'s emsdk submodule {commit} is not emsdk's tag {version}")
    raw = f"https://raw.githubusercontent.com/emscripten-core/emsdk/{commit}/"
    release = bv.http_json(raw + "emscripten-releases-tags.json")["releases"][version]
    node = ort_emsdk_node(bv.http_json(raw + "emsdk_manifest.json"))
    node_tar = f"node-v{node}-linux-x64.tar.xz"
    node_sums = bv.http_text(f"https://nodejs.org/dist/v{node}/SHASUMS256.txt")
    node_sha = next((ln.split()[0] for ln in node_sums.splitlines() if ln.endswith(f"  {node_tar}")), "")
    wasm_md5 = base64.b64decode(bv.http_json(f"{EMSDK_GCS_OBJECT}linux%2F{release}%2Fwasm-binaries.tar.xz")["md5Hash"]).hex()
    extras["ORT_EMSDK_COMMIT"] = commit
    extras["ORT_EMSDK_RELEASE"] = release
    extras["ORT_EMSDK_NODE_VERSION"] = node
    extras["ORT_EMSDK_NODE_LINUX_X64_SHA256"] = bv.sha256_of_url_checked(f"{EMSDK_ARCHIVES}deps/{node_tar}", "sha256", node_sha)
    extras["ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256"] = bv.sha256_of_url_checked(
        f"{EMSDK_ARCHIVES}linux/{release}/wasm-binaries.tar.xz", "md5", wasm_md5)
    return version, extras


def _asset_pins(repo: str, tag: str, pairs: Sequence[tuple[str, str]],
                sums: tuple[str, ...] = ()) -> dict[str, str]:
    return {key: bv.asset_sha256(repo, tag, asset, sums=sums) for key, asset in pairs}


def cargo_qa_pins(tool: str, v: str) -> dict[str, str]:
    """The prebuilt cargo QA binaries setup-package-image.sh installs (its _web_lane_asset_url), as {key: sha256}."""
    if tool == "cargo-audit":
        # Its aarch64 build is glibc, not musl.
        return bv._asset_pins("rustsec/rustsec", f"cargo-audit%2Fv{v}", [
            ("CARGO_AUDIT_LINUX_X86_64_SHA256", f"cargo-audit-x86_64-unknown-linux-musl-v{v}.tgz"),
            ("CARGO_AUDIT_LINUX_AARCH64_SHA256", f"cargo-audit-aarch64-unknown-linux-gnu-v{v}.tgz"),
        ])
    if tool == "cargo-deny":
        return bv._asset_pins("EmbarkStudios/cargo-deny", v, [
            ("CARGO_DENY_LINUX_X86_64_SHA256", f"cargo-deny-{v}-x86_64-unknown-linux-musl.tar.gz"),
            ("CARGO_DENY_LINUX_AARCH64_SHA256", f"cargo-deny-{v}-aarch64-unknown-linux-musl.tar.gz"),
        ])
    if tool == "cargo-tarpaulin":
        return bv._asset_pins("xd009642/tarpaulin", v, [
            ("CARGO_TARPAULIN_LINUX_X86_64_SHA256", "cargo-tarpaulin-x86_64-unknown-linux-musl.tar.gz"),
            ("CARGO_TARPAULIN_LINUX_AARCH64_SHA256", "cargo-tarpaulin-aarch64-unknown-linux-musl.tar.gz"),
        ])
    if tool == "cargo-mutants":
        # Its one Linux build is x86_64 glibc.
        return bv._asset_pins("sourcefrog/cargo-mutants", f"v{v}", [
            ("CARGO_MUTANTS_LINUX_X86_64_SHA256", "cargo-mutants-x86_64-unknown-linux-gnu.tar.gz"),
        ])
    raise ValueError(tool)


def spec_cargo_audit(cur: str) -> SpecResult:
    # rustsec/rustsec is a monorepo, so only the cargo-audit/v* tags are cargo-audit releases.
    v = bv.gh_latest("rustsec/rustsec", pattern=r"^cargo-audit/v\d+\.\d+\.\d+$").split("/v", 1)[1]
    return v, (bv.cargo_qa_pins("cargo-audit", v) if v != cur and bv.WRITE_MODE else {})


def spec_cargo_deny(cur: str) -> SpecResult:
    v = bv.gh_latest("EmbarkStudios/cargo-deny")
    return v, (bv.cargo_qa_pins("cargo-deny", v) if v != cur and bv.WRITE_MODE else {})


def spec_cargo_tarpaulin(cur: str) -> SpecResult:
    v = bv.gh_latest("xd009642/tarpaulin")
    return v, (bv.cargo_qa_pins("cargo-tarpaulin", v) if v != cur and bv.WRITE_MODE else {})


def spec_cargo_mutants(cur: str) -> SpecResult:
    v = bv.gh_latest("sourcefrog/cargo-mutants").lstrip("v")
    return v, (bv.cargo_qa_pins("cargo-mutants", v) if v != cur and bv.WRITE_MODE else {})


def web_lane_pins(tool: str, v: str) -> dict[str, str]:
    """wasm-pack's and flutter_rust_bridge_codegen's linux-musl release binaries, as {key: sha256}."""
    if tool == "wasm-pack":
        return bv._asset_pins("rustwasm/wasm-pack", f"v{v}", [
            ("WASM_PACK_LINUX_X86_64_SHA256", f"wasm-pack-v{v}-x86_64-unknown-linux-musl.tar.gz"),
            ("WASM_PACK_LINUX_AARCH64_SHA256", f"wasm-pack-v{v}-aarch64-unknown-linux-musl.tar.gz"),
        ])
    if tool == "flutter_rust_bridge_codegen":
        return bv._asset_pins("fzyzcjy/flutter_rust_bridge", f"v{v}", [
            ("FLUTTER_RUST_BRIDGE_LINUX_X86_64_SHA256",
             f"flutter_rust_bridge_codegen-x86_64-unknown-linux-musl-v{v}.tgz"),
            ("FLUTTER_RUST_BRIDGE_LINUX_AARCH64_SHA256",
             f"flutter_rust_bridge_codegen-aarch64-unknown-linux-musl-v{v}.tgz"),
        ])
    raise ValueError(tool)


def spec_wasm_pack(cur: str) -> SpecResult:
    v = bv.gh_latest("rustwasm/wasm-pack").lstrip("v")
    return v, (bv.web_lane_pins("wasm-pack", v) if v != cur and bv.WRITE_MODE else {})


def spec_flutter_rust_bridge(cur: str) -> SpecResult:
    """Report tier: consumers pin the flutter_rust_bridge crate to this exact version, so the codegen moves with them."""
    v = bv.gh_latest("fzyzcjy/flutter_rust_bridge").lstrip("v")
    return v, (bv.web_lane_pins("flutter_rust_bridge_codegen", v) if v != cur and bv.WRITE_MODE else {})


def oxidant_locked(crate: str) -> str:
    """The one version of crate in OxidANT's Cargo.lock."""
    lock = bv.http_text("https://raw.githubusercontent.com/Kataglyphis/OxidANT/develop/Cargo.lock")
    locked = set(re.findall(rf'^name = "{re.escape(crate)}"\nversion = "([^"]+)"$', lock, re.MULTILINE))
    if len(locked) != 1:
        raise RuntimeError(f"OxidANT's Cargo.lock holds {len(locked)} versions of {crate}, expected exactly 1")
    return locked.pop()


def spec_cxxbridge(cur: str) -> SpecResult:
    """OxidANT's lock decides, not the newest crate: Corrosion builds its own cxxbridge unless the image's is at the locked cxx."""
    return bv.oxidant_locked("cxx"), {}


def wasm_bindgen_pins(v: str) -> dict[str, str]:
    return bv._asset_pins("wasm-bindgen/wasm-bindgen", v, [
        ("WASM_BINDGEN_LINUX_X86_64_SHA256", f"wasm-bindgen-{v}-x86_64-unknown-linux-musl.tar.gz"),
        ("WASM_BINDGEN_LINUX_AARCH64_SHA256", f"wasm-bindgen-{v}-aarch64-unknown-linux-musl.tar.gz"),
        ("WASM_BINDGEN_LINUX_RISCV64_SHA256", f"wasm-bindgen-{v}-riscv64gc-unknown-linux-gnu.tar.gz"),
    ])


def spec_wasm_bindgen(cur: str) -> SpecResult:
    """OxidANT's lock decides: the CLI refuses a module that another wasm-bindgen built."""
    v = bv.oxidant_locked("wasm-bindgen")
    return v, (bv.wasm_bindgen_pins(v) if v != cur and bv.WRITE_MODE else {})


def gitleaks_pins(v: str) -> dict[str, str]:
    return bv._asset_pins("gitleaks/gitleaks", f"v{v}", [
        ("GITLEAKS_LINUX_X64_SHA256", f"gitleaks_{v}_linux_x64.tar.gz"),
        ("GITLEAKS_LINUX_ARM64_SHA256", f"gitleaks_{v}_linux_arm64.tar.gz"),
        ("GITLEAKS_WINDOWS_X64_SHA256", f"gitleaks_{v}_windows_x64.zip"),
    ], sums=(f"gitleaks_{v}_checksums.txt",))


def spec_gitleaks(cur: str) -> SpecResult:
    v = bv.gh_latest("gitleaks/gitleaks").lstrip("v")
    return v, (bv.gitleaks_pins(v) if v != cur and bv.WRITE_MODE else {})


def slang_pins(v: str) -> dict[str, str]:
    return bv._asset_pins("shader-slang/slang", f"v{v}", [
        ("SLANG_LINUX_X86_64_SHA256", f"slang-{v}-linux-x86_64.tar.gz"),
        ("SLANG_LINUX_AARCH64_SHA256", f"slang-{v}-linux-aarch64.tar.gz"),
        ("SLANG_WINDOWS_X86_64_SHA256", f"slang-{v}-windows-x86_64.zip"),
    ])


def spec_slang(cur: str) -> SpecResult:
    v = bv.gh_latest("shader-slang/slang").lstrip("v")
    return v, (slang_pins(v) if v != cur and bv.WRITE_MODE else {})


def geniex_pins(v: str) -> dict[str, str]:
    tag = f"v{v}"
    asset = f"geniex-cli-linux-arm64-cpu-{tag}.tar.gz"
    pins = bv._asset_pins("qualcomm/GenieX", tag, [("GENIEX_LINUX_ARM64_CPU_SHA256", asset)],
                          sums=(f"{asset}.sha256",))
    setup = f"geniex-cli-setup-windows-arm64-{tag}.exe"
    pins["GENIEX_WINDOWS_ARM64_SETUP_SHA256"] = bv.asset_sha256("qualcomm/GenieX", tag, setup, sums=(f"{setup}.sha256",))
    # Hashed at the tag (no release asset); literal keys, as audit_sha_pairs matches quoted strings only.
    for key, name in (("GENIEX_LICENSE_SHA256", "LICENSE"), ("GENIEX_NOTICE_SHA256", "NOTICE")):
        pins[key] = bv.sha256_of_url(f"https://raw.githubusercontent.com/qualcomm/GenieX/{tag}/{name}")
    return pins


def spec_geniex(cur: str) -> SpecResult:
    v = bv.gh_latest("qualcomm/GenieX").lstrip("v")
    return v, (geniex_pins(v) if v != cur and bv.WRITE_MODE else {})


def googletest_pins(v: str) -> dict[str, str]:
    return bv._asset_pins("google/googletest", f"v{v}", [("GOOGLETEST_SHA256", f"googletest-{v}.tar.gz")])


def spec_googletest(cur: str) -> SpecResult:
    v = bv.gh_latest("google/googletest").lstrip("v")
    return v, (googletest_pins(v) if v != cur and bv.WRITE_MODE else {})


def mold_pins(v: str) -> dict[str, str]:
    return bv._asset_pins("rui314/mold", f"v{v}", [
        ("MOLD_LINUX_X86_64_SHA256", f"mold-{v}-x86_64-linux.tar.gz"),
        ("MOLD_LINUX_AARCH64_SHA256", f"mold-{v}-aarch64-linux.tar.gz"),
        ("MOLD_LINUX_RISCV64_SHA256", f"mold-{v}-riscv64-linux.tar.gz"),
    ])


def spec_mold(cur: str) -> SpecResult:
    v = bv.gh_latest("rui314/mold").lstrip("v")
    return v, (bv.mold_pins(v) if v != cur and bv.WRITE_MODE else {})


def lavapipe_pins(v: str) -> dict[str, str]:
    return bv._asset_pins("mmozeiko/build-mesa", v, [
        ("LAVAPIPE_WINDOWS_X64_SHA256", f"mesa-lavapipe-x64-{v}.7z"),
        ("LAVAPIPE_WINDOWS_ARM64_SHA256", f"mesa-lavapipe-arm64-{v}.7z"),
    ])


def spec_lavapipe(cur: str) -> SpecResult:
    v = bv.gh_latest("mmozeiko/build-mesa")
    return v, (bv.lavapipe_pins(v) if v != cur and bv.WRITE_MODE else {})


def sqlite3_wasm_pin(v: str) -> dict[str, str]:
    return {"SQLITE3_WASM_SHA256": bv.asset_sha256("simolus3/sqlite3.dart", f"sqlite3-{v}", "sqlite3.wasm")}


def spec_sqlite3_wasm(cur: str) -> SpecResult:
    """Report tier: the wasm must match the sqlite3 Dart package a consumer locks; sqlite3.dart tags it sqlite3-<v>."""
    v = bv.gh_latest("simolus3/sqlite3.dart", pattern=r"^sqlite3-\d+\.\d+\.\d+$").removeprefix("sqlite3-")
    return v, (bv.sqlite3_wasm_pin(v) if v != cur and bv.WRITE_MODE else {})


def x265_pin(v: str) -> dict[str, str]:
    return {"X265_SHA256": bv.gh_asset_digest("Multicorewareinc/x265", v, f"x265_{v}.tar.gz")}


def spec_x265(cur: str) -> SpecResult:
    """x265's newest release, whose x265_<v>.tar.gz Build-FfmpegCodecs.ps1 fetches; a release without that tarball refuses."""
    rel = bv.http_json("https://api.github.com/repos/Multicorewareinc/x265/releases/latest")
    v = rel["tag_name"]
    if f"x265_{v}.tar.gz" not in [a["name"] for a in rel.get("assets", [])]:
        raise RuntimeError(f"x265 {v} publishes no x265_{v}.tar.gz")
    return v, (bv.x265_pin(v) if v != cur and bv.WRITE_MODE else {})


def spec_libvpl(cur: str) -> SpecResult:
    """The newest intel/libvpl release; Build-FfmpegCodecs.ps1 fetches its tag archive, whose SHA moves with it."""
    v = bv.gh_latest("intel/libvpl").lstrip("v")
    return v, ({"LIBVPL_SHA256": bv.gh_archive_sha256("intel/libvpl", f"v{v}")} if v != cur and bv.WRITE_MODE else {})


def gstreamer_wrap_pin(gst_version: str, wrap: str) -> tuple[str, str]:
    """(version, source_hash) of a GStreamer subprojects/<wrap>.wrap at a GStreamer tag."""
    text = bv.http_text(f"https://gitlab.freedesktop.org/gstreamer/gstreamer/-/raw/{gst_version}/subprojects/{wrap}.wrap")
    d = re.search(r"^directory\s*=\s*\S+?-(\d+(?:\.\d+)+)\s*$", text, re.MULTILINE)
    h = re.search(r"^source_hash\s*=\s*([0-9a-fA-F]{64})\s*$", text, re.MULTILINE)
    if not (d and h):
        raise RuntimeError(f"GStreamer {gst_version}: {wrap}.wrap has no versioned directory or source_hash")
    return d.group(1), h.group(1).lower()


def spec_dav1d(cur: str) -> SpecResult:
    """Slaved to GSTREAMER_VERSION: the Windows codec build uses exactly the dav1d tarball GStreamer's wrap pins."""
    v, sha = bv.gstreamer_wrap_pin(bv.read_env()["GSTREAMER_VERSION"], "dav1d")
    return v, ({"DAV1D_SHA256": sha} if v != cur and bv.WRITE_MODE else {})


def gstreamer_git_wrap(gst_version: str, wrap: str) -> tuple[str, str]:
    """(url, revision) of a GStreamer subprojects/<wrap>.wrap [wrap-git] at a GStreamer tag."""
    text = bv.http_text(f"https://gitlab.freedesktop.org/gstreamer/gstreamer/-/raw/{gst_version}/subprojects/{wrap}.wrap")
    url = re.search(r"^url\s*=\s*(\S+)\s*$", text, re.MULTILINE)
    rev = re.search(r"^revision\s*=\s*(\S+)\s*$", text, re.MULTILINE)
    if not (url and rev):
        raise RuntimeError(f"GStreamer's {wrap}.wrap names no url or revision")
    return url.group(1), rev.group(1)


def spec_x264_meson(cur: str) -> SpecResult:
    """Slaved to GSTREAMER_VERSION: x264.wrap names a meson-ports branch, and its head commit pins it."""
    url, rev = bv.gstreamer_git_wrap(bv.read_env()["GSTREAMER_VERSION"], "x264")
    extras = {}
    if rev != cur and bv.WRITE_MODE:
        extras["X264_MESON_COMMIT"] = bv.ls_remote_branch_commit(url, rev)
    return rev, extras


LIBVPX_MESON_URL = "https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx.git"


def spec_libvpx_meson_commit(cur: str) -> SpecResult:
    """The head of the branch GSTREAMER_VERSION's vpx.wrap names, taken once per GStreamer version, not per run."""
    env = bv.read_env()
    gst = env["GSTREAMER_VERSION"]
    if env.get("LIBVPX_MESON_GSTREAMER_VERSION") == gst:
        return cur, {}
    url, rev = bv.gstreamer_git_wrap(gst, "vpx")
    if url.removesuffix("/") != LIBVPX_MESON_URL:
        raise RuntimeError(f"GStreamer {gst}'s vpx.wrap moved libvpx to {url}; Build-GstreamerFromSource.ps1 fetches {LIBVPX_MESON_URL}")
    port = re.fullmatch(r"meson-(\d+)\.(\d+)", rev)
    # Ports before 1.16 default to C++11, which MSVC's STL refuses.
    if port and tuple(map(int, port.groups())) < tuple(map(int, env["LIBVPX_VERSION"].split(".")[:2])):
        return cur, {"LIBVPX_MESON_GSTREAMER_VERSION": gst}
    commit = rev if re.fullmatch(r"[0-9a-f]{40}", rev) else bv.ls_remote_branch_commit(url, rev)
    extras = {"LIBVPX_MESON_GSTREAMER_VERSION": gst}
    if commit != cur and bv.WRITE_MODE:
        archive = f"{LIBVPX_MESON_URL.removesuffix('.git')}/-/archive/{commit}/libvpx-{commit}.tar.gz"
        extras["LIBVPX_MESON_SHA256"] = bv.sha256_of_url(archive)
    return commit, extras


def spec_ffmpeg_tag_commit(cur: str) -> SpecResult:
    """The commit FFMPEG_VERSION's tag names and its archive's stream hash, read after Renovate moved the tag."""
    tag = bv.read_env()["FFMPEG_VERSION"]
    commit = bv.ls_remote_tag_commit("FFmpeg/FFmpeg", tag)
    extras = {}
    if commit != cur and bv.WRITE_MODE:
        extras["FFMPEG_SHA256"] = bv.sha256_of_gz_stream(f"https://github.com/FFmpeg/FFmpeg/archive/refs/tags/{tag}.tar.gz")
    return commit, extras


def spec_openvino_commit(cur: str) -> SpecResult:
    """OPENVINO_VERSION's tag commit; Renovate moves the release, the sweep in the same call moves this."""
    return bv.ls_remote_tag_commit("openvinotoolkit/openvino", bv.read_env()["OPENVINO_VERSION"]), {}


def spec_webdavclient(cur: str) -> SpecResult:
    """The owner's WebDavClient has no releases; report its default branch's head against the pinned commit."""
    out = subprocess.run(["git", "ls-remote", "https://github.com/Kataglyphis/WebDavClient.git", "HEAD"],
                         capture_output=True, text=True, timeout=120, check=False)
    m = re.match(r"([0-9a-f]{40})\tHEAD", out.stdout)
    if out.returncode or not m:
        raise RuntimeError(f"git ls-remote HEAD failed for Kataglyphis/WebDavClient: {out.stderr.strip()[:200]}")
    return m.group(1), {}


# The platforms an nvidia lane installs CUDA torch on: Linux amd64, Linux arm64 (SBSA) and Windows amd64.
_CUDA_TORCH_PLATFORMS = (r"manylinux[\w.]*_x86_64", r"manylinux[\w.]*_aarch64", r"win_amd64")


def pytorch_cuda_lines(html: str, torch: str, cp: str) -> set[str]:
    """The cuXYZ lines whose index serves torch at `torch` for `cp` on every _CUDA_TORCH_PLATFORMS entry."""
    per_platform = [set(re.findall(rf"torch-{re.escape(torch)}(?:\+|%2B)(cu\d+)-{cp}-{cp}-{plat}\.whl", html))
                    for plat in _CUDA_TORCH_PLATFORMS]
    return set.intersection(*per_platform)


def spec_pytorch_cuda_index(cur: str) -> SpecResult:
    """The newest download.pytorch.org cuXYZ line serving torch at PYTORCH_VERSION for PYTHON_VERSION on all three platforms."""
    env = bv.read_env()
    torch = env["PYTORCH_VERSION"].lstrip("v")
    cp = "cp" + "".join(env["PYTHON_VERSION"].split(".")[:2])
    found = pytorch_cuda_lines(bv.http_text("https://download.pytorch.org/whl/torch/"), torch, cp)
    if not found:
        raise RuntimeError(f"download.pytorch.org serves no cuXYZ line with torch {torch} {cp} for x86_64, aarch64 and win_amd64")
    return max(found, key=lambda line: int(line[2:])), {}


# install_opensource_deps.sh's nvds_rest_server dependencies: version key, commit key, GitHub repo.
_DEEPSTREAM_OSS_DEPS = (
    ("DEEPSTREAM_CIVETWEB_VERSION", "DEEPSTREAM_CIVETWEB_COMMIT", "civetweb/civetweb"),
    ("DEEPSTREAM_PROMETHEUS_CPP_VERSION", "DEEPSTREAM_PROMETHEUS_CPP_COMMIT", "jupp0r/prometheus-cpp"),
    ("DEEPSTREAM_OPENTELEMETRY_CPP_VERSION", "DEEPSTREAM_OPENTELEMETRY_CPP_COMMIT", "open-telemetry/opentelemetry-cpp"),
)


def deepstream_oss_pins(script: str, tag_commit: Callable[[str, str], str] | None = None) -> dict[str, str]:
    """Each dependency's tag (the script's `git clone --branch`) and that tag's commit."""
    tag_commit = tag_commit or bv.ls_remote_tag_commit
    pins = {}
    for ver_key, commit_key, repo in bv._DEEPSTREAM_OSS_DEPS:
        m = re.search(rf"--branch\s+(\S+)\s*\\?\s*https://github\.com/{re.escape(repo)}\.git", script)
        if not m:
            raise RuntimeError(f"install_opensource_deps.sh clones no {repo} at a --branch")
        pins[ver_key] = m.group(1)
        pins[commit_key] = tag_commit(repo, m.group(1))
    return pins


def deepstream_pins(v: str) -> dict[str, str]:
    """DEEPSTREAM_VERSION's tag commit, both runtime debs' GitHub digests and its open-source deps' tags."""
    repo, tag = "NVIDIA/DeepStream", f"v{v}"
    return {
        "DEEPSTREAM_COMMIT": bv.ls_remote_tag_commit(repo, tag),
        "DEEPSTREAM_BINARIES_AMD64_SHA256": bv.gh_asset_digest(repo, tag, f"deepstream-binaries-x86_{v}_amd64.deb"),
        "DEEPSTREAM_BINARIES_ARM64_SHA256": bv.gh_asset_digest(repo, tag, f"deepstream-binaries-aarch64_{v}_arm64.deb"),
        **bv.deepstream_oss_pins(bv.http_text(
            f"https://raw.githubusercontent.com/{repo}/{tag}/scripts/install_opensource_deps.sh")),
    }


def spec_deepstream(cur: str) -> SpecResult:
    """The newest tag whose own release carries deepstream.sh's runtime deb; v9.1.0.x tags have no release at all."""
    tags = sorted((t for t in bv.ls_remote_tags("NVIDIA/DeepStream") if re.fullmatch(r"v\d+(?:\.\d+)+", t)),
                  key=bv._vkey, reverse=True)
    base = "https://github.com/NVIDIA/DeepStream/releases/download"
    for tag in tags[:10]:
        v = tag[1:]
        if bv.artifact_exists(f"{base}/{tag}/deepstream-binaries-x86_{v}_amd64.deb"):
            return v, (bv.deepstream_pins(v) if v != cur and bv.WRITE_MODE else {})
    raise RuntimeError("none of the newest 10 NVIDIA/DeepStream tags publishes deepstream-binaries-x86_<v>_amd64.deb")


# (key, package, repo path): amd64 from x86_64, the arm64 route from sbsa (deepstream.sh ds_trt_deb_url). Literal keys: the sha-pair audit greps them.
_DEEPSTREAM_TRT_DEBS = (
    ("DEEPSTREAM_TRT_LIBNVINFER10_SHA256", "libnvinfer10", "x86_64"),
    ("DEEPSTREAM_TRT_LIBNVINFER_PLUGIN10_SHA256", "libnvinfer-plugin10", "x86_64"),
    ("DEEPSTREAM_TRT_LIBNVONNXPARSERS10_SHA256", "libnvonnxparsers10", "x86_64"),
    ("DEEPSTREAM_TRT_LIBNVINFER_HEADERS_DEV_SHA256", "libnvinfer-headers-dev", "x86_64"),
    ("DEEPSTREAM_TRT_LIBNVINFER_HEADERS_PLUGIN_DEV_SHA256", "libnvinfer-headers-plugin-dev", "x86_64"),
    ("DEEPSTREAM_TRT_LIBNVONNXPARSERS_DEV_SHA256", "libnvonnxparsers-dev", "x86_64"),
    ("DEEPSTREAM_TRT_LIBNVINFER10_ARM64_SHA256", "libnvinfer10", "sbsa"),
    ("DEEPSTREAM_TRT_LIBNVINFER_PLUGIN10_ARM64_SHA256", "libnvinfer-plugin10", "sbsa"),
    ("DEEPSTREAM_TRT_LIBNVONNXPARSERS10_ARM64_SHA256", "libnvonnxparsers10", "sbsa"),
    ("DEEPSTREAM_TRT_LIBNVINFER_HEADERS_DEV_ARM64_SHA256", "libnvinfer-headers-dev", "sbsa"),
    ("DEEPSTREAM_TRT_LIBNVINFER_HEADERS_PLUGIN_DEV_ARM64_SHA256", "libnvinfer-headers-plugin-dev", "sbsa"),
    ("DEEPSTREAM_TRT_LIBNVONNXPARSERS_DEV_ARM64_SHA256", "libnvonnxparsers-dev", "sbsa"),
)


def nvidia_apt_packages(repo: str, path: str = "x86_64") -> list[dict[str, str]]:
    """The stanzas of NVIDIA's CUDA apt repo Packages index for one path (x86_64 or sbsa)."""
    raw = gzip.decompress(bv.http_bytes(
        f"https://developer.download.nvidia.com/compute/cuda/repos/{repo}/{path}/Packages.gz")).decode("utf-8")
    return [dict(re.findall(r"^([A-Za-z0-9-]+): (.*)$", block, re.MULTILINE)) for block in raw.split("\n\n")]


def deepstream_trt_pins(stanzas: dict[str, list[dict[str, str]]] | list[dict[str, str]], trt_version: str, cuda: str) -> dict[str, str]:
    """Each TensorRT 10 deb's sha256 at <trt_version>-1+cuda<cuda>, from the parsed Packages stanzas of each repo path."""
    want = f"{trt_version}-1+cuda{cuda}"
    pins = {}
    # One list serves both paths (the offline fixture); the live spec passes {"x86_64": [...], "sbsa": [...]}.
    by_path = stanzas if isinstance(stanzas, dict) else {"x86_64": stanzas, "sbsa": stanzas}
    for key, pkg, path in bv._DEEPSTREAM_TRT_DEBS:
        hit = next((s for s in by_path[path] if s.get("Package") == pkg and s.get("Version") == want), None)
        if not hit or "SHA256" not in hit:
            raise RuntimeError(f"{path} Packages index has no {pkg} {want}")
        pins[key] = hit["SHA256"].lower()
    return pins


def spec_deepstream_trt(cur: str) -> SpecResult:
    """The newest TensorRT 10 (DeepStream links libnvinfer.so.10) the repo builds for DEEPSTREAM_TENSORRT_CUDA."""
    env = bv.read_env()
    cuda = env["DEEPSTREAM_TENSORRT_CUDA"]
    stanzas = {path: bv.nvidia_apt_packages(env["DEEPSTREAM_TENSORRT_REPO"], path) for path in ("x86_64", "sbsa")}
    found = [m.group(1) for s in stanzas["x86_64"] if s.get("Package") == "libnvinfer10"
             if (m := re.fullmatch(rf"(10\.[\d.]+)-1\+cuda{re.escape(cuda)}", s.get("Version", "")))]
    if not found:
        raise RuntimeError(f"no libnvinfer10 10.x for cuda{cuda} in {env['DEEPSTREAM_TENSORRT_REPO']}")
    v = max(found, key=bv._vkey)
    return v, (bv.deepstream_trt_pins(stanzas, v, cuda) if v != cur and bv.WRITE_MODE else {})


def spec_hailort(cur: str) -> SpecResult:
    v = bv.gh_latest("hailo-ai/hailort").lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["HAILORT_COMMIT"] = bv.ls_remote_tag_commit("hailo-ai/hailort", f"v{v}")
        extras["HAILORT_SOURCE_SHA256"] = bv.gh_archive_sha256("hailo-ai/hailort", f"v{v}")
    return v, extras


def hailo_protobuf_version(hailort_version: str) -> str:
    """The protobuf HailoRT's cmake/external/protobuf.cmake fetches at a tag, from its GIT_TAG's '# vX.Y' comment."""
    text = bv.http_text(f"https://raw.githubusercontent.com/hailo-ai/hailort/v{hailort_version}"
                     "/hailort/cmake/external/protobuf.cmake")
    m = re.search(r"GIT_TAG\s+[0-9a-f]{40}\s*#\s*v(\d+(?:\.\d+)+)", text)
    if not m:
        raise RuntimeError(f"HailoRT v{hailort_version}: protobuf.cmake names no '# vX.Y' GIT_TAG")
    return m.group(1)


def spec_hailo_protobuf(cur: str) -> SpecResult:
    """Slaved to HAILORT_VERSION: build-hailort.sh stages the protobuf HailoRT's own FetchContent pins."""
    v = bv.hailo_protobuf_version(bv.read_env()["HAILORT_VERSION"])
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["HAILO_PROTOBUF_SHA256"] = bv.gh_archive_sha256("protocolbuffers/protobuf", f"v{v}")
    return v, extras


def spec_tappas(cur: str) -> SpecResult:
    v = bv.gh_latest("hailo-ai/tappas").lstrip("v")
    return v, ({"TAPPAS_SOURCE_SHA256": bv.gh_archive_sha256("hailo-ai/tappas", f"v{v}")} if v != cur and bv.WRITE_MODE else {})


def spec_hailo_libzmq(cur: str) -> SpecResult:
    v = bv.gh_latest("zeromq/libzmq").lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["HAILO_LIBZMQ_SHA256"] = bv.asset_sha256("zeromq/libzmq", f"v{v}", f"zeromq-{v}.tar.gz")
    return v, extras


def spec_hailo_cppzmq(cur: str) -> SpecResult:
    v = bv.gh_latest("zeromq/cppzmq").lstrip("v")
    return v, ({"HAILO_CPPZMQ_SHA256": bv.gh_archive_sha256("zeromq/cppzmq", f"v{v}")} if v != cur and bv.WRITE_MODE else {})


_ROCM_TARBALL_BASE = "https://stable.repo.amd.com/rocm/core/tarball"


# Install-Tensorrt.ps1's -TargetArch -> the versions.env key that pins that arch's zip.
TENSORRT_WINDOWS_ZIP_SHA_KEYS = {"amd64": "TENSORRT_ZIP_SHA256", "arm64": "TENSORRT_WINDOWS_ARM64_ZIP_SHA256"}


def tensorrt_windows_zip_url(version: str, cuda: str, arch: str) -> str:
    """The zip Get-TensorRtZipUrl (Install-Tensorrt.ps1) downloads for one arch and CUDA major.minor."""
    release = ".".join(version.split(".")[:3])
    return (f"https://developer.nvidia.com/downloads/compute/machine-learning/tensorrt/{release}/zip/"
            f"TensorRT-Enterprise-{version}-Windows-{arch}-cuda-{cuda}-Release-external.zip")


def spec_tensorrt(cur: str) -> SpecResult:
    """PyPI's newest tensorrt once NVIDIA serves both Windows zips for CUDA_VERSION; NVIDIA publishes no checksum, so a bump hashes both."""
    cuda = ".".join(bv.read_env()["CUDA_VERSION"].split(".")[:2])
    v = bv.http_json("https://pypi.org/pypi/tensorrt/json")["info"]["version"]
    urls = {key: bv.tensorrt_windows_zip_url(v, cuda, arch) for arch, key in bv.TENSORRT_WINDOWS_ZIP_SHA_KEYS.items()}
    if v == cur or not all(bv.url_present(url) for url in urls.values()):
        return cur, {}
    return v, {key: bv.sha256_of_url(url) for key, url in urls.items()} if bv.WRITE_MODE else {}


def rocm_windows_tarball_url(family: str, release: str) -> str:
    return f"{bv._ROCM_TARBALL_BASE}/therock-dist-windows-{family}-{release}.tar.gz"


def spec_rocm_windows(cur: str) -> SpecResult:
    """TheRock's newest Windows tarball for ROCM_WINDOWS_GFX_FAMILY; AMD publishes no checksum, so a bump hashes ~5.6 GB (multiarch)."""
    family = bv.read_env()["ROCM_WINDOWS_GFX_FAMILY"]
    html = bv.http_text(f"{bv._ROCM_TARBALL_BASE}/")
    found = re.findall(rf"therock-dist-windows-{re.escape(family)}-(\d+\.\d+\.\d+)\.tar\.gz", html)
    if not found:
        raise RuntimeError(f"AMD's tarball index lists no therock-dist-windows-{family}-<release>.tar.gz")
    v = max(found, key=bv._vkey)
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["ROCM_WINDOWS_TARBALL_SHA256"] = bv.sha256_of_url(bv.rocm_windows_tarball_url(family, v))
    return v, extras



def spec_tensorflow_c(cur: str) -> SpecResult:
    tag = bv.gh_latest("tensorflow/tensorflow").lstrip("v")
    if not bv.artifact_exists(
        f"https://storage.googleapis.com/tensorflow/versions/{tag}/libtensorflow-cpu-linux-x86_64.tar.gz"
    ):
        tag = cur
    return tag, {}


_SLPROWEB_HASHES = "https://raw.githubusercontent.com/slproweb/opensslhashes/master/win32_openssl_hashes.json"


def openssl_windows_pins(files: Mapping[str, Mapping[str, object]], cur: str) -> SpecResult:
    """slproweb's newest full x64 OpenSSL in its published hash list, and both installers' SHA256 from that list."""
    versions = [str(f["basever"]) for f in files.values()
                if (f.get("arch"), f.get("bits"), f.get("light"), f.get("installer"), f.get("subver")) == ("INTEL", 64, False, "exe", "")]
    if not versions:
        raise RuntimeError("slproweb's hash list names no full 64-bit OpenSSL installer")
    v = max(versions, key=bv._vkey)
    if v == cur:
        return v, {}
    u = v.replace(".", "_")
    extras = {}
    for key, name in (("OPENSSL_WINDOWS_X64_EXE_SHA256", f"Win64OpenSSL-{u}.exe"),
                      ("OPENSSL_WINDOWS_ARM64_EXE_SHA256", f"Win64ARMOpenSSL-{u}.exe")):
        sha = str(files.get(name, {}).get("sha256", ""))
        if not re.fullmatch(r"[0-9a-f]{64}", sha):
            raise RuntimeError(f"slproweb's hash list has no sha256 for {name}")
        extras[key] = sha
    return v, extras


def spec_openssl_windows(cur: str) -> SpecResult:
    # slproweb publishes the hashes; its per-connection throttle makes re-hashing two 300 MB installers take hours.
    return openssl_windows_pins(bv.http_json(_SLPROWEB_HASHES)["files"], cur)


def windows_ltsc_newest(tags: Sequence[str]) -> str:
    """The newest ltsc<year> tag of an MCR tag list, as the year."""
    years = [m.group(1) for t in tags if (m := re.fullmatch(r"ltsc(\d{4})", t))]
    if not years:
        raise RuntimeError("MCR lists no ltsc<year> tag for windows/servercore")
    return max(years)


def spec_windows_ltsc(cur: str) -> SpecResult:
    # A new LTSC needs build hosts on that Windows release (process isolation), so only --approve moves it.
    newest = windows_ltsc_newest(bv.http_json("https://mcr.microsoft.com/v2/windows/servercore/tags/list")["tags"])
    if newest == cur or not bv.approved("WINDOWS_LTSC"):
        if newest != cur:
            print(f"  note: MCR serves ltsc{newest}; --approve WINDOWS_LTSC moves it with WINDOWS_BASE_DIGEST")
        return cur, {}
    return newest, {"WINDOWS_BASE_DIGEST": bv.manifest_digest(f"mcr.microsoft.com/windows/servercore:ltsc{newest}")}


def spec_flutter_riscv64_main(cur: str) -> SpecResult:
    """The pinned Flutter main commit, or "stable-<FLUTTER_VERSION>" once that stable holds the riscv64 engine commit."""
    env = bv.read_env()
    support, stable = env["FLUTTER_RISCV64_SUPPORT_COMMIT"], env["FLUTTER_COMMIT"]
    cmp = bv.http_json(f"https://api.github.com/repos/flutter/flutter/compare/{support}...{stable}")
    # ahead or identical: the stable commit descends from the riscv64 engine commit.
    if cmp.get("status") in ("ahead", "identical"):
        return f"stable-{env['FLUTTER_VERSION']}", {}
    return cur, {}
