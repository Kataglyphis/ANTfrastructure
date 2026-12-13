#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# CMakePresets.json read the way CMake reads it, so a consumer's presets and the hub's base presets can be graded without a configure.

Set-StrictMode -Version Latest

$script:KindKeys = [ordered]@{
  configure = 'configurePresets'
  build     = 'buildPresets'
  test      = 'testPresets'
  package   = 'packagePresets'
  workflow  = 'workflowPresets'
}

$script:RootFields = @('version', 'cmakeMinimumRequired', 'include', 'vendor', '$schema', '$comment') + @($script:KindKeys.Values)

# Ordinal, as CMake's JSON keys are case-sensitive; a field missing here is refused, never guessed.
function New-PresetFieldTable {
  param([Parameter(Mandatory)][hashtable]$Mode)
  $table = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
  foreach ($field in $Mode.Keys) { $table[$field] = $Mode[$field] }
  return , $table
}

$script:CommonFieldModes = New-PresetFieldTable @{
  name = 'own'; hidden = 'own'; inherits = 'own'; description = 'own'; displayName = 'own'; vendor = 'own'
  condition = 'condition'; environment = 'map'
}
$script:KindFieldModes = @{
  configure = New-PresetFieldTable @{
    generator = 'scalar'; toolchainFile = 'scalar'; graphviz = 'scalar'; binaryDir = 'scalar'; installDir = 'scalar'
    cacheVariables = 'map'; warnings = 'object'; errors = 'object'; debug = 'object'; trace = 'object'
    architecture = 'object'; toolset = 'object'; cmakeExecutable = 'own'
  }
  build     = New-PresetFieldTable @{
    configurePreset = 'scalar'; inheritConfigureEnvironment = 'scalar'; jobs = 'scalar'; targets = 'scalar'
    configuration = 'scalar'; cleanFirst = 'scalar'; resolvePackageReferences = 'scalar'; verbose = 'scalar'
    nativeToolOptions = 'scalar'
  }
  test      = New-PresetFieldTable @{
    configurePreset = 'scalar'; inheritConfigureEnvironment = 'scalar'; configuration = 'scalar'
    overwriteConfigurationFile = 'scalar'; output = 'object'; execution = 'object'; filter = 'filter'
  }
  package   = New-PresetFieldTable @{
    configurePreset = 'scalar'; inheritConfigureEnvironment = 'scalar'; generators = 'scalar'; configurations = 'scalar'
    variables = 'map'; output = 'object'; packageName = 'scalar'; packageVersion = 'scalar'; packageDirectory = 'scalar'
    vendorName = 'scalar'; configFile = 'own'
  }
  workflow  = New-PresetFieldTable @{ name = 'own'; description = 'own'; displayName = 'own'; vendor = 'own'; steps = 'own' }
}

function New-PresetMap {
  return [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
}

function New-PresetIssue {
  param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][string]$Message)
  return [pscustomobject]@{ Kind = $Kind; Message = $Message }
}

function Get-PresetFieldMode {
  param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)][string]$Field)
  $mode = $null
  if ($Kind -ne 'workflow' -and $script:CommonFieldModes.TryGetValue($Field, [ref]$mode)) { return $mode }
  if ($script:KindFieldModes[$Kind].TryGetValue($Field, [ref]$mode)) { return $mode }
  return $null
}

# CMake's InheritString and InheritVector: an empty string or list counts as not set.
function Test-PresetUnset {
  param($Value)
  if ($null -eq $Value) { return $true }
  if ($Value -is [string]) { return $Value.Length -eq 0 }
  return ($Value -is [System.Collections.IList] -and $Value.Count -eq 0)
}

function Test-PresetHidden {
  param([Parameter(Mandatory)]$Preset)
  return ($Preset['hidden'] -eq $true)
}

# A JSON value as a flat list: nothing for null, one item for a string or an object.
function Get-PresetList {
  param($Value)
  if ($null -eq $Value) { return }
  return $Value
}

# A deep copy without $comment keys, which CMake ignores in every object but a map field; -Sort orders keys for the census.
function Copy-PresetValue {
  param($Value, [switch]$Sort)
  if ($Value -is [System.Collections.IDictionary]) {
    $keys = [string[]]@($Value.Keys | Where-Object { $_ -cne '$comment' })
    if ($Sort) { [Array]::Sort($keys, [StringComparer]::Ordinal) }
    $copy = New-PresetMap
    foreach ($key in $keys) { $copy[$key] = Copy-PresetValue $Value[$key] -Sort:$Sort }
    return $copy
  }
  if ($Value -is [System.Collections.IList]) {
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $Value) { $items.Add((Copy-PresetValue $item -Sort:$Sort)) }
    return , $items.ToArray()
  }
  return $Value
}

