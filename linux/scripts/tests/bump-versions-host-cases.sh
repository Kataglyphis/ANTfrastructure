#!/usr/bin/env bash
# test-bump-versions.sh's Windows host and base pin cases: each function is one t_case, called in place.

bv_case_nsis() {
t_case "spec_nsis: v<major><minor> tags become NSIS_VERSION, and the zip's SHA256 waits for SourceForge's SHA1 (offline)"
_out="$(_bv_offline <<'PY'
import hashlib
zip_bytes = b"PK-nsis-3.14"
good_sha1 = hashlib.sha1(zip_bytes).hexdigest()
page = {"sha1": good_sha1}
bv.ls_remote_tags = lambda repo: ["v3061", "v313", "v314", "v2051", "list", "v40"]
bv.http_text = lambda url: '"nsis-3.14.zip" ... "sha1":"%s"' % page["sha1"] if "/3.14/" in url else ""
fetched = []
def http_bytes(url):
    fetched.append(url)
    return zip_bytes
bv.http_bytes = http_bytes
print("tag", bv.nsis_version_from_tag("v309"), bv.nsis_version_from_tag("v3061"), bv.nsis_version_from_tag("v40"))
bv.WRITE_MODE = False
print("report", bv.spec_nsis("3.13"), fetched)
bv.WRITE_MODE = True
print("bump", bv.spec_nsis("3.13"))
print("url", fetched[-1])
print("same", bv.spec_nsis("3.14"))
page["sha1"] = "0" * 40
try:
    bv.spec_nsis("3.13")
except RuntimeError as e:
    print("raised", e)
bv.ls_remote_tags = lambda repo: ["v3061", "list"]
try:
    bv.spec_nsis("3.13")
except RuntimeError as e:
    print("raised", e)
PY
)"
_nsis_sha="$(printf 'PK-nsis-3.14' | sha256sum | cut -d' ' -f1)"
t_assert_contains "${_out}" "tag 3.09 None None" "v309 is 3.09; four-digit and one-digit tags are not releases"
t_assert_contains "${_out}" "report ('3.14', {}) []" "a report run downloads nothing"
t_assert_contains "${_out}" "bump ('3.14', {'NSIS_WINDOWS_ZIP_SHA256': '${_nsis_sha}'})" "--write moves NSIS_WINDOWS_ZIP_SHA256 with the version"
t_assert_contains "${_out}" "url https://downloads.sourceforge.net/project/nsis/NSIS%203/3.14/nsis-3.14.zip" "the zip comes from SourceForge's release folder"
t_assert_contains "${_out}" "same ('3.14', {})" "an up-to-date pin drags no SHA"
t_assert_contains "${_out}" "raised nsis-3.14.zip does not match SourceForge's SHA1" "a zip that differs from SourceForge's SHA1 raises instead of pinning its hash"
t_assert_contains "${_out}" "raised nsis-dev/nsis has no v<major><minor> release tag" "no release tag raises"
}

