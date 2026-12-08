#!/usr/bin/env bash
# bump_versions.py's report/write machinery, in-process with fake specs. See docs/dependency-updates.md#version-bumping-as-agentsmd-carried-it
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1
# shellcheck source=linux/scripts/tests/bump-versions-scenarios.sh
source "${TESTS_DIR}/bump-versions-scenarios.sh" || exit 1


t_case "digest fallbacks handle network failures but expose implementation errors"
_out="$(_bv_offline <<'PY'
sums_calls = []
def http_text(url):
    sums_calls.append(url.rsplit("/", 1)[-1])
    if url.endswith("missing.sha256"):
        raise OSError("not published")
    if url.endswith("bug.sha256"):
        raise RuntimeError("checksum parser bug")
    return "a" * 64 + "  sample.tar.gz\n"
bv.http_text = http_text
bv.sha256_of_url = lambda url: "b" * 64
print("sums", bv.asset_sha256("example/project", "v1", "sample.tar.gz", ("missing.sha256", "good.sha256"))[:4], sums_calls)
try:
    bv.asset_sha256("example/project", "v1", "sample.tar.gz", ("bug.sha256",))
except RuntimeError as exc:
    print("sums-error", exc)

api_error = {"kind": "offline"}
def http_json(url):
    if api_error["kind"] == "bug":
        raise RuntimeError("API parser bug")
    if api_error["kind"] == "json":
        raise __import__("json").JSONDecodeError("bad response", "", 0)
    raise OSError("API unavailable")
bv.http_json = http_json
bv.asset_sha256 = lambda *args, **kwargs: "c" * 64
print("api-fallback", bv.gh_asset_digest("example/project", "v1", "sample.tar.gz")[:4])
api_error["kind"] = "bug"
try:
    bv.gh_asset_digest("example/project", "v1", "sample.tar.gz")
except RuntimeError as exc:
    print("api-error", exc)
api_error["kind"] = "json"
print("api-invalid-json", bv.gh_asset_digest("example/project", "v1", "sample.tar.gz")[:4])

fetch_globals = bv.artifact_exists.__globals__
request = fetch_globals["urllib"].request
request.urlopen = lambda *args, **kwargs: (_ for _ in ()).throw(OSError("offline"))
print("probe-offline", bv.artifact_exists("https://example.invalid/asset"))
request.urlopen = lambda *args, **kwargs: (_ for _ in ()).throw(RuntimeError("request code bug"))
try:
    bv.artifact_exists("https://example.invalid/asset")
except RuntimeError as exc:
    print("probe-error", exc)
PY
)"
t_assert_contains "${_out}" "sums aaaa ['missing.sha256', 'good.sha256']" "one unavailable checksum mirror does not block the next published digest"
t_assert_contains "${_out}" "sums-error checksum parser bug" "unexpected checksum code failures are not replaced by an asset download"
t_assert_contains "${_out}" "api-fallback cccc" "an unavailable GitHub digest API still falls back to hashing the release asset"
t_assert_contains "${_out}" "api-error API parser bug" "unexpected API code failures propagate instead of causing a large fallback download"
t_assert_contains "${_out}" "api-invalid-json cccc" "a non-JSON digest response still falls back to the streamed asset hash"
t_assert_contains "${_out}" "probe-offline False" "an unavailable artifact probe is still a negative candidate"
t_assert_contains "${_out}" "probe-error request code bug" "unexpected artifact probe bugs remain fatal"

t_case "--only names a key outside the safe set: rc 2, and the error names it"
_fx="$(_fixture only_bogus <<'ENV'
UP_VERSION=1.0.0
ENV
)"
_out="$(_bv only "${_fx}" --only bogus)"
t_assert_eq "2" "$(_rc_of "${_out}")" "an unknown --only key must be refused, not ignored"
t_assert_contains "${_out}" "ERROR: --only keys not in the safe set: bogus" \
  "and the refusal must name the key the caller typed"

t_case "a raising spec prints 'lookup failed', the sweep reaches the NEXT key, and the run exits 1 INCOMPLETE"
_fx="$(_fixture boom <<'ENV'
BOOM_VERSION=1.0.0
LATE_VERSION=1.0.0
ENV
)"
_out="$(_bv boom "${_fx}" --check)"
t_assert_eq "1" "$(_rc_of "${_out}")" "a partial report must exit nonzero so scripted callers notice"
t_assert_contains "${_out}" "lookup failed: boom-upstream" "the failing spec's message is printed, not swallowed"
t_assert_contains "$(_after "${_out}" 'lookup failed')" "LATE_VERSION" \
  "the sweep must reach the key AFTER the failing one"
t_assert_contains "${_out}" "INCOMPLETE for those keys" "and the verdict must say the report is incomplete"

t_case "--check: an up-to-date spec is rc 0 and 'up to date'; a newer one prints BUMP and writes nothing"
_fx="$(_fixture check <<'ENV'
UP_VERSION=1.0.0
BUMP_VERSION=1.0.0
ENV
)"
_out="$(_bv check "${_fx}" --check)"
t_assert_eq "0" "$(_rc_of "${_out}")" "a sweep with no failure and no newer pin is a success"
t_assert_contains "${_out}" "up to date" "an up-to-date spec must say so per key"
t_assert_contains "${_out}" "BUMP - rebuilds: fake layer" "a newer spec names the version AND the layer cost"
t_assert_eq "$(printf '%s\n' 'UP_VERSION=1.0.0' 'BUMP_VERSION=1.0.0')" "$(cat "${_fx}")" \
  "check mode must leave the file byte-identical"

t_case "--write rewrites the bumped key AND its paired SHA, skips a bump:hold key, and leaves every other byte alone"
_fx="$(_fixture write <<'ENV'
# bump:hold
HELD_VERSION=1.0.0
BUMP_VERSION=1.0.0
BUMP_SHA256=old-sha
KEEP_ME=untouched
ENV
)"
_out="$(_bv write "${_fx}" --write)"
_SHA="$(printf 'b%.0s' {1..64})"
t_assert_eq "0" "$(_rc_of "${_out}")" "a write over a held key is still a clean run"
t_assert_contains "${_out}" "HELD (bump:hold in versions.env)" "the hold must be visible in the report"
t_assert_contains "${_out}" "BUMP_SHA256" "the paired SHA must be reported as an extra"
t_assert_contains "${_out}" "Wrote 2 key(s)" "both the version and its SHA are written in one pass"
t_assert_contains "${_out}" "Finish the ritual:" "the follow-up ritual must still be printed"
t_assert_eq "$(printf '%s\n' '# bump:hold' 'HELD_VERSION=1.0.0' 'BUMP_VERSION=2.0.0' "BUMP_SHA256=${_SHA}" 'KEEP_ME=untouched')" \
  "$(cat "${_fx}")" "the hold and every untouched line stay byte-identical"

t_case "--write-all is the only switch that writes a REPORT-tier key; --check says NEWER AVAILABLE and writes nothing"
_fx="$(_fixture report <<'ENV'
REPORTED_VERSION=1.0.0
REPORTED_SHA256=old-sha
ENV
)"
_check="$(_bv report "${_fx}" --check)"
t_assert_contains "${_check}" "NEWER AVAILABLE" "without --write-all a report key is report-only"
t_assert_contains "$(cat "${_fx}")" "REPORTED_VERSION=1.0.0" "and the version is not written"
t_assert_contains "$(cat "${_fx}")" "REPORTED_SHA256=old-sha" "nor its paired SHA"
_write_all="$(_bv report "${_fx}" --write-all)"
t_assert_eq "0" "$(_rc_of "${_write_all}")" "the write-all run is clean"
t_assert_contains "${_write_all}" "BUMP (--write-all)" "the marker says which switch applies"
t_assert_contains "${_write_all}" "WRITTEN under --write-all" "and the tier heading says so too"
t_assert_contains "$(cat "${_fx}")" "REPORTED_VERSION=5.0.0" "the report key is written"
t_assert_contains "$(cat "${_fx}")" "REPORTED_SHA256=rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" \
  "with its paired SHA in the same pass"

