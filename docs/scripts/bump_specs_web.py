"""Spec lookups for the browser engines whose upstream names the other versions they build with (wllama, ExecuTorch)."""
from __future__ import annotations

import re

import bump_versions as bv  # tests patch names on bump_versions; every call reads them through it
from bump_tools import SpecResult


def _named(repo: str, commit: str, path: str, pattern: str) -> str:
    """The one version upstream's own file names at that commit."""
    found = set(re.findall(pattern, bv.http_text(f"https://raw.githubusercontent.com/{repo}/{commit}/{path}"), re.MULTILINE))
    if len(found) != 1:
        raise RuntimeError(f"{repo} {path} names {len(found)} versions for {pattern}, expected exactly 1")
    return found.pop()


def spec_wllama(cur: str) -> SpecResult:
    """wllama's tag, with its commit, its npm package and the Dawn bindings its own build takes."""
    v = bv.gh_latest("ngxson/wllama")
    if v == cur or not bv.WRITE_MODE:
        return v, {}
    commit = bv.ls_remote_tag_commit("ngxson/wllama", v)
    dawn = _named("ngxson/wllama", commit, "scripts/docker-compose.yml", r"^\s*DAWN_TAG=(\S+)$")
    return v, {
        "WLLAMA_COMMIT": commit,
        "WLLAMA_NPM_SHA256": bv.sha256_of_url(f"https://registry.npmjs.org/@wllama/wllama/-/wllama-{v}.tgz"),
        "EMDAWNWEBGPU_VERSION": dawn,
        "EMDAWNWEBGPU_SHA256": bv.gh_asset_digest("google/dawn", dawn, f"emdawnwebgpu_pkg-{dawn}.zip"),
    }


def spec_executorch(cur: str) -> SpecResult:
    """ExecuTorch's tag, with its commit and that of the PyTorch release its torch_pin.py names."""
    v = bv.gh_latest("pytorch/executorch")
    if v == cur or not bv.WRITE_MODE:
        return v, {}
    commit = bv.ls_remote_tag_commit("pytorch/executorch", v)
    torch = _named("pytorch/executorch", commit, "torch_pin.py", r'^TORCH_VERSION = "([^"]+)"$')
    return v, {"EXECUTORCH_COMMIT": commit, "EXECUTORCH_TORCH_COMMIT": bv.ls_remote_tag_commit("pytorch/pytorch", f"v{torch}")}