bv_case_scoop() {
t_case "spec_scoop: the bucket manifest's version, and each download's SHA256 once its published hash matches (offline)"
_out="$(_bv_offline <<'PY'
import hashlib
zip_bytes, dll_bytes = b"PK-gawk", b"xz-libgcc"
manifest = {"version": "5.5.0", "architecture": {"64bit": {
    "url": ["https://example.invalid/gawk.zip#/dl.zip", "https://example.invalid/libgcc.tar.xz"],
    "hash": ["sha1:" + hashlib.sha1(zip_bytes).hexdigest(), hashlib.sha256(dll_bytes).hexdigest()]}}}
asked = []
bv.http_json = lambda url: asked.append(url) or manifest
bv.http_bytes = lambda url: asked.append(url) or (zip_bytes if url.endswith("gawk.zip") else dll_bytes)
spec = bv.spec_scoop("GAWK_WINDOWS_VERSION")
print("report", spec("5.4.2"), asked)
bv.WRITE_MODE = True
print("bump", spec("5.4.2"))
print("same", spec("5.5.0"))
manifest["architecture"]["64bit"]["hash"][1] = "0" * 64
try:
    spec("5.4.2")
except RuntimeError as e:
    print("raised", e)
manifest["architecture"]["64bit"] = {"url": "https://example.invalid/gawk.zip", "hash": "0" * 64}
try:
    spec("5.4.2")
except RuntimeError as e:
    print("raised", e)
keys = {key for key, _, _ in bv.SAFE}
print("unregistered", sorted(p["version"] for p in bv.scoop_pins() if p["version"] not in keys))
PY
)"
_gawk_zip="$(printf 'PK-gawk' | sha256sum | cut -d' ' -f1)"
_gawk_dll="$(printf 'xz-libgcc' | sha256sum | cut -d' ' -f1)"
t_assert_contains "${_out}" "report ('5.5.0', {}) ['https://raw.githubusercontent.com/ScoopInstaller/Main/master/bucket/gawk.json']" \
  "a report run reads the Main bucket's manifest and downloads nothing"
t_assert_contains "${_out}" "bump ('5.5.0', {'GAWK_WINDOWS_ZIP_SHA256': '${_gawk_zip}', 'GAWK_WINDOWS_LIBGCC_SHA256': '${_gawk_dll}'})" \
  "--write moves every SHA256 key, in the manifest's url order, after a sha1 or sha256 check"
t_assert_contains "${_out}" "same ('5.5.0', {})" "an up-to-date pin drags no SHA"
t_assert_contains "${_out}" "raised https://example.invalid/libgcc.tar.xz does not match the scoop manifest's sha256" \
  "a download that differs from the manifest's hash raises instead of pinning it"
t_assert_contains "${_out}" "raised scoop gawk 5.5.0 downloads 1 file(s); scoop-pins.json names 2" "a changed download count raises"
t_assert_contains "${_out}" "unregistered []" "every scoop pin's version has a spec, so its SHA256 keys move with it"
}

bv_case_openssl() {
t_case "OPENSSL_WINDOWS_VERSION takes slproweb's newest full x64 installer and both SHA256 (offline)"
_out="$(_bv_offline <<'PY'
row = lambda arch, v, sha, **kw: {"arch": arch, "bits": 64, "light": False, "installer": "exe", "subver": "", "basever": v, "sha256": sha, **kw}
files = {"Win64OpenSSL-4_1_1.exe": row("INTEL", "4.1.1", "1" * 64), "Win64ARMOpenSSL-4_1_1.exe": row("ARM", "4.1.1", "2" * 64),
         "Win64OpenSSL_Light-4_2_0.exe": row("INTEL", "4.2.0", "3" * 64, light=True), "Win64OpenSSL-4_0_4.exe": row("INTEL", "4.0.4", "4" * 64)}
bv.http_json = lambda url: {"files": files}
print("bump", bv.spec_openssl_windows("4.0.4"))
print("same", bv.spec_openssl_windows("4.1.1"))
files["Win64ARMOpenSSL-4_1_1.exe"]["sha256"] = "md5-only"
try:
    bv.spec_openssl_windows("4.0.4")
except RuntimeError as e:
    print("raised", e)
PY
)"
t_assert_contains "${_out}" "bump ('4.1.1', {'OPENSSL_WINDOWS_X64_EXE_SHA256': '$(printf '1%.0s' {1..64})', 'OPENSSL_WINDOWS_ARM64_EXE_SHA256': '$(printf '2%.0s' {1..64})'})" \
  "the newest full installer moves with both architectures' published SHA256; a newer Light build does not count"
t_assert_contains "${_out}" "same ('4.1.1', {})" "an unmoved version drags no hash"
t_assert_contains "${_out}" "raised slproweb's hash list has no sha256 for Win64ARMOpenSSL-4_1_1.exe" "a missing arm64 SHA256 refuses the bump"
}