t_case "--write-all --only writes the named report key and never looks up the others"
_fx="$(_fixture report_only <<'ENV'
PICKED_VERSION=1.0.0
BROKEN_VERSION=1.0.0
ENV
)"
_out="$(_bv report-only "${_fx}" --write-all --only PICKED_VERSION)"
t_assert_eq "0" "$(_rc_of "${_out}")" "an unnamed report key that would fail its lookup must not fail the run: ${_out}"
t_assert_contains "$(cat "${_fx}")" "PICKED_VERSION=5.0.0" "the named report key is written"
t_assert_contains "$(cat "${_fx}")" "BROKEN_VERSION=1.0.0" "the unnamed one stays as it was"
_out="$(_bv report-only "${_fx}" --write --only BROKEN_VERSION)"
t_assert_eq "2" "$(_rc_of "${_out}")" "without --write-all a report key is still not a --only key"

t_case "the coverage self-audit prints an untiered key under UNCLASSIFIED while SHA and renovate-annotated keys stay quiet"
_fx="$(_fixture unclassified <<'ENV'
MYSTERY_VERSION=1.0.0
SOMETHING_SHA256=aaaa
# renovate: datasource=github-releases depName=foo/bar
ANNOTATED_VERSION=1.0.0
MANUAL_VERSION=1.0.0
ENV
)"
_out="$(_bv unclassified "${_fx}" --check)"
t_assert_contains "${_out}" "-- manual (no reliable programmatic source / deliberate pins) --" \
  "the manual registry gets its own section"
t_assert_contains "${_out}" "MANUAL_VERSION" "and its key is listed there"
t_assert_contains "${_out}" "UNCLASSIFIED versions.env keys" "the audit section must appear when a key is untiered"
_sec="$(_after "${_out}" 'UNCLASSIFIED')"
t_assert_contains "${_sec}" "MYSTERY_VERSION" "the untiered key is printed under it"
t_assert_eq "0" "$(printf '%s\n' "${_sec}" | grep -c -e SOMETHING_SHA256 || true)" \
  "a *_SHA256 key is non-version and must not be flagged"
t_assert_eq "0" "$(printf '%s\n' "${_sec}" | grep -c -e ANNOTATED_VERSION || true)" \
  "a renovate-annotated key is classified and must not be flagged"

t_case "--audit-sha-pairs: a spec-covered, an allowlisted and a held SHA key all pass offline (rc 0)"
_fx="$(_fixture audit_ok <<'ENV'
PWSH_ZIP_SHA256=aaaa
TENSORRT_ZIP_SHA256=bbbb
# bump:hold
HELD_SHA256=cccc
ENV
)"
_out="$(_bv empty "${_fx}" --audit-sha-pairs)"
t_assert_eq "0" "$(_rc_of "${_out}")" "every SHA key here is covered, allowlisted or held"
t_assert_contains "${_out}" "every *_SHA256/*_SHA512 key is refresh-covered, held, or allowlisted." \
  "and the audit must say so"

t_case "--audit-sha-pairs: an unpaired SHA key fails rc 1 and is named with the fix"
_fx="$(_fixture audit_stray <<'ENV'
STRAY_UNKNOWN_SHA256=dddd
ENV
)"
_out="$(_bv empty "${_fx}" --audit-sha-pairs)"
t_assert_eq "1" "$(_rc_of "${_out}")" "a SHA pin outside the refresh net must fail the audit"
t_assert_contains "${_out}" "SHA pins with NO refresh spec, NO bump:hold, NO allowlist entry" \
  "the audit names the hazard class"
t_assert_contains "${_out}" "STRAY_UNKNOWN_SHA256" "and the key itself"
t_assert_contains "${_out}" "allowlist it in SHA_PAIR_EXEMPT (bump_audit.py) WITH a justification." "and the fix"

t_case "--write with nothing to write says so and exits 0; a failed lookup makes that same run exit 1 'unverified'"
_fx="$(_fixture nowrite <<'ENV'
UP_VERSION=1.0.0
ENV
)"
_clean="$(_bv nowrite "${_fx}" --write)"
t_assert_eq "0" "$(_rc_of "${_clean}")" "nothing to write is a clean outcome"
t_assert_contains "${_clean}" "Nothing to write — safe set already at latest." "and it must say so"
_unverified="$(_bv boom-nowrite "${_fx}" --write)"
t_assert_eq "1" "$(_rc_of "${_unverified}")" "a lookup failure under --write is not a clean 'already at latest'"
t_assert_contains "${_unverified}" "is unverified for those keys." "the warning names what could not be checked"

t_case "protoc_from_protobuf_cmake: the slaved PROTOC_VERSION reads all three protobuf.cmake shapes (offline)"
_protoc="$(_bv_offline <<'PY'
for label, text in (
    ("0.18", 'set(LITERTLM_PROTOBUF_TAG "v36.1" CACHE STRING "Protobuf git tag")\n    GIT_TAG\n      ${LITERTLM_PROTOBUF_TAG}\n'),
    ("0.17", "    GIT_REPOSITORY\n      https://github.com/protocolbuffers/protobuf\n    GIT_TAG\n      v35.1\n"),
    ("0.14", "    GIT_TAG v6.31.1\n"),
    ("none", "    GIT_TAG ${SOMETHING_ELSE}\n"),
):
    print(f"{label}={bv.protoc_from_protobuf_cmake(text)}")
PY
)"
t_assert_contains "${_protoc}" "0.18=36.1" "LiteRT-LM 0.18's cache variable names protoc's own version"
t_assert_contains "${_protoc}" "0.17=35.1" "a two-part GIT_TAG is protoc's own version"
t_assert_contains "${_protoc}" "0.14=31.1" "a three-part runtime tag maps to protoc MINOR.PATCH"
t_assert_contains "${_protoc}" "none=None" "an unreadable pin is None, never a guess"

t_case "spec_llama_cpp_hip: newest bNNNN with a win-cpu AND a win-vulkan zip wins; source pin, both SHAs and LICENSE move; none = raise"
_fx="$(_fixture llama <<'ENV'
LLAMA_CPP_HIP_BUILD=100
ENV
)"
# Upstream faked: b103 has no Vulkan zip, b102 no CPU zip, v0.4.1 is the other tag family.
_out="$(_bv_tags_offline '["b99", "b100", "b101", "b102", "b103", "v0.4.1"]' "${_fx}" <<'PY'
from pathlib import Path
bv.VERSIONS_ENV = Path(sys.argv[2])
bv.ls_remote_tag_commit = lambda repo, tag: {"b101": "c" * 40}[tag]
bv.artifact_exists = lambda url: url.rsplit("/", 1)[1] in (
    "llama-b100-bin-win-cpu-x64.zip", "llama-b101-bin-win-cpu-x64.zip", "llama-b103-bin-win-cpu-x64.zip",
    "llama-b100-bin-win-vulkan-x64.zip", "llama-b101-bin-win-vulkan-x64.zip", "llama-b102-bin-win-vulkan-x64.zip")
bv.asset_sha256 = lambda repo, tag, asset, sums=(): ("a" if "-vulkan-" in asset else "f") * 64
bv.sha256_of_url = lambda url: {
    "https://raw.githubusercontent.com/ggml-org/llama.cpp/b101/LICENSE": "e" * 64,
    f"https://github.com/ggml-org/llama.cpp/archive/{'c' * 40}.tar.gz": "d" * 64}.get(url, url)
bv.WRITE_MODE = True
print("bump", bv.spec_llama_cpp_hip("100"))
print("same", bv.spec_llama_cpp_hip("101"))
bv.artifact_exists = lambda url: False
try:
    bv.spec_llama_cpp_hip("100")
except RuntimeError as e:
    print("raised", e)
PY
)"
t_assert_contains "${_out}" "bump ('101', {'LLAMA_CPP_HIP_COMMIT': 'cccccccc" \
  "the newest build with both zips wins (not b103 without Vulkan, not b102 without CPU), and its tag's commit is pinned"
t_assert_contains "${_out}" "'LLAMA_CPP_HIP_SOURCE_SHA256': 'dddddddd" \
  "the source pin is the archive of THAT commit, re-hashed, never the tag name"
