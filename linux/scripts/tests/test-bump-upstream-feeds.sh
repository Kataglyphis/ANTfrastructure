#!/usr/bin/env bash
# bump_versions.py lookups against upstream layouts that moved: HTTP error messages, the Vulkan runtime walk, binaryen's release filter, Temurin, Android cmdline-tools, TensorRT's Windows zips and the report tier under --write. Offline; does not cover the live feeds.
set -u
# test-deps: windows/scripts/host/scoop-pins.json
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

_e64="$(printf 'e%.0s' {1..64})"; _f64="$(printf 'f%.0s' {1..64})"

t_case "FetchError names the URL and status urllib omits; url_present reads only a 404 as absent"
_out="$(_bv_offline <<'PY'
import io, urllib.error
request = bv._urlopen.__globals__["urllib"].request
def fake(status):
    def urlopen(req, timeout):
        if status == "dns":
            raise urllib.error.URLError("Name or service not known")
        if status >= 400:
            raise urllib.error.HTTPError(req.full_url, status, "Nope", {}, io.BytesIO())
        class R:
            def __enter__(self): return self
            def __exit__(self, *a): return False
        r = R(); r.status = status
        return r
    return urlopen
for status in (404, 503, "dns"):
    request.urlopen = fake(status)
    try:
        bv.http_text("https://feed.example/a.json")
    except OSError as e:
        print("text", status, type(e).__name__, e)
for status in (200, 206, 404, 503):
    request.urlopen = fake(status)
    try:
        print("present", status, bv.url_present("https://feed.example/a.zip", ranged_get=status == 206))
    except OSError as e:
        print("present", status, "raised", e)
PY
)"
t_assert_contains "${_out}" "text 404 FetchError HTTP 404 (Nope) for https://feed.example/a.json" "an HTTP error names its status and URL"
t_assert_contains "${_out}" "text dns FetchError request failed (Name or service not known) for https://feed.example/a.json" "a network error names its URL"
t_assert_contains "${_out}" "present 200 True" "a 2xx is present"
t_assert_contains "${_out}" "present 206 True" "a ranged 206 is present"
t_assert_contains "${_out}" "present 404 False" "a 404 is absent"
t_assert_contains "${_out}" "present 503 raised HTTP 503 (Nope) for https://feed.example/a.zip" "an outage raises instead of reading as absent"

t_case "vulkan_rt_windows_version: the newest release <= the SDK whose x64 AND ARM64 zips both exist, walked from LunarG's windows list"
_out="$(_bv_offline <<'PY'
served = {("1.4.400.0", "X64"), ("1.4.400.0", "ARM64"), ("1.4.363.0", "X64"),
          ("1.4.357.0", "X64"), ("1.4.357.0", "ARM64"), ("1.4.341.0", "X64"), ("1.4.341.0", "ARM64")}
asked = []
bv.http_json = lambda url: asked.append(url) or ["1.4.400.0", "1.4.363.1", "1.4.363.0", "1.4.357.0", "1.4.341.0"]
def url_present(url, ranged_get=False):
    asked.append(url)
    v, arch = url.split("/")[5], url.split("VulkanRT-")[1].split("-")[0]
    return (v, arch) in served
bv.url_present = url_present
print("rt", bv.vulkan_rt_windows_version("1.4.363.1"))
print("asked", asked)
print("versions-probed", sorted({u.split("/")[5] for u in asked[1:]}))
served.clear()
try:
    bv.vulkan_rt_windows_version("1.4.363.1")
except RuntimeError as e:
    print("none", e)
PY
)"
t_assert_contains "${_out}" "rt 1.4.357.0" "1.4.363.1 serves no zip and 1.4.363.0 lacks ARM64, so the walk lands on 1.4.357.0"
t_assert_contains "${_out}" "https://vulkan.lunarg.com/sdk/versions/windows.json" "the candidates are LunarG's Windows release list"
t_assert_contains "${_out}" "https://sdk.lunarg.com/sdk/download/1.4.363.0/warm/VulkanRT-ARM64-1.4.363.0-Components.zip" "the ARM64 zip is probed under warm/"
t_assert_contains "${_out}" "versions-probed ['1.4.357.0', '1.4.363.0', '1.4.363.1']" "a release newer than VULKAN_VERSION is never probed, and the walk stops at the first complete one"
t_assert_contains "${_out}" "none no LunarG Windows release <= 1.4.363.1 in https://vulkan.lunarg.com/sdk/versions/windows.json serves both VulkanRT Components zips; tried 1.4.363.1 (404: X64/ARM64)" \
  "no release with both zips fails and names every release it tried"