bv_case_x265() {
t_case "X265_VERSION takes x265's newest GitHub release and the SHA256 of its source tarball (offline)"
_out="$(_bv_offline <<'PY'
tarball, binary = ({"name": n, "digest": "sha256:" + d * 64} for n, d in (("x265_4.5.tar.gz", "2"), ("x265-4.5-linux-x86_64.tar.gz", "1")))
latest = {"tag_name": "4.5", "assets": [binary, tarball]}
bv.http_json = lambda url: latest if "/Multicorewareinc/x265/releases/" in url else {}
print("report", bv.spec_x265("4.4"))
bv.WRITE_MODE = True
print("bump", bv.spec_x265("4.4"), "same", bv.spec_x265("4.5"))
latest["assets"] = [binary]
try:
    print("pinned", bv.spec_x265("4.4"))
except RuntimeError as e:
    print("raised", e)
PY
)"
t_assert_contains "${_out}" "report ('4.5', {})" "a report run hashes nothing"
t_assert_contains "${_out}" "bump ('4.5', {'X265_SHA256': '$(printf '2%.0s' {1..64})'}) same ('4.5', {})" \
  "--write takes the source tarball's hash, not a binary's, and only for a new version"
t_assert_contains "${_out}" "raised x265 4.5 publishes no x265_4.5.tar.gz" "a release without the tarball the build fetches refuses"
# shellcheck disable=SC2016  # the PowerShell variables are literal here
t_assert_contains "$(<"${REPO}/windows/scripts/build/Build-FfmpegCodecs.ps1")" \
  '"https://github.com/Multicorewareinc/x265/releases/download/$x265Version/x265_$x265Version.tar.gz"' "the build fetches the tarball that the bump hashed"
}

bv_case_cxxbridge() {
t_case "CXXBRIDGE_CMD_VERSION is the cxx that OxidANT locks, and an unclear lock refuses the bump (offline)"
_out="$(_bv_offline <<'PY'
row = '[[package]]\nname = "%s"\nversion = "%s"\n\n'
locks = [row % ("cxx-build", "1.0.9") + row % ("cxx", "1.0.206") + row % ("cxxbridge-cmd", "1.0.206"),
         row % ("cxx", "1.0.206") + row % ("cxx", "2.0.0"), row % ("cxx-build", "1.0.9")]
asked = []
bv.http_text = lambda url: asked.append(url) or locks[len(asked) - 1]
print("locked", bv.spec_cxxbridge("1.0.205"), asked)
for _ in range(2):
    try:
        bv.spec_cxxbridge("1.0.205")
    except RuntimeError as e:
        print("raised", e)
PY
)"
t_assert_contains "${_out}" "locked ('1.0.206', {}) ['https://raw.githubusercontent.com/Kataglyphis/OxidANT/develop/Cargo.lock']"
t_assert_contains "${_out}" "raised OxidANT's Cargo.lock holds 2 versions of cxx"
t_assert_contains "${_out}" "raised OxidANT's Cargo.lock holds 0 versions of cxx"
}

bv_case_node() {
t_case "Node moves to a final release only, although nodejs.org lists alphas first"
_out="$(_bv_offline <<'PY'
bv.http_json = lambda url: [{"version": v} for v in ("v27.0.0-alpha.0.6.0", "v26.4.0", "v26.4.0-rc.1", "v26.3.1")]
bv.approved = lambda key: key == "NODE_VERSION"
print(bv.spec_node("25.9.0")[0], bv.spec_renovate_node("26.3.1")[0])
PY
)"
t_assert_eq "26.4.0 26.4.0" "${_out}" "the approved new major, and the newest of the pinned one"
}