t_assert_contains "${_out}" "'LLAMA_CPP_CPU_SHA256': 'ffffffff" \
  "the CPU zip pin is its own asset's digest, moved with the one build pin"
t_assert_contains "${_out}" "'LLAMA_CPP_VULKAN_SHA256': 'aaaaaaaa" \
  "the Vulkan pin is its own asset's digest, moved with the one build pin"
t_assert_contains "${_out}" "'LLAMA_CPP_HIP_LICENSE_SHA256': 'eeeeeeee" \
  "the LICENSE pin is re-hashed at the NEW build's tag (b101), never left at the old one"
t_assert_contains "${_out}" "same ('101', {})" "an up-to-date build drags no extras"
t_assert_contains "${_out}" "raised none of the newest 30 ggml-org/llama.cpp builds publishes both a win-cpu-x64 and a win-vulkan-x64 zip" \
  "no matching pair of zips is a lookup failure, never a silent 'up to date'"

# <tags-json> <spec> <older-pin> <newest-pin> [prelude]: a report run, a --write run and an up-to-date run, each with its hashed assets; the prelude fakes more upstream lookups.
_bv_spec_runs() {
  _bv_tags_offline "$1" <<PY
hashed = []
bv.asset_sha256 = lambda repo, tag, asset, sums=(): hashed.append((repo, tag, asset)) or "e" * 64
${5:-}
bv.WRITE_MODE = False
print("report", bv.$2("$3"), hashed)
bv.WRITE_MODE = True
print("bump", bv.$2("$3"), hashed)
hashed.clear()
print("same", bv.$2("$4"), hashed)
PY
}

t_case "spec_amf_headers: only vX.Y.Z tags count, and the header asset's SHA moves with the tag (offline)"
# AMF's real tag shapes (1.4.14, 1.4.16.1, v.1.4.21, v1.4.7.0), faked NEWER than v1.5.3 in each shape.
_out="$(_bv_spec_runs '["1.4.14", "v1.4.36", "v1.5.2", "v1.5.3", "1.6.0", "1.6.0.1", "v.1.6.1", "v1.5.3.1"]' spec_amf_headers v1.5.2 v1.5.3)"
_e64="$(printf 'e%.0s' {1..64})"
t_assert_contains "${_out}" "report ('v1.5.3', {}) []" "a report run names the newest vX.Y.Z tag and downloads nothing"
t_assert_contains "${_out}" "bump ('v1.5.3', {'AMF_HEADERS_SHA256': '${_e64}'}) [('GPUOpen-LibrariesAndSDKs/AMF', 'v1.5.3', 'AMF-headers-v1.5.3.tar.gz')]" \
  "--write takes v1.5.3 (not 1.6.0, v.1.6.1 or v1.5.3.1) and re-hashes exactly its header asset"
t_assert_contains "${_out}" "same ('v1.5.3', {}) []" "an up-to-date tag drags no SHA and hashes nothing"


t_case "spec_uv: the installer's SHA moves with UV_VERSION, from that release's own asset (offline)"
_out="$(_bv_spec_runs '["0.13.1", "0.14.0"]' spec_uv 0.13.1 0.14.0)"
t_assert_contains "${_out}" "report ('0.14.0', {}) []" "a report run downloads nothing"
t_assert_contains "${_out}" "'UV_INSTALL_SH_SHA256': '${_e64}'" "--write moves UV_INSTALL_SH_SHA256 with the version"
t_assert_contains "${_out}" "('astral-sh/uv', '0.14.0', 'uv-installer.sh')" "the digest is that release's uv-installer.sh, which no later release rotates"
t_assert_contains "${_out}" "same ('0.14.0', {}) []" "an up-to-date pin drags no SHA"

t_case "spec_flutter: the release's commit moves with its version and tarball sha (offline)"
_out="$(_bv_offline <<'PY'
bv.http_json = lambda url: {"current_release": {"stable": "c" * 40}, "releases": [
    {"hash": "c" * 40, "channel": "stable", "version": "9.0.0", "sha256": "e" * 64}]}
bv.WRITE_MODE = False
print("report", bv.spec_flutter("8.0.0"))
bv.WRITE_MODE = True
print("bump", bv.spec_flutter("8.0.0"))
print("same", bv.spec_flutter("9.0.0"))
PY
)"
t_assert_contains "${_out}" "report ('9.0.0', {})" "a report run moves nothing"
t_assert_contains "${_out}" "'FLUTTER_COMMIT': '$(printf 'c%.0s' {1..40})'" "--write moves FLUTTER_COMMIT"
t_assert_contains "${_out}" "same ('9.0.0', {})" "an up-to-date pin drags nothing"

t_case "spec_flutter_riscv64_main: main stays pinned until stable holds the riscv64 engine, then the held row says switch back (offline)"
_out="$(_bv_offline <<'PY'
seen = []
bv.read_env = lambda: {"FLUTTER_RISCV64_SUPPORT_COMMIT": "s" * 40, "FLUTTER_COMMIT": "c" * 40, "FLUTTER_VERSION": "9.0.0"}
for status in ("diverged", "behind", "ahead", "identical"):
    bv.http_json = lambda url, st=status: seen.append(url) or {"status": st}
    print(status, bv.spec_flutter_riscv64_main("m" * 40))
bv._report_row("FLUTTER_RISCV64_MAIN_COMMIT", "m" * 40, "stable-9.0.0", {}, {}, {"FLUTTER_RISCV64_MAIN_COMMIT"}, {}, False)
print("none", repr(bv.held_note("FLUTTER_RISCV64_MAIN_COMMIT", "m" * 40, "n" * 40, {})),
      repr(bv.held_note("X265_VERSION", "1", "stable-9.0.0", {})))
print(seen[0])
PY
)"
_m40="$(printf 'm%.0s' {1..40})"
t_assert_contains "${_out}" "diverged ('${_m40}', {})" "a stable without the engine commit keeps the main pin"
t_assert_contains "${_out}" "behind ('${_m40}', {})"
t_assert_contains "${_out}" "ahead ('stable-9.0.0', {})" "a stable descending from it is the switch-back signal"
t_assert_contains "${_out}" "identical ('stable-9.0.0', {})"
t_assert_contains "${_out}" "HELD (bump:hold in versions.env); Flutter 9.0.0 holds the riscv64 engine: build riscv64 on FLUTTER_VERSION and drop FLUTTER_RISCV64_MAIN_COMMIT" \
  "the held row itself names the switch-back"
t_assert_contains "${_out}" "none '' ''" "no note while main is still needed, and none on another key's row"
t_assert_contains "${_out}" "compare/$(printf 's%.0s' {1..40})...$(printf 'c%.0s' {1..40})" "compared support...stable, in that order"

t_case "spec_ort_webgpu_dxc: DXC's latest release, its one dxc_<date>.zip, and that zip's SHA move together (offline)"
_out="$(_bv_offline <<'PY'
release = {"tag_name": "v1.9.2609", "assets": [{"name": n} for n in (
    "dxc_2026_09_01.zip", "linux_dxc_2026_09_01.x86_64.tar.gz", "pdb_2026_09_01.zip")]}
seen = []
bv.http_json = lambda url: seen.append(url) or release
bv.asset_sha256 = lambda *what, **_: seen.append(what) or "d" * 64
for write, pinned in ((False, "v1.9.2607"), (True, "v1.9.2607"), (True, "v1.9.2609")):
    bv.WRITE_MODE = write
    seen.clear()
    tag, extras = bv.spec_ort_webgpu_dxc(pinned)
    print("write=%s pinned=%s -> %s %s hashed=%s" % (write, pinned, tag, sorted(extras.items()), seen[1:]))
print("asked", seen[0])
for assets in ([], [{"name": "dxc_2026_09_01.zip"}, {"name": "dxc_2026_09_02.zip"}]):
    release["assets"] = assets
    try:
        bv.spec_ort_webgpu_dxc("v1.9.2607")
    except RuntimeError as e:
        print("refused:", e)
