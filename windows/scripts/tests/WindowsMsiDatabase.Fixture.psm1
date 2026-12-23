#requires -Version 7.0
# Real MSI databases and cabinets for package checks; Windows only (WindowsInstaller COM and makecab).
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Clear-TestMsiComObject([object[]]$ComObject) {
    $ComObject.Where({ $null -ne $_ }).ForEach({ [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($_) })
}

# One open database per call: Body gets the database and the installer, then the changes are committed.
function Invoke-TestMsiDatabase([string]$Path, [int]$Mode, [scriptblock]$Body) {
    $installer = New-Object -ComObject WindowsInstaller.Installer
    $database = $null
    try {
        $database = $installer.OpenDatabase($Path, $Mode)
        & $Body $database $installer
        $null = $database.Commit()
    } finally { Clear-TestMsiComObject @($database, $installer) }
}

function Invoke-TestMsiView($Database, [string]$Sql, $Record) {
    $view = $Database.OpenView($Sql)
    try {
        if ($Record) { $null = $view.Execute($Record) } else { $null = $view.Execute() }
        $null = $view.Close()
    } finally { Clear-TestMsiComObject @($view) }
}

function Set-TestMsiPayload($Database, $Installer, [string]$Cabinet, [string]$Sql, [object[]]$Text) {
    $record = $Installer.CreateRecord($Text.Count + 1)
    try {
        $field = 0
        foreach ($value in $Text) { $record.StringData(++$field) = $value }
        $record.SetStream($field + 1, $Cabinet)
        Invoke-TestMsiView $Database $Sql $record
    } finally { Clear-TestMsiComObject @($record) }
}

function Invoke-TestMsiStatement {
    <#
    .SYNOPSIS
        Runs SQL statements against one MSI and commits them; -Create starts a new database.
    #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Statement, [switch]$Create)
    $mode = if ($Create) { 3 } else { 1 }
    Invoke-TestMsiDatabase $Path $mode {
        param($database)
        foreach ($sql in $Statement) { Invoke-TestMsiView $database $sql }
    }
}

function New-TestMsiCabinet {
    <#
    .SYNOPSIS
        Packs Item (@{ Id; Name; Source }) into Directory\payload.cab and returns its path.
    .DESCRIPTION
        Replace maps a Name to another source file; Omit leaves a Name out of the cabinet.
    #>
    param([Parameter(Mandatory)][object[]]$Item, [Parameter(Mandatory)][string]$Directory,
        [hashtable]$Replace = @{}, [string[]]$Omit = @())
    $definition = Join-Path $Directory 'payload.ddf'
    $cabinet = Join-Path $Directory 'payload.cab'
    $lines = @('.OPTION EXPLICIT', '.Set CabinetNameTemplate=payload.cab', ".Set DiskDirectoryTemplate=$Directory",
        '.Set MaxDiskSize=0', '.Set Compress=ON')
    foreach ($entry in $Item) {
        if ($entry.Name -in $Omit) { continue }
        $source = $entry.Source
        if ($Replace.ContainsKey($entry.Name)) { $source = $Replace[$entry.Name] }
        $lines += "`"$source`" $($entry.Id)"
    }
    $null = New-Item -ItemType Directory -Path $Directory -Force
    Remove-Item -LiteralPath $cabinet -Force -ErrorAction SilentlyContinue
    [IO.File]::WriteAllLines($definition, [string[]]$lines)
    # makecab drops setup.inf and setup.rpt into the current directory.
    Push-Location -LiteralPath $Directory
    try {
        & makecab.exe /F $definition | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "makecab failed creating $cabinet" }
    } finally { Pop-Location }
    return $cabinet
}

function New-TestMsi {
    <#
    .SYNOPSIS
        Writes an MSI with Directory, Component, File and Media tables and an embedded cabinet.
    .PARAMETER Directory
        Ordered Id = (parent Id, name) below the TARGETDIR root, which is added here.
    .PARAMETER Item
        The cabinet's entries, each also holding Dir, the Id of its Directory row.
    #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Cabinet,
        [Parameter(Mandatory)][Collections.Specialized.OrderedDictionary]$Directory,
        [Parameter(Mandatory)][object[]]$Item)
    $sql = @(
        'CREATE TABLE `Directory` (`Directory` CHAR(72) NOT NULL, `Directory_Parent` CHAR(72), `DefaultDir` CHAR(255) NOT NULL PRIMARY KEY `Directory`)'
        'CREATE TABLE `Component` (`Component` CHAR(72) NOT NULL, `Directory_` CHAR(72) NOT NULL PRIMARY KEY `Component`)'
        'CREATE TABLE `File` (`File` CHAR(72) NOT NULL, `FileName` CHAR(255) NOT NULL, `Component_` CHAR(72) NOT NULL, `Sequence` SHORT NOT NULL PRIMARY KEY `File`)'
        'CREATE TABLE `Media` (`DiskId` SHORT NOT NULL, `LastSequence` SHORT NOT NULL, `Cabinet` CHAR(255) PRIMARY KEY `DiskId`)'
        'INSERT INTO `Directory` (`Directory`, `Directory_Parent`, `DefaultDir`) VALUES (''TARGETDIR'', NULL, ''SourceDir'')'
    )
    foreach ($row in $Directory.GetEnumerator()) {
        $parent, $name = $row.Value
        $sql += 'INSERT INTO `Directory` (`Directory`, `Directory_Parent`, `DefaultDir`) VALUES (''{0}'', ''{1}'', ''{2}'')' -f $row.Key, $parent, $name
    }
    $sql += 'INSERT INTO `Media` (`DiskId`, `LastSequence`, `Cabinet`) VALUES (1, {0}, ''#payload.cab'')' -f $Item.Count
    $sequence = 0
    foreach ($entry in $Item) {
        $sequence++
        $sql += 'INSERT INTO `Component` (`Component`, `Directory_`) VALUES (''c{0}'', ''{1}'')' -f $sequence, $entry.Dir
        $sql += 'INSERT INTO `File` (`File`, `FileName`, `Component_`, `Sequence`) VALUES (''{0}'', ''{1}'', ''c{2}'', {2})' -f $entry.Id, $entry.Name, $sequence
    }
    Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    Invoke-TestMsiDatabase $Path 3 {
        param($database, $installer)
        foreach ($statement in $sql) { Invoke-TestMsiView $database $statement }
        Set-TestMsiPayload $database $installer $Cabinet 'INSERT INTO `_Streams` (`Name`, `Data`) VALUES (?, ?)' @('payload.cab')
    }
}

function New-TestMsiFromFolder {
    <#
    .SYNOPSIS
        Packs the files below Root into the MSI Path; the Directory row APPDIR is Root itself.
    #>
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Path)
    $top = Get-Item -LiteralPath $Root
    $ids = @{ $top.FullName = 'APPDIR' }
    $folders = [ordered]@{ APPDIR = 'TARGETDIR', $top.Name }
    foreach ($folder in Get-ChildItem -LiteralPath $top.FullName -Recurse -Directory) {
        $ids[$folder.FullName] = "d$($ids.Count)"
        $folders[$ids[$folder.FullName]] = $ids[$folder.Parent.FullName], $folder.Name
    }
    $files = @(Get-ChildItem -LiteralPath $top.FullName -Recurse -File)
    $items = @(for ($i = 0; $i -lt $files.Count; $i++) {
            @{ Id = "f$i"; Name = $files[$i].Name; Dir = $ids[$files[$i].DirectoryName]; Source = $files[$i].FullName }
        })
    New-TestMsi -Path $Path -Item $items -Directory $folders -Cabinet (New-TestMsiCabinet -Directory "$Path.cab" -Item $items)
}

function Set-TestMsiCabinet {
    <#
    .SYNOPSIS
        Swaps the embedded payload.cab of an MSI that New-TestMsi wrote.
    #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Cabinet)
    Invoke-TestMsiDatabase $Path 1 {
        param($database, $installer)
        Set-TestMsiPayload $database $installer $Cabinet 'UPDATE `_Streams` SET `Data` = ? WHERE `Name` = ''payload.cab''' @()
    }
}

Export-ModuleMember -Function Invoke-TestMsiStatement, New-TestMsiCabinet, New-TestMsi, New-TestMsiFromFolder, Set-TestMsiCabinet
