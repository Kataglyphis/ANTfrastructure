#!/usr/bin/env bash
# A fake emsdk checkout and a stubbed download_file prove the pin checks, the sha256 gate and the offline install; real emsdk, GCS and ORT's build.py are not run.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: windows/scripts/host/scoop-pins.json
ORT_BUILD="${TESTS_DIR}/../03-media/build/onnxruntime/build"
LIB="${ORT_BUILD}/lib/emsdk-pin.sh"
PINS="${TESTS_DIR}/../01-core/versions.env"

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 KATAGLYPHIS_ASSET_MIRROR=off
ROOT="$(t_mktemp -d)" || exit 1
REL=1111111111111111111111111111111111111111

# <dir>: a fake emsdk checkout whose `emsdk` records its argv and environment, needs both archives and may try the network.
_fake_emsdk() {
  local dir="$1"
  mkdir -p "${dir}" || return 1
  git init -q "${dir}" || return 1
  printf '{"releases": {"4.0.23": "%s"}}\n' "${REL}" > "${dir}/emscripten-releases-tags.json"
  printf '{"sdks": [{"version": "releases-%%releases-tag%%", "os": "linux", "uses": ["node-22.16.0-64bit", "releases-%%releases-tag%%-64bit"]}]}\n' \
    > "${dir}/emsdk_manifest.json"
  cat > "${dir}/emsdk" <<'SH'
#!/usr/bin/env bash
printf 'emsdk %s keep=%s proxy=%s\n' "$*" "${EMSDK_KEEP_DOWNLOADS:-}" "${https_proxy:-}" >> "${FAKE_LOG}"
cd "$(dirname "$0")" || exit 1
[ "$1" = install ] || exit 0
if [ "${FAKE_EMSDK_FETCH}" = 1 ]; then
  python3 -I -c 'import urllib.request; urllib.request.urlopen("https://example.invalid/emsdk-own-fetch", timeout=5)' 2>/dev/null || exit 3
fi
for f in downloads/node-v22.16.0-linux-x64.tar.xz "downloads/${FAKE_REL}-wasm-binaries.tar.xz"; do [ -f "$f" ] || exit 4; done
mkdir -p upstream node/22.16.0_64bit
printf 'releases-%s-64bit\n' "${FAKE_REL}" > upstream/.emsdk_version
printf 'node-22.16.0-64bit\n' > node/22.16.0_64bit/.emsdk_version
SH
  chmod +x "${dir}/emsdk"
  t_git_commit "${dir}" || return 1
}

SRC="${ROOT}/upstream bytes"
mkdir -p "${SRC}" "${ROOT}/bin"
printf 'node archive\n' > "${SRC}/node-v22.16.0-linux-x64.tar.xz"
printf 'wasm binaries\n' > "${SRC}/wasm-binaries.tar.xz"
NODE_SHA="$(sha256sum "${SRC}/node-v22.16.0-linux-x64.tar.xz" | cut -d' ' -f1)"
WASM_SHA="$(sha256sum "${SRC}/wasm-binaries.tar.xz" | cut -d' ' -f1)"
printf '#!/bin/sh\nprintf "%%s\\n" "${FAKE_MACHINE:-x86_64}"\n' > "${ROOT}/bin/uname"
for _tool in curl wget; do printf '#!/bin/sh\nexit 97\n' > "${ROOT}/bin/${_tool}"; done
chmod +x "${ROOT}/bin/uname" "${ROOT}/bin/curl" "${ROOT}/bin/wget"