PY
)"
_d64="$(printf 'd%.0s' {1..64})"
t_assert_contains "${_out}" "write=False pinned=v1.9.2607 -> v1.9.2609 [] hashed=[]" "a report run names the release and downloads nothing"
t_assert_contains "${_out}" "write=True pinned=v1.9.2607 -> v1.9.2609 [('ORT_WEBGPU_WINDOWS_DXC_ASSET', 'dxc_2026_09_01.zip'), ('ORT_WEBGPU_WINDOWS_DXC_SHA256', '${_d64}')] hashed=[('microsoft/DirectXShaderCompiler', 'v1.9.2609', 'dxc_2026_09_01.zip')]" \
  "--write moves the dated asset name and re-hashes exactly that zip (not the linux tarball or the pdb zip)"
t_assert_contains "${_out}" "write=True pinned=v1.9.2609 -> v1.9.2609 [] hashed=[]" "an up-to-date tag drags no extras"
t_assert_contains "${_out}" "asked https://api.github.com/repos/microsoft/DirectXShaderCompiler/releases/latest" \
  "releases/latest: GitHub's newest NON-prerelease (the v1.10 previews are prereleases)"
t_assert_contains "${_out}" "refused: DXC v1.9.2609: expected one dxc_<date>.zip asset, found []" "no zip is a lookup failure"
t_assert_contains "${_out}" "found ['dxc_2026_09_01.zip', 'dxc_2026_09_02.zip']" "two zips are ambiguous, never a guess"

t_case "--audit-sha-pairs: a SHA beside a hand-moved *_URL passes; beside a renovate-moved *_URL it fails"
_fx="$(_fixture audit_url <<'ENV'
FOO_WHEEL_URL=https://files.example/foo-1.0-py3-none-any.whl
FOO_WHEEL_SHA256=aaaa
# renovate: datasource=github-releases depName=bar/bar
BAR_URL=https://example/bar-1.0.tar.gz
BAR_SHA256=bbbb
ENV
)"
_out="$(_bv empty "${_fx}" --audit-sha-pairs)"
t_assert_eq "1" "$(_rc_of "${_out}")" "a URL Renovate can move is a version mover, so its SHA needs a spec"
t_assert_contains "${_out}" "  BAR_SHA256" "the renovate-moved pair is named"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -e FOO_WHEEL_SHA256 || true)" \
  "a pin whose only version is a hand-edited URL beside it is not flagged"

# _audit_src <fixture> <source text> -- the audit with this file's text standing in for bump_versions.py.
_audit_src() {
  local src="${_WORK}/audit_src.py"
  printf '%s\n' "$2" > "${src}"
  _bv_offline <<PY
from pathlib import Path
bv.VERSIONS_ENV = Path("$1")
bv.__file__ = "${src}"
print("rc", bv.audit_sha_pairs())
PY
}

t_case "--audit-sha-pairs: only a quoted key in the source counts as specced, never a comment naming it"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
_fx="$(_fixture audit_src <<'ENV'
QUOTED_SHA256=aaaa
COMMENTED_SHA256=bbbb
ENV
)"
_out="$(_audit_src "${_fx}" '# COMMENTED_SHA256 is refreshed somewhere
PINS = {"QUOTED_SHA256": "x"}')"
t_assert_contains "${_out}" "  COMMENTED_SHA256" "a comment is not a refresh spec"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -e '  QUOTED_SHA256' || true)" "a quoted key is"
t_assert_contains "${_out}" "rc 1" "and the audit fails"


t_case "--audit-sha-pairs on the REAL versions.env + tool-pins.env: rc 0, and one new unspecced SHA key turns it red"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
t_assert_contains "$(_audit_pins audit_sha_pairs)" "rc 0" "every committed SHA pin is specced, held, exempt or URL-paired"
_mut="$(_audit_pins audit_sha_pairs tool-pins.env "NEWTOOL_LINUX_X86_64_SHA256=$(printf '%064d' 0)")"
t_assert_contains "${_mut}" "rc 1" "a SHA key added with no spec, hold or exemption fails the audit"
t_assert_eq "1" "$(printf '%s\n' "${_mut}" | grep -c -e '^  [A-Z]' || true)" "and it is the only key named"
t_assert_contains "${_mut}" "  NEWTOOL_LINUX_X86_64_SHA256" "the new key itself"

t_case "--audit-unclassified on the REAL pin files: rc 0, and one new untiered version key turns it red"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
_real="$(_audit_pins audit_unclassified)"
t_assert_contains "${_real}" "rc 0" "every committed key is tiered, derived, manual, Renovate-annotated or non-version"
t_assert_eq "0" "$(printf '%s\n' "${_real}" | grep -c -e UNCLASSIFIED || true)" "and none is listed as unclassified"
_mut="$(_audit_pins audit_unclassified versions.env NEWTOOL_VERSION=1.0.0 versions.env PYTEST_WINDOWS_ARM64_NOSHA_URL=https://x/y.whl)"
t_assert_contains "${_mut}" "rc 1" "a version key added with no tier fails the audit"
t_assert_contains "${_mut}" "NEWTOOL_VERSION" "the new key is named"
t_assert_contains "${_mut}" "PYTEST_WINDOWS_ARM64_NOSHA_URL" "a wheel-store *_URL with no *_SHA256 beside it is not a wheel pin"
t_assert_eq "2" "$(printf '%s\n' "${_mut}" | grep -c -e '^  [A-Z]' || true)" "and only those two are named"

t_case "the derived and slaved specs: DeepStream's OSS deps, x264's meson branch, the ROCm torch line (offline)"
_out="$(_bv_offline <<'PY'
script = ("git clone --depth 1 --branch v1.23.0 \\\n      https://github.com/open-telemetry/opentelemetry-cpp.git \"$D\"\n"
          "git clone --depth 1 --branch v1.16 \\\n      https://github.com/civetweb/civetweb.git \"$D\"\n"
          "git clone --depth 1 --branch v1.2.4 \\\n      https://github.com/jupp0r/prometheus-cpp.git \"$D\"\n")
pins = bv.deepstream_oss_pins(script, lambda repo, tag: f"{repo}@{tag}")
print("oss", pins["DEEPSTREAM_CIVETWEB_VERSION"], pins["DEEPSTREAM_OPENTELEMETRY_CPP_COMMIT"])
try:
    bv.deepstream_oss_pins(script.replace("civetweb/civetweb", "elsewhere/civetweb"), lambda r, t: "x")
except RuntimeError as e:
    print("refused:", e)
print("derived", sorted(set(bv.derived_keys().values())), len(bv.derived_keys()))
bv.read_env = lambda: {"GSTREAMER_VERSION": "1.30.0", "PYTORCH_VERSION": "v2.14.1", "PYTHON_VERSION": "3.14.8"}
bv.http_text = lambda url: {
    "https://gitlab.freedesktop.org/gstreamer/gstreamer/-/raw/1.30.0/subprojects/x264.wrap":
        "[wrap-git]\nurl = https://gitlab.example/x264.git\nrevision = 165.0-meson\n",
    "https://download.pytorch.org/whl/torch/": " ".join(
        f"torch-{v}{sep}{line}-{cp}-{cp}-{plat}.whl" for v, sep, line, cp, plat in (
            *(("2.14.1", "%2B", "cu99", "cp314", p) for p in ("manylinux_2_28_x86_64", "manylinux_2_28_aarch64", "win_amd64")),
            *(("2.14.1", "+", "cu134", "cp314", p) for p in ("manylinux_2_28_x86_64", "manylinux_2_28_aarch64", "win_amd64")),
            ("2.14.1", "+", "cu136", "cp314", "manylinux_2_28_x86_64"), ("2.14.1", "+", "cu136", "cp314", "manylinux_2_28_aarch64"),
            *(("2.14.1", "+", "cu138", "cp313", p) for p in ("manylinux_2_28_x86_64", "manylinux_2_28_aarch64", "win_amd64")),
            *(("2.15.0", "+", "cu140", "cp314", p) for p in ("manylinux_2_28_x86_64", "manylinux_2_28_aarch64", "win_amd64")),
            ("2.14.1", "+", "rocm7.14", "cp314", "manylinux_2_28_x86_64")))}[url]
