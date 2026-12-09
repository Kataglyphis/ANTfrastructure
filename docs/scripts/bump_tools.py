#!/usr/bin/env python3
"""Spec lookups for bump_versions.py: the tool, toolchain and base-image pins in versions.env."""
from __future__ import annotations

import hashlib
import io
import json
import re
import zipfile
from collections.abc import Callable
from pathlib import Path

import bump_versions as bv  # tests patch names on bump_versions; every call reads them through it

SpecResult = tuple[str, dict[str, str]]


def derive_protoc_from_litert_lm(litert_lm_version: str) -> str | None:
    """The slaved PROTOC_VERSION for a LiteRT-LM tag, from its pinned protobuf runtime (v6.31.1 -> '31.1'); None if unrecognizable."""
    url = (
        "https://raw.githubusercontent.com/google-ai-edge/LiteRT-LM/"
        f"v{litert_lm_version.lstrip('v')}/cmake/packages/protobuf/protobuf.cmake"
    )
    try:
        text = bv.http_text(url)
    except Exception:  # noqa: BLE001 — advisory only, never abort the sweep
        return None
    return bv.protoc_from_protobuf_cmake(text)


def protoc_held_note(cur: str, env: dict[str, str]) -> str:
    """The held PROTOC_VERSION row's check against the protoc the pinned LiteRT-LM derives."""
    derived = bv.derive_protoc_from_litert_lm(env.get("LITERT_LM_VERSION", ""))
    if not derived:
        return ""
    ok = "matches" if derived == cur else f"MISMATCH — set PROTOC_VERSION={derived}"
    return f"; slaved pin derived from LiteRT-LM's protobuf.cmake: {derived} ({ok})"


def held_note(key: str, cur: str, latest: str, env: dict[str, str]) -> str:
    """The note a held row carries: PROTOC's derived pin, or the stable release that ends Flutter main's riscv64 pin."""
    if key == "FLUTTER_RISCV64_MAIN_COMMIT" and latest.startswith("stable-"):
        return f"; Flutter {latest[7:]} holds the riscv64 engine: build riscv64 on FLUTTER_VERSION and drop FLUTTER_RISCV64_MAIN_COMMIT"
    return protoc_held_note(cur, env) if key == "PROTOC_VERSION" else ""


def litert_protoc_hint(latest: str) -> str:
    """PROTOC_VERSION is slaved to LiteRT-LM; the note a newer LiteRT-LM row carries."""
    hint = "PROTOC_VERSION is SLAVED to this pin (bump:hold) — re-derive when bumping"
    derived = bv.derive_protoc_from_litert_lm(latest)
    return hint + (f"; the new tag's protobuf.cmake wants protoc {derived}" if derived else "")


def protoc_from_protobuf_cmake(text: str) -> str | None:
    """protoc for a protobuf.cmake: LITERTLM_PROTOBUF_TAG "v36.1" (0.18+) or GIT_TAG v35.1 is protoc itself; a 3-part runtime tag v6.31.1 maps to 31.1."""
    m = (re.search(r'LITERTLM_PROTOBUF_TAG\s+"v?(\d+)\.(\d+)(?:\.(\d+))?"', text)
         or re.search(r"GIT_TAG\s+v?(\d+)\.(\d+)(?:\.(\d+))?\b", text))
    if not m:
        return None
    if m.group(3):
        return f"{m.group(2)}.{m.group(3)}"
    return f"{m.group(1)}.{m.group(2)}"


# Build-LitertLmBazel.ps1's prebuilt Dawn DLL: key -> the tag paths it may sit at, in order.
_LITERT_LM_GPU_DLL_PINS = (
    ("LITERT_LM_WEBGPU_DAWN_SHA256", ("prebuilt/windows_x86_64/webgpu_dawn.dll",)),
)


def _first_lfs_pointer(tag_text: Callable[[str], str], paths: tuple[str, ...]) -> tuple[str, str]:
    """(path, text) of the first path the tag serves; a 404 tries the next, and none raises with every URL tried."""
    missing = []
    for path in paths:
        try:
            return path, tag_text(path)
        except bv.FetchError as e:
            if e.status != 404:
                raise
            missing.append(str(e))
    raise RuntimeError("LiteRT-LM tag serves none of the known locations: " + "; ".join(missing))


def litert_lm_dawn_source_url(workspace: str, litert_text: Callable[[str, str], str]) -> str:
    """The Dawn archive LiteRT's dawn repo rule fetches unhashed, at the LITERT_REF LiteRT-LM's WORKSPACE pins."""
    ref = re.search(r'^LITERT_REF\s*=\s*"([0-9a-f]{40})"', workspace, re.MULTILINE)
    if not ref:
        raise RuntimeError("WORKSPACE has no LITERT_REF commit")
    bzl = litert_text(ref.group(1), "third_party/dawn/workspace.bzl")
    version = re.search(r'^_DAWN_VERSION\s*=\s*"([0-9.]+)"', bzl, re.MULTILINE)
    if not version:
        raise RuntimeError(f"LiteRT {ref.group(1)} third_party/dawn/workspace.bzl has no _DAWN_VERSION")
    if '"https://github.com/google/dawn/archive/v%s.tar.gz" % _DAWN_VERSION' not in bzl:
        raise RuntimeError(f"LiteRT {ref.group(1)} no longer fetches Dawn's GitHub archive: re-derive LITERT_LM_DAWN_SOURCE_SHA256 by hand")
    return f"https://github.com/google/dawn/archive/v{version.group(1)}.tar.gz"


def litert_lm_gpu_pins(tag_text: Callable[[str], str], litert_text: Callable[[str, str], str]) -> dict[str, str]:
    """LiteRT-LM's GPU pins at a tag: the Dawn DLL's git-LFS oid, the Dawn source archive's sha256, WORKSPACE's DXC zip sha256."""
    pins = {}
    for key, paths in bv._LITERT_LM_GPU_DLL_PINS:
        path, text = _first_lfs_pointer(tag_text, paths)
        m = re.search(r"^oid sha256:([0-9a-f]{64})$", text, re.MULTILINE)
        if not m:
            raise RuntimeError(f"no git-LFS pointer for {path}")
        pins[key] = m.group(1)
    workspace = tag_text("WORKSPACE")
    m = re.search(r'name\s*=\s*"directx_shader_compiler"[^)]*?sha256\s*=\s*"([0-9a-fA-F]{64})"', workspace)
    if not m:
        raise RuntimeError("WORKSPACE has no sha256-pinned directx_shader_compiler http_archive")
    pins["LITERT_LM_DXC_ZIP_SHA256"] = m.group(1).lower()
    pins["LITERT_LM_DAWN_SOURCE_SHA256"] = bv.sha256_of_url(litert_lm_dawn_source_url(workspace, litert_text))
    return pins


