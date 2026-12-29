#requires -Version 7.0
# The .cmake patchers' only gate (the patch-drift job globs *.patch): see docs/windows-build-invariants.md § Never rewrite upstream sources with a bare string(REPLACE)


Describe 'CMake source patchers guard against silent no-ops (backlog #56)' {

    $repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
    $patchRoot = Join-Path $repoRoot 'windows\scripts\patches'

    # A replace rewriting no upstream source is exempted by an explicit marker, so the exemption is on the record.
    $exemptMarker = 'patch-assert-exempt'

    function Get-CmakePatcher {
        if (-not (Test-Path $patchRoot)) { return , @() }
        return , @(Get-ChildItem $patchRoot -Recurse -Filter '*.cmake' -File)
    }

    It 'finds .cmake patchers to check (guards against a dead scanner)' {
        $files = Get-CmakePatcher
        Assert-True ($files.Count -ge 3) "expected >=3 .cmake patchers under windows/scripts/patches, got $($files.Count)"
    }

    It 'allows no bare string(REPLACE), which says nothing when it matches nothing' {
        $offenders = @()
        foreach ($f in (Get-CmakePatcher)) {
            $lines = Get-Content $f.FullName
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ($lines[$i] -notmatch '^\s*string\s*\(\s*(REGEX\s+)?REPLACE') { continue }
                # Exemption may sit on the same line or in the 3 lines above it.
                $ctxStart = [Math]::Max(0, $i - 3)
                $context = ($lines[$ctxStart..$i] -join "`n")
                if ($context -match [regex]::Escape($exemptMarker)) { continue }
                $offenders += "$($f.Name):$($i + 1)"
            }
        }
        $detail = ($offenders -join ', ')
        Assert-Equal 0 $offenders.Count ("unguarded string(REPLACE) in a source patcher — use a .patch file or Edit-SourceFile -Require, or mark it '$exemptMarker' with a reason: $detail")
    }
}
