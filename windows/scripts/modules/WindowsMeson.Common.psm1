#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# Read-PeLayout is shared so this merge leaf keeps one PE parser; see docs/windows-build-resources.md under The Windows cache, tier by tier.

Import-Module (Join-Path $PSScriptRoot 'WindowsTargetArch.Common.psm1') -ErrorAction Stop

Set-StrictMode -Version Latest

# rust_ld: for an -msvc target meson takes the linker of a bare cl it finds itself, which is link.exe.
function Format-MesonWindowsBinaries {
    param([Parameter(Mandatory)][string]$C, [Parameter(Mandatory)][string]$Cpp, [string[]]$ExtraLine = @())
    (@('[binaries]', "c = [$C]", "cpp = [$Cpp]", "ar = 'llvm-lib'", "rust_ld = 'lld-link'", "strip = 'llvm-strip'",
        "windres = 'llvm-rc'", "pkg-config = 'pkg-config'", "cmake = 'cmake'") + $ExtraLine) -join "`n"
}

Export-ModuleMember -Function Format-MesonWindowsBinaries

# The site-count throws are load-bearing: see docs/failure-modes.md § meson cross
function Invoke-MesonBuildSubprojectPatch {
    param(
        [Parameter(Mandatory)]
        [string]$InterpreterPath
    )
    if (-not (Test-Path $InterpreterPath -PathType Leaf)) { throw "Invoke-MesonBuildSubprojectPatch: $InterpreterPath not found" }
    $text = [System.IO.File]::ReadAllText($InterpreterPath)
    $applied = @()

    # (2) failed build-only subprojects must be recorded under THEIR machine.
    $markerKey = '[kataglyphis meson build-subproject machine-key fix]'
    if ($text -notmatch [regex]::Escape($markerKey)) {
        # [ \t], not \s: a trailing `\s*$` swallows the blank line after a site.
        $rxKey = '(?m)^([ \t]+return self\.disabled_subproject\(subp_name, exception=e)\)[ \t]*$'
        $hits = [regex]::Matches($text, $rxKey).Count
        if ($hits -ne 2) { throw "Invoke-MesonBuildSubprojectPatch: expected exactly 2 'disabled_subproject(subp_name, exception=e)' sites in $InterpreterPath, found $hits -- meson layout changed; the cross lane would lose webrtc/nice without this fix" }
        $text = [regex]::Replace($text, $rxKey, ('$1, for_machine=for_machine)  # ' + $markerKey))
        $applied += 'machine-key'
    }

    # (3) configure_file outputs of a build-only subproject go to its prefixed dir.
    $markerCf = '[kataglyphis meson build-subproject configure_file fix]'
    if ($text -notmatch [regex]::Escape($markerCf)) {
        $rxCfPath = '(?m)^(        ofile_rpath = os\.path\.join\()self\.subdir(, build_subdir, output\))[ \t]*$'
        $rxCfFile = '(?m)^(        return mesonlib\.File\.from_built_file\()self\.subdir(, output\))[ \t]*$'
        foreach ($rx in @($rxCfPath, $rxCfFile)) {
            $n = [regex]::Matches($text, $rx).Count
            if ($n -ne 1) { throw "Invoke-MesonBuildSubprojectPatch: expected exactly 1 configure_file site for '$rx' in $InterpreterPath, found $n -- meson layout changed" }
        }
        $text = [regex]::Replace($text, $rxCfPath, ('$1self.current_build_project().prefix + self.subdir$2  # ' + $markerCf))
        $text = [regex]::Replace($text, $rxCfFile, ('$1self.current_build_project().prefix + self.subdir$2  # ' + $markerCf))
        $applied += 'configure_file'
    }

    if ($applied.Count -gt 0) {
        [System.IO.File]::WriteAllText($InterpreterPath, $text)
        Write-Host "Patched meson build-subproject fixes ($($applied -join ', ')) ($InterpreterPath)"
    } else {
        Write-Host "meson build-subproject fixes already applied ($InterpreterPath)"
    }
    return $true
}