# A map field keeps every key: CMake makes a cacheVariables key named $comment a cache variable like any other.
function Copy-PresetMapField {
  param($Value)
  if ($Value -isnot [System.Collections.IDictionary]) { return $Value }
  $copy = New-PresetMap
  foreach ($key in $Value.Keys) { $copy[$key] = Copy-PresetValue $Value[$key] }
  return $copy
}

function ConvertFrom-PresetJson {
  param([Parameter(Mandatory)][string]$Path)
  # -NoEnumerate, or a top-level array of one object would pass as that object.
  $options = @{ AsHashtable = $true; Depth = 100; NoEnumerate = $true }
  # Else an ISO date-time string comes back a DateTime and prints differently in the census.
  if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $options['DateKind'] = 'String' }
  try {
    $data = [IO.File]::ReadAllText($Path) | ConvertFrom-Json @options
  } catch {
    throw "Could not read presets from ${Path}: $($_.Exception.Message)"
  }
  if ($data -isnot [System.Collections.IDictionary]) { throw "Could not read presets from ${Path}: the top level is not a JSON object." }
  foreach ($field in $data.Keys) {
    if ($script:RootFields -cnotcontains $field) { throw "Unsupported field '$field' at the top of $Path." }
  }
  return $data
}

function Get-PresetHostSystemName {
  if ($IsWindows) { return 'Windows' }
  if ($IsMacOS) { return 'Darwin' }
  return 'Linux'
}

# One include macro's value, or $null for one CMake refuses there: $env{} and any name it does not know.
function Get-PresetMacroValue {
  param([Parameter(Mandatory)]$Macros, [string]$Space, [string]$Name)
  if ($Space -ceq 'penv') { return "$([Environment]::GetEnvironmentVariable($Name))" }
  if ($Space -ceq '' -and $Macros.ContainsKey($Name)) { return $Macros[$Name] }
  return $null
}

function Expand-PresetInclude {
  param([Parameter(Mandatory)]$Graph, [Parameter(Mandatory)][string]$Raw, [Parameter(Mandatory)][string]$FileDir)
  $macros = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
  $macros['sourceDir'] = $Graph.SourceDir
  $macros['sourceParentDir'] = [IO.Path]::GetDirectoryName($Graph.SourceDir)
  $macros['sourceDirName'] = [IO.Path]::GetFileName($Graph.SourceDir)
  $macros['fileDir'] = $FileDir
  $macros['hostSystemName'] = Get-PresetHostSystemName
  $macros['pathListSep'] = [string][IO.Path]::PathSeparator
  $text = $Raw
  foreach ($match in [regex]::Matches($Raw, '\$(?<ns>[A-Za-z]*)\{(?<name>[^}]*)\}')) {
    $value = Get-PresetMacroValue $macros $match.Groups['ns'].Value $match.Groups['name'].Value
    if ($null -eq $value) { throw "Unsupported macro $($match.Value) in include '$Raw'." }
    $text = $text.Replace($match.Value, $value)
  }
  if (-not [IO.Path]::IsPathRooted($text)) { $text = Join-Path $FileDir $text }
  return [IO.Path]::GetFullPath($text)
}

# CMake reads a string or a value and strategy object and inherits the two apart, so a string becomes the object.
function ConvertTo-PresetArchToolset {
  param($Value, [string]$Where)
  if ($Value -is [string]) {
    $wrapped = New-PresetMap
    $wrapped.Add('value', $Value)
    return $wrapped
  }
  $problem = if ($Value -isnot [System.Collections.IDictionary]) { 'is neither a string nor a JSON object' } else {
    $extra = @($Value.Keys | Where-Object { $_ -cnotin 'value', 'strategy', '$comment' })
    if ($extra.Count) { "has the unsupported field '$($extra[0])'" }
    elseif ($Value.Contains('value') -and $Value['value'] -isnot [string]) { 'has a value that is not a string' }
    elseif ($Value.Contains('strategy') -and $Value['strategy'] -cnotin 'set', 'external') { 'has a strategy other than set or external' }
  }
  if ($problem) { throw "$Where $problem." }
  return $Value
}

