# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""Run trusted GPU checks and clean up their Windows process tree after a timeout or Ctrl+C."""

import os
import subprocess
from pathlib import Path


def run_process(
    command: str | list[str],
    *,
    timeout: float,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
) -> None:
    process = subprocess.Popen(command, cwd=cwd, env=env)
    try:
        status = process.wait(timeout=timeout)
    except (subprocess.TimeoutExpired, KeyboardInterrupt) as error:
        cleanup_failed = False
        # Ctrl+C reaches the process as well, and it may be gone by now.
        if os.name == "nt" and process.poll() is None:
            taskkill = Path(os.environ["SystemRoot"]) / "System32/taskkill.exe"
            try:
                subprocess.run(
                    [str(taskkill), "/PID", str(process.pid), "/T", "/F"],
                    check=True,
                    timeout=30,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
            except (OSError, subprocess.SubprocessError):
                cleanup_failed = True
        if process.poll() is None:
            process.kill()
        process.wait(timeout=30)
        if cleanup_failed:
            raise RuntimeError(
                "the process tree of the stopped GPU check could not be fully terminated"
            ) from error
        raise
    if status:
        raise subprocess.CalledProcessError(status, command)
