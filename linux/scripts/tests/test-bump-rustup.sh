#!/usr/bin/env bash
# bump_tools.py's spec_rustup: a write moves both installer digests with RUSTUP_VERSION, the exe's against its published .sha256. Does not cover the live API or the live download.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

_d64="$(printf 'd%.0s' {1..64})"
_e64="$(printf 'e%.0s' {1..64})"
_exe='https://static.rust-lang.org/rustup/archive/1.30.0/x86_64-pc-windows-msvc/rustup-init.exe'
_sh='https://raw.githubusercontent.com/rust-lang/rustup/1.30.0/rustup-init.sh'

t_case "spec_rustup: a write hashes the tagged rustup-init.sh and the archived Windows exe; a check or an up-to-date pin hashes nothing (offline)"
_out="$(_bv_offline <<PY
hashed = []
bv.gh_latest = lambda repo: "1.30.0"
bv.http_text = lambda url: hashed.append(url) or "${_e64}  rustup-init.exe\n"
bv.sha256_of_url = lambda url: hashed.append(url) or "${_d64}"
bv._stream_digests = lambda url, algs: hashed.append(url) or {a: "${_e64}" for a in algs}
bv.WRITE_MODE = False
print("report", bv.spec_rustup("1.29.3"), hashed)
bv.WRITE_MODE = True
print("bump", bv.spec_rustup("1.29.3"), sorted(hashed))
hashed.clear()
print("same", bv.spec_rustup("1.30.0"), hashed)
PY
)"
t_assert_contains "${_out}" "report ('1.30.0', {}) []" "a check names the newest tag and hashes nothing"
t_assert_contains "${_out}" "bump ('1.30.0', {'RUSTUP_INIT_SHA256': '${_d64}', 'RUSTUP_INIT_WIN_X64_SHA256': '${_e64}'}) ['${_sh}', '${_exe}', '${_exe}.sha256']" \
  "a write moves the Windows exe digest with the version, from the version's archive"
t_assert_contains "${_out}" "same ('1.30.0', {}) []" "an up-to-date pin computes nothing"

t_case "spec_rustup: an archived exe whose bytes differ from its published .sha256 refuses the bump (offline)"
_out="$(_bv_offline <<PY 2>&1
bv.gh_latest = lambda repo: "1.30.0"
bv.http_text = lambda url: "${_e64}  rustup-init.exe\n"
bv.sha256_of_url = lambda url: "${_d64}"
bv._stream_digests = lambda url, algs: {a: "${_d64}" for a in algs}
bv.WRITE_MODE = True
try:
    print("moved", bv.spec_rustup("1.29.3"))
except RuntimeError as exc:
    print("refused", exc)
PY
)"
t_assert_contains "${_out}" "refused ${_exe}: sha256 ${_d64} does not match the published ${_e64}" "a mismatched exe never becomes the pin"

t_summary