t_case "spec_vulkan: the SDK tarball follows VULKAN_VERSION, the runtime zips and their digests follow VULKAN_RT_WINDOWS_VERSION"
_fx="${_WORK}/vulkan.env"
printf 'VULKAN_VERSION=1.4.357.0\nVULKAN_RT_WINDOWS_VERSION=1.4.357.0\n' > "${_fx}"
_out="$(_bv_offline "${_fx}" <<'PY'
from pathlib import Path
bv.VERSIONS_ENV = Path(sys.argv[2])
fetched = []
sums = {"mode": "ok"}
def http_text(url):
    fetched.append(url)
    if url.endswith("latest.json"):
        return '{"linux": "1.4.363.1", "windows": "1.4.363.1"}'
    if sums["mode"] == "boom":
        raise OSError("404")
    name = url.rsplit("/", 1)[1].removesuffix(".txt")
    return ("ABCD" * 16 + "  " + name + "\n") if sums["mode"] == "ok" else ("c" * 64 + "  other.zip\n")
bv.http_text = http_text
bv.vulkan_rt_windows_version = lambda v: fetched.append(f"walk<={v}") or "1.4.363.0"
bv.sha256_of_url = lambda url: fetched.append(url) or ("f" * 64 if "VulkanRT" in url else "e" * 64)
bv.WRITE_MODE = False
print("report", bv.spec_vulkan("1.4.357.0"), fetched[1:])
bv.WRITE_MODE = True
for mode in ("ok", "other", "boom"):
    sums["mode"] = mode
    fetched.clear()
    print(mode, sorted(bv.spec_vulkan("1.4.357.0")[1].items()))
print("fetched", fetched)
print("rt-only", sorted(bv.spec_vulkan("1.4.363.1")[1]))
bv.vulkan_rt_windows_version = lambda v: "1.4.357.0"
print("same", bv.spec_vulkan("1.4.363.1"))
PY
)"
t_assert_contains "${_out}" "report ('1.4.363.1', {}) []" "a report run probes, downloads and hashes nothing"
t_assert_contains "${_out}" "ok [('VULKAN_RT_WINDOWS_ARM64_ZIP_SHA256', 'abcdabcd" "--write takes LunarG's published digest, lower-cased"
t_assert_contains "${_out}" "('VULKAN_RT_WINDOWS_VERSION', '1.4.363.0')" "--write moves the runtime pin to the walk's answer"
t_assert_contains "${_out}" "('VULKAN_SDK_SHA256', '${_e64}')" "the SDK tarball still moves with VULKAN_VERSION"
t_assert_contains "${_out}" "other [('VULKAN_RT_WINDOWS_ARM64_ZIP_SHA256', '${_f64}')" "a digest file that does not name the zip falls back to hashing it"
t_assert_contains "${_out}" "boom [('VULKAN_RT_WINDOWS_ARM64_ZIP_SHA256', '${_f64}')" "an unreachable digest file falls back to hashing the zip"
t_assert_contains "${_out}" "https://sdk.lunarg.com/sdk/download/1.4.363.0/warm/VulkanRT-ARM64-1.4.363.0-Components.zip" \
  "the zips are hashed at the runtime version, not VULKAN_VERSION"
t_assert_contains "${_out}" "https://sdk.lunarg.com/sdk/download/1.4.363.1/linux/vulkansdk-linux-x86_64-1.4.363.1.tar.xz" "the tarball is hashed at VULKAN_VERSION"
t_assert_contains "${_out}" "walk<=1.4.363.1" "the walk is capped at the new VULKAN_VERSION"
t_assert_contains "${_out}" "rt-only ['VULKAN_RT_WINDOWS_ARM64_ZIP_SHA256', 'VULKAN_RT_WINDOWS_VERSION', 'VULKAN_RT_WINDOWS_ZIP_SHA256']" \
  "a runtime release that moved alone is written without re-hashing the SDK"