# <function> [VAR=value...]: runs one lib function on a fresh fake checkout, pins from the environment, downloads from SRC.
_run() {
  local fn="$1" dir
  shift
  dir="$(mktemp -d "${ROOT}/case.XXXXXX")/emsdk" || return 1
  _fake_emsdk "${dir}" >/dev/null || return 1
  CASE_DIR="${dir}"
  : > "${ROOT}/log"
  OUT="$(env PATH="${ROOT}/bin:${PATH}" FAKE_LOG="${ROOT}/log" FAKE_REL="${REL}" FAKE_EMSDK_FETCH=0 SRC="${SRC}" \
    ORT_EMSDK_VERSION=4.0.23 ORT_EMSDK_COMMIT="$(git -C "${dir}" rev-parse HEAD)" ORT_EMSDK_RELEASE="${REL}" \
    ORT_EMSDK_NODE_VERSION=22.16.0 ORT_EMSDK_NODE_LINUX_X64_SHA256="${NODE_SHA}" \
    ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256="${WASM_SHA}" "$@" \
    bash -c 'source "$1/downloads.sh"; source "$2"
download_file() { printf "fetch %s\n" "$1" >> "${FAKE_LOG}"; cp "${SRC}/${1##*/}" "$2"; }
"$3" "$4"' _ "${TESTS_DIR}/../01-core" "${LIB}" "${fn}" "${dir}" 2>&1)"
  RC=$?
  LOG="$(cat "${ROOT}/log")"
}

t_case "versions.env pins emsdk by full commit and each archive by sha256"
for _pin in 'ORT_EMSDK_VERSION ^[0-9]+\.[0-9]+\.[0-9]+$' 'ORT_EMSDK_COMMIT ^[0-9a-f]{40}$' 'ORT_EMSDK_RELEASE ^[0-9a-f]{40}$' \
  'ORT_EMSDK_NODE_VERSION ^[0-9]+\.[0-9]+\.[0-9]+$' 'ORT_EMSDK_NODE_LINUX_X64_SHA256 ^[0-9a-f]{64}$' \
  'ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256 ^[0-9a-f]{64}$' 'ORT_EMSDK_WASM_BINARIES_LINUX_ARM64_SHA256 ^[0-9a-f]{64}$' \
  'ORT_EMSDK_LLVM_COMMIT ^[0-9a-f]{40}$' 'ORT_EMSDK_BINARYEN_COMMIT ^[0-9a-f]{40}$'; do
  t_assert_grep "${PINS}" "^${_pin%% *}=${_pin#* ^}"
done

t_case "the fetch and WASM steps reach emsdk only through the verified installer"
t_assert_grep "${ORT_BUILD}/20-fetch.sh" '^ort_emsdk_install "\$\{EMSDK_DIR\}" \|\| err '
t_assert_no_grep "${ORT_BUILD}/20-fetch.sh" '\./emsdk |emsdk_version\.txt'
t_assert_no_grep "${LIB}" '(^|[^_])(curl|wget|download_file) '
t_assert_grep "${ORT_BUILD}/40-build-wasm.sh" '"--emsdk_version" "\$\{ORT_EMSDK_VERSION\}"'
_ready_line="$(grep -n -e '^ort_emsdk_ready ' "${ORT_BUILD}/40-build-wasm.sh" | cut -d: -f1)"
_build_line="$(grep -n -e '^"\${BUILD_SH}"' "${ORT_BUILD}/40-build-wasm.sh" | head -n 1 | cut -d: -f1)"
t_assert_ok test "${_ready_line:-999999}" -lt "${_build_line:-0}"

t_case "install: both archives verified first, then emsdk installs offline and the archives leave the layer"
_run ort_emsdk_install
t_assert_eq 0 "${RC}" "${OUT}"
t_assert_contains "${LOG}" "fetch https://storage.googleapis.com/webassembly/emscripten-releases-builds/deps/node-v22.16.0-linux-x64.tar.xz"
t_assert_contains "${LOG}" "fetch https://storage.googleapis.com/webassembly/emscripten-releases-builds/linux/${REL}/wasm-binaries.tar.xz"
t_assert_contains "${LOG}" "emsdk install 4.0.23 keep=1 proxy=http://127.0.0.1:9"
t_assert_contains "${LOG}" "emsdk activate 4.0.23 keep=1 proxy=http://127.0.0.1:9"
t_assert_eq "" "$(find "${CASE_DIR}/downloads" -type f)" "the verified archives are deleted after the install"

