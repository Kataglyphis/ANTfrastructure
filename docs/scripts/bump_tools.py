#!/usr/bin/env python3
"""Spec lookups for bump_versions.py: the tool, toolchain and base-image pins in versions.env."""
from __future__ import annotations

import hashlib
import io
import json
import re
import zipfile

import bump_versions as bv  # tests patch names on bump_versions; every call reads them through it

SpecResult = tuple[str, dict[str, str]]


def held_note(key: str, cur: str, latest: str, env: dict[str, str]) -> str:
    """The note a held row carries: the stable release that ends Flutter main's riscv64 pin."""
    if key == "FLUTTER_RISCV64_MAIN_COMMIT" and latest.startswith("stable-"):
        return f"; Flutter {latest[7:]} holds the riscv64 engine: build riscv64 on FLUTTER_VERSION and drop FLUTTER_RISCV64_MAIN_COMMIT"
    return ""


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


def _node_releases() -> list[str]:
    """nodejs.org's final releases, newest first; its index also lists alphas."""
    idx = bv.http_json("https://nodejs.org/dist/index.json")
    return [m[1] for e in idx if (m := re.fullmatch(r"v(\d+\.\d+\.\d+)", e["version"]))]


def _same_major_node(cur: str) -> str:
    major = cur.split(".")[0]
    return next(v for v in _node_releases() if v.split(".")[0] == major)


def _node_for(key: str, cur: str) -> str:
    """Node's newest release once the owner approves key's new major, else the newest of the pinned major."""
    if bv.approved(key):
        return _node_releases()[0]
    return bv._same_major_node(cur)


def spec_sccache(cur: str) -> SpecResult:
    """mozilla/sccache's newest stable release for Windows, its zip's sha256 moved with the tag; Linux pins the hub build by hand."""
    v = bv.gh_latest("mozilla/sccache", pattern=r"^v\d+\.\d+\.\d+$").removeprefix("v")
    extras: dict[str, str] = {}
    if v != cur and bv.WRITE_MODE:
        extras["SCCACHE_WINDOWS_ZIP_SHA256"] = bv.gh_asset_digest(
            "mozilla/sccache", f"v{v}", f"sccache-v{v}-x86_64-pc-windows-msvc.zip")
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


def spec_crane(cur: str) -> SpecResult:
    tag = bv.gh_latest("google/go-containerregistry")
    extras = {}
    if tag != cur and bv.WRITE_MODE:
        for env_key, asset in [
            ("CRANE_LINUX_X86_64_SHA256", "go-containerregistry_Linux_x86_64.tar.gz"),
            ("CRANE_LINUX_ARM64_SHA256", "go-containerregistry_Linux_arm64.tar.gz"),
            ("CRANE_LINUX_RISCV64_SHA256", "go-containerregistry_Linux_riscv64.tar.gz"),
        ]:
            extras[env_key] = bv.asset_sha256("google/go-containerregistry", tag, asset, sums=("checksums.txt",))
    return tag, extras


def spec_rust(cur: str) -> SpecResult:
    return bv.gh_latest("rust-lang/rust").lstrip("v"), {}


_RUSTUP_WIN_X64_URL = "https://static.rust-lang.org/rustup/archive/{v}/x86_64-pc-windows-msvc/rustup-init.exe"


def spec_rustup(cur: str) -> SpecResult:
    """rust-lang/rustup's newest tag; its immutable rustup-init.sh and archived Windows exe are hashed, never the moving installers."""
    v = bv.gh_latest("rust-lang/rustup")
    extras = {}
    if v != cur and bv.WRITE_MODE:
        extras["RUSTUP_INIT_SHA256"] = bv.sha256_of_url(
            f"https://raw.githubusercontent.com/rust-lang/rustup/{v}/rustup-init.sh")
        exe = _RUSTUP_WIN_X64_URL.format(v=v)
        published = bv.http_text(f"{exe}.sha256").split()[0]
        extras["RUSTUP_INIT_WIN_X64_SHA256"] = bv.sha256_of_url_checked(exe, "sha256", published)
    return v, extras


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


def _genai_dep_commit(name: str) -> str:
    """The commit GenAI's cmake/deps.txt names for `name`, at the GenAI commit the pin files hold."""
    commit = bv.read_env()["ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT"]
    text = bv.http_text(f"https://raw.githubusercontent.com/microsoft/onnxruntime-genai/{commit}/cmake/deps.txt")
    rows = [line.strip().split(";") for line in text.splitlines() if line.startswith(f"{name};")]
    if len(rows) != 1 or not re.fullmatch(r"[0-9a-f]{40}", rows[0][-1]):
        raise RuntimeError(f"GenAI's cmake/deps.txt has {len(rows)} {name} row(s), not one name;url;commit row")
    return rows[0][-1]


def spec_genai_extensions_commit(cur: str) -> SpecResult:
    """onnxruntime-extensions as GenAI pins it; the Linux and Android fetch refuses any other commit."""
    return _genai_dep_commit("onnxruntime_extensions"), {}


def spec_genai_llguidance_commit(cur: str) -> SpecResult:
    """llguidance as GenAI pins it; test-llguidance-cargo-lock.sh then asks for the lock patch of the new commit."""
    return _genai_dep_commit("llguidance"), {}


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
    """What one python-build release date pins: its manifest, its packing scripts, and the dart bridge source the manifest names."""
    raw = bv.http_bytes(f"https://github.com/flet-dev/python-build/releases/download/{date}/manifest.json")
    bridge = json.loads(raw)["dart_bridge_version"]
    return {
        "FLET_PYTHON_BUILD_MANIFEST_SHA256": hashlib.sha256(raw).hexdigest(),
        "FLET_PYTHON_BUILD_SOURCE_SHA256": bv.gh_archive_sha256("flet-dev/python-build", date),
        "FLET_DART_BRIDGE_VERSION": bridge,
        "FLET_DART_BRIDGE_SOURCE_SHA256": bv.gh_archive_sha256("flet-dev/dart-bridge", f"v{bridge}"),
    }


def spec_flet_python_build(cur: str) -> SpecResult:
    """flet-cli's PYTHON_BUILD_RELEASE_DATE at FLET_BUILD_VERSION; that release's manifest sets the dart bridge (CON305)."""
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
    return bv.manifest_digest(f"ubuntu:{env['UBUNTU_VERSION']}"), {}


def spec_windows_digest(cur: str) -> SpecResult:
    env = bv.read_env()
    return bv.manifest_digest(f"mcr.microsoft.com/windows/servercore:ltsc{env['WINDOWS_LTSC']}"), {}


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
    """The zip Build-LitertLmFromSource.ps1 builds from TEMURIN_JDK_WINDOWS_VERSION (21.0.5+11)."""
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
