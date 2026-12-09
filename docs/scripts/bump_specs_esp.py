"""Spec lookups for the esp-rs host tools (espup, espflash) the ESP32 toolchain layer downloads."""
from __future__ import annotations

import bump_versions as bv  # tests patch names on bump_versions; every call reads them through it
from bump_tools import SpecResult


def _esp_rs_release(repo: str, cur: str, assets: tuple[tuple[str, str], ...]) -> SpecResult:
    """Newest esp-rs tag, which keeps its v (the env stores it); each (pin key, asset) digest moves with it."""
    v = bv.gh_latest(repo)
    extras: dict[str, str] = {}
    if v != cur and bv.WRITE_MODE:
        extras = {key: bv.gh_asset_digest(repo, v, asset) for key, asset in assets}
    return v, extras


def spec_espup(cur: str) -> SpecResult:
    """Both host binaries move with the tag: install-esp32-toolchain.sh checks each download."""
    return _esp_rs_release("esp-rs/espup", cur, (
        ("ESPUP_X86_64_SHA256", "espup-x86_64-unknown-linux-gnu"),
        ("ESPUP_AARCH64_SHA256", "espup-aarch64-unknown-linux-gnu"),
    ))


def spec_espflash(cur: str) -> SpecResult:
    """Both host zips move with the tag: install-esp32-toolchain.sh checks each download."""
    return _esp_rs_release("esp-rs/espflash", cur, (
        ("ESPFLASH_X86_64_SHA256", "espflash-x86_64-unknown-linux-gnu.zip"),
        ("ESPFLASH_AARCH64_SHA256", "espflash-aarch64-unknown-linux-gnu.zip"),
    ))
