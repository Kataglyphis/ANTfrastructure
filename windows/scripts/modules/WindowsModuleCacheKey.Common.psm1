#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# The sccache cache-key suffix for C++ module interfaces (CON336): the same rule as linux/scripts/01-core/sccache-module-buster.sh.

function Get-ModuleInterfaceFile {
    # A filter on the relative path: build* trees are generated, so their interfaces do not count.
    param([Parameter(Mandatory)][string]$Directory)
    $root = (Resolve-Path -LiteralPath $Directory).Path.TrimEnd('\', '/')
    foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.ixx') {
        $parts = [IO.Path]::GetRelativePath($root, $file.FullName) -split '[\\/]'
        if ($parts | Where-Object { $_ -eq '.git' -or $_ -like 'build*' }) { continue }
        $file
    }
}

function Get-ModuleInterfaceBuster {
    # A SHA-256 over the sorted relative paths and contents of the root's module interfaces; no interfaces give the hash of nothing.
    param([Parameter(Mandatory)][string]$SourceRoot)
    $root = (Resolve-Path -LiteralPath $SourceRoot).Path.TrimEnd('\', '/')
    $entries = [Collections.Generic.List[string]]::new()
    foreach ($file in Get-ModuleInterfaceFile -Directory $root) {
        $relative = [IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/')
        $entries.Add(('{0}  {1}' -f (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant(), $relative))
    }
    $entries.Sort([StringComparer]::Ordinal)
    $text = [string]::Join("`n", $entries) + $(if ($entries.Count -gt 0) { "`n" } else { '' })
    $bytes = [Text.Encoding]::UTF8.GetBytes($text)
    return ([Security.Cryptography.SHA256]::HashData($bytes) | ForEach-Object { $_.ToString('x2') }) -join ''
}

Export-ModuleMember -Function Get-ModuleInterfaceBuster
