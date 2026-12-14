#requires -Version 7.0
# Install-LavapipeHost.ps1 runs in a child pwsh over stub modules; NOT covered: the real download, the loader's files and a runner's PATH.

# The stub Shared claims elevation, so a loader-only run that still registers its ICD shows in the log.
function Invoke-LavapipeHostProbe {
    param([Parameter(Mandatory)][string]$Text, [switch]$LoaderOnly)
    Invoke-InTestDir -Body { param($dir)
        $log = Join-Path $dir 'calls.log'
        $resultPath = Join-Path $dir 'result.json'
        $logText = ConvertTo-TestPwshLiteral -Value $log
        Write-TestFileTree -Root $dir -Files @{
            'windows/scripts/host/Install-LavapipeHost.ps1' = $Text
            'windows/scripts/modules/WindowsContainerImage.Common.psm1' = @"
function Install-LavapipeRuntime {
    param([string]`$Arch, [scriptblock]`$Lookup, [string]`$ArchiveDirectory, [string]`$Destination, [string]`$Operation, [string[]]`$RequiredFile, [switch]`$LoaderOnly)
    Add-Content -LiteralPath $logText -Value "install `$Arch loader-only=`$LoaderOnly"
    @{ MesaVersion = '2.3.4'; VulkanVersion = '1.2.3.4'; IcdName = 'lvp_icd.aarch64.json' }
}
function Register-LavapipeIcd { param([string]`$IcdPath) Add-Content -LiteralPath $logText -Value "register `$IcdPath" }
Export-ModuleMember -Function Install-LavapipeRuntime, Register-LavapipeIcd
"@
            'windows/scripts/modules/WindowsScripts.Shared.psm1' = @'
function Test-Elevated { $true }
function ConvertFrom-VersionsEnv { param([string]$Path) @{} }
Export-ModuleMember -Function Test-Elevated, ConvertFrom-VersionsEnv
'@
            'linux/scripts/01-core/versions.env' = ''
        }
        Copy-Item -LiteralPath (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsContainerImage.Bootstrap.psm1') -Destination (Join-Path $dir 'windows/scripts/modules')
        $hostScript = ConvertTo-TestPwshLiteral -Value (Join-Path $dir 'windows/scripts/host/Install-LavapipeHost.ps1')
        $toolDir = ConvertTo-TestPwshLiteral -Value (Join-Path $dir 'tools')
        $child = Join-Path $dir 'probe.ps1'
        [IO.File]::WriteAllText($child, @"
`$ErrorActionPreference = 'Stop'
Remove-Item -Path Env:VK_DRIVER_FILES, Env:VK_LOADER_DRIVERS_SELECT -ErrorAction SilentlyContinue
`$result = @(& $hostScript -Arch arm64 -ToolDir $toolDir -LoaderOnly:`$$($LoaderOnly.IsPresent) 6>`$null)
[ordered]@{ Count = `$result.Count; Icd = `$result[0].Icd; LoaderDir = `$result[0].LoaderDir; DriverFiles = "`$env:VK_DRIVER_FILES"; Select = "`$env:VK_LOADER_DRIVERS_SELECT" } |
    ConvertTo-Json -Compress | Set-Content -LiteralPath $(ConvertTo-TestPwshLiteral -Value $resultPath)
"@)
        $probe = Invoke-TestPwshProbe -Source "& $(ConvertTo-TestPwshLiteral -Value $child)"
        [pscustomobject]@{
            ExitCode = $probe.ExitCode; Output = $probe.Output; LoaderDir = Join-Path $dir 'tools' 'lavapipe'
            Log = @(if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log })
            Result = if (Test-Path -LiteralPath $resultPath) { Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json } else { $null }
        }
    }
}

function Assert-LavapipeHostLoaderOnly {
    param([Parameter(Mandatory)]$Probe)
    Assert-Equal 0 $Probe.ExitCode "the host script must run: $($Probe.Output)"
    Assert-Equal 'install arm64 loader-only=True' ($Probe.Log | Select-Object -First 1) 'the host forwards -LoaderOnly'
    Assert-Equal 1 $Probe.Log.Count 'loader-only registers no ICD'
    Assert-Equal 1 $Probe.Result.Count 'only the result reaches stdout'
    Assert-Equal '' $Probe.Result.Icd 'loader-only returns no ICD'
    Assert-Equal $Probe.LoaderDir $Probe.Result.LoaderDir 'the caller puts this directory on PATH'
    Assert-Equal '|' (($Probe.Result.DriverFiles, $Probe.Result.Select) -join '|') 'loader-only sets no driver variable'
}

function Assert-LavapipeHostFull {
    param([Parameter(Mandatory)]$Probe)
    Assert-Equal 0 $Probe.ExitCode "the host script must run: $($Probe.Output)"
    $icd = Join-Path $Probe.LoaderDir 'lvp_icd.aarch64.json'
    Assert-Equal "install arm64 loader-only=False|register $icd" ($Probe.Log -join '|') 'an elevated full install registers its ICD'
    Assert-Equal $icd $Probe.Result.Icd 'a full install returns its ICD'
    Assert-Equal "$icd|*lvp_icd*" (($Probe.Result.DriverFiles, $Probe.Result.Select) -join '|') 'a full install selects lavapipe'
}

Describe 'Install-LavapipeHost.ps1 -LoaderOnly' {
    It 'installs the loader alone, sets no driver and registers nothing, and leaves the full install as it was' {
        $source = Get-TestRepoText -Path 'windows/scripts/host/Install-LavapipeHost.ps1'
        Assert-LavapipeHostLoaderOnly (Invoke-LavapipeHostProbe -Text $source -LoaderOnly)
        Assert-LavapipeHostFull (Invoke-LavapipeHostProbe -Text $source)
    }

    It 'detects a dropped switch forward and a loader-only run that falls through to the ICD' {
        $source = Get-TestRepoText -Path 'windows/scripts/host/Install-LavapipeHost.ps1'
        foreach ($case in @(
                @{ Find = ' -LoaderOnly:$LoaderOnly'; Expected = 'the host forwards -LoaderOnly' },
                @{ Find = "    return @{ Icd = ''; LoaderDir = `$lavapipeDir; VulkanInfo = `$vulkanInfo }"; Expected = 'loader-only registers no ICD' })) {
            $mutant = Update-TestLiteralText -Text $source -Find $case.Find -Replace ''
            Assert-Throws { Assert-LavapipeHostLoaderOnly (Invoke-LavapipeHostProbe -Text $mutant -LoaderOnly) } -MessagePattern $case.Expected
        }
    }
}