function Get-MesonLogTail {
    param([AllowEmptyCollection()][string[]]$Lines = @(), [int]$Count = 0)
    $total = @($Lines).Count
    $tailCount = [Math]::Min($Count, $total)
    [string[]]$tail = @()
    if ($tailCount -gt 0) { $tail = @($Lines[($total - $tailCount)..($total - 1)]) }
    return ,$tail
}

# meson-log.txt runs to 800k lines; keep diagnostic lines, sanity-check blocks and the tail, never probe `error:` noise.
function Select-MesonLogExcerpt {
    param(
        [AllowEmptyCollection()]
        [string[]]$Lines = @(),
        [int]$TailLines = 300,
        [int]$MaxDiagnostics = 400,
        [int]$BlockContext = 12
    )
    $diagPattern  = 'ERROR|Exception|required but not found|conflicts with|is buildable: NO|Cannot run cross'
    $blockPattern = 'Sanity check compile stderr:|Sanity check compiler command line:'
    $picked = New-Object 'System.Collections.Generic.List[string]'
    $total = @($Lines).Count
    $keepUntil = -1
    $diagCount = 0
    # -cmatch: case-insensitive `ERROR` would catch every probe's `error:` line.
    for ($i = 0; $i -lt $total; $i++) {
        $line = $Lines[$i]
        $isBlock = $line -cmatch $blockPattern
        $isDiag  = $isBlock -or ($line -cmatch $diagPattern)
        if ($isBlock) { $keepUntil = $i + $BlockContext }
        if ($isDiag) { $diagCount++ }
        if (($isDiag -or $i -le $keepUntil) -and $picked.Count -lt $MaxDiagnostics) {
            $picked.Add(('{0,7}: {1}' -f ($i + 1), $line))
        }
    }
    $tail = Get-MesonLogTail -Lines $Lines -Count $TailLines
    [pscustomobject]@{
        Total           = $total
        DiagnosticTotal = $diagCount
        Diagnostics     = [string[]]@($picked.ToArray())
        Tail            = $tail
    }
}

# Network signatures only in the log's tail, with word boundaries: inlined probe sources mention SSLERRORS too.
function Get-MesonSetupFailureClass {
    param(
        [AllowEmptyCollection()]
        [string[]]$Output = @(),
        [AllowEmptyCollection()]
        [string[]]$LogLines = @(),
        [int]$NetworkTail = 400
    )
    $all = @($Output) + @($LogLines)
    [string[]]$hard = @($all -match 'meson\.build:\d+:\d+: (ERROR|Exception)')
    [string[]]$scan = @($Output) + @(Get-MesonLogTail -Lines $LogLines -Count $NetworkTail)
    [string[]]$network = @($scan -match 'HTTP Error \d+|Failed to download|\bURLError\b|\bSSLError\b|urlopen error|\btimed out\b|connection timeout|actively refused|Temporary failure in name resolution')
    [pscustomobject]@{
        HardError    = $hard
        NetworkError = $network
    }
}

# -Logger replaces the stage script's `log` closure, which cannot follow a function into a module.
function Invoke-WrapDownload {
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$DestinationPath,
        [string]$Description = '',
        [scriptblock]$Logger = $null
    )
    # curl's native UA: see docs/windows-build-invariants.md § freedesktop/videolan GitLab downloads must go through Invoke-WrapDownload
    $emit = { param($m) if ($Logger) { & $Logger $m } else { Write-Host $m } }
    $label = if ($Description) { $Description } else { $Url }
    for ($attempt = 1; $attempt -le 4; $attempt++) {
        # --fail: 4xx/5xx exit non-zero instead of saving the error body.
        $curlOut = & curl.exe --fail --location --silent --show-error --connect-timeout 30 -o $DestinationPath $Url 2>&1
        if ($LASTEXITCODE -eq 0 -and (Test-Path $DestinationPath) -and (Get-Item $DestinationPath).Length -ge 3) {
            $head = [byte[]](Get-Content -Path $DestinationPath -AsByteStream -TotalCount 3)
            $isGzip  = ($head[0] -eq 0x1f -and $head[1] -eq 0x8b)
            $isBzip2 = ($head[0] -eq 0x42 -and $head[1] -eq 0x5a -and $head[2] -eq 0x68)  # 'BZh'
            if ($isGzip -or $isBzip2) { return }
            & $emit "attempt ${attempt}: $label returned non-archive bytes ($($head -join ' ')) - likely an HTML challenge/error page"
        } else {
            & $emit "attempt ${attempt}: curl exit $LASTEXITCODE for $label - $curlOut"
        }
        Remove-Item -Path $DestinationPath -Force -ErrorAction SilentlyContinue
        if ($attempt -lt 4) { Start-Sleep -Seconds (3 * $attempt) }
    }
    throw "download failed after 4 attempts: $label"
}

