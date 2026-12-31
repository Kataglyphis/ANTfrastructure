#!/usr/bin/env bash
# bump_specs_web.py: the pins that upstream couples to a wllama or ExecuTorch release move with it; no network. See docs/dependency-pins-and-lockfiles.md#what-one-call-does-not-move
set -u
# test-deps: docs/scripts/*.py
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

t_case "spec_wllama and spec_executorch: what upstream's own file names moves with the tag, and an unclear file is refused (offline)"
_out="$(_bv_offline <<'PY'
bv.gh_latest = lambda repo, pattern=None: {"ngxson/wllama": "4.2.0", "pytorch/executorch": "v1.8.0"}[repo]
bv.ls_remote_tag_commit = lambda repo, tag: f"{repo.split('/')[1]}@{tag}"
bv.sha256_of_url = lambda url: url.rsplit("/", 1)[1]
bv.gh_asset_digest = lambda repo, tag, asset: f"{repo}/{asset}"
files = {"wllama/wllama@4.2.0/scripts/docker-compose.yml": "        DAWN_TAG=v2026.1\n        EMDAWN_PKG=\"emdawnwebgpu_pkg-$${DAWN_TAG}.zip\"\n",
         "executorch/executorch@v1.8.0/torch_pin.py": 'TORCH_VERSION = "2.17.0"\n'}
bv.http_text = lambda url: files[url.split("/", 4)[4]]
bv.WRITE_MODE = False
print("report", bv.spec_wllama("4.1.0"), bv.spec_executorch("v1.7.0"))
bv.WRITE_MODE = True
print("wllama", bv.spec_wllama("4.1.0"))
print("executorch", bv.spec_executorch("v1.7.0"))
print("same", bv.spec_wllama("4.2.0"), bv.spec_executorch("v1.8.0"))
for text in ("", 'TORCH_VERSION = "2.17.0"\nTORCH_VERSION = "2.18.0"\n'):
    files["executorch/executorch@v1.8.0/torch_pin.py"] = text
    try:
        bv.spec_executorch("v1.7.0")
    except RuntimeError as e:
        print("refused:", e)
PY
)"
t_assert_contains "${_out}" "report ('4.2.0', {}) ('v1.8.0', {})" "a report run downloads nothing"
t_assert_contains "${_out}" "wllama ('4.2.0', {'WLLAMA_COMMIT': 'wllama@4.2.0', 'WLLAMA_NPM_SHA256': 'wllama-4.2.0.tgz', 'EMDAWNWEBGPU_VERSION': 'v2026.1', 'EMDAWNWEBGPU_SHA256': 'google/dawn/emdawnwebgpu_pkg-v2026.1.zip'})"
t_assert_contains "${_out}" "executorch ('v1.8.0', {'EXECUTORCH_COMMIT': 'executorch@v1.8.0', 'EXECUTORCH_TORCH_COMMIT': 'pytorch@v2.17.0'})"
t_assert_contains "${_out}" "same ('4.2.0', {}) ('v1.8.0', {})"
t_assert_contains "${_out}" "torch_pin.py names 0 versions"
t_assert_contains "${_out}" "torch_pin.py names 2 versions"

t_summary
