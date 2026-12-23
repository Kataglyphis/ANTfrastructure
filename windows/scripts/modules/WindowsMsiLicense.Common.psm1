#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Maps a unique MSI File-table name to its cabinet identifier; it does not discover dependency obligations.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1') -DisableNameChecking -ErrorAction Stop

function Clear-MsiLicenseComReference {
    param($Object)
    if ($null -ne $Object -and [Runtime.InteropServices.Marshal]::IsComObject($Object)) {
        $null = [Runtime.InteropServices.Marshal]::FinalReleaseComObject($Object)
    }
}

function Invoke-WithMsiLicenseDatabase {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][int]$Mode, [Parameter(Mandatory)][scriptblock]$Body,
        [object[]]$ArgumentList = @())
    $installer = $null; $database = $null
    $resolved = if ($Mode -eq 0) { (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath } else { $Path }
    try {
        $installer = New-Object -ComObject WindowsInstaller.Installer -ErrorAction Stop
        $database = $installer.OpenDatabase($resolved, $Mode)
        & $Body $database @ArgumentList
    } finally {
        try { Clear-MsiLicenseComReference $database }
        finally { Clear-MsiLicenseComReference $installer }
    }
}

function Invoke-MsiLicenseQuery {
    param($Database, [string]$Sql, [scriptblock]$ReadRecord)
    $view = $null; $record = $null
    try {
        $view = $Database.OpenView($Sql)
        $null = $view.Execute()
        while ($null -ne ($record = $view.Fetch())) {
            try { & $ReadRecord $record }
            finally { Clear-MsiLicenseComReference $record; $record = $null }
        }
    } finally {
        try { if ($null -ne $view) { $null = $view.Close() } }
        finally { try { Clear-MsiLicenseComReference $record } finally { Clear-MsiLicenseComReference $view } }
    }
}

# The rows of an exported table as objects; Column maps each property to its column, and every value is a string.
function ConvertFrom-MsiTableExport {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][Collections.IDictionary]$Column)
    $lines = [IO.File]::ReadAllLines($Path, [Text.Encoding]::Latin1)
    # Above the rows stand the names, the types and '[code page,] table, keys'; only a table with non-ASCII text names a code page.
    $codePage = 0
    if ([int]::TryParse($lines[2].Split("`t")[0], [ref]$codePage)) { $lines = [IO.File]::ReadAllLines($Path, [Text.Encoding]::GetEncoding($codePage)) }
    $names = $lines[0].Split("`t")
    $index = [ordered]@{}
    foreach ($property in $Column.Keys) {
        $index[$property] = [Array]::IndexOf($names, $Column[$property])
        if ($index[$property] -lt 0) { throw "MSI table has no column '$($Column[$property])'" }
    }
    for ($i = 3; $i -lt $lines.Count; $i++) {
        $values = $lines[$i].Split("`t")
        if ($values.Count -ne $names.Count) { throw "MSI table row $($i - 2) has $($values.Count) of $($names.Count) columns" }
        $row = [ordered]@{}
        foreach ($property in $index.Keys) { $row[$property] = $values[$index[$property]] }
        [pscustomobject]$row
    }
}

# Reads a whole table by one export: 8340 rows take 0.3 seconds, and 14 when each is fetched.
function Read-MsiTable {
    param([Parameter(Mandatory)]$Database, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][Collections.IDictionary]$Column)
    $folder = [IO.Directory]::CreateTempSubdirectory('msi-table-').FullName
    try {
        $null = $Database.Export($Name, $folder, 'table.idt')
        ConvertFrom-MsiTableExport -Path (Join-Path $folder 'table.idt') -Column $Column
    } finally { Remove-Item -LiteralPath $folder -Recurse -Force }
}

function Get-MsiLicenseFileRows {
    param([Parameter(Mandatory)][string]$Path)
    Invoke-WithMsiLicenseDatabase -Path $Path -Mode 0 -Body {
        param($database)
        Read-MsiTable -Database $database -Name File -Column @{ Id = 'File'; FileName = 'FileName' }
    }
}

function Get-MsiInstalledFileNames {
    <#
    .SYNOPSIS
        Returns the raw installed file names from an MSI File table.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    Invoke-WithMsiLicenseDatabase -Path $Path -Mode 0 -Body {
        param($database)
        Read-MsiTable -Database $database -Name File -Column @{ Name = 'FileName' } | ForEach-Object { $_.Name }
    }
}