bv.ls_remote_branch_commit = lambda url, branch: f"{url}#{branch}"
bv.WRITE_MODE = True
print("x264", bv.spec_x264_meson("164.3108-meson"), bv.spec_x264_meson("165.0-meson"))
print("cuda", bv.spec_pytorch_cuda_index("cu130"))
PY
)"
t_assert_contains "${_out}" "oss v1.16 open-telemetry/opentelemetry-cpp@v1.23.0" \
  "each dep's tag is the script's --branch, and its commit is that tag's in that repo"
t_assert_contains "${_out}" "refused: install_opensource_deps.sh clones no civetweb/civetweb at a --branch" \
  "a dependency the script no longer clones is a lookup failure, never a stale pin"
t_assert_contains "${_out}" "derived ['CUDA_VERSION', 'DEEPSTREAM_VERSION'] 16" "the derived keys, DeepStream's OSS commits included, come from the specs' own tables"
t_assert_contains "${_out}" "x264 ('165.0-meson', {'X264_MESON_COMMIT': 'https://gitlab.example/x264.git#165.0-meson'}) ('165.0-meson', {})" \
  "the branch is the wrap's revision at GSTREAMER_VERSION, and a new one re-pins its head commit"
t_assert_contains "${_out}" "cuda ('cu134', {})" \
  "the newest cuXYZ by number (cu134 over cu99) serving all three platforms at PYTORCH_VERSION for cp314: not cu136 (no win_amd64), cu138 (cp313) or cu140 (a newer torch)"

t_case "spec_shellcheck --write refreshes all three shellcheck assets, the aarch64 tarball included (offline)"
_out="$(_bv_offline <<'PY'
bv.gh_latest = lambda repo, pattern=None: "v0.12.0"
bv.asset_sha256 = lambda repo, tag, asset, sums=(): asset
bv.WRITE_MODE = True
for k, v in sorted(bv.spec_shellcheck("v0.11.0")[1].items()):
    print(k, v)
PY
)"
t_assert_contains "${_out}" "SHELLCHECK_LINUX_AARCH64_SHA256 shellcheck-v0.12.0.linux.aarch64.tar.xz" \
  "the arm64-host asset moves with the version"
t_assert_contains "${_out}" "SHELLCHECK_LINUX_X86_64_SHA256 shellcheck-v0.12.0.linux.x86_64.tar.xz" "so does x86_64"
t_assert_contains "${_out}" "SHELLCHECK_WINDOWS_SHA256 shellcheck-v0.12.0.zip" "and the Windows zip"

t_case "spec_espup and spec_espflash: the tag keeps its v, and each host asset's digest moves with it (offline)"
_out="$(_bv_offline <<'PY'
bv.gh_latest = lambda repo, pattern=None: "v0.20.0"
bv.gh_asset_digest = lambda repo, tag, asset: f"{repo}/{asset}"
bv.WRITE_MODE = False
print("report", bv.spec_espup("v0.19.0"))
bv.WRITE_MODE = True
print("bump", bv.spec_espup("v0.19.0"))
print("flash", bv.spec_espflash("v4.5.0"))
print("same", bv.spec_espup("v0.20.0"))
PY
)"
t_assert_contains "${_out}" "report ('v0.20.0', {})" "a report run names the tag and downloads nothing"
t_assert_contains "${_out}" "bump ('v0.20.0', {'ESPUP_X86_64_SHA256': 'esp-rs/espup/espup-x86_64-unknown-linux-gnu', 'ESPUP_AARCH64_SHA256': 'esp-rs/espup/espup-aarch64-unknown-linux-gnu'})" \
  "--write moves both espup digests with the tag, under the names install-esp32-toolchain.sh downloads"
t_assert_contains "${_out}" "flash ('v0.20.0', {'ESPFLASH_X86_64_SHA256': 'esp-rs/espflash/espflash-x86_64-unknown-linux-gnu.zip', 'ESPFLASH_AARCH64_SHA256': 'esp-rs/espflash/espflash-aarch64-unknown-linux-gnu.zip'})" \
  "and espflash's two zips"
t_assert_contains "${_out}" "same ('v0.20.0', {})" "an up-to-date pin drags no digest"

t_case "the manifest-derived pins: CUDA arm64 redists, cuDNN arm64, TensorRT debs, a GStreamer wrap, HailoRT's protobuf (offline)"
_out="$(_bv_offline <<'PY'
manifest = {c: {"windows-arm64": {"relative_path": f"{c}/windows-arm64/{c}-windows-arm64-1.2.{i}-archive.zip",
                                  "sha256": f"{i:064d}"}}
            for i, (_, _, c) in enumerate(bv._CUDA_WINDOWS_ARM64_COMPONENTS)}
pins = bv.cuda_windows_arm64_pins(manifest)
print("cuda", len(pins), pins["CUDA_WINDOWS_ARM64_CUBLAS_VERSION"], pins["CUDA_WINDOWS_ARM64_CUPTI_SHA256"][-2:])
del manifest["libnpp"]["windows-arm64"]
try:
    bv.cuda_windows_arm64_pins(manifest)
except RuntimeError as e:
    print("refused:", e)
cudnn = {"cudnn": {"windows-arm64": {"cuda12": {"sha256": "12" * 32}, "cuda13": {"sha256": "13" * 32}}}}
print("cudnn", bv.cudnn_windows_arm64_sha256(cudnn, "cuda13")[:4])
stanzas = [{"Package": p, "Version": v, "SHA256": f"{p}@{v}"} for p in
           ("libnvinfer10", "libnvinfer-plugin10", "libnvonnxparsers10", "libnvinfer-headers-dev",
            "libnvinfer-headers-plugin-dev", "libnvonnxparsers-dev")
           for v in ("10.16.1.11-1+cuda12.9", "10.16.1.11-1+cuda13.2")]
print("trt", bv.deepstream_trt_pins(stanzas, "10.16.1.11", "13.2")["DEEPSTREAM_TRT_LIBNVINFER10_SHA256"])
bv.http_text = lambda url: ("[wrap-file]\ndirectory=dav1d-1.5.2\nsource_hash = " + "AB" * 32 + "\n"
                            if url.endswith("/1.30.0/subprojects/dav1d.wrap") else
                            "GIT_TAG         f0dc78d7e6e331b8c6bb2d5283e06aa26883ca7c # v21.12\n")
print("wrap", bv.gstreamer_wrap_pin("1.30.0", "dav1d")[0], bv.gstreamer_wrap_pin("1.30.0", "dav1d")[1][:4])
print("protobuf", bv.hailo_protobuf_version("5.4.0"))
PY
)"
t_assert_contains "${_out}" "cuda 20 1.2.1 09" "each arm64 component's version comes from its archive path, its SHA from the manifest"
t_assert_contains "${_out}" "refused: CUDA redist manifest has no windows-arm64 libnpp" "a missing component is a lookup failure"
t_assert_contains "${_out}" "cudnn 1313" "the arm64 cuDNN zip is the entry for CUDA_VERSION's major"
t_assert_contains "${_out}" "trt libnvinfer10@10.16.1.11-1+cuda13.2" "the TensorRT deb is the one built for the pinned CUDA"
t_assert_contains "${_out}" "wrap 1.5.2 abab" "dav1d's version and hash come from GStreamer's wrap at its tag, lower-cased"
t_assert_contains "${_out}" "protobuf 21.12" "HailoRT's protobuf is the version its FetchContent GIT_TAG names"

t_case "spec_deepstream: the newest tag whose OWN release carries the runtime deb wins (v9.1.0.x tags have none) (offline)"
_out="$(_bv_tags_offline '["v9.0.2", "v9.1.0", "v9.1.0.1", "v9.1.0.2"]' <<'PY'
probed = []
bv.artifact_exists = lambda url: probed.append(url.rsplit("/", 2)[1]) or "/v9.1.0/" in url
bv.WRITE_MODE = False
print("picked", bv.spec_deepstream("9.0.2"), probed)
PY
)"
t_assert_contains "${_out}" "picked ('9.1.0', {}) ['v9.1.0.2', 'v9.1.0.1', 'v9.1.0']" \
  "release-less tags are skipped newest-first, never pinned"

