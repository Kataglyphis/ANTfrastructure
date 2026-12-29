#!/usr/bin/env bash
# test-bump-versions.sh's cases for pins read out of a PyPI wheel: each function is one t_case, called in place.

bv_case_flet() {
t_case "the Flet build pins come from flet-cli's wheel and its python-build manifest, digests from GitHub (offline, CON305)"
_out="$(_bv_offline <<'PY'
import hashlib, json
manifest = {"default_python_version": "3.14", "dart_bridge_version": "1.12.0", "release": "20261101"}
raw = {"manifest": json.dumps(manifest).encode()}
wheels = {"flet": one_member_zip("flet_cli/utils/python_versions.py", 'PYTHON_BUILD_RELEASE_DATE = "20261101"\n')}
env = {"FLET_BUILD_VERSION": "1.2.0", "PY_PLAYWRIGHT_VERSION": "1.66.0"}
bv.read_env = lambda: env
def http_json(url):
    if url.endswith("/flet-cli/1.2.0/json"):
        return pypi_urls(("flet_cli-1.2.0.tar.gz", "https://files.example/sdist"),
                         ("flet_cli-1.2.0-py3-none-any.whl", "https://files.example/flet.whl"))
    raise AssertionError(url)
def http_bytes(url):
    if url.endswith("manifest.json"):
        return raw["manifest"]
    if url.endswith("flet.whl"):
        return wheels["flet"]
    raise AssertionError(url)
bv.http_json = http_json
bv.http_bytes = http_bytes
archives = []
bv.gh_archive_sha256 = lambda repo, tag: archives.append((repo, tag)) or "d" * 64
print("date", bv.flet_release_date("1.2.0"))
ex = bv.flet_manifest_extras("20261101")
print("keys", len(ex), sorted(ex)[0])
print("pins", ex["FLET_DART_BRIDGE_VERSION"], ex["FLET_PYTHON_BUILD_MANIFEST_SHA256"] == hashlib.sha256(raw["manifest"]).hexdigest())
print("archives", archives)
bv.WRITE_MODE = False
print("report", bv.spec_flet_python_build("20261027"))
bv.WRITE_MODE = True
print("bump", bv.spec_flet_python_build("20261027")[0], bv.spec_flet_python_build("20261027")[1]["FLET_DART_BRIDGE_SOURCE_SHA256"])
print("same", bv.spec_flet_python_build("20261101"))
wheels["flet"] = one_member_zip("flet_cli/utils/python_versions.py", 'PYTHON_BUILD_RELEASE_DATE = "20261101"\n')
http_json = lambda url: pypi_urls(("flet_cli-1.2.0.tar.gz", "https://files.example/sdist"))
bv.http_json = http_json
try:
    bv.flet_release_date("1.2.0")
except RuntimeError as e:
    print("raised", e)
PY
)"
_d="$(printf 'd%.0s' {1..64})"
t_assert_contains "${_out}" "date 20261101" "flet-cli's PYTHON_BUILD_RELEASE_DATE names the python-build release"
t_assert_contains "${_out}" "keys 4 FLET_DART_BRIDGE_SOURCE_SHA256" "our own build needs no digest of Flet's Python"
t_assert_contains "${_out}" "pins 1.12.0 True" "the dart bridge and the manifest SHA256 come from that release"
t_assert_contains "${_out}" "archives [('flet-dev/python-build', '20261101'), ('flet-dev/dart-bridge', 'v1.12.0')]" "both sources are hashed at the tags the release names"
t_assert_contains "${_out}" "report ('20261101', {})" "a report run downloads no manifest and no digest"
t_assert_contains "${_out}" "bump 20261101 ${_d}" "--write takes the new date and the bridge source digest"
t_assert_contains "${_out}" "same ('20261101', {})" "an unmoved release date drags nothing"
t_assert_contains "${_out}" "raised flet-cli 1.2.0 has 0 py3-none-any wheels, not one" "a flet-cli release without its wheel refuses"
}

bv_case_playwright() {
t_case "PLAYWRIGHT_FIREFOX_REVISION is Firefox in the playwright wheel's browsers.json, both Linux zips hashed from the CDN (offline, CON305)"
_out="$(_bv_offline "$(t_records_json browsers name revision chromium 1200 firefox 1600)" <<'PY'
wheel = one_member_zip("playwright/driver/package/browsers.json", sys.argv[2])
env = {"PY_PLAYWRIGHT_VERSION": "1.66.0"}
bv.read_env = lambda: env
bv.http_json = lambda url: pypi_urls(("playwright-1.66.0-py3-none-manylinux1_x86_64.whl", "https://files.example/pw.whl"))
bv.http_bytes = lambda url: wheel
hashed = []
bv.sha256_of_url = lambda url: hashed.append(url) or "sha:" + url.rsplit("/", 1)[1]
print("revision", bv.playwright_firefox_revision("1.66.0"))
print("report", bv.spec_playwright_firefox("1572"))
bv.WRITE_MODE = True
print("bump", bv.spec_playwright_firefox("1572"))
print("same", bv.spec_playwright_firefox("1600"))
print("hashed", hashed)
PY
)"
t_assert_contains "${_out}" "revision 1600" "the Firefox revision is the one browsers.json names for it"
t_assert_contains "${_out}" "report ('1600', {})" "a report run hashes no zip"
t_assert_contains "${_out}" "bump ('1600', {'PLAYWRIGHT_FIREFOX_LINUX_X64_SHA256': 'sha:firefox-ubuntu-24.04.zip', 'PLAYWRIGHT_FIREFOX_LINUX_ARM64_SHA256': 'sha:firefox-ubuntu-24.04-arm64.zip'})" "--write hashes the x64 and arm64 zips the installer fetches"
t_assert_contains "${_out}" "same ('1600', {})" "an unmoved revision drags nothing"
t_assert_contains "${_out}" "hashed ['https://cdn.playwright.dev/builds/firefox/1600/firefox-ubuntu-24.04.zip', 'https://cdn.playwright.dev/builds/firefox/1600/firefox-ubuntu-24.04-arm64.zip']" "from the CDN path the installer downloads"
}