def spec_litert_lm(cur: str) -> SpecResult:
    """LITERT_LM_VERSION drags its three Dawn and DXC pins with it (versions.env)."""
    v = bv.gh_latest("google-ai-edge/LiteRT-LM").lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        base = f"https://raw.githubusercontent.com/google-ai-edge/LiteRT-LM/v{v}/"
        extras = bv.litert_lm_gpu_pins(
            lambda path: bv.http_text(base + path),
            lambda ref, path: bv.http_text(f"https://raw.githubusercontent.com/google-ai-edge/LiteRT/{ref}/{path}"))
    return v, extras


# Key specs: each returns (new_version, {paired_env_key: value}) or raises.
def spec_pwsh(cur: str) -> SpecResult:
    tag = bv.gh_latest("PowerShell/PowerShell")
    v = tag.lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["PWSH_ZIP_SHA256"] = bv.asset_sha256(
            "PowerShell/PowerShell", tag, f"PowerShell-{v}-win-x64.zip", sums=("hashes.sha256",))
        # The Linux package stage's tarballs (CON131).
        for key, arch in (("PWSH_LINUX_X64_SHA256", "x64"), ("PWSH_LINUX_ARM64_SHA256", "arm64")):
            extras[key] = bv.asset_sha256(
                "PowerShell/PowerShell", tag, f"powershell-{v}-linux-{arch}.tar.gz", sums=("hashes.sha256",))
    return v, extras


def spec_psscriptanalyzer(cur: str) -> SpecResult:
    v = bv.gh_latest("PowerShell/PSScriptAnalyzer")
    pins = {"PSSCRIPTANALYZER_NUPKG_SHA256": bv.asset_sha256(
        "PowerShell/PSScriptAnalyzer", v, f"PSScriptAnalyzer.{v}.nupkg")} if v != cur and bv.WRITE_MODE else {}
    return v, pins


def spec_pester(cur: str) -> SpecResult:
    # GitHub tags the release; install_pester downloads the gallery's nupkg, whose hash is the pin.
    v = bv.gh_latest("pester/Pester")
    pins = {"PESTER_NUPKG_SHA256": bv.sha256_of_url(
        f"https://www.powershellgallery.com/api/v2/package/Pester/{v}")} if v != cur and bv.WRITE_MODE else {}
    return v, pins


def spec_git(cur: str) -> SpecResult:
    # Only .windows.1 releases: Install-ScoopTools.ps1 hardcodes that installer suffix.
    tag = bv.gh_latest("git-for-windows/git", pattern=r"^v\d+\.\d+\.\d+\.windows\.1$")
    v = tag.split(".windows.")[0].lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["GIT_WINDOWS_INSTALLER_SHA256"] = bv.asset_sha256(
            "git-for-windows/git", tag, f"Git-{v}-64-bit.exe")
    return v, extras


def spec_nuget(cur: str) -> SpecResult:
    tools = bv.http_json("https://dist.nuget.org/tools.json")
    v = next(t["version"] for t in tools["nuget.exe"] if t["stage"] == "ReleasedAndBlessed")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["NUGET_EXE_SHA256"] = bv.sha256_of_url(
            f"https://dist.nuget.org/win-x86-commandline/v{v}/nuget.exe"
        )
    return v, extras


def spec_uv(cur: str) -> SpecResult:
    tag = bv.gh_latest("astral-sh/uv")
    v = tag.lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("UV_AMD64_SHA256", "uv-x86_64-unknown-linux-gnu.tar.gz"),
            ("UV_ARM64_SHA256", "uv-aarch64-unknown-linux-gnu.tar.gz"),
            ("UV_RISCV64_SHA256", "uv-riscv64gc-unknown-linux-gnu.tar.gz"),
        ]:
            extras[env_key] = bv.asset_sha256("astral-sh/uv", tag, asset, sums=(f"{asset}.sha256",))
        extras["UV_INSTALL_SH_SHA256"] = bv.asset_sha256("astral-sh/uv", tag, "uv-installer.sh")
        extras["UV_WINDOWS_ZIP_SHA256"] = bv.asset_sha256(
            "astral-sh/uv", tag, "uv-x86_64-pc-windows-msvc.zip", sums=("uv-x86_64-pc-windows-msvc.zip.sha256",)
        )
    return v, extras


def node_pins(v: str, keys: tuple[str, str]) -> dict[str, str]:
    """The linux-x64/linux-arm64 tarball digests from nodejs.org's SHASUMS256.txt, as {key: sha256}."""
    sums = bv.http_text(f"https://nodejs.org/dist/v{v}/SHASUMS256.txt")
    pins = {}
    for env_key, plat in zip(keys, ("linux-x64", "linux-arm64")):
        asset = f"node-v{v}-{plat}.tar.xz"
        m = re.search(rf"^([0-9a-f]{{64}})\s+{re.escape(asset)}$", sums, re.MULTILINE)
        if not m:
            raise RuntimeError(f"node {v}: SHASUMS256.txt lists no {asset}")
        pins[env_key] = m.group(1)
    return pins


def _same_major_node(cur: str) -> str:
    major = cur.split(".")[0]
    idx = bv.http_json("https://nodejs.org/dist/index.json")
    return next(e["version"].lstrip("v") for e in idx if e["version"].lstrip("v").split(".")[0] == major)


def _node_for(key: str, cur: str) -> str:
    """Node's newest release once the owner approves key's new major, else the newest of the pinned major."""
    if bv.approved(key):
        return str(bv.http_json("https://nodejs.org/dist/index.json")[0]["version"]).lstrip("v")
    return bv._same_major_node(cur)