t_case "install: a tampered archive fails its sha256 before emsdk runs"
_run ort_emsdk_install ORT_EMSDK_NODE_LINUX_X64_SHA256="$(printf '0%.0s' {1..64})"
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "Checksum verification FAILED"
t_assert_eq 0 "$(printf '%s\n' "${LOG}" | grep -c -e '^emsdk ' || true)" "emsdk never ran"

t_case "install: a malformed checksum pin refuses before any fetch"
_run ort_emsdk_install ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256=unpinned
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256='unpinned' is not a sha256"
t_assert_eq "" "${LOG}" "nothing was fetched"

t_case "install: a submodule at another commit refuses before any fetch"
_run ort_emsdk_install ORT_EMSDK_COMMIT="$(printf 'a%.0s' {1..40})"
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "not the pinned $(printf 'a%.0s' {1..40})"
t_assert_eq "" "${LOG}" "nothing was fetched"

t_case "install: an emsdk that maps the version to another release refuses before any fetch"
_run ort_emsdk_install ORT_EMSDK_RELEASE="$(printf 'b%.0s' {1..40})"
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "emsdk maps 4.0.23 to ${REL}, not the pinned"
t_assert_eq "" "${LOG}" "nothing was fetched"

t_case "install: an emsdk that installs another node refuses before any fetch"
_run ort_emsdk_install ORT_EMSDK_NODE_VERSION=24.7.0
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "not node-24.7.0-64bit"
t_assert_eq "" "${LOG}" "nothing was fetched"

t_case "install: emsdk's own download attempt hits the refused proxy and fails loudly"
_run ort_emsdk_install FAKE_EMSDK_FETCH=1
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "failed offline from the verified archives"

t_case "install: a host with no pinned archives refuses before any fetch"
_run ort_emsdk_install FAKE_MACHINE=aarch64
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "no pinned emsdk archives for aarch64"
t_assert_eq "" "${LOG}" "nothing was fetched"

t_case "ready: a checkout the fetch step never installed is refused"
_run ort_emsdk_ready
t_assert_eq 1 "${RC}" "${OUT}"
t_assert_contains "${OUT}" "upstream holds nothing, not releases-${REL}-64bit"

t_case "ORT_EMSDK_VERSION is build.py's --emsdk_version at the release tag; the submodule commit, release, node, cross-checked SHA256s and source commits follow it"
_out="$(python3 - "${TESTS_DIR}/../../../docs/scripts" <<'PY'
import base64
import importlib
import sys

sys.path.insert(0, sys.argv[1])
bv = importlib.import_module("bump_versions")
bv.read_env = lambda: {"ONNXRUNTIME_VERSION": "v1.32.0"}
args = 'parser.add_argument("--emsdk_version", default="4.0.24", help="x")'
sha_c = "c" * 40
deps = "vars = {\n  'binaryen_revision': '" + "b" * 40 + "',\n  'emscripten_revision': '" + "e" * 40 + "',\n  'llvm_project_revision': '" + "a" * 40 + "',\n}\n"
fetched, hashed = [], []
def http_text(url):
    fetched.append(url)
    if url.endswith("SHASUMS256.txt"):
        return "9" * 64 + "  node-v22.17.0-linux-x64.tar.xz\n"
    if "/emscripten-releases/+/" + "r" * 40 + "/DEPS" in url:
        return base64.b64encode(deps.encode()).decode()
    return args
def http_json(url):
    fetched.append(url)
    if "contents/cmake/external/emsdk" in url:
        return {"sha": sha_c}
    if url.endswith("emscripten-releases-tags.json"):
        return {"releases": {"4.0.24": "r" * 40}}
    if url.endswith("emsdk_manifest.json"):
        return {"sdks": [{"version": "releases-%releases-tag%", "os": "linux", "uses": ["node-22.17.0-64bit", "releases-%releases-tag%-64bit"]}]}
    return {"md5Hash": base64.b64encode(bytes.fromhex("ab" * 16)).decode()}