t_assert_contains "${_out}" "same ('1.4.363.1', {})" "nothing moved, nothing written"

t_case "spec_binaryen: the newest tag whose release serves all three tarballs, never a bare tag"
_out="$(_bv_tags_offline '["version_132", "version_133", "version_134", "version_134.a", "version_135", "version_135-rc1", "v1"]' <<'PY'
missing = {"version_134", "version_135"}
probed = []
def url_present(url, ranged_get=False):
    probed.append((url.split("/")[7], ranged_get))
    tag, asset = url.split("/")[7], url.rsplit("/", 1)[1]
    return tag not in missing and asset not in missing
bv.url_present = url_present
digests = []
bv.gh_asset_digest = lambda repo, tag, asset: digests.append(asset) or "e" * 64
bv.WRITE_MODE = False
print("report", bv.spec_binaryen("version_133"), digests)
bv.WRITE_MODE = True
print("bump", bv.spec_binaryen("version_133"), digests)
print("probed", sorted(set(probed)))
print("rc-probed", any(t == "version_135-rc1" for t, _ in probed))
missing.add("binaryen-version_134.a-aarch64-linux.tar.gz")
print("partial", bv.binaryen_release())
missing.update({"version_133", "version_132"})
try:
    bv.binaryen_release()
except RuntimeError as e:
    print("none", e)
PY
)"
t_assert_contains "${_out}" "report ('version_134.a', {}) []" "the release behind version_134.a wins over the newer, release-less version_135 tag"
t_assert_contains "${_out}" "'BINARYEN_LINUX_AARCH64_SHA256': '${_e64}'" "--write moves the aarch64 digest with the version"
t_assert_contains "${_out}" "['binaryen-version_134.a-x86_64-linux.tar.gz', 'binaryen-version_134.a-aarch64-linux.tar.gz', 'binaryen-version_134.a-x86_64-windows.tar.gz']" \
  "the digests are the new release's own three tarballs"
t_assert_contains "${_out}" "('version_134.a', True)" "the probe is a ranged GET, since GitHub's CDN answers an authenticated HEAD with 401"
t_assert_contains "${_out}" "rc-probed False" "a prerelease tag is never a candidate"
t_assert_contains "${_out}" "partial version_133" "a release missing one tarball is skipped"
t_assert_contains "${_out}" "none none of the newest 5 WebAssembly/binaryen tags has a release with all three tarballs: version_135 (404: binaryen-version_135-x86_64-linux.tar.gz, binaryen-version_135-aarch64-linux.tar.gz, binaryen-version_135-x86_64-windows.tar.gz); version_134.a (404: binaryen-version_134.a-aarch64-linux.tar.gz)" \
  "no complete release fails and names each tag with its missing tarballs"

t_case "spec_temurin_jdk_windows: Adoptium's newest GA zip of the pinned major; the .sha256.txt must agree with the API and the URL with the build's derivation"
_out="$(_bv_offline <<'PY'
link = ("https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/"
        "OpenJDK21U-jdk_x64_windows_hotspot_21.0.13.1_2.zip")
api = [{"release_name": "jdk-21.0.13.1+2", "binary": {"package": {"name": link.rsplit("/", 1)[1], "link": link, "checksum": "E" * 64}}},
       {"release_name": "jdk-21.0.13.1+2", "binary": {"package": {"name": "OpenJDK21U-jdk_x64_windows_hotspot_21.0.13.1_2.msi"}}}]