def spec_sccache(cur: str) -> SpecResult:
    """mozilla/sccache's newest stable release; each installed asset's sha256 is GitHub's digest, moved with the tag."""
    v = bv.gh_latest("mozilla/sccache", pattern=r"^v\d+\.\d+\.\d+$").removeprefix("v")
    extras: dict[str, str] = {}
    if v != cur and bv.WRITE_MODE:
        for key, asset in (
            ("SCCACHE_LINUX_X86_64_SHA256", "x86_64-unknown-linux-musl.tar.gz"),
            ("SCCACHE_LINUX_AARCH64_SHA256", "aarch64-unknown-linux-musl.tar.gz"),
            ("SCCACHE_LINUX_RISCV64_SHA256", "riscv64gc-unknown-linux-musl.tar.gz"),
            ("SCCACHE_WINDOWS_ZIP_SHA256", "x86_64-pc-windows-msvc.zip"),
        ):
            extras[key] = bv.gh_asset_digest("mozilla/sccache", f"v{v}", f"sccache-v{v}-{asset}")
        extras["SCCACHE_WINDOWS_VERSION"] = v
    return v, extras


def spec_garage(cur: str) -> SpecResult:
    """Garage's newest stable release on the Forgejo API; the binary's digest moves with it (Garage publishes no checksum file)."""
    rels = bv.http_json("https://git.deuxfleurs.fr/api/v1/repos/Deuxfleurs/garage/releases?limit=50")
    stable = [r["tag_name"] for r in rels
              if not r.get("prerelease") and not r.get("draft") and re.fullmatch(r"v\d+\.\d+\.\d+", r["tag_name"])]
    v = max(stable, key=lambda t: tuple(int(p) for p in t[1:].split("."))).removeprefix("v")
    extras: dict[str, str] = {}
    if v != cur and bv.WRITE_MODE:
        extras["GARAGE_LINUX_X86_64_SHA256"] = bv.sha256_of_url(
            f"https://garagehq.deuxfleurs.fr/_releases/v{v}/x86_64-unknown-linux-musl/garage"
        )
    return v, extras


def spec_node(cur: str) -> SpecResult:
    v = _node_for("NODE_VERSION", cur)
    extras = bv.node_pins(v, ("NODE_AMD64_SHA256", "NODE_ARM64_SHA256")) if v != cur and bv.WRITE_MODE else {}
    return v, extras


def spec_renovate_node(cur: str) -> SpecResult:
    """Renovate's own Node: same major only, since Renovate declares engines.node for one major (tool-pins.env)."""
    v = _node_for("RENOVATE_NODE_VERSION", cur)
    keys = ("RENOVATE_NODE_LINUX_X64_SHA256", "RENOVATE_NODE_LINUX_ARM64_SHA256")
    return v, (bv.node_pins(v, keys) if v != cur and bv.WRITE_MODE else {})


def spec_cmake(cur: str) -> SpecResult:
    tag = bv.gh_latest("Kitware/CMake")
    v = tag.lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("CMAKE_AMD64_SHA256", f"cmake-{v}-linux-x86_64.tar.gz"),
            ("CMAKE_ARM64_SHA256", f"cmake-{v}-linux-aarch64.tar.gz"),
        ]:
            extras[env_key] = bv.asset_sha256("Kitware/CMake", tag, asset, sums=(f"cmake-{v}-SHA-256.txt",))
    return v, extras


def spec_ollama(cur: str) -> SpecResult:
    tag = bv.gh_latest("ollama/ollama")
    v = tag.lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("OLLAMA_AMD64_SHA256", "ollama-linux-amd64.tar.zst"),
            ("OLLAMA_ARM64_SHA256", "ollama-linux-arm64.tar.zst"),
        ]:
            extras[env_key] = bv.asset_sha256("ollama/ollama", tag, asset, sums=("sha256sum.txt",))
    return v, extras


def spec_pandoc(cur: str) -> SpecResult:
    v = bv.gh_latest("jgm/pandoc")  # pandoc tags have no v prefix
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("PANDOC_SHA256_AMD64", f"pandoc-{v}-1-amd64.deb"),
            ("PANDOC_SHA256_ARM64", f"pandoc-{v}-1-arm64.deb"),
        ]:
            extras[env_key] = bv.asset_sha256("jgm/pandoc", v, asset)
    return v, extras


def spec_chrome_for_testing(cur: str) -> SpecResult:
    """Google's Stable Chrome for Testing; the bucket publishes md5 only, so each zip is hashed."""
    v = bv.http_json("https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json"
                  )["channels"]["Stable"]["version"]
    extras = {}
    if v != cur and bv.WRITE_MODE:
        base = f"https://storage.googleapis.com/chrome-for-testing-public/{v}"
        for env_key, plat, comp in [
            ("CHROME_FOR_TESTING_LINUX64_SHA256", "linux64", "chrome"),
            ("CHROME_FOR_TESTING_LINUX_ARM64_SHA256", "linux-arm64", "chrome"),
            ("CHROMEDRIVER_LINUX64_SHA256", "linux64", "chromedriver"),
            ("CHROMEDRIVER_LINUX_ARM64_SHA256", "linux-arm64", "chromedriver"),
        ]:
            extras[env_key] = bv.sha256_of_url(f"{base}/{plat}/{comp}-{plat}.zip")
    return v, extras


def binaryen_assets(tag: str) -> list[tuple[str, str]]:
    """The three tarballs lib/wasm-opt.sh and WindowsWasmOpt install (aarch64 on arm64 hosts), as (pin key, asset)."""
    return [
        ("BINARYEN_LINUX_X86_64_SHA256", f"binaryen-{tag}-x86_64-linux.tar.gz"),
        ("BINARYEN_LINUX_AARCH64_SHA256", f"binaryen-{tag}-aarch64-linux.tar.gz"),
        ("BINARYEN_WINDOWS_X86_64_SHA256", f"binaryen-{tag}-x86_64-windows.tar.gz"),
    ]


def binaryen_release(limit: int = 5) -> str:
    """The newest version_N[.x] tag whose release serves all three tarballs; upstream tags before it releases (version_134)."""
    repo = "WebAssembly/binaryen"
    tags = sorted((t for t in bv.ls_remote_tags(repo) if re.fullmatch(r"version_\d+(?:\.[a-z])?", t)),
                  key=lambda t: (bv._vkey(t), t), reverse=True)
    tried = []
    for tag in tags[:limit]:
        base = f"https://github.com/{repo}/releases/download/{tag}/"
        missing = [a for _, a in binaryen_assets(tag) if not bv.url_present(base + a, ranged_get=True)]
        if not missing:
            return tag
        tried.append(f"{tag} (404: {', '.join(missing)})")
    raise RuntimeError(f"none of the newest {limit} {repo} tags has a release with all three tarballs: {'; '.join(tried)}")