t_case "spec_cuda: the pin is the NETWORK installer's SHA256, taken only when its MD5 is NVIDIA's (offline)"
# 2026-10-14: the full installer's digest was pinned, and the nvidia chain refused the network installer it downloads.
_out="$(_bv_offline <<'PY'
import hashlib
blob = b"network installer bytes"
md5 = {"ok": hashlib.md5(blob, usedforsecurity=False).hexdigest(), "bad": "0" * 32}
mode = {"md5": "ok"}
fetched = []
bv.nvidia_redist_latest = lambda product: "13.4.3"
bv.http_json = lambda url: {}
bv.cuda_windows_arm64_pins = lambda manifest: {}
def http_text(url):
    fetched.append(url)
    return f"{'f' * 32} cuda_13.4.3_windows_x86_64.exe\n{md5[mode['md5']]} cuda_13.4.3_windows_x86_64_network.exe\n"
bv.http_text = http_text
bv.http_bytes = lambda url: fetched.append(url) or blob
bv.sha256_of_url = lambda url: fetched.append(url) or "e" * 64
bv.WRITE_MODE = True
print("bump", bv.spec_cuda("13.4.2")[1]["CUDA_INSTALLER_SHA256"] == hashlib.sha256(blob).hexdigest())
print("urls", fetched)
print("full", any("local_installers" in u for u in fetched))
mode["md5"] = "bad"
try:
    bv.spec_cuda("13.4.2")
except RuntimeError as e:
    print("raised", e)
PY
)"
t_assert_contains "${_out}" "bump True" "the pin is the SHA256 of the bytes whose MD5 NVIDIA published"
t_assert_contains "${_out}" "/network_installers/cuda_13.4.3_windows_x86_64_network.exe" \
  "the hashed file is the network installer Install-Cuda.ps1 runs"
t_assert_contains "${_out}" "full False" "the ~4 GB full installer is never the pinned file"
t_assert_contains "${_out}" "raised cuda_13.4.3_windows_x86_64_network.exe: MD5" "an MD5 that is not NVIDIA's refuses the pin"

# _bv_vendor_spec_runs <spec> <oracle text> <current> <latest>: the oracle page, the served-probe and the hashing faked.
_bv_vendor_spec_runs() {
  BV_ORACLE="$2" _bv_spec_runs '[]' "$1" "$3" "$4" "bv.http_text = lambda url: os.environ['BV_ORACLE']
bv.artifact_exists = lambda url: True
bv.sha256_of_url = lambda url: hashed.append(url) or 'e' * 64"
}
_e64="$(printf 'e%.0s' {1..64})"

t_case "the vendor feeds: LiteCore and QAIRT follow LiteRT main with their sha, the NDK Google's stable channel, and the archive's sha moves with it under --write (offline)"
_lurl="https://soc-developer.semiconductor.samsung.com/api/v1/resource/download-file/ai-litecore-ubuntu2404-v1.2.0.tar.gz"
_qurl="https://softwarecenter.qualcomm.com/api/download/software/sdks/Qualcomm_AI_Runtime_Community/All/2.51.1.261002/v2.51.1.261002.zip"
# One stable 30.x, a newer 31.x beta on channel-1 and the current pin: the beta must lose.
_ndk_xml='<remotePackage path="ndk;30.0.16248370"><channelRef ref="channel-0"/></remotePackage><remotePackage path="ndk;31.0.17000000"><channelRef ref="channel-1"/></remotePackage><remotePackage path="ndk;29.0.14206865"><channelRef ref="channel-0"/></remotePackage>'
# spec | oracle text | current | latest | hashed URL | paired key (empty: nothing paired)
while IFS='|' read -r _spec _oracle _cur _new _hurl _key; do
  _out="$(_bv_vendor_spec_runs "${_spec}" "${_oracle}" "${_cur}" "${_new}")"
  t_assert_contains "${_out}" "report ('${_new}', {}) []" "${_spec}: a report run names the oracle's version and downloads nothing"
  if [ -n "${_key}" ]; then
    t_assert_contains "${_out}" "bump ('${_new}', {'${_key}': '${_e64}'}) ['${_hurl}']" "${_spec}: --write hashes exactly the vendor's archive for that version"
  else
    t_assert_contains "${_out}" "bump ('${_new}', {}) []" "${_spec}: nothing is paired, the package manager checks the archive"
  fi
  t_assert_contains "${_out}" "same ('${_new}', {}) []" "${_spec}: an up-to-date pin hashes nothing"
done <<ROWS
spec_litecore|EXYNOS_AI_LITECORE_URL = 'https://x/ai-litecore-ubuntu2404-v1.2.0.tar.gz'|1.1.0|1.2.0|${_lurl}|LITECORE_SHA256
spec_qnn_sdk|url = "${_qurl}",|2.49.0.260730|2.51.1.261002|${_qurl}|QNN_SDK_ZIP_SHA256
spec_android_ndk|${_ndk_xml}|29.0.14206865|30.0.16248370||
ROWS
_out="$(_bv_offline <<'PY'
def raised(spec, cur):
    try:
        spec(cur)
    except RuntimeError as e:
        return f"raised {e}"
    return "no error"
bv.http_text = lambda url: "nothing named here"
print("\n".join(raised(spec, "0") for spec in (bv.spec_litecore, bv.spec_qnn_sdk, bv.spec_android_ndk)))
bv.http_text = lambda url: 'Qualcomm_AI_Runtime_Community/All/2.51.1.261002/v2.51.1.261002.zip'
bv.artifact_exists = lambda url: False
print(raised(bv.spec_qnn_sdk, "2.49.0.260730"))
PY
)"
t_assert_contains "${_out}" "raised LiteRT main's samsung vendor SDK names no" "a vendor file without the archive raises"
t_assert_contains "${_out}" "raised LiteRT main's qairt workspace names no" "a workspace without the zip raises"
t_assert_contains "${_out}" "raised no stable ndk;* package" "an index without a stable NDK raises instead of reporting the current pin as newest"
t_assert_contains "${_out}" "raised QAIRT 2.51.1.261002 is not served at ${_qurl}" "a version the software center does not serve raises"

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

t_case "LLVM_COMMIT, TVM_COMMIT and FFMPEG_TAG_COMMIT follow the tags Renovate wrote earlier in the same call (offline)"
_out="$(_bv_offline <<'PY'
bv.read_env = lambda: {"LLVM_RELEASE": "23.2.0", "TVM_REF": "v0.28.0", "FFMPEG_VERSION": "n9.1", "SLANG_VERSION": "2026.24.0"}
asked = []
def tag_commit(repo, tag):
    asked.append((repo, tag))
    return "c" * 40
bv.ls_remote_tag_commit = tag_commit
print("llvm", bv.spec_llvm_commit("a" * 40))
print("tvm", bv.spec_tvm_commit("b" * 40))
print("slang", bv.spec_slang_commit("b" * 40))
bv.sha256_of_gz_stream = lambda url: "stream:" + url
print("ffmpeg report", bv.spec_ffmpeg_tag_commit("a" * 40))
bv.WRITE_MODE = True
print("ffmpeg bump", bv.spec_ffmpeg_tag_commit("a" * 40))
print("ffmpeg same", bv.spec_ffmpeg_tag_commit("c" * 40))
print("asked", asked)
PY
)"
t_assert_contains "${_out}" "llvm ('$(printf 'c%.0s' {1..40})', {})" "the release's tag commit is LLVM_COMMIT"
t_assert_contains "${_out}" "('llvm/llvm-project', 'llvmorg-23.2.0')" "read from the llvmorg tag of the current LLVM_RELEASE"
t_assert_contains "${_out}" "('apache/tvm', 'v0.28.0')" "and TVM_COMMIT from the current TVM_REF tag"
t_assert_contains "${_out}" "('shader-slang/slang', 'v2026.24.0')" "and SLANG_SOURCE_COMMIT from the current SLANG_VERSION tag"
_c40="$(printf 'c%.0s' {1..40})"
t_assert_contains "${_out}" "ffmpeg report ('${_c40}', {})" "a report run hashes no FFmpeg archive"
t_assert_contains "${_out}" "ffmpeg bump ('${_c40}', {'FFMPEG_SHA256': 'stream:https://github.com/FFmpeg/FFmpeg/archive/refs/tags/n9.1.tar.gz'})" "--write pins the tag archive's stream hash, the one both lanes check"
t_assert_contains "${_out}" "ffmpeg same ('${_c40}', {})" "an unmoved FFmpeg tag drags no hash"
t_assert_contains "${_out}" "('FFmpeg/FFmpeg', 'n9.1')" "and FFMPEG_TAG_COMMIT from the current FFMPEG_VERSION tag"

