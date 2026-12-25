"""Takes one function out of a Bash file, with the extractor the shell suites use."""

import shutil
import subprocess
from functools import lru_cache
from pathlib import Path

HARNESS = Path(__file__).resolve().with_name("test-harness.sh")
# A bare name starts the WSL launcher on Windows, which wins over the bash on PATH.
BASH = shutil.which("bash") or "bash"


@lru_cache
def bash_function(file: Path, name: str) -> str:
    """The source of one top-level function; a missing one raises CalledProcessError."""
    return subprocess.run(
        [
            BASH,
            "-c",
            'source "$1"; t_fn_src "$2" "$3"',
            "_",
            str(HARNESS),
            str(file),
            name,
        ],
        stdout=subprocess.PIPE,
        encoding="utf-8",
        timeout=10,
        check=True,
    ).stdout