# Untars the largest inner .tar, unlike Expand-SourceTarball's first; $true when a directory moved onto $Target.
function Expand-SubprojectArchive {
    param(
        [Parameter(Mandatory)][string]$Archive,
        [Parameter(Mandatory)][string]$Target
    )
    $extractDir = Join-Path (Split-Path -Parent $Target) ('_ext_' + (Split-Path -Leaf $Target))
    New-Item -Path $extractDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
    # Exit-checked: a bad archive otherwise surfaces far downstream as a missing meson subproject.
    cmd.exe /c "7z.exe x ""$Archive"" -o""$extractDir"" -y >nul 2>&1"
    if ($LASTEXITCODE -ne 0) { throw "Expand-SubprojectArchive: 7z failed (exit $LASTEXITCODE) on $Archive -- truncated download or not an archive (size $((Get-Item $Archive -ErrorAction SilentlyContinue).Length) bytes)" }
    $tarFile = @(Get-ChildItem -Path $extractDir -Filter '*.tar' | Sort-Object Length -Descending | Select-Object -First 1)
    if ($tarFile) {
        cmd.exe /c "7z.exe x ""$($tarFile[0].FullName)"" -o""$extractDir"" -y >nul 2>&1"
        if ($LASTEXITCODE -ne 0) { throw "Expand-SubprojectArchive: 7z failed (exit $LASTEXITCODE) on the inner tar of $Archive" }
        Remove-Item $tarFile[0].FullName -Force -ErrorAction SilentlyContinue
    }
    $extracted = @(Get-ChildItem -Path $extractDir -Directory)
    $moved = $false
    if ($extracted.Count -ge 1) {
        Move-Item -Path $extracted[0].FullName -Destination $Target -Force
        $moved = $true
    }
    Remove-Item -Path $extractDir -Recurse -Force -ErrorAction SilentlyContinue
    return $moved
}

# One cleanup path covers both the wrap-git archives and the forced libffi archive.
function Invoke-MesonSubprojectArchive {
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$Archive,
        [Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][string]$Description,
        [scriptblock]$Logger
    )
    $result = @{ Extracted = $false; ErrorRecord = $null }
    try {
        Invoke-WrapDownload -Url $Url -DestinationPath $Archive -Description $Description -Logger $Logger
        $result.Extracted = Expand-SubprojectArchive -Archive $Archive -Target $Target
    } catch {
        $result.ErrorRecord = $_
    } finally {
        Remove-Item -Path $Archive -Force -ErrorAction SilentlyContinue
    }
    return [pscustomobject]$result
}

# git clone fails in Windows containers, so wrap-gits become tarballs; returns failures for the caller's fail-closed throw.
function Get-GstLibffiArchiveUrl {
    param([Parameter(Mandatory)][string]$Version)
    return "https://gitlab.freedesktop.org/gstreamer/meson-ports/libffi/-/archive/meson-$Version/libffi-meson-$Version.tar.bz2"
}

