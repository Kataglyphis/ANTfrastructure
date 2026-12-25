#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Covers modules\WindowsDataLock.Common.psm1. The fetcher's own suite is linux/scripts/tests/test-fetch-data-lock.sh.

Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsDataLock.Common.psm1') -Force

Describe 'WindowsDataLock.Common' {

    Invoke-InTestDir -Prefix 'datalock-' -Body { param($root)
    $lock = Join-Path $root 'models.lock'
    $sha = 'a' * 64
    $write = { param([string[]]$Name) [IO.File]::WriteAllLines($lock, [string[]]@('# sha256 file url', '') + @($Name | ForEach-Object { "$sha  $_  https://example.invalid/$_" })) }

    It 'lists every pinned file in the lock''s order, without comments and blank lines (mutation)' {
        [IO.File]::WriteAllText($lock, "# $sha retired.onnx https://example.invalid/r`r`n`r`n  $($sha.ToUpper())`tb.onnx  https://example.invalid/b`n   # note`n$sha a.NOTICE https://example.invalid/a")
        Assert-Equal 'b.onnx a.NOTICE' (@(Get-DataLockFile -Lock $lock) -join ' ')
    }

    It 'returns the one file with a suffix, and throws for none and for two (mutation)' {
        & $write 'x.LICENSE', 'x.onnx', 'x.NOTICE'
        Assert-Equal 'x.onnx' (Get-DataLockFile -Lock $lock -Suffix '.onnx')
        Assert-Throws { Get-DataLockFile -Lock $lock -Suffix '.ONNX' } -MessagePattern 'models\.lock pins 0 file\(s\) ending in \.ONNX, not one'
        & $write 'x.onnx', 'y.onnx'
        Assert-Throws { Get-DataLockFile -Lock $lock -Suffix '.onnx' } -MessagePattern 'pins 2 file\(s\) ending in \.onnx, not one'
    }

    It 'takes the first of several on request, with the files that belong to it (mutation)' {
        & $write 'x.NOTICE', 'y.onnx', 'y.NOTICE', 'x.onnx', 'y.LICENSE'
        Assert-Equal 'y.onnx y.LICENSE y.NOTICE' (@(Get-DataLockFile -Lock $lock -Suffix '.onnx' -First -Companion '.LICENSE', '.NOTICE') -join ' ')
        Assert-Throws { Get-DataLockFile -Lock $lock -Suffix '.gguf' -First } -MessagePattern 'pins 0 file\(s\)'
        & $write 'x.onnx', 'x.license'
        Assert-Throws { Get-DataLockFile -Lock $lock -Suffix '.onnx' -Companion '.LICENSE' } -MessagePattern 'pins x\.onnx without x\.LICENSE'
        & $write 'x.onnx', 'y.LICENSE', 'y.NOTICE'
        Assert-Throws { Get-DataLockFile -Lock $lock -Suffix '.onnx' -Companion '.LICENSE', '.NOTICE' } -MessagePattern 'pins x\.onnx without x\.LICENSE, x\.NOTICE'
    }

    It 'refuses a choice without a suffix, which would silently return every file (mutation)' {
        & $write 'x.onnx', 'x.LICENSE'
        Assert-Throws { Get-DataLockFile -Lock $lock -First } -MessagePattern 'need -Suffix'
        Assert-Throws { Get-DataLockFile -Lock $lock -Companion '.LICENSE' } -MessagePattern 'need -Suffix'
    }

    It 'throws for a missing lock and for one that pins nothing (mutation)' {
        Assert-Throws { Get-DataLockFile -Lock (Join-Path $root 'absent.lock') } -MessagePattern 'absent\.lock'
        [IO.File]::WriteAllText($lock, "# only a comment`n")
        Assert-Throws { Get-DataLockFile -Lock $lock } -MessagePattern 'models\.lock pins no file'
    }

    It 'refuses the rows that the hub''s fetcher refuses, naming the line (mutation)' {
        $fetcher = Join-Path (Get-RepoRoot) 'linux/scripts/lib/fetch-data-lock.py'
        $python = Get-TestPython
        $rows = [ordered]@{
            "$sha x.onnx" = "expected 'sha256 file url'"
            "$sha x.onnx https://example.invalid/x more" = "expected 'sha256 file url'"
            'abc123 x.onnx https://example.invalid/x' = "'abc123' is no sha256"
            "$sha ../x.onnx https://example.invalid/x" = "'\.\./x\.onnx' is not a plain file name"
            "$sha .. https://example.invalid/x" = "'\.\.' is not a plain file name"
            "$sha y.onnx https://example.invalid/2" = 'a second line for y\.onnx'
        }
        foreach ($row in $rows.Keys) {
            [IO.File]::WriteAllText($lock, "$sha y.onnx https://example.invalid/y`n$row`n")
            Assert-Throws { Get-DataLockFile -Lock $lock } -MessagePattern "models\.lock:2: $($rows[$row])" $row
            $said = & $python -I $fetcher --lock $lock --dest $root --cache $root 2>&1 | Out-String
            Assert-Equal 1 $LASTEXITCODE "the fetcher takes the row: $row"
            Assert-Match "models\.lock:2: $($rows[$row])" $said
        }
    }

    }
}