bv_case_crane() {
t_case "a new crane brings the checksum of each host's archive, and its version keeps the v"
_out="$(_bv_offline <<'PY'
asked = {}
bv.gh_latest = lambda repo: "v0.23.0"
bv.asset_sha256 = lambda repo, tag, asset, sums=(): asked.setdefault(asset, (repo, tag, *sums)) and asset.split("_")[-1]
unwritten = bv.spec_crane("v0.22.1")
bv.WRITE_MODE = True
print(unwritten, bv.spec_crane("v0.23.0"), bv.spec_crane("v0.22.1"), set(asked.values()), len(asked))
PY
)"
t_assert_contains "${_out}" "('v0.23.0', {}) ('v0.23.0', {}) ('v0.23.0', {'CRANE_LINUX_X86_64_SHA256': '64.tar.gz', 'CRANE_LINUX_ARM64_SHA256': 'arm64.tar.gz', 'CRANE_LINUX_RISCV64_SHA256': 'riscv64.tar.gz'})"
t_assert_contains "${_out}" "{('google/go-containerregistry', 'v0.23.0', 'checksums.txt')} 3" "one release, three archives, and the release's own list"
}

bv_case_wasm_bindgen() {
t_case "WASM_BINDGEN_VERSION is the wasm-bindgen that OxidANT locks, and --write takes its three Linux archives with it (offline)"
_out="$(_bv_offline <<'PY'
row = '[[package]]\nname = "%s"\nversion = "%s"\n\n'
bv.http_text = lambda url: row % ("wasm-bindgen", "0.2.131") + row % ("wasm-bindgen-backend", "0.2.99")
bv._asset_pins = lambda repo, tag, assets: {key: f"{repo}@{tag}/{name}" for key, name in assets}
print("report", bv.spec_wasm_bindgen("0.2.130"))
bv.WRITE_MODE = True
print("same", bv.spec_wasm_bindgen("0.2.131"))
for key, value in bv.spec_wasm_bindgen("0.2.130")[1].items():
    print(key, value)
PY
)"
t_assert_contains "${_out}" "report ('0.2.131', {})" "a report run hashes nothing"
t_assert_contains "${_out}" "same ('0.2.131', {})"
t_assert_contains "${_out}" "WASM_BINDGEN_LINUX_X86_64_SHA256 wasm-bindgen/wasm-bindgen@0.2.131/wasm-bindgen-0.2.131-x86_64-unknown-linux-musl.tar.gz"
t_assert_contains "${_out}" "WASM_BINDGEN_LINUX_AARCH64_SHA256 wasm-bindgen/wasm-bindgen@0.2.131/wasm-bindgen-0.2.131-aarch64-unknown-linux-musl.tar.gz"
t_assert_contains "${_out}" "WASM_BINDGEN_LINUX_RISCV64_SHA256 wasm-bindgen/wasm-bindgen@0.2.131/wasm-bindgen-0.2.131-riscv64gc-unknown-linux-gnu.tar.gz"
}

bv_case_windows_ltsc() {
t_case "WINDOWS_LTSC reports MCR's newest ltsc<year> tag and moves only with --approve, with WINDOWS_BASE_DIGEST (offline)"
_out="$(_bv_offline <<'PY'
bv.http_json = lambda url: {"tags": ["ltsc2019", "ltsc2022-KB5005039", "ltsc2028", "ltsc2028-amd64", "ltsc2025"]}
bv.manifest_digest = lambda ref: f"sha256:{ref}"
print("held", bv.spec_windows_ltsc("2025"))
bv.approved = lambda key: key == "WINDOWS_LTSC"
print("approved", bv.spec_windows_ltsc("2025"))
PY
)"
t_assert_contains "${_out}" "note: MCR serves ltsc2028; --approve WINDOWS_LTSC moves it" "the report names the newer LTSC"
t_assert_contains "${_out}" "held ('2025', {})" "without --approve the pin stays, so --write-all cannot move it"
t_assert_contains "${_out}" "approved ('2028', {'WINDOWS_BASE_DIGEST': 'sha256:mcr.microsoft.com/windows/servercore:ltsc2028'})" "--approve moves it with the new tag's digest"
}
