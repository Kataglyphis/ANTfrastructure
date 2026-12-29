#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""flet CLI on the image's Flutter, JDK, SDK packages and warm caches. See docs/consumer-image-contract.md#flet-builds-android-apks-offline"""

import json
import os
import sys
from pathlib import Path
from typing import Any

import flet.version  # ty: ignore[import-not-found]
from flet_cli.commands import build_base  # ty: ignore[import-not-found]
from flet_cli.utils import android_sdk  # ty: ignore[import-not-found]


def apply(config: dict[str, str]) -> None:
    """Flet pins a Flutter minor and API 35 exactly; the image ships its own, so each check names those."""
    flet.version.flutter_version = config["flutter_version"]
    android_sdk.MINIMAL_PACKAGES[:] = [
        "platform-tools",
        f"platforms;android-{config['compile_sdk']}",
        f"build-tools;{config['build_tools']}",
    ]
    wheels = config.get("wheelhouse", "")
    if wheels and os.path.isdir(wheels):
        # serious_python's pip finds the warm build's Android wheels here when PyPI is out of reach.
        os.environ.setdefault("PIP_FIND_LINKS", wheels)
    # Our own Python for Android, its manifest row, and the Python that packs the app: Flet publishes none for this version.
    for name, key in (("SERIOUS_PYTHON_BUILD_DIST", "python_dist"), ("SERIOUS_PYTHON_DART_BRIDGE_DIST", "bridge_dist"),
                      ("FLET_PYTHON_BUILD_MANIFEST", "python_manifest"), ("SERIOUS_PYTHON_HOST_PYTHON", "host_python")):
        if os.path.exists(config.get(key, "")):
            os.environ.setdefault(name, config[key])


_run = build_base.BaseBuildCommand.run


def offline_first_run(self: Any, args: list[Any], cwd: Any, env: dict[str, str] | None = None,
                      capture_output: bool = True) -> Any:
    """`dart run` and `flutter build` resolve the shell's packages online; a cache-only resolve first makes a warm cache enough."""
    command = [str(arg) for arg in args]
    if "serious_python:main" in command or command[:2] == [str(self.flutter_exe), "build"]:
        _run(self, [self.flutter_exe, "pub", "get", "--offline"], cwd, env, capture_output)
    return _run(self, args, cwd, env, capture_output)


def main() -> None:
    config_path = os.environ.get("FLET_BUILD_CONFIG") or str(Path(__file__).with_name("flet-build.json"))
    with open(config_path, encoding="utf-8") as f:
        apply(json.load(f))
    build_base.BaseBuildCommand.run = offline_first_run
    from flet_cli.cli import main as flet_main  # ty: ignore[import-not-found]

    sys.argv[0] = "flet"
    flet_main()


if __name__ == "__main__":
    main()