asked = []
bv.http_json = lambda url: asked.append(url) or api
sha_txt = {"text": "e" * 64 + "  OpenJDK21U-jdk_x64_windows_hotspot_21.0.13.1_2.zip\n"}
bv.http_text = lambda url: asked.append(url) or sha_txt["text"]
bv.WRITE_MODE = False
print("report", bv.spec_temurin_jdk_windows("21.0.5+11"))
bv.WRITE_MODE = True
print("bump", bv.spec_temurin_jdk_windows("21.0.5+11"))
print("same", bv.spec_temurin_jdk_windows("21.0.13.1+2"))
print("asked", asked)
for label, change in (("sha", lambda: sha_txt.update(text="a" * 64 + "  x.zip\n")),
                      ("link", lambda: api[0]["binary"]["package"].update(link="https://mirror.example/jdk.zip"))):
    change()
    try:
        bv.spec_temurin_jdk_windows("21.0.5+11")
    except RuntimeError as e:
        print(label, e)
PY
)"
t_assert_contains "${_out}" "report ('21.0.13.1+2', {})" "the version is the release name without jdk-, and a report downloads nothing"
t_assert_contains "${_out}" "bump ('21.0.13.1+2', {'TEMURIN_JDK_WINDOWS_X64_SHA256': '${_e64}'})" "--write moves the zip digest with the version"
t_assert_contains "${_out}" "same ('21.0.13.1+2', {})" "an up-to-date pin moves nothing"
t_assert_contains "${_out}" "https://api.adoptium.net/v3/assets/latest/21/hotspot?os=windows&architecture=x64&image_type=jdk" "the major comes from the pin"
t_assert_contains "${_out}" "https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jdk_x64_windows_hotspot_21.0.13.1_2.zip.sha256.txt" "the digest is the release's own .sha256.txt"
t_assert_contains "${_out}" "sha Temurin 21.0.13.1+2: .sha256.txt says $(printf 'a%.0s' {1..64}), the Adoptium API ${_e64^^}" "two disagreeing digests refuse"
t_assert_contains "${_out}" "link Temurin 21.0.13.1+2 is served at https://mirror.example/jdk.zip, not at the URL the build derives" \
  "a release the build's URL pattern cannot reach refuses"

t_case "spec_android_sdk: the newest stable cmdline-tools build; the sha256 comes from a download that matches Google's sha1"
_out="$(_bv_offline <<'PY'
def pkg(path, channel, build, sha1):
    return (f'<remotePackage path="cmdline-tools;{path}"><channelRef ref="channel-{channel}"/><archives>'
            f'<archive><complete><size>1</size><checksum type="sha1">{sha1}</checksum>'
            f'<url>commandlinetools-mac-{build}_latest.zip</url></complete></archive>'
            f'<archive><complete><size>1</size><checksum type="sha1">{sha1}</checksum>'
            f'<url>commandlinetools-linux-{build}_latest.zip</url></complete><host-os>linux</host-os></archive></archives></remotePackage>')
xml = "".join((pkg("25.0-rc01", 1, 99000000, "9" * 40), pkg("25.0-alpha01", 0, 98000000, "8" * 40),
               pkg("24.0", 0, 17093898, "4" * 40), pkg("latest", 0, 17093898, "4" * 40), pkg("22.0", 0, 15859902, "2" * 40)))
bv.http_text = lambda url: xml
checked = []
bv.sha256_of_url_checked = lambda url, algo, sha: checked.append((url, algo, sha)) or "e" * 64
print("builds", sorted(bv.android_cmdline_tools_builds(xml)))
bv.WRITE_MODE = False
print("report", bv.spec_android_sdk("15859902"), checked)
bv.WRITE_MODE = True
print("bump", bv.spec_android_sdk("15859902"), checked)
print("same", bv.spec_android_sdk("17093898"))
PY
)"
t_assert_contains "${_out}" "builds ['15859902', '17093898']" "only channel-0 X.Y packages count: no rc, no alpha, no 'latest' alias"
t_assert_contains "${_out}" "report ('17093898', {}) []" "a report downloads nothing"
t_assert_contains "${_out}" "bump ('17093898', {'ANDROID_CMDLINE_TOOLS_SHA256': '${_e64}'}) [('https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip', 'sha1', '$(printf '4%.0s' {1..40})')]" \
  "--write hashes the linux zip and checks it against that build's published sha1"
t_assert_contains "${_out}" "same ('17093898', {})" "an up-to-date pin moves nothing"