def spec_binaryen(cur: str) -> SpecResult:
    v = bv.binaryen_release()
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in bv.binaryen_assets(v):
            extras[env_key] = bv.gh_asset_digest("WebAssembly/binaryen", v, asset)
    return v, extras


def spec_shellcheck(cur: str) -> SpecResult:
    # No sums file, so asset_sha256 downloads and hashes; the env keeps the leading v.
    v = bv.gh_latest("koalaman/shellcheck")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("SHELLCHECK_LINUX_X86_64_SHA256", f"shellcheck-{v}.linux.x86_64.tar.xz"),
            ("SHELLCHECK_LINUX_AARCH64_SHA256", f"shellcheck-{v}.linux.aarch64.tar.xz"),
            ("SHELLCHECK_LINUX_RISCV64_SHA256", f"shellcheck-{v}.linux.riscv64.tar.xz"),
            ("SHELLCHECK_WINDOWS_SHA256", f"shellcheck-{v}.zip"),
        ]:
            extras[env_key] = bv.asset_sha256("koalaman/shellcheck", v, asset)
    return v, extras


def spec_gstreamer(cur: str) -> SpecResult:
    # The repo pins an odd-minor development release, so compare with the newest tag overall.
    tags = bv.http_json(
        "https://gitlab.freedesktop.org/api/v4/projects/gstreamer%2Fgstreamer/repository/tags?per_page=100")
    v = max((t["name"] for t in tags if re.match(r"^\d+\.\d+\.\d+$", t["name"])),
            key=lambda s: [int(x) for x in s.split(".")], default="")
    extras = {}
    # From the android tarball's .sha256sum sidecar; a dev tag without an android build fails loud here.
    if v and v != cur and bv.WRITE_MODE:
        url = (f"https://gstreamer.freedesktop.org/data/pkg/android/{v}/"
               f"gstreamer-1.0-android-universal-{v}.tar.xz.sha256sum")
        extras["GSTREAMER_ANDROID_UNIVERSAL_SHA256"] = bv.http_text(url).split()[0]
    return v, extras


def spec_hadolint(cur: str) -> SpecResult:
    v = bv.gh_latest("hadolint/hadolint")  # keep the leading v (env stores it)
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("HADOLINT_LINUX_X86_64_SHA256", "hadolint-linux-x86_64"),
            ("HADOLINT_LINUX_ARM64_SHA256", "hadolint-linux-arm64"),
            ("HADOLINT_WINDOWS_X86_64_SHA256", "hadolint-windows-x86_64.exe"),
        ]:
            extras[env_key] = bv.asset_sha256("hadolint/hadolint", v, asset, sums=("checksums.sha256",))
    return v, extras


def spec_amf_headers(cur: str) -> SpecResult:
    # Only vX.Y.Z tags carry the AMF-headers-<tag>.tar.gz asset; the env stores the tag.
    tag = bv.gh_latest("GPUOpen-LibrariesAndSDKs/AMF", pattern=r"^v\d+\.\d+\.\d+$")
    extras = {}
    if tag != cur and bv.WRITE_MODE:
        extras["AMF_HEADERS_SHA256"] = bv.asset_sha256(
            "GPUOpen-LibrariesAndSDKs/AMF", tag, f"AMF-headers-{tag}.tar.gz")
    return tag, extras


def spec_actionlint(cur: str) -> SpecResult:
    tag = bv.gh_latest("rhysd/actionlint")
    v = tag.lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("ACTIONLINT_LINUX_AMD64_SHA256", f"actionlint_{v}_linux_amd64.tar.gz"),
            ("ACTIONLINT_LINUX_ARM64_SHA256", f"actionlint_{v}_linux_arm64.tar.gz"),
            ("ACTIONLINT_WINDOWS_AMD64_SHA256", f"actionlint_{v}_windows_amd64.zip"),
        ]:
            extras[env_key] = bv.asset_sha256(
                "rhysd/actionlint", tag, asset, sums=(f"actionlint_{v}_checksums.txt", "checksums.txt"))
    return v, extras


def spec_osv_scanner(cur: str) -> SpecResult:
    tag = bv.gh_latest("google/osv-scanner")
    v = tag.lstrip("v")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("OSV_SCANNER_LINUX_AMD64_SHA256", "osv-scanner_linux_amd64"),
            ("OSV_SCANNER_LINUX_ARM64_SHA256", "osv-scanner_linux_arm64"),
        ]:
            extras[env_key] = bv.asset_sha256("google/osv-scanner", tag, asset, sums=("osv-scanner_SHA256SUMS",))
    return v, extras


def spec_rust(cur: str) -> SpecResult:
    return bv.gh_latest("rust-lang/rust").lstrip("v"), {}


def spec_cargo_c(cur: str) -> SpecResult:
    return bv.gh_latest("lu-zero/cargo-c").lstrip("v"), {}


def spec_llvm_commit(cur: str) -> SpecResult:
    """LLVM_RELEASE's peeled llvmorg tag; Renovate moves the release, the sweep in the same call moves this."""
    return bv.ls_remote_tag_commit("llvm/llvm-project", f"llvmorg-{bv.read_env()['LLVM_RELEASE']}"), {}


def spec_tvm_commit(cur: str) -> SpecResult:
    """TVM_REF's peeled tag; refs/tags only, since apache/tvm also has a branch of the same name."""
    return bv.ls_remote_tag_commit("apache/tvm", bv.read_env()["TVM_REF"]), {}


def spec_slang_commit(cur: str) -> SpecResult:
    """SLANG_VERSION's peeled tag, the commit riscv64's source build checks out."""
    return bv.ls_remote_tag_commit("shader-slang/slang", f"v{bv.read_env()['SLANG_VERSION']}"), {}


def spec_onnxruntime_windows_commit(cur: str) -> SpecResult:
    """ONNXRUNTIME_VERSION's peeled tag on microsoft/onnxruntime, the commit the Windows source build checks out (CON305)."""
    return bv.ls_remote_tag_commit("microsoft/onnxruntime", bv.read_env()["ONNXRUNTIME_VERSION"]), {}


def spec_onnxruntime_genai_windows_commit(cur: str) -> SpecResult:
    """ONNXRUNTIME_GENAI_VERSION's peeled tag on microsoft/onnxruntime-genai, the commit the Windows source build checks out (CON305)."""
    return bv.ls_remote_tag_commit("microsoft/onnxruntime-genai", bv.read_env()["ONNXRUNTIME_GENAI_VERSION"]), {}