function Invoke-GstWrapProvisioning {
    param(
        [Parameter(Mandatory)][string]$SubprojectDir,
        [Parameter(Mandatory)][string]$TempDir,
        # Resolved by the caller, where SourceBuild.PinParity's scanner keys on the file name.
        [Parameter(Mandatory)][string]$LibffiVersion,
        [scriptblock]$Logger = { param($m) Write-Host $m }
    )
    # A local list: script scope here is the module's, which the caller's gate never reads.
    $failures = [System.Collections.Generic.List[string]]::new()
    $say = { param($m) & $Logger $m }

    Get-ChildItem -Path $SubprojectDir -Filter '*.wrap' | ForEach-Object {
        $content = Get-Content $_.FullName -Raw
        $fname = $_.Name
        if ($content -notmatch '^\[wrap-git\]') { return }
        $url = if ($content -match '(?ms)url\s*=\s*(.+?)\r?\n') { $matches[1].Trim() } else { return }
        $rev = if ($content -match '(?ms)revision\s*=\s*(.+?)\r?\n') { $matches[1].Trim() } else { return }
        $dir = if ($content -match '(?ms)directory\s*=\s*(.+?)\r?\n') { $matches[1].Trim() } else { return }
        $target = Join-Path $SubprojectDir $dir
        if (Test-Path $target) { Remove-Item -Path $_.FullName -Force; return }
        # GitLab answers a .git-in-path /-/archive/ URL with HTML, not a tarball.
        $base = $url -replace '\.git$', ''
        $tarballUrl = if ($url -match 'github\.com') { "$base/archive/$rev.tar.gz" }
                      else { "$base/-/archive/$rev/$dir-$rev.tar.bz2" }
        $tmp = Join-Path $TempDir "$dir-$rev.tar"
        $tmpFile = if ($tarballUrl -match '\.bz2$') { "$tmp.bz2" } else { "$tmp.gz" }
        & $say "Pre-extracting $fname..."
        $archive = Invoke-MesonSubprojectArchive -Url $tarballUrl -Archive $tmpFile -Target $target `
            -Description "gst wrap $fname ($rev)" -Logger $Logger
        if ($archive.ErrorRecord) {
            $message = $archive.ErrorRecord.Exception.Message
            $failures.Add("$fname : $message")
            & $say "ERROR: wrap download failed: $fname - $message"
        } elseif ($archive.Extracted) {
            Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue
            & $say "Pre-extracted $fname to $target"
        } else {
            $failures.Add("$fname (downloaded but extraction into $dir failed)")
        }
    }

    $libffiTarget = Join-Path $SubprojectDir 'libffi'
    if (-not (Test-Path $libffiTarget)) {
        & $say 'Force-downloading libffi...'
        $libffiUrl = Get-GstLibffiArchiveUrl -Version $LibffiVersion
        $libffiTmp = Join-Path $TempDir 'libffi.tar.bz2'
        $archive = Invoke-MesonSubprojectArchive -Url $libffiUrl -Archive $libffiTmp -Target $libffiTarget `
            -Description "libffi meson port $LibffiVersion" -Logger $Logger
        if ($archive.ErrorRecord) {
            $message = $archive.ErrorRecord.Exception.Message
            $failures.Add("libffi : $message")
            & $say "ERROR: libffi download failed - $message"
        } elseif ($archive.Extracted) {
            & $say 'Force-pre-extracted libffi'
        } else {
            $failures.Add('libffi (downloaded but extraction failed)')
        }
        Remove-Item -Path (Join-Path $SubprojectDir 'libffi.wrap') -Force -ErrorAction SilentlyContinue
    }

    # Not comma-wrapped: the caller @()-wraps, and nesting would make .Count read 1 even when empty.
    return [string[]]$failures.ToArray()
}