t_case "LIBVPX_MESON_COMMIT moves once per GStreamer version, with its archive SHA256 (offline)"
_out="$(_bv_offline <<'PY'
wrap = {"url": "https://gitlab.freedesktop.org/gstreamer/meson-ports/libvpx.git"}
env = {"GSTREAMER_VERSION": "1.30.0", "LIBVPX_MESON_GSTREAMER_VERSION": "1.30.0"}
bv.read_env = lambda: env
bv.http_text = lambda url: f"[wrap-git]\nurl = {wrap['url']}\nrevision = meson-1.16\n" if "/1.30.0/subprojects/vpx.wrap" in url else ""
bv.ls_remote_branch_commit = lambda url, branch: "d" * 40
bv.sha256_of_url = lambda url: "sha:" + url.rsplit("/", 1)[1]
bv.WRITE_MODE = True
print("same", bv.spec_libvpx_meson_commit("a" * 40))
env["LIBVPX_MESON_GSTREAMER_VERSION"] = "1.29.2"
print("moved", bv.spec_libvpx_meson_commit("a" * 40))
wrap["url"] = "https://gitlab.example/libvpx.git"
try:
    bv.spec_libvpx_meson_commit("a" * 40)
except RuntimeError as e:
    print("raised", e)
PY
)"
_d40="$(printf 'd%.0s' {1..40})"
t_assert_contains "${_out}" "same ('$(printf 'a%.0s' {1..40})', {})" "the same GStreamer version keeps the commit, however far the branch moved"
t_assert_contains "${_out}" "moved ('${_d40}', {'LIBVPX_MESON_GSTREAMER_VERSION': '1.30.0', 'LIBVPX_MESON_SHA256': 'sha:libvpx-${_d40}.tar.gz'})" \
  "a new GStreamer version takes its wrap's branch head, records the version and hashes that archive"
t_assert_contains "${_out}" "raised GStreamer 1.30.0's vpx.wrap moved libvpx to https://gitlab.example/libvpx.git" "a wrap naming another repository refuses"

t_case "the ORT source commits follow ONNXRUNTIME_VERSION and GENAI_VERSION, and the Dawn tag follows deps.txt, in the same call (offline, CON305)"
_out="$(_bv_offline <<'PY'
pins = {"ONNXRUNTIME_VERSION": "v1.31.2", "ONNXRUNTIME_GENAI_VERSION": "v0.19.1"}
bv.read_env = lambda: pins
pulled = []
bv.ls_remote_tag_commit = lambda repo, tag: pulled.append((repo, tag)) or "e" * 40
print("ort", bv.spec_onnxruntime_windows_commit("a" * 40))
print("genai", bv.spec_onnxruntime_genai_windows_commit("b" * 40))
fetched = []
deps = "dawn;https://github.com/google/dawn/archive/refs/tags/v20260920.100000.zip;" + "5" * 40 + "\n"
def get_text(url):
    fetched.append(url)
    return deps
bv.http_text = get_text
hashed = []
bv.sha256_of_url_checked = lambda *args: hashed.append(args) or "6" * 64
bv.WRITE_MODE = False
print("dawn report", bv.spec_ort_webgpu_dawn("v20260916.214021"))
bv.WRITE_MODE = True
print("dawn bump", bv.spec_ort_webgpu_dawn("v20260916.214021"))
print("dawn same", bv.spec_ort_webgpu_dawn("v20260920.100000"))
print("hashed", hashed)
print("fetched", fetched)
print("pulled", pulled)
deps = "dawn;https://example.invalid/dawn.zip;" + "5" * 40 + "\n"
try:
    bv.spec_ort_webgpu_dawn("v20260916.214021")
except RuntimeError as e:
    print("raised", e)
deps = "onnx;x;y\n"
try:
    bv.spec_ort_webgpu_dawn("v20260916.214021")
except RuntimeError as e:
    print("raised", e)
PY
)"
_e40="$(printf 'e%.0s' {1..40})"; _5_40="$(printf '5%.0s' {1..40})"; _6_64="$(printf '6%.0s' {1..64})"
t_assert_contains "${_out}" "ort ('${_e40}', {})" "the release's peeled tag is ONNXRUNTIME_WINDOWS_SOURCE_COMMIT"
t_assert_contains "${_out}" "genai ('${_e40}', {})" "and the GenAI tag's peeled commit is ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT"
t_assert_contains "${_out}" "pulled [('microsoft/onnxruntime', 'v1.31.2'), ('microsoft/onnxruntime-genai', 'v0.19.1')]" "each reads the tag the pin files name, after Renovate wrote it"
t_assert_contains "${_out}" "dawn report ('v20260920.100000', {})" "a report run hashes no Dawn archive"
t_assert_contains "${_out}" "dawn bump ('v20260920.100000', {'ORT_WEBGPU_WINDOWS_DAWN_SHA256': '${_6_64}'})" "--write pins the archive's SHA256 once its tag moves"
t_assert_contains "${_out}" "dawn same ('v20260920.100000', {})" "an unmoved Dawn tag drags no hash"
t_assert_contains "${_out}" "hashed [('https://github.com/google/dawn/archive/refs/tags/v20260920.100000.zip', 'sha1', '${_5_40}')]" "the archive is checked against deps.txt's SHA1"
t_assert_contains "${_out}" "fetched ['https://raw.githubusercontent.com/microsoft/onnxruntime/v1.31.2/cmake/deps.txt'" "the dawn row is read from ORT's deps.txt at the release tag"
t_assert_contains "${_out}" "raised ORT's deps.txt dawn row names https://example.invalid/dawn.zip, not a google/dawn tag archive" "a dawn row naming another archive refuses"
t_assert_contains "${_out}" "raised ORT's cmake/deps.txt has 0 dawn row(s), not one name;url;sha1 row" "a deps.txt without a dawn row refuses"

t_case "ORT_DNNL_WINDOWS_VERSION is the DNNL_TAG of ORT's dnnl.cmake at the release tag, and its commit follows the tag (offline, CON305)"
_out="$(_bv_offline <<'PY'
bv.read_env = lambda: {"ONNXRUNTIME_VERSION": "v1.31.2"}
urls = []
cmake = 'set(DNNL_URL https://github.com/oneapi-src/onednn.git)\nset(DNNL_TAG v3.1.0)\n'
def http_text(url):
    urls.append(url)
    return cmake
bv.http_text = http_text
asked = []
bv.ls_remote_tag_commit = lambda repo, tag: asked.append((repo, tag)) or "f" * 40
bv.WRITE_MODE = False
print("dnnl report", bv.spec_ort_dnnl("v3.0.1"))
bv.WRITE_MODE = True
print("dnnl bump", bv.spec_ort_dnnl("v3.0.1"))
print("dnnl same", bv.spec_ort_dnnl("v3.1.0"))
print("urls", urls)
print("asked", asked)
cmake = 'set(DNNL_URL https://example.invalid/onednn.git)\nset(DNNL_TAG v3.1.0)\n'
try:
    bv.spec_ort_dnnl("v3.0.1")
except RuntimeError as e:
    print("raised", e)
cmake = 'set(DNNL_URL https://github.com/oneapi-src/onednn.git)\n'
try:
    bv.spec_ort_dnnl("v3.0.1")
except RuntimeError as e:
    print("raised", e)
