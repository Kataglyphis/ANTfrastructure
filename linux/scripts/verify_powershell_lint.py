#!/usr/bin/env python3
"""The Windows lane's strict lint and complexity limits over the PowerShell files this branch changes."""
# That lane runs nightly and stops at its first finding, before any of its suites.
import os
import re
import shutil
import subprocess
import sys

from verify_blob_eol import GateError, git, resolve_base

# Invoke-Lint.ps1's own default scope.
SCOPE = ("windows/", "shared/windows/", ".github/actions/")
VERSIONS = "linux/scripts/01-core/versions.env"
# A change to one of these can turn up findings in any script.
RULES = {
    "windows/PSScriptAnalyzerSettings.psd1",
    "windows/scripts/Invoke-CodeComplexity.ps1",
    "windows/scripts/Invoke-Lint.ps1",
    "windows/scripts/modules/WindowsAst.Common.psm1",
    "windows/scripts/modules/WindowsLint.Common.psm1",
}
RUN = """
$ErrorActionPreference = 'Stop'
$files = @($input)
$scope = if ($files) { @{ Path = $files } } else { @{} }
Import-Module ./windows/scripts/modules/WindowsCi.ModuleBootstrap.psm1
$null = Install-PinnedPowerShellModule -Name PSScriptAnalyzer -Version $env:PSSCRIPTANALYZER_PIN
./windows/scripts/Invoke-Lint.ps1 -FailOnAnalyzer @scope
if ($LASTEXITCODE) { exit $LASTEXITCODE }
./windows/scripts/Invoke-CodeComplexity.ps1 -Strict @scope
"""


def changed_scripts(root: str) -> list[str] | None:
    """The changed scripts, or None for all of them when the rules themselves change."""
    base = resolve_base(root, None)
    names = git(root, "diff", "--name-only", "-z", "--no-ext-diff", "--diff-filter=d", base).decode().split("\0")
    if RULES & set(names) or b"PSSCRIPTANALYZER_VERSION" in git(root, "diff", "-U0", "--no-ext-diff", base, "--", VERSIONS):
        return None
    return [n for n in names if n.startswith(SCOPE) and n.endswith((".ps1", ".psm1"))]


def main() -> int:
    root = os.getcwd()
    try:
        files = changed_scripts(root)
    except GateError as exc:
        print(f"verify_powershell_lint.py: {exc}", file=sys.stderr)
        return 2
    if files == []:
        print("no PowerShell script changed")
        return 0
    with open(os.path.join(root, VERSIONS), encoding="utf-8") as pins:
        pin = re.search(r"^PSSCRIPTANALYZER_VERSION=(\S+)$", pins.read(), re.MULTILINE)
    if not pin or not shutil.which("pwsh"):
        print(f"verify_powershell_lint.py: needs pwsh on PATH and PSSCRIPTANALYZER_VERSION in {VERSIONS}", file=sys.stderr)
        return 2
    return subprocess.run(["pwsh", "-NoProfile", "-NonInteractive", "-Command", RUN], cwd=root, text=True, check=False,
                          input="\n".join(files or []), env={**os.environ, "PSSCRIPTANALYZER_PIN": pin[1]}).returncode


if __name__ == "__main__":
    sys.exit(main())