function ConvertTo-PresetEntry {
  param([Parameter(Mandatory)][string]$Kind, $Preset, [Parameter(Mandatory)][string]$Path)
  if ($Preset -isnot [System.Collections.IDictionary] -or $Preset['name'] -isnot [string] -or -not $Preset['name']) {
    throw "A $Kind preset in $Path has no name."
  }
  $name = $Preset['name']
  $clean = New-PresetMap
  foreach ($field in $Preset.Keys) {
    if ($field -ceq '$comment') { continue }
    $mode = Get-PresetFieldMode -Kind $Kind -Field $field
    if (-not $mode) { throw "Unsupported field '$field' in $Kind preset '$name' ($Path): this reader does not model how CMake inherits it." }
    $value = $Preset[$field]
    if ($Kind -eq 'configure' -and $field -cin 'architecture', 'toolset') {
      $value = ConvertTo-PresetArchToolset $value -Where "Field '$field' in $Kind preset '$name' ($Path)"
    }
    if ($mode -in 'map', 'object', 'filter' -and $null -ne $value -and $value -isnot [System.Collections.IDictionary]) {
      throw "Field '$field' in $Kind preset '$name' ($Path) is not a JSON object."
    }
    $clean[$field] = if ($mode -eq 'map') { Copy-PresetMapField $value } else { Copy-PresetValue $value }
  }
  return [pscustomobject]@{ Name = $name; Preset = $clean; File = $Path }
}

