#!/usr/bin/env bash
# bump_tools.py's litert_lm_gpu_pins: the Dawn DLL, Dawn source and DXC pins a LiteRT-LM tag drags along. Does not cover the live fetches.
set -u
# test-deps: windows/scripts/host/scoop-pins.json
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

t_case "litert_lm_gpu_pins: LiteRT-LM's Dawn DLL, Dawn source and DXC pins come from a tag's LFS pointer, WORKSPACE and LiteRT's dawn rule (offline)"
_pins="$(_bv_offline <<'PY'
base = "https://raw.example/LiteRT-LM/v9.9.9/"
ref = "1" * 40
files = {"prebuilt/windows_x86_64/webgpu_dawn.dll": f"version https://git-lfs.github.com/spec/v1\noid sha256:{'a' * 64}\nsize 1\n"}
files["WORKSPACE"] = (f'LITERT_REF = "{ref}"\n\nhttp_archive(\n    name = "directx_shader_compiler",\n'
                      '    build_file = "@//:BUILD.directx_shader_compiler",\n'
                      f'    sha256 = "{"D" * 64}",\n    url = "https://x/dxc.zip",\n)\n')
dawn_bzl = ('_DAWN_VERSION = "20260720.160313"\n\ndef _dawn_repo_impl(rctx):\n    rctx.download_and_extract(\n'
            '        url = "https://github.com/google/dawn/archive/v%s.tar.gz" % _DAWN_VERSION,\n'
            '        stripPrefix = "dawn-" + _DAWN_VERSION,\n    )\n')
litert = {(ref, "third_party/dawn/workspace.bzl"): dawn_bzl}
hashed = []
bv.sha256_of_url = lambda url: hashed.append(url) or "e" * 64
def tag_text(path):
    if path not in files:
        raise bv.FetchError(base + path, 404, "Not Found")
    if files[path] is None:
        raise bv.FetchError(base + path, 503, "Service Unavailable")
    return files[path]
def litert_text(r, path):
    return litert[(r, path)]
for k, v in sorted(bv.litert_lm_gpu_pins(tag_text, litert_text).items()):
    print(f"{k}={v}")
print("hashed", hashed)
print("fallback", bv._first_lfs_pointer(tag_text, ("old/x.dll", "prebuilt/windows_x86_64/webgpu_dawn.dll"))[0])
def attempt(label):
    try:
        bv.litert_lm_gpu_pins(tag_text, litert_text)
        print(label, "NO-RAISE")
    except (RuntimeError, OSError) as exc:
        print(label, type(exc).__name__, exc)
litert[(ref, "third_party/dawn/workspace.bzl")] = dawn_bzl.replace("https://github.com/google/dawn/archive/", "https://dawn.example/")
attempt("dawn-moved")
litert[(ref, "third_party/dawn/workspace.bzl")] = dawn_bzl.replace("_DAWN_VERSION = ", "_DAWN_RELEASE = ")
attempt("dawn-unversioned")
litert[(ref, "third_party/dawn/workspace.bzl")] = dawn_bzl
files["WORKSPACE"] = files["WORKSPACE"].replace("LITERT_REF", "LITERT_TAG")
attempt("no-ref")
files["prebuilt/windows_x86_64/webgpu_dawn.dll"] = "a real DLL, not a git-LFS pointer"
attempt("not-lfs")
del files["prebuilt/windows_x86_64/webgpu_dawn.dll"]
attempt("moved")
files["prebuilt/windows_x86_64/webgpu_dawn.dll"] = None
attempt("outage")
PY
)"
_a64="$(printf 'a%.0s' {1..64})"; _d64="$(printf 'd%.0s' {1..64})"; _e64="$(printf 'e%.0s' {1..64})"
t_assert_contains "${_pins}" "LITERT_LM_WEBGPU_DAWN_SHA256=${_a64}" "the Dawn DLL pin is its pointer's oid"
t_assert_contains "${_pins}" "LITERT_LM_DXC_ZIP_SHA256=${_d64}" "the DXC pin is WORKSPACE's sha256, lower-cased"
t_assert_contains "${_pins}" "LITERT_LM_DAWN_SOURCE_SHA256=${_e64}" "the Dawn source pin is the archive's measured sha256"
t_assert_contains "${_pins}" "hashed ['https://github.com/google/dawn/archive/v20260720.160313.tar.gz']" \
  "it hashes the archive LiteRT's dawn rule fetches at WORKSPACE's LITERT_REF, once"
t_assert_contains "${_pins}" "fallback prebuilt/windows_x86_64/webgpu_dawn.dll" "a 404 at the first known location tries the next"
t_assert_contains "${_pins}" "dawn-moved RuntimeError LiteRT 1111111111111111111111111111111111111111 no longer fetches Dawn's GitHub archive" \
  "a Dawn rule that fetches elsewhere fails loudly, never hashes a guessed URL"
t_assert_contains "${_pins}" "dawn-unversioned RuntimeError LiteRT 1111111111111111111111111111111111111111 third_party/dawn/workspace.bzl has no _DAWN_VERSION" \
  "a dawn rule without its version fails loudly"
t_assert_contains "${_pins}" "no-ref RuntimeError WORKSPACE has no LITERT_REF commit" "a WORKSPACE without LITERT_REF fails loudly"
t_assert_contains "${_pins}" "not-lfs RuntimeError no git-LFS pointer for prebuilt/windows_x86_64/webgpu_dawn.dll" \
  "a file that is not an LFS pointer must fail loudly, never pin a guess"
t_assert_contains "${_pins}" "moved RuntimeError LiteRT-LM tag serves none of the known locations: HTTP 404 (Not Found) for https://raw.example/LiteRT-LM/v9.9.9/prebuilt/windows_x86_64/webgpu_dawn.dll" \
  "a DLL the tag no longer ships fails with every URL it tried and its status"
t_assert_contains "${_pins}" "outage FetchError HTTP 503 (Service Unavailable) for https://raw.example/LiteRT-LM/v9.9.9/prebuilt/windows_x86_64/webgpu_dawn.dll" \
  "only a 404 moves on; an outage propagates instead of reading as a moved file"

t_summary