# Flet's build pins follow one flet-cli release: its wheel names a python-build date, whose manifest names the rest (CON305).
PLAYWRIGHT_FIREFOX_CDN = "https://cdn.playwright.dev/builds/firefox/{revision}/{zip}"


def flet_release_date(flet_version: str) -> str:
    """PYTHON_BUILD_RELEASE_DATE in flet-cli's wheel at that version (flet_cli/utils/python_versions.py)."""
    meta = bv.http_json(f"https://pypi.org/pypi/flet-cli/{flet_version}/json")
    wheels = [u["url"] for u in meta["urls"] if u["filename"].endswith("-py3-none-any.whl")]
    if len(wheels) != 1:
        raise RuntimeError(f"flet-cli {flet_version} has {len(wheels)} py3-none-any wheels, not one")
    with zipfile.ZipFile(io.BytesIO(bv.http_bytes(wheels[0]))) as wheel:
        text = wheel.read("flet_cli/utils/python_versions.py").decode("utf-8")
    m = re.search(r'^PYTHON_BUILD_RELEASE_DATE = "(\d{8})"$', text, re.MULTILINE)
    if not m:
        raise RuntimeError(f"flet-cli {flet_version} names no PYTHON_BUILD_RELEASE_DATE")
    return m.group(1)


def flet_manifest_extras(date: str) -> dict[str, str]:
    """What one python-build release date pins: its manifest, the Python and dart bridge it names, the host CPython and the Android digests."""
    android_keys = {  # the ABIs python-build publishes, and the versions.env key each digest pins
        "arm64-v8a": "FLET_PYTHON_ANDROID_ARM64_V8A_SHA256",
        "x86_64": "FLET_PYTHON_ANDROID_X86_64_SHA256",
        "armeabi-v7a": "FLET_PYTHON_ANDROID_ARMEABI_V7A_SHA256",
    }
    bridge_keys = {
        "arm64-v8a": "FLET_DART_BRIDGE_ARM64_V8A_SHA256",
        "x86_64": "FLET_DART_BRIDGE_X86_64_SHA256",
        "armeabi-v7a": "FLET_DART_BRIDGE_ARMEABI_V7A_SHA256",
    }
    raw = bv.http_bytes(f"https://github.com/flet-dev/python-build/releases/download/{date}/manifest.json")
    manifest = json.loads(raw)
    minor = manifest["default_python_version"]
    py = manifest["pythons"][minor]
    full, host_date, bridge = py["full_version"], py["standalone_release_date"], manifest["dart_bridge_version"]
    missing = sorted(set(android_keys) - set(py["android_abis"]))
    if missing:
        raise RuntimeError(f"python-build {date} lists no Android ABI {missing} for Python {minor}")
    extras = {
        "FLET_PYTHON_BUILD_MANIFEST_SHA256": hashlib.sha256(raw).hexdigest(),
        "FLET_PYTHON_VERSION": full,
        "FLET_DART_BRIDGE_VERSION": bridge,
        "FLET_HOST_PYTHON_BUILD_DATE": host_date,
        "FLET_HOST_PYTHON_SHA256": bv.gh_asset_digest(
            "astral-sh/python-build-standalone", host_date,
            f"cpython-{full}+{host_date}-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz"),
    }
    for abi, key in android_keys.items():
        extras[key] = bv.gh_asset_digest("flet-dev/python-build", date, f"python-android-dart-{full}-{abi}.tar.gz")
    for abi, key in bridge_keys.items():
        extras[key] = bv.gh_asset_digest("flet-dev/dart-bridge", f"v{bridge}", f"libdart_bridge-android-{abi}-py{minor}.so")
    return extras


def spec_flet_python_build(cur: str) -> SpecResult:
    """flet-cli's PYTHON_BUILD_RELEASE_DATE at FLET_BUILD_VERSION; that release's manifest sets the Python, dart bridge and host CPython (CON305)."""
    date = flet_release_date(bv.read_env()["FLET_BUILD_VERSION"])
    return date, (flet_manifest_extras(date) if date != cur and bv.WRITE_MODE else {})


def playwright_firefox_revision(playwright_version: str) -> str:
    """Firefox's revision in the playwright wheel's driver/package/browsers.json, the list the installer checks the pin against."""
    meta = bv.http_json(f"https://pypi.org/pypi/playwright/{playwright_version}/json")
    wheels = [u["url"] for u in meta["urls"] if u["filename"].endswith("-py3-none-manylinux1_x86_64.whl")]
    if len(wheels) != 1:
        raise RuntimeError(f"playwright {playwright_version} has {len(wheels)} manylinux1 x86_64 wheels, not one")
    with zipfile.ZipFile(io.BytesIO(bv.http_bytes(wheels[0]))) as wheel:
        browsers = json.loads(wheel.read("playwright/driver/package/browsers.json"))
    return str(next(b["revision"] for b in browsers["browsers"] if b["name"] == "firefox"))


def spec_playwright_firefox(cur: str) -> SpecResult:
    """Firefox's revision for PY_PLAYWRIGHT_VERSION; both Linux zips the installer fetches ride along, hashed from the CDN (CON305)."""
    revision = playwright_firefox_revision(bv.read_env()["PY_PLAYWRIGHT_VERSION"])
    extras = {}
    if revision != cur and bv.WRITE_MODE:
        extras["PLAYWRIGHT_FIREFOX_LINUX_X64_SHA256"] = bv.sha256_of_url(
            PLAYWRIGHT_FIREFOX_CDN.format(revision=revision, zip="firefox-ubuntu-24.04.zip"))
        extras["PLAYWRIGHT_FIREFOX_LINUX_ARM64_SHA256"] = bv.sha256_of_url(
            PLAYWRIGHT_FIREFOX_CDN.format(revision=revision, zip="firefox-ubuntu-24.04-arm64.zip"))
    return revision, extras


def spec_flutter(cur: str) -> SpecResult:
    # GitHub's "latest release" is stale; flutter_infra_release is the authoritative stable pointer.
    data = bv.http_json("https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json")
    stable_hash = data["current_release"]["stable"]
    rel = next(r for r in data["releases"] if r["hash"] == stable_hash and r["channel"] == "stable")
    v = rel["version"]
    extras = {}
    # The same release object carries the SDK tarball's sha256.
    if v != cur and bv.WRITE_MODE and rel.get("sha256"):
        extras["FLUTTER_SDK_SHA256"] = rel["sha256"]
    if v != cur and bv.WRITE_MODE:
        extras["FLUTTER_COMMIT"] = rel["hash"]
    return v, extras