function Add-PresetFileEntry {
  param([Parameter(Mandatory)]$Graph, [Parameter(Mandatory)]$Data, [Parameter(Mandatory)][string]$Path)
  foreach ($kind in $script:KindKeys.Keys) {
    foreach ($preset in @(Get-PresetList $Data[$script:KindKeys[$kind]])) {
      $entry = ConvertTo-PresetEntry -Kind $kind -Preset $preset -Path $Path
      $known = $Graph.Presets[$kind][$entry.Name]
      if ($null -ne $known) {
        throw "Duplicate preset: `"$($entry.Name)`" ($kind, in $($known.File) and $Path)."
      }
      $Graph.Presets[$kind][$entry.Name] = [pscustomobject]@{ Preset = $entry.Preset; File = $Path }
    }
  }
}

function Read-PresetFile {
  param([Parameter(Mandatory)]$Graph, [Parameter(Mandatory)][string]$Path, [string[]]$Chain = @())
  if ($Chain -ccontains $Path) { throw "Cyclic include among presets files: $((@($Chain) + $Path) -join ' -> ')" }
  if ($Graph.Files.Contains($Path)) { return }
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "File not found: $Path" }
  $data = ConvertFrom-PresetJson -Path $Path
  $fileDir = [IO.Path]::GetDirectoryName($Path)
  $includes = @(foreach ($raw in @(Get-PresetList $data['include'])) {
      Expand-PresetInclude -Graph $Graph -Raw ([string]$raw) -FileDir $fileDir
    })
  $Graph.Files[$Path] = [pscustomobject]@{ Data = $data; Includes = $includes; Reachable = $null }
  Add-PresetFileEntry -Graph $Graph -Data $data -Path $Path
  foreach ($include in $includes) { Read-PresetFile -Graph $Graph -Path $include -Chain (@($Chain) + $Path) }
}

# The file itself and every file it includes, directly or through others: where CMake looks a name up.
function Get-PresetReachableFile {
  param([Parameter(Mandatory)]$Graph, [Parameter(Mandatory)][string]$Path)
  $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  $frontier = @($Path)
  while ($frontier.Count -gt 0) {
    $frontier = @(foreach ($file in $frontier) { if ($seen.Add($file)) { $Graph.Files[$file].Includes } })
  }
  return , $seen
}

function Test-PresetFileReach {
  param([Parameter(Mandatory)]$Graph, [string]$From, [string]$To)
  return $Graph.Files[$From].Reachable.Contains($To)
}

# The entry of one preset; -Missing is thrown when there is none.
function Get-PresetEntry {
  param([Parameter(Mandatory)]$Graph, [string]$Kind, [string]$Name, [Parameter(Mandatory)][string]$Missing)
  $entry = $Graph.Presets[$Kind][$Name]
  if ($null -eq $entry) { throw $Missing }
  return $entry
}

function Read-CMakePresetGraph {
  <#
    .SYNOPSIS
      Loads a CMakePresets.json and every file it includes, and indexes their presets by kind and name.
    .DESCRIPTION
      A relative include resolves against the including file's directory, and ${sourceDir} is the root file's.
      Throws CMake's refusals: 'File not found: <path>', an include cycle, 'Duplicate preset: "<name>"', and any field or
      include macro this reader does not model. CMakeUserPresets.json is not read.
    .OUTPUTS
      A PSCustomObject: SourceDir, RootFile, Files (path -> Data, Includes, Reachable) and Presets (kind -> name -> Preset, File).
  #>
  param([Parameter(Mandatory)][string]$Path)
  # PowerShell's location, not the process's, which [IO.Path]::GetFullPath alone would use.
  $root = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path))
  $graph = [pscustomobject]@{
    SourceDir = [IO.Path]::GetDirectoryName($root)
    RootFile  = $root
    Files     = New-PresetMap
    Presets   = New-PresetMap
    Resolved  = New-PresetMap
  }
  foreach ($kind in $script:KindKeys.Keys) { $graph.Presets[$kind] = New-PresetMap }
  Read-PresetFile -Graph $graph -Path $root
  foreach ($file in @($graph.Files.Keys)) { $graph.Files[$file].Reachable = Get-PresetReachableFile -Graph $graph -Path $file }
  return $graph
}

function Get-PresetParentName {
  param([Parameter(Mandatory)]$Preset)
  return @(Get-PresetList $Preset['inherits'] | ForEach-Object { [string]$_ })
}

function Get-PresetParentEntry {
  param([Parameter(Mandatory)]$Graph, [string]$Kind, [string]$Name, [string]$Parent)
  $file = $Graph.Presets[$Kind][$Name].File
  $parentEntry = Get-PresetEntry $Graph $Kind $Parent "$Kind preset '$Name' inherits '$Parent', which does not exist."
  if (-not (Test-PresetFileReach $Graph $file $parentEntry.File)) {
    throw "$Kind preset '$Name' in $file inherits '$Parent' from $($parentEntry.File), a file $file does not include."
  }
  return $parentEntry
}

# A new map with the child's entries: a merge must never write into the preset it read.
function Copy-PresetShallow {
  param($Value)
  $copy = New-PresetMap
  if ($Value -is [System.Collections.IDictionary]) { foreach ($key in $Value.Keys) { $copy[$key] = $Value[$key] } }
  return $copy
}

# keep: a key the child holds wins even as null, as CMake's map insert never overwrites; fill: an unset one takes the parent's.
$script:MergeRules = @{ scalar = 'fill'; condition = 'keep'; map = 'map'; object = 'object'; filter = 'filter' }
$script:MergeInnerRules = @{ map = 'keep'; object = 'fill'; filter = 'object' }

function Merge-PresetParentValue {
  param([Parameter(Mandatory)][System.Collections.IDictionary]$Child, [Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][string]$Rule, $Parent)
  if ($Rule -eq 'keep') {
    if (-not $Child.Contains($Key)) { $Child[$Key] = $Parent }
  } elseif ($Rule -eq 'fill') {
    if (Test-PresetUnset $Child[$Key]) { $Child[$Key] = $Parent }
  } else {
    $merged = Copy-PresetShallow $Child[$Key]
    foreach ($sub in (Copy-PresetShallow $Parent).Keys) {
      Merge-PresetParentValue -Child $merged -Key $sub -Rule $script:MergeInnerRules[$Rule] -Parent $Parent[$sub]
    }
    $Child[$Key] = $merged
  }
}

function Merge-PresetParent {
  param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)]$Child, [Parameter(Mandatory)]$Parent)
  foreach ($field in $Parent.Keys) {
    $rule = $script:MergeRules[[string](Get-PresetFieldMode -Kind $Kind -Field $field)]
    if ($rule) { Merge-PresetParentValue -Child $Child -Key $field -Rule $rule -Parent $Parent[$field] }
  }
}

function Resolve-PresetNode {
  param([Parameter(Mandatory)]$Graph, [string]$Kind, [string]$Name, [string[]]$Chain = @())
  $key = "$Kind/$Name"
  if ($Graph.Resolved.Contains($key)) { return $Graph.Resolved[$key] }
  if ($Chain -ccontains $Name) { throw "Cyclic preset inheritance for $Kind preset '$Name': $((@($Chain) + $Name) -join ' -> ')" }
  $entry = Get-PresetEntry $Graph $Kind $Name "$Kind preset '$Name' does not exist."
  $resolved = New-PresetMap
  foreach ($field in $entry.Preset.Keys) { if ($field -cne 'inherits') { $resolved[$field] = $entry.Preset[$field] } }
  foreach ($parent in @(Get-PresetParentName -Preset $entry.Preset)) {
    $null = Get-PresetParentEntry -Graph $Graph -Kind $Kind -Name $Name -Parent $parent
    $parentResolved = Resolve-PresetNode -Graph $Graph -Kind $Kind -Name $parent -Chain (@($Chain) + $Name)
    Merge-PresetParent -Kind $Kind -Child $resolved -Parent $parentResolved
  }
  # An own "condition": null blocks every parent's and then means none.
  if ($resolved.Contains('condition') -and $null -eq $resolved['condition']) { $resolved.Remove('condition') }
  $Graph.Resolved[$key] = $resolved
  return $resolved
}

function Resolve-CMakePreset {
  <#
    .SYNOPSIS
      One preset with its inherits applied as CMake applies them; values stay unexpanded, and a null cache variable stays the unset it is.
    .DESCRIPTION
      The preset's own fields win, then each parent in order. cacheVariables, environment and package variables merge per key;
      configure warnings, errors, debug, trace, architecture and toolset (a string is read as their value), test output and
      execution, and package output merge per field; test filter.include and filter.exclude merge per field one level deeper.
      name, hidden, inherits, description, displayName, vendor, cmakeExecutable and package configFile are never inherited;
      condition is. Throws for a missing, unreachable or cyclic parent.
  #>
  param(
    [Parameter(Mandatory)]$Graph,
    [Parameter(Mandatory)][ValidateSet('configure', 'build', 'test', 'package')][string]$Kind,
    [Parameter(Mandatory)][string]$Name
  )
  return Resolve-PresetNode -Graph $Graph -Kind $Kind -Name $Name
}

function Add-PresetFieldValue {
  param([Parameter(Mandatory)]$Out, [string]$Mode, [Parameter(Mandatory)][string]$Field, $Value, [switch]$KeepNull)
  if ($Mode -eq 'condition' -and $KeepNull) { $Out[$Field] = $Value; return }
  if ($Mode -notin 'map', 'object', 'filter' -or $Value -isnot [System.Collections.IDictionary]) {
    if (-not (Test-PresetUnset $Value)) { $Out[$Field] = $Value }
    return
  }
  foreach ($key in $Value.Keys) {
    $sub = $Value[$key]
    if ($Mode -eq 'filter') {
      Add-PresetFieldValue -Out $Out -Mode 'object' -Field "$Field.$key" -Value $sub -KeepNull:$KeepNull
    } elseif ($Mode -eq 'map' -and ($KeepNull -or $null -ne $sub)) {
      $Out["$Field.$key"] = $sub
    } elseif ($Mode -eq 'object' -and -not (Test-PresetUnset $sub)) {
      $Out["$Field.$key"] = $sub
    }
  }
}

# Field paths to values, objects flattened by dots; -Inherited keeps only what a child can take and the nulls that block it.
function Get-PresetFieldValue {
  param([Parameter(Mandatory)][string]$Kind, [Parameter(Mandatory)]$Preset, [switch]$Inherited)
  $out = New-PresetMap
  foreach ($field in $Preset.Keys) {
    if ($field -cin 'name', 'hidden', 'inherits') { continue }
    $mode = Get-PresetFieldMode -Kind $Kind -Field $field
    if ($Inherited -and $mode -eq 'own') { continue }
    Add-PresetFieldValue -Out $out -Mode $mode -Field $field -Value $Preset[$field] -KeepNull:$Inherited
  }
  return $out
}

function ConvertTo-PresetJson {
  param($Value)
  return ConvertTo-Json -InputObject (Copy-PresetValue $Value -Sort) -Compress -Depth 100
}

function Get-CMakePresetCensus {
  <#
    .SYNOPSIS
      Every visible preset as one '<kind> <name>' line and one '<kind> <name> <field>=<compact JSON>' line per resolved field, sorted.
    .DESCRIPTION
      Diff it across a presets refactor, or across a pin bump that moves the hub's base file: an empty diff means every name and
      value survived. Objects flatten by dots except condition, which prints whole; a null cache variable is dropped, as CMake
      drops it; values stay unexpanded.
  #>
  [CmdletBinding(DefaultParameterSetName = 'Path')]
  param(
    [Parameter(Mandatory, ParameterSetName = 'Path')][string]$Path,
    [Parameter(Mandatory, ParameterSetName = 'Graph')]$Graph
  )
  if ($PSCmdlet.ParameterSetName -eq 'Path') { $Graph = Read-CMakePresetGraph -Path $Path }
  $lines = [System.Collections.Generic.List[string]]::new()
  foreach ($kind in $script:KindKeys.Keys) {
    foreach ($name in $Graph.Presets[$kind].Keys) {
      $preset = $Graph.Presets[$kind][$name].Preset
      if (Test-PresetHidden $preset) { continue }
      if ($kind -ne 'workflow') { $preset = Resolve-CMakePreset -Graph $Graph -Kind $kind -Name $name }
      $lines.Add("$kind $name")
      $values = Get-PresetFieldValue -Kind $kind -Preset $preset
      foreach ($field in $values.Keys) { $lines.Add("$kind $name $field=$(ConvertTo-PresetJson $values[$field])") }
    }
  }
  $sorted = $lines.ToArray()
  [Array]::Sort($sorted, [StringComparer]::Ordinal)
  return $sorted
}

# '' when the preset exists, is visible and is reachable from -FromFile; otherwise the reason, as a clause.
function Get-PresetTargetProblem {
  param([Parameter(Mandatory)]$Graph, [string]$Kind, [string]$Name, [string]$FromFile)
  if ([string]::IsNullOrEmpty($Name)) { return 'which is empty' }
  $target = $Graph.Presets[$Kind][$Name]
  if ($null -eq $target) { return 'which does not exist' }
  if (Test-PresetHidden $target.Preset) { return 'which is hidden' }
  if (Test-PresetFileReach $Graph $FromFile $target.File) { return '' }
  return "which lives in $($target.File), a file $FromFile does not include"
}

function Get-PresetOrderIssue {
  param([Parameter(Mandatory)]$Graph, [string]$Kind, [string]$Name)
  $preset = $Graph.Presets[$Kind][$Name].Preset
  $parents = @(Get-PresetParentName -Preset $preset)
  if ($parents.Count -lt 2) { return }
  $own = Get-PresetFieldValue -Kind $Kind -Preset $preset -Inherited
  $first = New-PresetMap
  foreach ($parent in $parents) {
    $values = Get-PresetFieldValue -Kind $Kind -Preset (Resolve-CMakePreset -Graph $Graph -Kind $Kind -Name $parent) -Inherited
    foreach ($field in $values.Keys) {
      if ($own.Contains($field)) { continue }
      $json = ConvertTo-PresetJson $values[$field]
      if (-not $first.Contains($field)) { $first[$field] = @($parent, $json); continue }
      if ($first[$field][1] -cne $json) {
        New-PresetIssue 'order' ("$Kind preset '$Name': its parents '$($first[$field][0])' and '$parent' give $field " +
          "different values ($($first[$field][1]) and $json), and CMake silently takes the first; set it in '$Name' itself.")
      }
    }
  }
}

function Get-PresetReferenceIssue {
  param([Parameter(Mandatory)]$Graph, [string]$Kind, [string]$Name, [Parameter(Mandatory)]$Resolved)
  $target = [string]$Resolved['configurePreset']
  if (-not $target) {
    New-PresetIssue 'reference' "$Kind preset '$Name' is visible but names no configurePreset."
    return
  }
  $problem = Get-PresetTargetProblem -Graph $Graph -Kind 'configure' -Name $target -FromFile $Graph.Presets[$Kind][$Name].File
  if ($problem) { New-PresetIssue 'reference' "$Kind preset '$Name' names configure preset '$target', $problem." }
}

function Get-PresetEntryIssue {
  param([Parameter(Mandatory)]$Graph, [string]$Kind, [string]$Name)
  try {
    $resolved = Resolve-CMakePreset -Graph $Graph -Kind $Kind -Name $Name
  } catch {
    New-PresetIssue 'inherits' $_.Exception.Message
    return
  }
  Get-PresetOrderIssue -Graph $Graph -Kind $Kind -Name $Name
  if ($Kind -ne 'configure' -and -not (Test-PresetHidden $Graph.Presets[$Kind][$Name].Preset)) {
    Get-PresetReferenceIssue -Graph $Graph -Kind $Kind -Name $Name -Resolved $resolved
  }
}

function Get-PresetWorkflowStepIssue {
  param([Parameter(Mandatory)]$Graph, [string]$Workflow, [int]$Index, $Step, [string]$Configure)
  $where = "workflow preset '$Workflow' step $($Index + 1)"
  $type = [string]$Step['type']
  $name = [string]$Step['name']
  if ($type -cnotin 'configure', 'build', 'test', 'package') { return New-PresetIssue 'workflow' "$where has type '$type'." }
  if (($Index -eq 0) -ne ($type -ceq 'configure')) {
    return New-PresetIssue 'workflow' "$where is $type '$name'; CMake wants one configure step, first."
  }
  $problem = Get-PresetTargetProblem -Graph $Graph -Kind $type -Name $name -FromFile $Graph.Presets['workflow'][$Workflow].File
  if ($problem) { return New-PresetIssue 'workflow' "$where names $type preset '$name', $problem." }
  if ($type -ceq 'configure') { return }
  try { $target = [string](Resolve-CMakePreset -Graph $Graph -Kind $type -Name $name)['configurePreset'] } catch { return }
  if ($target -cne $Configure) {
    New-PresetIssue 'workflow' "$where names $type preset '$name', which configures '$target', not the workflow's '$Configure'."
  }
}

function Get-PresetWorkflowIssue {
  param([Parameter(Mandatory)]$Graph, [string]$Name)
  $steps = @(Get-PresetList $Graph.Presets['workflow'][$Name].Preset['steps'])
  if ($steps.Count -eq 0) { return New-PresetIssue 'workflow' "workflow preset '$Name' has no steps." }
  $configure = [string]$steps[0]['name']
  for ($i = 0; $i -lt $steps.Count; $i++) {
    Get-PresetWorkflowStepIssue -Graph $Graph -Workflow $Name -Index $i -Step $steps[$i] -Configure $configure
  }
}

function Test-PresetWindowsCondition {
  param($Condition)
  if ($Condition -isnot [System.Collections.IDictionary] -or $Condition['type'] -cne 'equals') { return $false }
  $sides = @([string]$Condition['lhs'], [string]$Condition['rhs'])
  return (($sides -ccontains '${hostSystemName}') -and ($sides -ccontains 'Windows'))
}

# Visible configure presets whose resolved condition is equals ${hostSystemName} Windows, inherited or their own.
function Get-PresetWindowsName {
  param([Parameter(Mandatory)]$Graph)
  foreach ($name in @($Graph.Presets['configure'].Keys)) {
    if (Test-PresetHidden $Graph.Presets['configure'][$name].Preset) { continue }
    try { $resolved = Resolve-CMakePreset -Graph $Graph -Kind 'configure' -Name $name } catch { continue }
    if (Test-PresetWindowsCondition $resolved['condition']) { $name }
  }
}

# One spelling per directory: Windows paths ignore case, and a trailing separator names the same directory.
function ConvertTo-PresetDirKey {
  param([string]$Dir)
  return ($Dir -replace '\\', '/').TrimEnd('/').ToLowerInvariant()
}

function Get-PresetWindowsDirIssue {
  param([Parameter(Mandatory)]$Graph)
  $byDir = New-PresetMap
  foreach ($name in @(Get-PresetWindowsName -Graph $Graph)) {
    $dir = (Resolve-CMakePreset -Graph $Graph -Kind 'configure' -Name $name)['binaryDir']
    if (Test-PresetUnset $dir) { continue }
    $key = ConvertTo-PresetDirKey $dir
    if (-not $byDir.Contains($key)) { $byDir[$key] = [System.Collections.Generic.List[string]]::new() }
    $byDir[$key].Add("$name ($dir)")
  }
  foreach ($key in $byDir.Keys) {
    if ($byDir[$key].Count -gt 1) {
      New-PresetIssue 'windows-binarydir' "visible Windows configure presets share one binaryDir: $($byDir[$key] -join ', '); each needs its own."
    }
  }
}

function Get-CMakePresetIssue {
  <#
    .SYNOPSIS
      What breaks a presets graph without CMake refusing it on load, as Kind and Message items.
    .DESCRIPTION
      inherits: a missing, unreachable or cyclic parent. order: two parents give a field the preset does not set itself
      different values. reference: a visible build, test or package preset whose resolved configurePreset is missing,
      hidden or unreachable. workflow: a step that is not the one leading configure step, or names a missing, hidden or
      unreachable preset, or one that configures another preset. windows-binarydir: visible configure presets whose
      resolved condition is equals ${hostSystemName} Windows sharing a binaryDir. Other condition shapes are not graded.
  #>
  param([Parameter(Mandatory)]$Graph)
  $issues = [System.Collections.Generic.List[object]]::new()
  $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  $found = @(
    foreach ($kind in 'configure', 'build', 'test', 'package') {
      foreach ($name in @($Graph.Presets[$kind].Keys)) { Get-PresetEntryIssue -Graph $Graph -Kind $kind -Name $name }
    }
    foreach ($name in @($Graph.Presets['workflow'].Keys)) { Get-PresetWorkflowIssue -Graph $Graph -Name $name }
    Get-PresetWindowsDirIssue -Graph $Graph
  )
  # A broken base breaks every preset below it with the same message; one is enough.
  foreach ($issue in $found) { if ($seen.Add("$($issue.Kind)`n$($issue.Message)")) { $issues.Add($issue) } }
  return $issues.ToArray()
}

function Get-PresetRowIssue {
  param([Parameter(Mandatory)]$Graph, [string]$Row, [string]$Preset, [string]$BuildDir)
  $problem = Get-PresetTargetProblem -Graph $Graph -Kind 'configure' -Name $Preset -FromFile $Graph.RootFile
  if ($problem) { return New-PresetIssue 'psd1-preset' "row '$Row' names configure preset '$Preset', $problem." }
  try { $resolved = Resolve-CMakePreset -Graph $Graph -Kind 'configure' -Name $Preset } catch { return }
  $expected = '${sourceDir}/' + $BuildDir + '/'
  if ((ConvertTo-PresetDirKey ([string]$resolved['binaryDir'])) -cne (ConvertTo-PresetDirKey $expected)) {
    New-PresetIssue 'psd1-builddir' "row '$Row' builds in '$BuildDir', but '$Preset' resolves binaryDir to '$($resolved['binaryDir'])', not '$expected'."
  }
  if (-not (Test-PresetWindowsCondition $resolved['condition'])) {
    New-PresetIssue 'psd1-windows' "row '$Row' builds '$Preset', whose resolved condition is not equals `${hostSystemName} Windows, so the Windows checks cannot see it."
  }
}

function Get-CMakePresetBuildConfigIssue {
  <#
    .SYNOPSIS
      Where Build-Windows.config.psd1's rows and the presets disagree, as Kind and Message items.
    .DESCRIPTION
      psd1-preset: a row's Preset is missing or hidden. psd1-builddir: its resolved binaryDir is not ${sourceDir}/<BuildDir>/.
      psd1-duplicate: two rows share a BuildDir. psd1-windows: a row's preset is not Windows-conditioned, so the other checks
      would grade nothing. psd1-missing: visible Windows configure presets but no rows. The rows are graded as committed:
      BuildDirEnv and PresetEnv overrides are run-time choices, not the repository's.
    .PARAMETER Configurations
      The psd1's Build.Configurations; $null when the repository has no such file.
  #>
  param([Parameter(Mandatory)]$Graph, [AllowNull()][System.Collections.IDictionary]$Configurations)
  if ($null -eq $Configurations -or $Configurations.Count -eq 0) {
    $windows = @(Get-PresetWindowsName -Graph $Graph)
    if ($windows.Count -gt 0) {
      New-PresetIssue 'psd1-missing' ("visible Windows configure presets $($windows -join ', ') but no Build-Windows.config.psd1 rows; " +
        "the hub's Windows build reads its configurations from there.")
    }
    return
  }
  $rows = [string[]]@($Configurations.Keys)
  [Array]::Sort($rows, [StringComparer]::Ordinal)
  $byDir = New-PresetMap
  foreach ($row in $rows) {
    $buildDir = [string]$Configurations[$row]['BuildDir']
    Get-PresetRowIssue -Graph $Graph -Row $row -Preset ([string]$Configurations[$row]['Preset']) -BuildDir $buildDir
    $key = ConvertTo-PresetDirKey $buildDir
    if ($byDir.Contains($key)) {
      New-PresetIssue 'psd1-duplicate' "rows '$($byDir[$key])' and '$row' share BuildDir '$buildDir'."
    } else {
      $byDir[$key] = $row
    }
  }
}

Export-ModuleMember -Function Read-CMakePresetGraph, Resolve-CMakePreset, Get-CMakePresetCensus, Get-CMakePresetIssue,
  Get-CMakePresetBuildConfigIssue
