"""Spec lookups for the Windows host installers (WiX, NSIS, Scoop packages, OpenSSL, the Vulkan runtime) and the LTSC base."""
from __future__ import annotations

import hashlib
import json
import re
from collections.abc import Callable, Mapping, Sequence
from pathlib import Path

import bump_versions as bv  # tests patch names on bump_versions; every call reads them through it
from bump_tools import SpecResult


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