def _wix_latest(pkg: str, key: str, cur: str) -> str:
    """Same major only unless approved: a WiX major changes the CLI, the authoring model and the licence."""
    return bv._nuget_pkg_latest(pkg, same_major_as="" if bv.approved(key) else cur)


def spec_wix(cur: str) -> SpecResult:
    return _wix_latest("wix", "WIX_VERSION", cur), {}


def spec_wix_ui(cur: str) -> SpecResult:
    return _wix_latest("WixToolset.UI.wixext", "WIX_UI_EXT_VERSION", cur), {}


def spec_wix_firewall(cur: str) -> SpecResult:
    return _wix_latest("WixToolset.Firewall.wixext", "WIX_FIREWALL_EXT_VERSION", cur), {}


def nsis_version_from_tag(tag: str) -> str | None:
    """The release a nsis-dev/nsis tag names (v313 -> '3.13', v309 -> '3.09'); None for any other tag shape."""
    m = re.fullmatch(r"v(\d)(\d{2})", tag)
    return f"{m.group(1)}.{m.group(2)}" if m else None


def nsis_zip_url(v: str) -> str:
    return f"https://downloads.sourceforge.net/project/nsis/NSIS%20{v.split('.')[0]}/{v}/nsis-{v}.zip"


def nsis_zip_sha256(v: str) -> str:
    """SHA256 of the release zip, after its SHA1 matches the one SourceForge publishes for it."""
    page = bv.http_text(f"https://sourceforge.net/projects/nsis/files/NSIS%20{v.split('.')[0]}/{v}/")
    m = re.search(rf'"nsis-{re.escape(v)}\.zip".{{0,400}}?"sha1": ?"([0-9a-f]{{40}})"', page, re.DOTALL)
    if not m:
        raise RuntimeError(f"SourceForge publishes no SHA1 for nsis-{v}.zip")
    data = bv.http_bytes(nsis_zip_url(v))
    # SHA1 is the only digest upstream publishes; the pinned SHA256 stays the build's gate.
    if hashlib.sha1(data).hexdigest() != m.group(1):
        raise RuntimeError(f"nsis-{v}.zip does not match SourceForge's SHA1 {m.group(1)}")
    return hashlib.sha256(data).hexdigest()


def spec_nsis(cur: str) -> SpecResult:
    versions = [v for v in (nsis_version_from_tag(t) for t in bv.ls_remote_tags("nsis-dev/nsis")) if v]
    if not versions:
        raise RuntimeError("nsis-dev/nsis has no v<major><minor> release tag")
    v = max(versions, key=bv._vkey)
    extras = {"NSIS_WINDOWS_ZIP_SHA256": nsis_zip_sha256(v)} if v != cur and bv.WRITE_MODE else {}
    return v, extras


SCOOP_PINS_PATH = Path(__file__).resolve().parents[2] / "windows" / "scripts" / "host" / "scoop-pins.json"


def scoop_pins() -> list[dict]:
    """windows/scripts/host/scoop-pins.json: each scoop package, its version key and its SHA256 keys in url order."""
    return json.loads(SCOOP_PINS_PATH.read_text(encoding="utf-8"))


def scoop_manifest_assets(manifest: dict) -> list[tuple[str, str]]:
    """The 64-bit (url, published hash) pairs of a scoop manifest, url fragments dropped, in manifest order."""
    arch = manifest.get("architecture", {}).get("64bit", {})
    urls, hashes = arch.get("url", manifest.get("url")), arch.get("hash", manifest.get("hash"))
    urls, hashes = ([urls], [hashes]) if isinstance(urls, str) else (urls or [], hashes or [])
    if len(urls) != len(hashes):
        raise RuntimeError(f"scoop manifest {manifest.get('version')}: {len(urls)} url(s) but {len(hashes)} hash(es)")
    return [(u.split("#")[0], h) for u, h in zip(urls, hashes, strict=True)]


def scoop_asset_sha256(url: str, published: str) -> str:
    """SHA256 of one download, after it matches the hash scoop's manifest publishes (sha256 unless prefixed)."""
    algo, want = published.split(":", 1) if ":" in published else ("sha256", published)
    data = bv.http_bytes(url)
    if hashlib.new(algo, data).hexdigest() != want.lower():
        raise RuntimeError(f"{url} does not match the scoop manifest's {algo} {want}")
    return hashlib.sha256(data).hexdigest()


def spec_scoop(version_key: str) -> Callable[[str], SpecResult]:
    """The current scoop bucket manifest's version, and each download's SHA256 as the pin's extras."""
    pin = next(p for p in scoop_pins() if p["version"] == version_key)
    bucket, app = pin["package"].split("/")

    def fn(cur: str) -> SpecResult:
        manifest = bv.http_json(
            f"https://raw.githubusercontent.com/ScoopInstaller/{bucket.capitalize()}/master/bucket/{app}.json"
        )
        v = manifest["version"]
        if v == cur or not bv.WRITE_MODE:
            return v, {}
        assets = scoop_manifest_assets(manifest)
        if len(assets) != len(pin["sha256"]):
            raise RuntimeError(f"scoop {app} {v} downloads {len(assets)} file(s); scoop-pins.json names {len(pin['sha256'])}")
        return v, {key: scoop_asset_sha256(url, h) for key, (url, h) in zip(pin["sha256"], assets, strict=True)}

    return fn


def spec_python(cur: str) -> SpecResult:
    # Patches only, unless the owner approves a new minor for this call.
    minor = r"\d+\.\d+" if bv.approved("PYTHON_VERSION") else re.escape(".".join(cur.split(".")[:2]))
    tag = bv.gh_latest("python/cpython", pattern=rf"^v{minor}\.\d+$")
    v = tag.lstrip("v")
    extras = {}
    if bv.WRITE_MODE:
        sha = bv.sha256_of_url(f"https://www.python.org/ftp/python/{v}/Python-{v}.tgz")
        if sha != bv.read_env().get("PYTHON_TGZ_SHA256"):
            extras["PYTHON_TGZ_SHA256"] = sha
    return v, extras


