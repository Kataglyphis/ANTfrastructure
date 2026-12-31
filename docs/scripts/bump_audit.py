"""Offline audit: every *_SHA256/*_SHA512 pin has a refresh spec, a hold, an exemption or a URL pair."""
from __future__ import annotations

from pathlib import Path

import bump_versions as bv  # tests patch names on bump_versions; every call reads them through it

# SHA pins no spec refreshes, each for a stated reason; a *_URL-paired pin needs no entry (url_paired_sha_keys).
SHA_PAIR_EXEMPT = {
    # Slaved to the DirectML nuget ORT's packages.config names; a mismatch is the signal to re-read its licence.
    "DIRECTML_NUPKG_SHA256",
    # Always-latest bootstrap installer: the hash is re-reviewed by hand on each deliberate update.
    "SCOOP_INSTALLER_SHA256",  # get.scoop.sh
    # Paired with the MANUAL ANDROID_EMULATOR_* pins; sha1 cross-check beside the keys.
    "ANDROID_EMULATOR_SHA256", "ANDROID_EMULATOR_SYSIMG_SHA256",
    # Slaved to the MANUAL LLVM_WINDOWS_VERSION (source tarball, aarch64 release archive), bumped together.
    "LLVM_WINDOWS_SRC_SHA256", "LLVM_WINDOWS_AARCH64_RT_SHA256",
    # Slaved to MIGRAPHX_WINDOWS_COMMIT / ORT_AMDGPU_EP_COMMIT, re-measured by hand.
    "MIGRAPHX_WINDOWS_SOURCE_SHA256", "MIGRAPHX_WINDOWS_ABSEIL_SHA256", "MIGRAPHX_WINDOWS_PROTOBUF_SHA256",
    "MIGRAPHX_WINDOWS_MSGPACK_SHA256", "MIGRAPHX_WINDOWS_SQLITE_SHA256",
    "ORT_AMDGPU_EP_SOURCE_SHA256", "ORT_AMDGPU_EP_FMT_SHA256", "ORT_AMDGPU_EP_GSL_SHA256",
    "ORT_AMDGPU_EP_JSON_SHA256", "ORT_AMDGPU_EP_ZLIB_SHA256", "ORT_AMDGPU_EP_PROTOBUF_SHA256",
    "ORT_AMDGPU_EP_ABSEIL_SHA256", "ORT_AMDGPU_EP_ONNX_SHA256", "ORT_AMDGPU_EP_FLATBUFFERS_SHA256",
    "ORT_AMDGPU_EP_RANGE_V3_SHA256",
    # Slaved to ORT_QNN_EP_VERSION, ORT_TENSORRT_EP_COMMIT, ORT_OPENVINO_EP_VERSION or INTEL_NPU_DRIVER_VERSION: a tarball or its GIT_TAG seeds, re-measured by hand.
    "ORT_QNN_EP_SOURCE_SHA256", "INTEL_NPU_DRIVER_SHA256", *(f"ORT_OPENVINO_EP_{d}_SHA256" for d in ("SOURCE", "GSL", "JSON", "GOOGLETEST")),
    *(f"ORT_TENSORRT_EP_{d}_SHA256" for d in ("SOURCE", "PROTOBUF", "ONNX", "GSL", "FLATBUFFERS")),
    # Slaved to ORT_SPACEMIT_EP_COMMIT, re-measured by hand.
    "ORT_SPACEMIT_EP_SOURCE_SHA256", "ORT_SPACEMIT_EP_KERNEL_SHA256", "SPACEMIT_TOOLCHAIN_SHA256", "SPERT_MIMALLOC_LICENSE_SHA256",
    # Slaved to the Renovate-moved PY_PSUTIL_VERSION; Build-TargetSdistWheel.ps1 stops the arm64 merge until it moves too.
    "PY_PSUTIL_SDIST_SHA256",
}


def url_paired_sha_keys(env: dict[str, str]) -> set[str]:
    """SHA keys whose sibling <name>_URL is their version: no tool moves that URL, so the hand edit moves both."""
    automated = bv.renovate_owned() | {k for k, _, _ in bv.SAFE} | {k for k, _ in bv.REPORT}
    out = set()
    for key in env:
        for suffix in ("_SHA256", "_SHA512"):
            url_key = key.removesuffix(suffix) + "_URL"
            if key.endswith(suffix) and url_key in env and url_key not in automated:
                out.add(key)
    return out


SPEC_MODULES = ("bump_fetch", "bump_tools", "bump_images", "bump_specs_esp", "bump_specs_web", "bump_specs_windows")


def _spec_sources() -> str:
    """The text a spec's key literal may sit in: bump_versions.py and the spec modules beside it."""
    here = Path(bv.__file__)
    texts = [here.read_text(encoding="utf-8")]
    for mod in SPEC_MODULES:
        sibling = here.with_name(f"{mod}.py")
        if sibling.exists():
            texts.append(sibling.read_text(encoding="utf-8"))
    return "\n".join(texts)


def audit_sha_pairs() -> int:
    """Fail when a *_SHA256/*_SHA512 key is neither quoted in a spec module or MANUAL, held, exempt nor URL-paired."""
    env = bv.read_env()
    holds = bv.read_holds()
    url_paired = url_paired_sha_keys(env)
    src = _spec_sources()
    scoop_sha = {key for pin in bv.scoop_pins() for key in pin["sha256"]}
    counts = {"specced": 0, "held": 0, "exempt": 0, "url-paired": 0}
    stray: list[str] = []
    for key in sorted(env):
        if not key.endswith(("_SHA256", "_SHA512")):
            continue
        if key in SHA_PAIR_EXEMPT:
            counts["exempt"] += 1
        elif key in holds:
            counts["held"] += 1
        elif key in url_paired:
            counts["url-paired"] += 1
        elif f'"{key}"' in src or key in scoop_sha:
            counts["specced"] += 1  # a string literal, so a comment naming the key does not count
        else:
            stray.append(key)
    if stray:
        print("SHA pins with NO refresh spec, NO bump:hold, NO allowlist entry")
        print("(their version key can bump while the SHA silently freezes):")
        for key in stray:
            print(f"  {key}")
        print("\nFix: add the pair to the owning bump spec's extras, hold it, or")
        print("allowlist it in SHA_PAIR_EXEMPT (bump_audit.py) WITH a justification.")
        return 1
    print("sha-pair audit: every *_SHA256/*_SHA512 key is refresh-covered, held, or allowlisted.")
    print("  " + ", ".join(f"{n} {label}" for label, n in counts.items()))
    return 0
