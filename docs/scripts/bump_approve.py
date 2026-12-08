"""The owner's --approve for bump_versions.py: locks a spec keeps until one call lifts them. See docs/dependency-pins-and-lockfiles.md#owner-decided-pins"""
from __future__ import annotations

import argparse

OWNER_DECIDED: dict[str, str] = {
    "NODE_VERSION": "a new Node major",
    "RENOVATE_NODE_VERSION": "a new Node major, beyond the one Renovate declares",
    "PYTHON_VERSION": "a new CPython minor",
    "TEMURIN_JDK_WINDOWS_VERSION": "a new JDK major",
    "WIX_VERSION": "a new WiX major, which is a new licence decision",
    "WIX_UI_EXT_VERSION": "a new WiX major, which is a new licence decision",
    "WIX_FIREWALL_EXT_VERSION": "a new WiX major, which is a new licence decision",
    "WINDOWS_LTSC": "a new Windows Server LTSC, which every Windows build host must run first",
    "CUDA_ARCHITECTURES": "the arch policy, an owner edit of versions.env (the list stays 75;86;87;89;120, owner 2026-12-08)",
}
APPROVED: set[str] = set()


def approved(key: str) -> bool:
    """Whether this call's --approve names key: a lock in OWNER_DECIDED lifted, or a report-tier key written."""
    return key in APPROVED


def selection(args: argparse.Namespace, safe_keys: set[str], report_keys: set[str]) -> tuple[set[str], str]:
    """Records this call's approvals; its --only keys, and the error for a stray approval or an unwritable --only key."""
    only = {k.strip() for k in args.only.split(",") if k.strip()}
    APPROVED.clear()
    APPROVED.update(k.strip() for k in args.approve.split(",") if k.strip())
    stray = APPROVED - set(OWNER_DECIDED) - report_keys
    if stray:
        return only, f"--approve keys neither owner-decided nor report-tier: {', '.join(sorted(stray))}"
    # A report key is selectable only where it is writable, so one key moves without the tier's failures.
    unknown = only - safe_keys - (report_keys if args.write_all else report_keys & APPROVED)
    return only, f"--only keys not in the safe set: {', '.join(sorted(unknown))}" if unknown else ""


def print_owner_decided(env: dict[str, str]) -> None:
    """The report's section of locks, each with the key that lifts it."""
    print("\n-- owner-decided (a spec stays inside its lock unless --approve KEY lifts it for this call) --")
    for key, lifts in OWNER_DECIDED.items():
        state = "APPROVED in this call" if approved(key) else f"--approve {key}: {lifts}"
        print(f"{key:32} {env.get(key, ''):22} {'-':22} {state}")