def spec_vulkan(cur: str) -> SpecResult:
    # One key feeds the linux and windows lanes and LunarG versions per platform, so take the oldest of the two.
    latest = json.loads(bv.http_text("https://vulkan.lunarg.com/sdk/latest.json"))
    consumed = {p: str(latest[p]).strip() for p in ("linux", "windows") if latest.get(p)}
    if not consumed:
        raise RuntimeError("vulkan: latest.json carried neither a linux nor a windows version")

    def _key(s: str) -> tuple[int, ...]:
        return tuple(int(x) for x in re.findall(r"\d+", s))

    v = min(consumed.values(), key=_key)
    if len(set(consumed.values())) > 1:
        print(
            f"  note: vulkan platforms disagree ({', '.join(f'{p}={x}' for p, x in sorted(consumed.items()))})"
            f" -- pinning the oldest ({v}), since VULKAN_VERSION feeds both lanes"
        )
    extras = {}
    if not bv.WRITE_MODE:
        return v, extras
    # Stream-hash the tarball; LunarG's sdk/sha/<v>/linux/<tarball>.txt is the second source to compare by hand.
    if v != cur:
        url = f"https://sdk.lunarg.com/sdk/download/{v}/linux/vulkansdk-linux-x86_64-{v}.tar.xz"
        extras["VULKAN_SDK_SHA256"] = bv.sha256_of_url(url)
    rt = bv.vulkan_rt_windows_version(v)
    if v != cur or rt != bv.read_env().get("VULKAN_RT_WINDOWS_VERSION"):
        extras["VULKAN_RT_WINDOWS_VERSION"] = rt
        extras["VULKAN_RT_WINDOWS_ZIP_SHA256"] = bv.vulkan_rt_windows_zip_sha256(rt)
        extras["VULKAN_RT_WINDOWS_ARM64_ZIP_SHA256"] = bv.vulkan_rt_windows_zip_sha256(rt, arch="ARM64")
    return v, extras


_VULKAN_WINDOWS_VERSIONS = "https://vulkan.lunarg.com/sdk/versions/windows.json"


def vulkan_rt_zip_url(v: str, arch: str = "X64") -> str:
    """LunarG's Runtime Components zip: x64 under windows/, ARM64 under warm/."""
    return f"https://sdk.lunarg.com/sdk/download/{v}/{'windows' if arch == 'X64' else 'warm'}/VulkanRT-{arch}-{v}-Components.zip"


def vulkan_rt_windows_version(sdk_version: str) -> str:
    """The newest Windows release <= sdk_version that serves both Runtime Components zips; point releases since 1.4.341.1 ship none."""
    ceiling = bv._vkey(sdk_version)
    versions = sorted((str(x) for x in bv.http_json(bv._VULKAN_WINDOWS_VERSIONS) if bv._vkey(str(x)) <= ceiling),
                      key=bv._vkey, reverse=True)
    tried = []
    for v in versions:
        missing = [arch for arch in ("X64", "ARM64") if not bv.url_present(bv.vulkan_rt_zip_url(v, arch))]
        if not missing:
            return v
        tried.append(f"{v} (404: {'/'.join(missing)})")
    raise RuntimeError(f"no LunarG Windows release <= {sdk_version} in {bv._VULKAN_WINDOWS_VERSIONS} "
                       f"serves both VulkanRT Components zips; tried {'; '.join(tried) or 'nothing'}")


def vulkan_rt_windows_zip_sha256(v: str, arch: str = "X64") -> str:
    """A Windows loader zip (x64 under windows/, ARM64 under warm/): LunarG's published digest, else a stream-hash."""
    platform = "windows" if arch == "X64" else "warm"
    name = f"VulkanRT-{arch}-{v}-Components.zip"
    try:
        text = bv.http_text(f"https://sdk.lunarg.com/sdk/sha/{v}/{platform}/{name}.txt")
    except Exception:  # noqa: BLE001 — fall back to hashing the zip itself
        text = ""
    m = re.search(rf"^([0-9a-fA-F]{{64}})\s+{re.escape(name)}\s*$", text, re.MULTILINE)
    return m.group(1).lower() if m else bv.sha256_of_url(bv.vulkan_rt_zip_url(v, arch))


def spec_abseil(cur: str) -> SpecResult:
    """ABSEIL_VERSION drags its immutable commit and that archive's decompressed-stream sha256 along."""
    v = bv.gh_latest("abseil/abseil-cpp")  # tags are bare datestamps (20260817.0)
    extras = {}
    if v != cur and bv.WRITE_MODE:
        commit = bv.ls_remote_tag_commit("abseil/abseil-cpp", v)
        extras["ABSEIL_COMMIT"] = commit
        extras["ABSEIL_TARBALL_STREAM_SHA256"] = bv.sha256_of_gz_stream(
            f"https://github.com/abseil/abseil-cpp/archive/{commit}.tar.gz")
    return v, extras


def spec_appimagetool(cur: str) -> SpecResult:
    """Report tier until packaging-deps.sh reads the *_SHA256 keys instead of its own literals."""
    v = bv.gh_latest("AppImage/appimagetool")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("APPIMAGETOOL_X86_64_SHA256", "appimagetool-x86_64.AppImage"),
            ("APPIMAGETOOL_AARCH64_SHA256", "appimagetool-aarch64.AppImage"),
            ("APPIMAGETOOL_ARMHF_SHA256", "appimagetool-armhf.AppImage"),
            ("APPIMAGETOOL_I686_SHA256", "appimagetool-i686.AppImage"),
        ]:
            extras[env_key] = bv.asset_sha256("AppImage/appimagetool", v, asset)
    return v, extras


def spec_ubuntu_digest(cur: str) -> SpecResult:
    env = bv.read_env()
    return bv.dockerhub_manifest_digest("library/ubuntu", env["UBUNTU_VERSION"]), {}


def spec_windows_digest(cur: str) -> SpecResult:
    env = bv.read_env()
    return bv.mcr_manifest_digest("windows/servercore", f"ltsc{env['WINDOWS_LTSC']}"), {}


_NDK_REPOSITORY_XML = "https://dl.google.com/android/repository/repository2-3.xml"
_LITERT_MAIN_RAW = "https://raw.githubusercontent.com/google-ai-edge/LiteRT/main/"
_LITECORE_URL = "https://soc-developer.semiconductor.samsung.com/api/v1/resource/download-file/ai-litecore-ubuntu2404-v{v}.tar.gz"
_QAIRT_COMMUNITY_URL = "https://softwarecenter.qualcomm.com/api/download/software/sdks/Qualcomm_AI_Runtime_Community/All/{v}/v{v}.zip"