function Get-MsiRow {
    <#
    .SYNOPSIS
        The rows an MSI's own tables answer -Query with, each an array of strings.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Query)
    Invoke-WithMsiLicenseDatabase -Path $Path -Mode 0 -ArgumentList $Query -Body {
        param($database, $sql)
        Invoke-MsiLicenseQuery -Database $database -Sql $sql -ReadRecord {
            param($record)
            # $record.FieldCount does not bind: the record has no type information.
            $count = $record.GetType().InvokeMember('FieldCount', [Reflection.BindingFlags]::GetProperty, $null, $record, $null)
            , @(1..$count | ForEach-Object { [string]$record.StringData($_) })
        }
    }
}

function Test-NsisSetup {
    <#
    .SYNOPSIS
        True when Path carries NSIS's first header at a 512-byte boundary, where the NSIS stub itself looks for it.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $signature = [byte[]](@(0xEF, 0xBE, 0xAD, 0xDE) + [Text.Encoding]::ASCII.GetBytes('NullsoftInst'))
    $stream = [IO.File]::OpenRead((Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath)
    try {
        $buffer = [byte[]]::new(1MB)
        while (($read = $stream.ReadAtLeast($buffer, $buffer.Length, $false)) -gt 0) {
            for ($offset = 0; $offset + 20 -le $read; $offset += 512) {
                if ($buffer[$offset + 4] -eq 0xEF -and
                    [Linq.Enumerable]::SequenceEqual([byte[]]$buffer[($offset + 4)..($offset + 19)], $signature)) { return $true }
            }
        }
    } finally { $stream.Dispose() }
    return $false
}

# NSIS_SETUP_LISTING_API=1
function Get-NsisSetupFileNames {
    <#
    .SYNOPSIS
        Returns an NSIS setup's installed files, '/'-separated and relative to $INSTDIR; installer-internal `$` entries are left out.
    .PARAMETER Lister
        Returns 7-Zip's technical listing as { param($Path) }; the default runs 7z l -slt -tNsis.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path,
        [scriptblock]$Lister = { param($p) & 7z l -slt -tNsis -- $p; if ($LASTEXITCODE) { throw "7-Zip cannot read the NSIS setup $p (exit $LASTEXITCODE)" } })
    $listing = @(& $Lister (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath) -join "`n"
    $sections = $listing -split '(?m)^-{10}\r?$', 2
    if ($sections.Count -lt 2) { throw "7-Zip returned no member list for $Path" }
    $names = @([regex]::Matches($sections[1], '(?m)^Path = (.+?)\r?$') | ForEach-Object { $_.Groups[1].Value.Replace('\', '/') } |
            Where-Object { -not $_.StartsWith('$') })
    $unsafe = @($names | Where-Object { $_.StartsWith('/') -or '..' -in $_.Split('/') })
    if ($unsafe) { throw "unsafe NSIS setup member: $($unsafe[0])" }
    # Windows installs case variants onto one file, so a later one would replace a checked one; Group-Object ignores case.
    $repeated = @($names | Group-Object | Where-Object Count -gt 1)
    if ($repeated) { throw "duplicate NSIS setup member: $($repeated[0].Name)" }
    return $names
}

function Assert-MsiLicenseFileId {
    param([Parameter(Mandatory)][string]$Id)
    if ($Id -notmatch '^[A-Za-z_][A-Za-z0-9_.]*$') { throw "invalid MSI file identifier: $Id" }
}

function Resolve-MsiLicenseFileId {
    param([Parameter(Mandatory)][string]$FileName, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows)
    if ($FileName -match '[\\/]' -or $FileName -in @('.', '..')) { throw "MSI file name must be a basename: $FileName" }
    $matchingRows = @($Rows | Where-Object {
        $names = @([string]$_.FileName -split '\|', 2)
        @($names | Where-Object { [string]::Equals($_, $FileName, [StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
    })
    if ($matchingRows.Count -ne 1) { throw "MSI file name '$FileName' matched $($matchingRows.Count) rows; expected exactly one" }
    $id = [string]$matchingRows[0].Id
    Assert-MsiLicenseFileId -Id $id
    return $id
}

function Get-MsiLicenseFileId {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$FileName)
    $resolved = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) { throw "MSI is not a file: $resolved" }
    return Resolve-MsiLicenseFileId -FileName $FileName -Rows @(Get-MsiLicenseFileRows -Path $resolved)
}

function Get-MsiInstalledPathTables {
    param($Database)
    return @{
        Files = @(Read-MsiTable -Database $Database -Name File -Column @{ Id = 'File'; Name = 'FileName'; Component = 'Component_' })
        Components = @(Read-MsiTable -Database $Database -Name Component -Column @{ Id = 'Component'; Directory = 'Directory_' })
        Directories = @(Read-MsiTable -Database $Database -Name Directory -Column @{ Id = 'Directory'; Parent = 'Directory_Parent'; Name = 'DefaultDir' })
    }
}

function Get-MsiTargetLongName {
    param([Parameter(Mandatory)][string]$Name)
    $target = ($Name -split ':', 2)[0]
    $parts = @($target -split '\|', 2)
    $name = $parts[-1]
    if (-not $name -or $name -match '[\\/:*?\[\]<>"|\x00-\x1f]' -or $name -eq '..' -or
        ($name -ne '.' -and $name -match '[ .]$')) { throw "unsafe MSI target name: $Name" }
    return $name
}

# A colon separates target and source only in a directory's name.
function Get-MsiFileLongName {
    param([Parameter(Mandatory)][object]$File)
    if ($File.Name -match ':') { throw "unsafe MSI file name: $($File.Name)" }
    return Get-MsiTargetLongName -Name $File.Name
}

function Get-MsiRowsById {
    param([object[]]$Rows, [string]$Kind, [switch]$DirectoryOnly)
    $byId = @{}
    foreach ($row in $Rows) {
        if (-not $row.Id -or $byId.ContainsKey($row.Id)) { throw "duplicate or empty MSI $Kind identifier" }
        $byId[$row.Id] = if ($DirectoryOnly) { [string]$row.Directory } else { $row }
    }
    return $byId
}

function Assert-MsiRootDirectory {
    param([hashtable]$Directories, [string]$RootDirectoryId, [string]$RootDirectoryName)
    Assert-MsiLicenseFileId -Id $RootDirectoryId
    if (-not $Directories.ContainsKey($RootDirectoryId)) { throw "missing MSI root directory: $RootDirectoryId" }
    $rootName = Get-MsiTargetLongName -Name $Directories[$RootDirectoryId].Name
    if ($RootDirectoryName -and -not [string]::Equals($rootName, $RootDirectoryName, [StringComparison]::OrdinalIgnoreCase)) {
        throw "MSI root directory '$RootDirectoryId' names '$rootName', expected '$RootDirectoryName'"
    }
}

function Get-MsiInstalledPath {
    param([string]$Leaf, [string]$DirectoryId, [hashtable]$Directories, [string]$RootDirectoryId)
    $path = @($Leaf); $visited = @{}; $dir = $DirectoryId; $underRoot = $false
    while ($dir) {
        if ($visited.ContainsKey($dir) -or -not $Directories.ContainsKey($dir)) { throw "cyclic or missing MSI directory: $dir" }
        $visited[$dir] = $true
        $node = $Directories[$dir]
        if ($RootDirectoryId -and [string]::Equals($dir, $RootDirectoryId, [StringComparison]::OrdinalIgnoreCase)) {
            $underRoot = $true
            break
        }
        $name = Get-MsiTargetLongName -Name $node.Name
        if ($name -ne '.') { $path = @($name) + $path }
        $dir = [string]$node.Parent
    }
    if ($RootDirectoryId -and -not $underRoot) { return $null }
    return $path -join '/'
}

function Resolve-MsiInstalledFileId {
    <#
    .SYNOPSIS
        Maps each unique relative installed path to its MSI File-table identifier, in input order.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$RelativePath, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Files,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Components, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Directories,
        [string]$RootDirectoryId = '', [string]$RootDirectoryName = '')
    # File name -> the installed files that have it; a table's keys ignore case, as Windows names do.
    $installedByName = @{}
    foreach ($path in $RelativePath) {
        $relative = $path.Replace('\', '/')
        if ($relative -match '(^/|//|(^|/)\.{1,2}(/|$)|[:*?\[\]<>"|\x00-\x1f]|[ .](/|$))' -or $relative.EndsWith('/')) { throw "unsafe MSI relative path: $path" }
        $installedByName[($relative -split '/')[-1]] = [Collections.Generic.List[object]]::new()
    }
    $componentById = Get-MsiRowsById -Rows $Components -Kind 'component'
    $directoryById = Get-MsiRowsById -Rows $Directories -Kind 'directory'
    if ($RootDirectoryName -and -not $RootDirectoryId) { throw 'MSI root directory name requires a root directory identifier' }
    if ($RootDirectoryId) {
        Assert-MsiRootDirectory -Directories $directoryById -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName
    }
    foreach ($file in $Files) {
        $leaf = Get-MsiFileLongName -File $file
        if (-not $installedByName.ContainsKey($leaf)) { continue }
        if (-not $componentById.ContainsKey($file.Component)) { throw "missing MSI component: $($file.Component)" }
        $installed = Get-MsiInstalledPath -Leaf $leaf -DirectoryId ([string]$componentById[$file.Component].Directory) `
            -Directories $directoryById -RootDirectoryId $RootDirectoryId
        if ($null -ne $installed) { $installedByName[$leaf].Add([pscustomobject]@{ Id = $file.Id; Path = $installed }) }
    }
    foreach ($path in $RelativePath) {
        $relative = $path.Replace('\', '/')
        $found = @($installedByName[($relative -split '/')[-1]] | Where-Object {
                [string]::Equals($_.Path, $relative, [StringComparison]::OrdinalIgnoreCase) -or
                    (-not $RootDirectoryId -and $_.Path.EndsWith("/$relative", [StringComparison]::OrdinalIgnoreCase))
            })
        if ($found.Count -ne 1) { throw "MSI installed path '$path' matched $($found.Count) rows; expected exactly one" }
        Assert-MsiLicenseFileId -Id $found[0].Id
        $found[0].Id
    }
}

# MSI_INSTALLED_PATH_BATCH_API=1
function Get-MsiInstalledFileId {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$RelativePath,
        [string]$RootDirectoryId = '', [string]$RootDirectoryName = '')
    return Invoke-MsiInstalledPathQuery -Path $Path -Target $RelativePath -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName
}

function Resolve-MsiDirectoryFileNames {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Directory = '', [Parameter(Mandatory)][string]$RootDirectoryId,
        [string]$RootDirectoryName = '', [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Files,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Components, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Directories)
    if ($Directory -match '(^/|//|(^|/)\.{1,2}(/|$)|[:*?\[\]<>"|\x00-\x1f\\]|[ .](/|$))' -or $Directory.EndsWith('/')) {
        throw "unsafe MSI relative directory: $Directory"
    }
    Assert-MsiLicenseFileId -Id $RootDirectoryId
    $byId = Get-MsiRowsById -Rows $Directories -Kind 'directory'
    Assert-MsiRootDirectory -Directories $byId -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName
    $dir = $RootDirectoryId
    foreach ($segment in @($Directory -split '/' | Where-Object { $_ })) {
        $children = @($Directories | Where-Object {
                $_.Parent -eq $dir -and [string]::Equals((Get-MsiTargetLongName -Name $_.Name), $segment, [StringComparison]::OrdinalIgnoreCase)
            })
        if ($children.Count -ne 1) { throw "MSI directory '$segment' matched $($children.Count) rows under '$dir'; expected one" }
        if ((Get-MsiTargetLongName -Name $children[0].Name) -cne $segment) { throw "MSI directory case differs: $segment" }
        $dir = [string]$children[0].Id
    }
    $componentIds = Get-MsiRowsById -Rows $Components -Kind 'component' -DirectoryOnly
    foreach ($file in $Files) {
        if (-not $componentIds.ContainsKey($file.Component)) { throw "missing MSI component: $($file.Component)" }
        if ($componentIds[$file.Component] -ne $dir) { continue }
        Get-MsiFileLongName -File $file
    }
}

function Get-MsiDirectoryFileNames {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$Directory = '',
        [Parameter(Mandatory)][string]$RootDirectoryId, [string]$RootDirectoryName = '')
    return Invoke-MsiInstalledPathQuery -Path $Path -Target $Directory -RootDirectoryId $RootDirectoryId -RootDirectoryName $RootDirectoryName -DirectoryQuery
}

function Invoke-MsiInstalledPathQuery {
    param([string]$Path, [AllowEmptyString()][string[]]$Target, [string]$RootDirectoryId, [string]$RootDirectoryName, [switch]$DirectoryQuery)
    return Invoke-WithMsiLicenseDatabase -Path $Path -Mode 0 -ArgumentList @($Target, $RootDirectoryId, $RootDirectoryName, [bool]$DirectoryQuery) -Body {
        param($database, $target, $rootId, $rootName, $isDirectory)
        $tables = Get-MsiInstalledPathTables -Database $database
        if ($isDirectory) {
            Resolve-MsiDirectoryFileNames -Directory $target[0] -RootDirectoryId $rootId -RootDirectoryName $rootName -Files $tables.Files -Components $tables.Components -Directories $tables.Directories
        } else {
            Resolve-MsiInstalledFileId -RelativePath $target -Files $tables.Files -Components $tables.Components -Directories $tables.Directories -RootDirectoryId $rootId -RootDirectoryName $rootName
        }
    }
}

function Resolve-MsiCabinetPattern {
    <#
    .SYNOPSIS
        Maps each File-table identifier to 'cabinet::identifier', in input order; the media row that covers its sequence names the cabinet.
    #>
    param([Parameter(Mandatory)][string[]]$FileId, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Files,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Media)
    $sequences = [Collections.Generic.Dictionary[string, int]]::new([StringComparer]::Ordinal)
    foreach ($file in $Files) { $sequences[$file.Id] = if ($sequences.ContainsKey($file.Id)) { 0 } else { [int]$file.Sequence } }
    $ordered = @($Media | Sort-Object { [int]$_.DiskId })
    $previousDisk = 0; $previousSequence = -1
    foreach ($row in $ordered) {
        if ([int]$row.DiskId -le $previousDisk -or [int]$row.LastSequence -le $previousSequence) { throw 'MSI media boundaries are ambiguous or unordered' }
        $previousDisk = [int]$row.DiskId; $previousSequence = [int]$row.LastSequence
    }
    foreach ($id in $FileId) {
        Assert-MsiLicenseFileId -Id $id
        $sequence = 0
        if (-not $sequences.TryGetValue($id, [ref]$sequence) -or $sequence -le 0) { throw "MSI file id '$id' has no unique positive sequence" }
        $winner = $ordered | Where-Object { [int]$_.LastSequence -ge $sequence } | Select-Object -First 1
        if (-not $winner) { throw "MSI file id '$id' has no matching media" }
        if ($winner.Cabinet -notmatch '^#[^\\/:*?\[\]\x00-\x1f]+\.cab$') { throw "MSI media is not a safe embedded cabinet: $($winner.Cabinet)" }
        "$($winner.Cabinet.Substring(1))::$id"
    }
}

function Get-MsiCabinetPattern {
    <#
    .SYNOPSIS
        Maps each File-table identifier to the verifier's 'cabinet::identifier', in input order.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$FileId)
    return Invoke-WithMsiLicenseDatabase -Path $Path -Mode 0 -ArgumentList @(, $FileId) -Body {
        param($database, $ids)
        $files = @(Read-MsiTable -Database $database -Name File -Column @{ Id = 'File'; Sequence = 'Sequence' })
        $media = @(Read-MsiTable -Database $database -Name Media -Column @{ DiskId = 'DiskId'; LastSequence = 'LastSequence'; Cabinet = 'Cabinet' })
        Resolve-MsiCabinetPattern -FileId $ids -Files $files -Media $media
    }
}

function Get-WixSourceFileId {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WixPath, [Parameter(Mandatory)][string]$SourcePath)
    $wix = (Resolve-Path -LiteralPath $WixPath -ErrorAction Stop).ProviderPath
    $source = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $SourcePath -ErrorAction Stop).ProviderPath)
    $document = Read-SafeXmlDocument -Path $wix -DtdPolicy Prohibit
    $matched = @($document.SelectNodes("//*[local-name()='File' and @Source]") | Where-Object {
        $candidate = $_.GetAttribute('Source')
        [IO.Path]::IsPathFullyQualified($candidate) -and
            [string]::Equals([IO.Path]::GetFullPath($candidate), $source, [StringComparison]::OrdinalIgnoreCase)
    })
    if ($matched.Count -ne 1) { throw "WiX source '$source' matched $($matched.Count) files; expected exactly one" }
    $row = [pscustomobject]@{ Id = $matched[0].GetAttribute('Id'); FileName = [IO.Path]::GetFileName($source) }
    return Resolve-MsiLicenseFileId -FileName $row.FileName -Rows @($row)
}

function Assert-PackageLicense {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Pattern,
        [Parameter(Mandatory)][string]$LicensePath,
        [string]$PythonPath = 'python',
        [string]$VerifierPath = (Join-Path $PSScriptRoot '../../../linux/scripts/verify_package_license.py')
    )
    if (-not (Test-Path -LiteralPath $VerifierPath -PathType Leaf)) { throw "package license verifier is missing: $VerifierPath" }
    if ([IO.Path]::GetExtension($Path) -ieq '.msi') { $Pattern = Get-MsiCabinetPattern -Path $Path -FileId $Pattern }
    & $PythonPath $VerifierPath $Path --require "$Pattern=$LicensePath"
    if ($LASTEXITCODE -ne 0) { throw "package license verification failed for '$Pattern' (exit $LASTEXITCODE)" }
}

function Assert-MsiPackageLicense {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$FileName,
        [Parameter(Mandatory)][string]$LicensePath,
        [string]$PythonPath = 'python',
        [string]$VerifierPath = (Join-Path $PSScriptRoot '../../../linux/scripts/verify_package_license.py')
    )
    $id = Get-MsiLicenseFileId -Path $Path -FileName $FileName
    Assert-PackageLicense -Path $Path -Pattern $id -LicensePath $LicensePath -PythonPath $PythonPath -VerifierPath $VerifierPath
}

function Get-MsiLicenseBatchPatterns {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Names, [switch]$FileNames)
    if ($FileNames) {
        $rows = @(Get-MsiLicenseFileRows -Path $Path)
        $Names = @(foreach ($name in $Names) { Resolve-MsiLicenseFileId -FileName $name -Rows $rows })
    }
    return Get-MsiCabinetPattern -Path $Path -FileId $Names
}

function Get-PackageVerifierMembers {
    param([string]$Path, [string[]]$Members, [switch]$MsiFileNames)
    $isMsi = [IO.Path]::GetExtension($Path) -ieq '.msi'
    if ($MsiFileNames -and -not $isMsi) { throw 'MSI file-name mapping requires an MSI package.' }
    if (-not $isMsi) { return $Members }
    return Get-MsiLicenseBatchPatterns -Path $Path -Names $Members -FileNames:$MsiFileNames
}

function Invoke-PackageVerifier {
    param([hashtable]$Request, [switch]$Binary, [switch]$MsiFileNames)
    $path = $Request.Path; $members = $Request.Member; $sources = $Request.Source
    $verifier = $Request.VerifierPath
    $kind = if ($Binary) { 'binary' } else { 'license' }
    if ($Binary -and -not (Test-Path -LiteralPath $verifier -PathType Leaf)) { throw "package $kind verifier is missing: $verifier" }
    if ($members.Count -eq 0 -or $members.Count -ne $sources.Count) {
        if ($Binary) { throw 'package binary members and sources must have equal, nonzero counts' }
        throw 'Package license patterns and source paths must have equal, nonzero counts.'
    }
    if (-not (Test-Path -LiteralPath $verifier -PathType Leaf)) { throw "package $kind verifier is missing: $verifier" }
    $mapped = @(Get-PackageVerifierMembers -Path $path -Members $members -MsiFileNames:$MsiFileNames)
    $rules = @(for ($i = 0; $i -lt $mapped.Count; $i++) { '--require'; "$($mapped[$i])=$($sources[$i])" })
    $options = @(if ($Binary) { '-I' })
    & $Request.PythonPath @options $verifier $path @rules
    if ($LASTEXITCODE -ne 0) {
        $failure = if ($Binary) { "package binary verification failed for '$($members -join ', ')'" } else { 'package license batch verification failed' }
        throw "$failure (exit $LASTEXITCODE)"
    }
}

function Invoke-PackageLicenseBatch {
    param([string]$Path, [string[]]$Pattern, [string[]]$LicensePath, [string]$PythonPath, [string]$VerifierPath, [switch]$MsiFileNames)
    $request = @{ Path = $Path; Member = $Pattern; Source = $LicensePath; PythonPath = $PythonPath; VerifierPath = $VerifierPath }
    Invoke-PackageVerifier -Request $request -MsiFileNames:$MsiFileNames
}

# One 'member=source' rule per text. An MSI's members are cabinet entries, found by installed path, so its folders are listed here.
function Get-PackageTextRule {
    param([string]$Path, [Collections.IDictionary]$Text, [string]$Prefix, [string]$MsiRoot)
    if ([IO.Path]::GetExtension($Path) -ine '.msi') { return @(foreach ($name in $Text.Keys) { "$Prefix$name=$($Text[$name])" }) }
    $files = [ordered]@{}
    foreach ($name in $Text.Keys) {
        $source = Get-Item -LiteralPath $Text[$name] -ErrorAction Stop
        if (-not $source.PSIsContainer) { $files[$name] = $source.FullName; continue }
        $below = @(Get-ChildItem -LiteralPath $source.FullName -Recurse -File)
        if ($below.Count -eq 0) { throw "no license text in folder: $source" }
        foreach ($file in $below) { $files["$name/$([IO.Path]::GetRelativePath($source.FullName, $file.FullName).Replace('\', '/'))"] = $file.FullName }
    }
    $sources = @($files.Values)
    $ids = @(Get-MsiInstalledFileId -Path $Path -RelativePath @($files.Keys) -RootDirectoryId $MsiRoot)
    $members = @(Get-MsiCabinetPattern -Path $Path -FileId $ids)
    return @(for ($i = 0; $i -lt $sources.Count; $i++) { "$($members[$i])=$($sources[$i])" })
}

function Assert-PackageLicenses {
    <#
    .SYNOPSIS
        Fails unless a finished package carries every given text: a bundle folder, ZIP, MSIX, NSIS setup or MSI.
    .PARAMETER Text
        Path in the program's folder -> source text, or source folder for every text below it.
    .PARAMETER Prefix
        What an archive puts before the program's folder, such as 'app-1.0/' or '*/'.
    .PARAMETER MsiRoot
        The MSI's Directory row of the program's folder; without it, each path must end only one installed file's.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Text')]
    param([Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory, ParameterSetName = 'Text')][Collections.IDictionary]$Text,
        [Parameter(ParameterSetName = 'Text')][string]$Prefix = '', [Parameter(ParameterSetName = 'Text')][string]$MsiRoot = '',
        [Parameter(Mandatory, ParameterSetName = 'Pattern')][string[]]$Pattern,
        [Parameter(Mandatory, ParameterSetName = 'Pattern')][string[]]$LicensePath,
        [string]$PythonPath = 'python', [string]$VerifierPath = (Join-Path $PSScriptRoot '../../../linux/scripts/verify_package_license.py'))
    if ($PSCmdlet.ParameterSetName -eq 'Pattern') {
        Invoke-PackageLicenseBatch -Path $Path -Pattern $Pattern -LicensePath $LicensePath -PythonPath $PythonPath -VerifierPath $VerifierPath
        return
    }
    $rules = @(Get-PackageTextRule -Path $Path -Text $Text -Prefix $Prefix -MsiRoot $MsiRoot)
    # Over standard input, because hundreds of rules exceed Windows' command line.
    $rules | & $PythonPath $VerifierPath $Path --require -
    if ($LASTEXITCODE -ne 0) { throw "package license verification failed for $Path (exit $LASTEXITCODE)" }
}

function Assert-MsiPackageLicenses {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$FileName,
        [Parameter(Mandatory)][string[]]$LicensePath, [string]$PythonPath = 'python',
        [string]$VerifierPath = (Join-Path $PSScriptRoot '../../../linux/scripts/verify_package_license.py'))
    Invoke-PackageLicenseBatch -Path $Path -Pattern $FileName -LicensePath $LicensePath -PythonPath $PythonPath -VerifierPath $VerifierPath -MsiFileNames
}

Export-ModuleMember -Function Resolve-MsiLicenseFileId, Get-MsiLicenseFileId, Get-MsiInstalledFileNames, Get-MsiRow, Test-NsisSetup, Get-NsisSetupFileNames, Resolve-MsiInstalledFileId, Get-MsiInstalledFileId, Resolve-MsiDirectoryFileNames, Get-MsiDirectoryFileNames, Resolve-MsiCabinetPattern, Get-MsiCabinetPattern, Get-WixSourceFileId, Assert-PackageLicense, Assert-MsiPackageLicense, Assert-PackageLicenses, Assert-MsiPackageLicenses, Invoke-PackageVerifier