function Read-PeExportData {
    # The first $Count bytes behind a named export, as the loader maps them: a .bss tail reads as zeros, as it does at run time.
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [int]$Count = 16
    )
    $img = [System.IO.File]::ReadAllBytes($Path)
    $dosSignature = [byte[]](0x4D, 0x5A)
    if ($img.Length -lt 0x40 -or -not (Test-BytePrefix -Bytes $img -Signature $dosSignature)) {
        throw "Read-PeExportData: $Path is not a PE image (no MZ header)"
    }
    try {
        $pe = Read-PeLayout -Path $Path -Caller 'Read-PeExportData'
    } catch {
        if ($_.Exception.Message -match ' is not a PE file$') { throw "Read-PeExportData: $Path has no PE signature" }
        throw
    }
    $img = $pe.Bytes
    $u16 = { param($o) [BitConverter]::ToUInt16($img, $o) }
    $u32 = { param($o) [BitConverter]::ToUInt32($img, $o) }
    $exportDirRva = & $u32 $pe.DdOff
    $sections = $pe.Sections
    $toFile = {
        param([uint32]$rva)
        foreach ($s in $sections) {
            if ($rva -ge $s.VA -and $rva -lt $s.VA + [Math]::Max($s.VSize, $s.RawSize)) {
                $delta = $rva - $s.VA
                return [pscustomobject]@{ Offset = [long]($s.Raw + $delta); Raw = ($delta -lt $s.RawSize) }
            }
        }
        throw "Read-PeExportData: RVA 0x$($rva.ToString('X')) of $Path lies in no section"
    }
    if ($exportDirRva -eq 0) { throw "Read-PeExportData: $Path exports nothing" }
    $dir = (& $toFile $exportDirRva).Offset
    $names = (& $toFile (& $u32 ($dir + 32))).Offset
    $ordinals = (& $toFile (& $u32 ($dir + 36))).Offset
    $functions = (& $toFile (& $u32 ($dir + 28))).Offset
    for ($i = 0; $i -lt (& $u32 ($dir + 24)); $i++) {
        $at = (& $toFile (& $u32 ($names + 4 * $i))).Offset
        $end = $at
        while ($img[$end] -ne 0) { $end++ }
        if ([System.Text.Encoding]::ASCII.GetString($img, $at, $end - $at) -cne $Name) { continue }
        $target = & $toFile (& $u32 ($functions + 4 * (& $u16 ($ordinals + 2 * $i))))
        $data = [byte[]]::new($Count)
        if ($target.Raw) { [Array]::Copy($img, $target.Offset, $data, 0, [Math]::Min($Count, $img.Length - $target.Offset)) }
        return ,$data
    }
    throw "Read-PeExportData: $Path does not export $Name"
}

function Assert-LibffiTypeExport {
    # Fails a libffi whose exported ffi_type descriptors are not the ones types.c defines; see docs/windows-builds.md § libffi's type exports.
    param([Parameter(Mandatory)][string]$Path)
    # size_t size, then unsigned short alignment and type; size_t is 8 bytes on both Windows lanes.
    $expected = [ordered]@{ ffi_type_sint32 = @(4, 4, 10); ffi_type_pointer = @(8, 8, 14); ffi_type_void = @(1, 1, 0) }
    $bad = @()
    foreach ($name in $expected.Keys) {
        $raw = Read-PeExportData -Path $Path -Name $name -Count 12
        $got = @([BitConverter]::ToUInt64($raw, 0), [BitConverter]::ToUInt16($raw, 8), [BitConverter]::ToUInt16($raw, 10))
        $want = $expected[$name]
        if ($got[0] -ne $want[0] -or $got[1] -ne $want[1] -or $got[2] -ne $want[2]) {
            $bad += "$name is size=$($got[0]) align=$($got[1]) type=$($got[2]), types.c defines size=$($want[0]) align=$($want[1]) type=$($want[2])"
        }
    }
    if ($bad.Count -gt 0) {
        throw ("libffi $Path exports broken type descriptors: $($bad -join '; '). Every GObject signal with arguments then " +
            'fails ffi_prep_cif and its C handler never runs. The usual cause is a duplicate-symbol link that kept a ' +
            "tentative definition's zeros; see docs/windows-builds.md § libffi's type exports.")
    }
    return "libffi type exports OK in ${Path}: sint32 4/4/10, pointer 8/8/14, void 1/1/0"
}

Export-ModuleMember -Function Invoke-MesonBuildSubprojectPatch, Select-MesonLogExcerpt,
    Get-MesonSetupFailureClass, Invoke-WrapDownload, Expand-SubprojectArchive,
    Invoke-GstWrapProvisioning, Get-GstLibffiArchiveUrl, Read-PeExportData, Assert-LibffiTypeExport
