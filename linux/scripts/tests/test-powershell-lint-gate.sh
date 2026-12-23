#!/usr/bin/env bash
# verify_powershell_lint.py in throwaway repositories, whose lint and complexity scripts only print what they were asked to grade.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless "the gate's PowerShell half" command -v pwsh
GATE="$(cd "${TESTS_DIR}/.." && pwd)/verify_powershell_lint.py"
W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT
cd "${W}" || exit 1

git init -q -b develop .
mkdir -p windows/scripts/modules linux/scripts/01-core docs
printf 'PSSCRIPTANALYZER_VERSION=1.2.3\nOTHER=1\n' > linux/scripts/01-core/versions.env
cat > windows/scripts/modules/WindowsCi.ModuleBootstrap.psm1 <<'STUB'
function Install-PinnedPowerShellModule { param($Name, $Version) Write-Host "pinned $Name $Version" }
STUB
cat > windows/scripts/Invoke-Lint.ps1 <<'STUB'
param([switch]$FailOnAnalyzer, [string[]]$Path)
Write-Host "lint strict=$FailOnAnalyzer files=$($Path.Count): $($Path -join ' ')"
exit [int]$env:LINT_RC
STUB
cat > windows/scripts/Invoke-CodeComplexity.ps1 <<'STUB'
param([switch]$Strict, [string[]]$Path)
Write-Host "complexity strict=$Strict files=$($Path.Count)"
if ($env:COMPLEX) { throw 'too complex' }
STUB
for name in windows/kept windows/gone windows/edited docs/outside; do echo '$null = 1' > "${name}.ps1"; done
t_git_commit "${W}" >/dev/null
git update-ref refs/remotes/origin/develop HEAD
git checkout -q -b work
_gate() { python3 "${GATE}"; }

t_case "a branch without a PowerShell change starts no PowerShell"
echo text > notes.txt
t_git_commit "${W}" >/dev/null
t_assert_eq "no PowerShell script changed" "$(t_out _gate)"

t_case "exactly the changed scripts of the Windows lane's scope are graded, uncommitted edits included, by the pinned analyzer"
echo '$null = 2' > windows/new.psm1
echo '$null = 2' > docs/outside.ps1
git rm -q windows/gone.ps1
t_git_commit "${W}" >/dev/null
echo '$null = 2' > windows/edited.ps1
t_assert_eq "pinned PSScriptAnalyzer 1.2.3
lint strict=True files=2: windows/edited.ps1 windows/new.psm1
complexity strict=True files=2" "$(t_out _gate)"

t_case "a finding of either check fails the gate, and the lint's own exit code passes through"
t_assert_eq 0 "$(t_rc _gate)"
t_assert_eq 2 "$(LINT_RC=2 t_rc _gate)"
t_assert_eq 1 "$(COMPLEX=1 t_rc _gate)"

t_case "a change to the rules or to the analyzer's pin grades every script"
sed -i 's/1\.2\.3/1.3.0/' linux/scripts/01-core/versions.env
t_assert_contains "$(t_out _gate)" "lint strict=True files=0"
git checkout -q -- linux/scripts/01-core/versions.env
echo '# rule' >> windows/scripts/Invoke-Lint.ps1
t_assert_contains "$(t_out _gate)" "lint strict=True files=0"

t_case "a clone with nothing to compare against is an error, not a pass"
git update-ref -d refs/remotes/origin/develop
git checkout -q --orphan alone
t_git_commit "${W}" >/dev/null
t_assert_eq 2 "$(t_rc _gate)"

t_summary