PY
)"
_f40="$(printf 'f%.0s' {1..40})"
t_assert_contains "${_out}" "dnnl report ('v3.1.0', {})" "a report run names the tag and clones nothing"
t_assert_contains "${_out}" "dnnl bump ('v3.1.0', {'ORT_DNNL_WINDOWS_COMMIT': '${_f40}'})" "--write takes the commit of the new DNNL_TAG from oneapi-src/onednn"
t_assert_contains "${_out}" "dnnl same ('v3.1.0', {})" "an unmoved DNNL_TAG drags no commit"
t_assert_contains "${_out}" "urls ['https://raw.githubusercontent.com/microsoft/onnxruntime/v1.31.2/cmake/external/dnnl.cmake'" "the tag is read from ORT's dnnl.cmake at the release tag"
t_assert_contains "${_out}" "asked [('oneapi-src/onednn', 'v3.1.0')" "the commit is that tag's on the repository ORT clones"
t_assert_contains "${_out}" "raised ORT's cmake/external/dnnl.cmake does not clone https://github.com/oneapi-src/onednn.git" "a DNNL_URL on another repository refuses"
t_assert_contains "${_out}" "raised ORT's cmake/external/dnnl.cmake names no DNNL_TAG" "a dnnl.cmake without a DNNL_TAG refuses"

t_case "the Flet build pins come from flet-cli's wheel and its python-build manifest, digests from GitHub (offline, CON305)"
_out="$(_bv_offline <<'PY'
import hashlib, io, json, zipfile
def zip_bytes(name, text):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr(name, text)
    return buf.getvalue()
manifest = {"default_python_version": "3.14", "dart_bridge_version": "1.12.0", "release": "20261101",
            "pythons": {"3.13": {"full_version": "3.13.19", "standalone_release_date": "20261001", "android_abis": ["x86_64"]},
                        "3.14": {"full_version": "3.14.11", "standalone_release_date": "20261030",
                                 "android_abis": ["arm64-v8a", "x86_64", "armeabi-v7a"]}}}
raw = {"manifest": json.dumps(manifest).encode()}
wheels = {"flet": zip_bytes("flet_cli/utils/python_versions.py", 'PYTHON_BUILD_RELEASE_DATE = "20261101"\n')}
env = {"FLET_BUILD_VERSION": "1.2.0", "PY_PLAYWRIGHT_VERSION": "1.66.0"}
bv.read_env = lambda: env
def http_json(url):
    if url.endswith("/flet-cli/1.2.0/json"):
        return {"urls": [{"filename": "flet_cli-1.2.0.tar.gz", "url": "https://files.example/sdist"},
                         {"filename": "flet_cli-1.2.0-py3-none-any.whl", "url": "https://files.example/flet.whl"}]}
    raise AssertionError(url)
def http_bytes(url):
    if url.endswith("manifest.json"):
        return raw["manifest"]
    if url.endswith("flet.whl"):
        return wheels["flet"]
    raise AssertionError(url)
digests = []
bv.http_json = http_json
bv.http_bytes = http_bytes
bv.gh_asset_digest = lambda repo, tag, asset: digests.append((repo, tag, asset)) or "d" * 64
print("date", bv.flet_release_date("1.2.0"))
ex = bv.flet_manifest_extras("20261101")
print("keys", len(ex), sorted(ex)[0])
print("pins", ex["FLET_PYTHON_VERSION"], ex["FLET_DART_BRIDGE_VERSION"], ex["FLET_HOST_PYTHON_BUILD_DATE"],
      ex["FLET_PYTHON_BUILD_MANIFEST_SHA256"] == hashlib.sha256(raw["manifest"]).hexdigest())
print("digests", digests)
bv.WRITE_MODE = False
print("report", bv.spec_flet_python_build("20261027"))
bv.WRITE_MODE = True
print("bump", bv.spec_flet_python_build("20261027")[0], bv.spec_flet_python_build("20261027")[1]["FLET_HOST_PYTHON_SHA256"])
print("same", bv.spec_flet_python_build("20261101"))
raw["manifest"] = json.dumps({**manifest, "pythons": {"3.14": {**manifest["pythons"]["3.14"], "android_abis": ["x86_64"]}}}).encode()
try:
    bv.flet_manifest_extras("20261101")
except RuntimeError as e:
    print("raised", e)
wheels["flet"] = zip_bytes("flet_cli/utils/python_versions.py", 'PYTHON_BUILD_RELEASE_DATE = "20261101"\n')
http_json = lambda url: {"urls": [{"filename": "flet_cli-1.2.0.tar.gz", "url": "https://files.example/sdist"}]}
bv.http_json = http_json
try:
    bv.flet_release_date("1.2.0")
except RuntimeError as e:
    print("raised", e)
PY
)"
_d="$(printf 'd%.0s' {1..64})"
t_assert_contains "${_out}" "date 20261101" "flet-cli's PYTHON_BUILD_RELEASE_DATE names the python-build release"
t_assert_contains "${_out}" "pins 3.14.11 1.12.0 20261030 True" "the manifest's default Python, dart bridge, host CPython and manifest SHA256 come from that release"
t_assert_contains "${_out}" "('flet-dev/python-build', '20261101', 'python-android-dart-3.14.11-x86_64.tar.gz')" "each Android digest is the release asset of the default Python"
t_assert_contains "${_out}" "('flet-dev/dart-bridge', 'v1.12.0', 'libdart_bridge-android-armeabi-v7a-py3.14.so')" "the dart bridge digests come from the bridge version the manifest names"
t_assert_contains "${_out}" "('astral-sh/python-build-standalone', '20261030', 'cpython-3.14.11+20261030-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz')" "the host CPython is the standalone release the manifest names"
t_assert_contains "${_out}" "report ('20261101', {})" "a report run downloads no manifest and no digest"
t_assert_contains "${_out}" "bump 20261101 ${_d}" "--write takes the new date and the host CPython digest"
t_assert_contains "${_out}" "same ('20261101', {})" "an unmoved release date drags nothing"
t_assert_contains "${_out}" "raised python-build 20261101 lists no Android ABI ['arm64-v8a', 'armeabi-v7a'] for Python 3.14" "a manifest missing a shipped ABI refuses"
t_assert_contains "${_out}" "raised flet-cli 1.2.0 has 0 py3-none-any wheels, not one" "a flet-cli release without its wheel refuses"

t_case "PLAYWRIGHT_FIREFOX_REVISION is Firefox in the playwright wheel's browsers.json, both Linux zips hashed from the CDN (offline, CON305)"
_out="$(_bv_offline <<'PY'
import io, json, zipfile
buf = io.BytesIO()
with zipfile.ZipFile(buf, "w") as z:
    z.writestr("playwright/driver/package/browsers.json", json.dumps({"browsers": [{"name": "chromium", "revision": "1200"}, {"name": "firefox", "revision": "1600"}]}))
wheel = buf.getvalue()
env = {"PY_PLAYWRIGHT_VERSION": "1.66.0"}
bv.read_env = lambda: env
bv.http_json = lambda url: {"urls": [{"filename": "playwright-1.66.0-py3-none-manylinux1_x86_64.whl", "url": "https://files.example/pw.whl"}]}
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

t_case "WINDOWS_LTSC reports MCR's newest ltsc<year> tag and moves only with --approve, with WINDOWS_BASE_DIGEST (offline)"
_out="$(_bv_offline <<'PY'
bv.http_json = lambda url: {"tags": ["ltsc2019", "ltsc2022-KB5005039", "ltsc2028", "ltsc2028-amd64", "ltsc2025"]}
bv.mcr_manifest_digest = lambda repo, tag: f"sha256:{repo}:{tag}"
print("held", bv.spec_windows_ltsc("2025"))
bv.approved = lambda key: key == "WINDOWS_LTSC"
print("approved", bv.spec_windows_ltsc("2025"))
PY
)"
t_assert_contains "${_out}" "note: MCR serves ltsc2028; --approve WINDOWS_LTSC moves it" "the report names the newer LTSC"
t_assert_contains "${_out}" "held ('2025', {})" "without --approve the pin stays, so --write-all cannot move it"
t_assert_contains "${_out}" "approved ('2028', {'WINDOWS_BASE_DIGEST': 'sha256:windows/servercore:ltsc2028'})" "--approve moves it with the new tag's digest"

t_summary