t_case "sha256_of_url_checked: a download whose published digest does not match is refused"
_out="$(_bv_offline <<'PY'
bv._stream_digests = lambda url, algos: {"sha256": "e" * 64, "sha1": "1" * 40}
print("ok", bv.sha256_of_url_checked("https://dl.example/z.zip", "sha1", "1" * 40))
try:
    bv.sha256_of_url_checked("https://dl.example/z.zip", "sha1", "2" * 40)
except RuntimeError as e:
    print("bad", e)
PY
)"
t_assert_contains "${_out}" "ok ${_e64}" "a matching sha1 returns the sha256"
t_assert_contains "${_out}" "bad https://dl.example/z.zip: sha1 $(printf '1%.0s' {1..40}) does not match the published $(printf '2%.0s' {1..40})" \
  "a mismatch refuses and names the URL and both digests"

t_case "spec_tensorrt: PyPI's newest, only once both Windows zips exist for CUDA_VERSION, and a bump hashes each arch's own zip"
_out="$(_bv_offline <<'PY'
bv.read_env = lambda: {"CUDA_VERSION": "13.6.1"}
bv.http_json = lambda url: {"info": {"version": "11.6.0.12"}}
missing, probed = set(), []
bv.url_present = lambda url, ranged_get=False: probed.append(url) or not any(m in url for m in missing)
bv.sha256_of_url = lambda url: ("a" if "-Windows-arm64-" in url else "b") * 64
bv.WRITE_MODE = False
print("report", bv.spec_tensorrt("11.5.0.63"))
bv.WRITE_MODE = True
print("bump", bv.spec_tensorrt("11.5.0.63"))
print("current", bv.spec_tensorrt("11.6.0.12"))
missing.add("-Windows-arm64-")
print("no-arm64", bv.spec_tensorrt("11.5.0.63"))
print("url", probed[-1])
PY
)"
t_assert_contains "${_out}" "report ('11.6.0.12', {})" "a report run names the new version without downloading either zip"
t_assert_contains "${_out}" "bump ('11.6.0.12', {'TENSORRT_ZIP_SHA256': '$(printf 'b%.0s' {1..64})', 'TENSORRT_WINDOWS_ARM64_ZIP_SHA256': '$(printf 'a%.0s' {1..64})'})" \
  "a bump moves both zip pins, each with its own arch's hash"
t_assert_contains "${_out}" "current ('11.6.0.12', {})" "the current pin downloads nothing"
t_assert_contains "${_out}" "no-arm64 ('11.5.0.63', {})" "a release NVIDIA serves no arm64 zip for is not a bump"
t_assert_contains "${_out}" "url https://developer.nvidia.com/downloads/compute/machine-learning/tensorrt/11.6.0/zip/TensorRT-Enterprise-11.6.0.12-Windows-arm64-cuda-13.6-Release-external.zip" \
  "the probed URL is Get-TensorRtZipUrl's, CUDA_VERSION cut to major.minor"

t_case "--write never fetches report-tier extras; --write-all does"
_fx="${_WORK}/report.env"
printf 'REPORTED_VERSION=1.0.0\n' > "${_fx}"
_out="$(_bv_offline "${_fx}" <<'PY'
import contextlib, io
from pathlib import Path
bv.VERSIONS_ENV = Path(sys.argv[2])
bv.REPO_ROOT = bv.VERSIONS_ENV.parent
seen = []
def spec(cur):
    seen.append(bv.WRITE_MODE)
    if bv.WRITE_MODE:
        raise RuntimeError("extras fetched")
    return "2.0.0", {}
bv.SAFE, bv.REPORT, bv.MANUAL = [], [("REPORTED_VERSION", spec)], []
for flag in ("--write", "--write-all"):
    sys.argv = ["bump_versions.py", flag]
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        rc = bv.main()
    print(flag, rc, seen[-1])
PY
)"
t_assert_contains "${_out}" "--write 0 False" "a --write run leaves the report tier's extras alone, so a moved upstream file cannot fail it"
t_assert_contains "${_out}" "--write-all 1 True" "--write-all still fetches them, and fails loudly when it cannot"

t_summary