bv.http_text, bv.http_json = http_text, http_json
bv.ls_remote_tag_commit = lambda repo, tag: sha_c
bv.sha256_of_url_checked = lambda *a: hashed.append(a) or "6" * 64
bv.WRITE_MODE = False
print("emsdk report", bv.spec_ort_emsdk("4.0.23"))
bv.WRITE_MODE = True
print("emsdk same", bv.spec_ort_emsdk("4.0.24"))
print("emsdk bump", bv.spec_ort_emsdk("4.0.23"))
print("hashed", hashed)
print("fetched", fetched[0])
deps = deps.replace("binaryen_revision", "binaryen_url")
try:
    bv.spec_ort_emsdk("4.0.23")
except RuntimeError as e:
    print("raised", e)
bv.ls_remote_tag_commit = lambda repo, tag: "d" * 40
try:
    bv.spec_ort_emsdk("4.0.23")
except RuntimeError as e:
    print("raised", e)
args = "no default here"
try:
    bv.spec_ort_emsdk("4.0.23")
except RuntimeError as e:
    print("raised", e)
PY
)"
_6_64="$(printf '6%.0s' {1..64})"; _c40="$(printf 'c%.0s' {1..40})"; _r40="$(printf 'r%.0s' {1..40})"
t_assert_contains "${_out}" "emsdk report ('4.0.24', {})" "a report run names the version and hashes nothing"
t_assert_contains "${_out}" "emsdk same ('4.0.24', {})" "an unmoved version drags no pin"
t_assert_contains "${_out}" "emsdk bump ('4.0.24', {'ORT_EMSDK_COMMIT': '${_c40}', 'ORT_EMSDK_RELEASE': '${_r40}', 'ORT_EMSDK_NODE_VERSION': '22.17.0', 'ORT_EMSDK_NODE_LINUX_X64_SHA256': '${_6_64}', 'ORT_EMSDK_WASM_BINARIES_LINUX_X64_SHA256': '${_6_64}', 'ORT_EMSDK_WASM_BINARIES_LINUX_ARM64_SHA256': '${_6_64}', 'ORT_EMSDK_LLVM_COMMIT': '$(printf 'a%.0s' {1..40})', 'ORT_EMSDK_BINARYEN_COMMIT': '$(printf 'b%.0s' {1..40})'})" \
  "--write moves the commit, release, node, every SHA256 and both source commits together"
t_assert_contains "${_out}" "('https://storage.googleapis.com/webassembly/emscripten-releases-builds/deps/node-v22.17.0-linux-x64.tar.xz', 'sha256', '$(printf '9%.0s' {1..64})')" "node is checked against nodejs.org's SHASUMS256"
t_assert_contains "${_out}" "('https://storage.googleapis.com/webassembly/emscripten-releases-builds/linux/${_r40}/wasm-binaries.tar.xz', 'md5', '$(printf 'ab%.0s' {1..16})')" "the release binaries are checked against the md5 GCS publishes"
t_assert_contains "${_out}" "linux/${_r40}/wasm-binaries-arm64.tar.xz', 'md5'" "arm64's archive too"
t_assert_contains "${_out}" "raised emscripten-releases ${_r40}'s DEPS names no llvm_project and binaryen revision" "a release without its source commits refuses"
t_assert_contains "${_out}" "fetched https://raw.githubusercontent.com/microsoft/onnxruntime/v1.32.0/tools/ci_build/build_args.py" "the version is read from ORT's build_args.py at the release tag"
t_assert_contains "${_out}" "raised ORT v1.32.0's emsdk submodule ${_c40} is not emsdk's tag 4.0.24" "a submodule that is not the tag's commit refuses"
t_assert_contains "${_out}" "raised ORT's tools/ci_build/build_args.py names no --emsdk_version default" "a build_args.py without the default refuses"

t_summary