def android_ndk_stable_versions(xml: str) -> list[str]:
    """Every ndk;<version> package Google's repository index puts on the stable channel (channel-0)."""
    return [
        m.group(1)
        for m in re.finditer(r'<remotePackage path="ndk;([0-9.]+)">(.*?)</remotePackage>', xml, re.DOTALL)
        if '<channelRef ref="channel-0"/>' in m.group(2)
    ]


def spec_android_ndk(cur: str) -> SpecResult:
    """The newest stable NDK as sdkmanager names it (30.0.16248370); the archive's sha1 is sdkmanager's to check."""
    versions = android_ndk_stable_versions(bv.http_text(_NDK_REPOSITORY_XML))
    if not versions:
        raise RuntimeError("no stable ndk;* package in repository2-3.xml")
    return max(versions, key=lambda v: tuple(int(x) for x in v.split("."))), {}


def android_cmdline_tools_builds(xml: str) -> dict[str, str]:
    """Linux commandlinetools build -> its published sha1, for every stable (channel-0, X.Y) cmdline-tools package."""
    out = {}
    for m in re.finditer(r'<remotePackage path="cmdline-tools;(\d+(?:\.\d+)*)">(.*?)</remotePackage>', xml, re.DOTALL):
        if '<channelRef ref="channel-0"/>' not in m.group(2):
            continue
        a = re.search(r'<checksum type="sha1">([0-9a-f]{40})</checksum>\s*<url>commandlinetools-linux-(\d+)_latest\.zip</url>',
                      m.group(2))
        if a:
            out[a.group(2)] = a.group(1)
    return out


def spec_android_sdk(cur: str) -> SpecResult:
    """The newest stable commandlinetools build; its sha256 is measured from a download that must match Google's sha1."""
    builds = android_cmdline_tools_builds(bv.http_text(_NDK_REPOSITORY_XML))
    if not builds:
        raise RuntimeError(f"no stable cmdline-tools;X.Y linux archive in {_NDK_REPOSITORY_XML}")
    v = max(builds, key=int)
    extras = {}
    if v != cur and bv.WRITE_MODE:
        url = f"https://dl.google.com/android/repository/commandlinetools-linux-{v}_latest.zip"
        extras["ANDROID_CMDLINE_TOOLS_SHA256"] = bv.sha256_of_url_checked(url, "sha1", builds[v])
    return v, extras


_ADOPTIUM_RELEASES = "https://api.adoptium.net/v3/info/available_releases"
_ADOPTIUM_LATEST = "https://api.adoptium.net/v3/assets/latest/{major}/hotspot?os=windows&architecture=x64&image_type=jdk"


def temurin_jdk_zip_url(v: str) -> str:
    """The zip Build-LitertLmBazel.ps1 builds from TEMURIN_JDK_WINDOWS_VERSION (21.0.5+11)."""
    major = v.split(".")[0]
    return (f"https://github.com/adoptium/temurin{major}-binaries/releases/download/jdk-{v.replace('+', '%2B')}/"
            f"OpenJDK{major}U-jdk_x64_windows_hotspot_{v.replace('+', '_')}.zip")


def spec_temurin_jdk_windows(cur: str) -> SpecResult:
    """Adoptium's newest GA JDK of the pinned major; the sha256 is the release's .sha256.txt, which must agree with the API."""
    major = cur.split(".")[0]
    if bv.approved("TEMURIN_JDK_WINDOWS_VERSION"):
        major = str(bv.http_json(_ADOPTIUM_RELEASES)["most_recent_feature_release"])
    url = _ADOPTIUM_LATEST.format(major=major)
    zips = [a for a in bv.http_json(url) if str(a.get("binary", {}).get("package", {}).get("name", "")).endswith(".zip")]
    if len(zips) != 1:
        raise RuntimeError(f"{url} lists {len(zips)} jdk zips, expected exactly one")
    v = str(zips[0]["release_name"]).removeprefix("jdk-")
    package = zips[0]["binary"]["package"]
    if package["link"] != temurin_jdk_zip_url(v):
        raise RuntimeError(f"Temurin {v} is served at {package['link']}, not at the URL the build derives: {temurin_jdk_zip_url(v)}")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        published = bv.http_text(temurin_jdk_zip_url(v) + ".sha256.txt").split()[0].lower()
        if published != str(package["checksum"]).lower():
            raise RuntimeError(f"Temurin {v}: .sha256.txt says {published}, the Adoptium API {package['checksum']}")
        extras["TEMURIN_JDK_WINDOWS_X64_SHA256"] = published
    return v, extras


def litecore_version_from_litert(text: str) -> str | None:
    """The LiteCore archive LiteRT main's Samsung vendor SDK fetches (ai-litecore-ubuntu2404-v1.2.0.tar.gz -> 1.2.0)."""
    m = re.search(r"ai-litecore-ubuntu2404-v(\d+\.\d+\.\d+)\.tar\.gz", text)
    return m.group(1) if m else None


def spec_litecore(cur: str) -> SpecResult:
    """Samsung lists no versions, so the pin follows the archive LiteRT main builds against, and the sha moves with it."""
    v = litecore_version_from_litert(bv.http_text(_LITERT_MAIN_RAW + "ci/tools/python/vendor_sdk/samsung/setup.py"))
    if v is None:
        raise RuntimeError("LiteRT main's samsung vendor SDK names no ai-litecore-ubuntu2404 archive")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["LITECORE_SHA256"] = bv.sha256_of_url(_LITECORE_URL.format(v=v))
    return v, extras


def qairt_version_from_litert(text: str) -> str | None:
    """The QAIRT Community zip LiteRT main's workspace fetches (All/2.51.1.261002/v2.51.1.261002.zip -> 2.51.1.261002)."""
    m = re.search(r"Qualcomm_AI_Runtime_Community/All/([0-9.]+)/v\1\.zip", text)
    return m.group(1) if m else None


def spec_qnn_sdk(cur: str) -> SpecResult:
    """Qualcomm's software center lists nothing, so the pin follows LiteRT main; the zip must be served and its sha moves with it."""
    v = qairt_version_from_litert(bv.http_text(_LITERT_MAIN_RAW + "third_party/qairt/workspace.bzl"))
    if v is None:
        raise RuntimeError("LiteRT main's qairt workspace names no Qualcomm_AI_Runtime_Community zip")
    url = _QAIRT_COMMUNITY_URL.format(v=v)
    if v != cur and not bv.artifact_exists(url):
        raise RuntimeError(f"QAIRT {v} is not served at {url}")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["QNN_SDK_ZIP_SHA256"] = bv.sha256_of_url(url)
    return v, extras
