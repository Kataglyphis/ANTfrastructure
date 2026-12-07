#requires -Version 7.0
# Install-Lavapipe: the URL builders, the arch->pin mapping and the loader-zip layout; no downloads.

. (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsContainerImage.Common.psm1' -FunctionName 'Assert-LavapipeReleaseVersion', 'Get-LavapipeArchFact', 'Get-LavapipeAssetUrl')

Describe 'Install-Lavapipe: the mmozeiko release asset' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsContainerImage.Common.psm1' -FunctionName 'Get-LavapipeWindowsUrl')

    It 'builds the arch-suffixed asset URL' {
        Assert-Equal 'https://github.com/mmozeiko/build-mesa/releases/download/26.2.3/mesa-lavapipe-x64-26.2.3.7z' `
            (Get-LavapipeWindowsUrl -Version '26.2.3' -Arch 'amd64') 'x64 URL'
        Assert-Equal 'https://github.com/mmozeiko/build-mesa/releases/download/26.2.3/mesa-lavapipe-arm64-26.2.3.7z' `
            (Get-LavapipeWindowsUrl -Version '26.2.3' -Arch 'arm64') 'arm64 URL'
    }

    It 'refuses a version that is not x.y.z' {
        foreach ($bad in @('', '26.2', 'v26.2.3', '26.2.3.1')) {
            Assert-Throws { Get-LavapipeWindowsUrl -Version $bad -Arch 'amd64' } "version '$bad'" -MessagePattern 'LAVAPIPE_VERSION'
        }
    }
}

Describe 'Install-Lavapipe: the LunarG loader zip' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsContainerImage.Common.psm1' -FunctionName 'Get-VulkanRuntimeComponentsUrl')

    It 'builds the x64 URL under windows/ and the arm64 one under warm/' {
        Assert-Equal 'https://sdk.lunarg.com/sdk/download/1.4.357.0/windows/VulkanRT-X64-1.4.357.0-Components.zip' `
            (Get-VulkanRuntimeComponentsUrl -Version '1.4.357.0' -Arch 'amd64') 'x64 URL'
        Assert-Equal 'https://sdk.lunarg.com/sdk/download/1.4.357.0/warm/VulkanRT-ARM64-1.4.357.0-Components.zip' `
            (Get-VulkanRuntimeComponentsUrl -Version '1.4.357.0' -Arch 'arm64') 'arm64 URL'
    }

    It 'refuses a version that is not four-part' {
        foreach ($bad in @('', '1.4.357', 'v1.4.357.0')) {
            Assert-Throws { Get-VulkanRuntimeComponentsUrl -Version $bad -Arch 'amd64' } "version '$bad'" -MessagePattern 'VULKAN_RT_WINDOWS_VERSION'
        }
    }
}

Describe 'Install-Lavapipe: the versions.env pin names' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsContainerImage.Common.psm1' -FunctionName 'Get-LavapipePinName')

    It 'maps each arch and kind to its versions.env key' {
        Assert-Equal 'LAVAPIPE_WINDOWS_X64_SHA256' (Get-LavapipePinName -Arch 'amd64' -Kind 'mesa') 'amd64 mesa pin'
        Assert-Equal 'LAVAPIPE_WINDOWS_ARM64_SHA256' (Get-LavapipePinName -Arch 'arm64' -Kind 'mesa') 'arm64 mesa pin'
        Assert-Equal 'VULKAN_RT_WINDOWS_ZIP_SHA256' (Get-LavapipePinName -Arch 'amd64' -Kind 'loader') 'amd64 loader pin'
        Assert-Equal 'VULKAN_RT_WINDOWS_ARM64_ZIP_SHA256' (Get-LavapipePinName -Arch 'arm64' -Kind 'loader') 'arm64 loader pin'
    }
}

Describe 'Install-Lavapipe version guard' {
    It 'detects removal of the shared version check' {
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsContainerImage.Common.psm1' `
            -FunctionName Assert-LavapipeReleaseVersion -Find 'if ($Version -notmatch $Pattern)' -Replace 'if ($false)' `
            -Expected 'expected an exception but none was thrown' -IncludeControl -Body {
            Assert-Throws {
                Assert-MutLavapipeReleaseVersion -Version 'v1.4.357.0' -Pattern '^\d+\.\d+\.\d+\.\d+$' -FailureMessage 'release shape is rejected'
            } -MessagePattern 'release shape is rejected'
        }
    }
}

function Get-LavapipeRegistryPrelude {
    return @'
function New-Item {
    param([string]$Path, [switch]$Force)
    $State.Calls.Add(@{ Name = 'key'; Path = $Path; Force = [bool]$Force })
}
function New-ItemProperty {
    param([string]$LiteralPath, [string]$Name, [int]$Value, [string]$PropertyType, [switch]$Force)
    $State.Calls.Add(@{ Name = 'value'; Path = $LiteralPath; Icd = $Name; Value = $Value; Type = $PropertyType; Force = [bool]$Force })
    if ($State.FailWrite) { throw 'registry write failed' }
}
'@
}

function New-LavapipeRegistryModuleArguments {
    param([Parameter(Mandatory)][object]$State)
    return @{
        ScriptPath = 'windows/scripts/modules/WindowsContainerImage.Common.psm1'
        FunctionName = @('Register-LavapipeIcd')
        Prefix = 'Mut'
        FixtureState = $state
        Prelude = Get-LavapipeRegistryPrelude
    }
}

Describe 'Lavapipe ICD registration' {
    It 'creates the loader key and writes the ICD path as a zero DWORD; mutation control checks the property write' {
        $module = New-LavapipeRegistryModuleArguments -State (New-TestCallState @{ FailWrite = $false })
        Invoke-TestFunctionMutations -ModuleArguments $module -Find 'New-ItemProperty -LiteralPath $key -Name $IcdPath -Value 0 -PropertyType DWord -Force | Out-Null' -Replace '' -Expected 'registry key and ICD property are both written' -IncludeControl -Body {
            param($state)
            $state.Calls.Clear()
            Register-MutLavapipeIcd -IcdPath 'C:\runtime\lavapipe\lvp_icd.x86_64.json'
            Assert-Equal 2 $state.Calls.Count 'registry key and ICD property are both written'
            Assert-Equal 'key|value' ($state.Calls.Name -join '|')
            Assert-Equal 'HKLM:\SOFTWARE\Khronos\Vulkan\Drivers' $state.Calls[0].Path
            Assert-True $state.Calls[0].Force
            Assert-Equal $state.Calls[0].Path $state.Calls[1].Path
            Assert-Equal 'C:\runtime\lavapipe\lvp_icd.x86_64.json' $state.Calls[1].Icd
            Assert-Equal 0 $state.Calls[1].Value
            Assert-Equal 'DWord' $state.Calls[1].Type
            Assert-True $state.Calls[1].Force
        }
    }

    It 'propagates registry write failures' {
        $state = New-TestCallState @{ FailWrite = $true }
        $module = New-LavapipeRegistryModuleArguments -State $state
        Invoke-WithFunctionModule @module -Body {
            param($state)
            Assert-Throws { Register-MutLavapipeIcd -IcdPath 'C:\runtime\lavapipe\lvp_icd.aarch64.json' } -MessagePattern 'registry write failed'
            Assert-Equal 'key|value' ($state.Calls.Name -join '|') 'the registry failure is not swallowed'
        }
    }
}

Describe 'Install-Lavapipe: the loader-zip layout' {
    # The extraction has ONE owner: the shared image module Install-Lavapipe and Install-VulkanLoader both call.
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows\scripts\modules\WindowsContainerImage.Common.psm1' -FunctionName 'Expand-VulkanRuntimeComponents')

    function New-FakeLoaderZip {
        # The real zips: x64 nests its binaries under x64\ beside an x86\ pair, arm64 keeps them at the root.
        param([string]$Path, [string]$Arch)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::Open($Path, 'Create')
        try {
            if ($Arch -eq 'amd64') {
                $names = @(
                    'VulkanRT-X64-1.4.357.0-Components/x64/vulkan-1.dll',
                    'VulkanRT-X64-1.4.357.0-Components/x64/vulkaninfo.exe',
                    'VulkanRT-X64-1.4.357.0-Components/x86/vulkan-1.dll',
                    'VulkanRT-X64-1.4.357.0-Components/x86/vulkaninfo.exe',
                    'VulkanRT-X64-1.4.357.0-Components/VulkanRT-License.txt')
            } else {
                $names = @(
                    'VulkanRT-ARM64-1.4.357.0-Components/vulkan-1.dll',
                    'VulkanRT-ARM64-1.4.357.0-Components/vulkaninfo.exe',
                    'VulkanRT-ARM64-1.4.357.0-Components/VulkanRT-License.txt')
            }
            foreach ($n in $names) {
                $entry = $zip.CreateEntry($n)
                $stream = $entry.Open()
                $bytes = [System.Text.Encoding]::ASCII.GetBytes("from $n")
                $stream.Write($bytes, 0, $bytes.Length)
                $stream.Dispose()
            }
        } finally { $zip.Dispose() }
    }

    It 'extracts the arch pair flat, never the other arch' {
        Invoke-InTestDir { param($dir)
            foreach ($case in @(
                    @{ Arch = 'amd64'; Prefix = 'x64/'; Expect = 'from VulkanRT-X64-1.4.357.0-Components/x64/vulkan-1.dll' },
                    @{ Arch = 'arm64'; Prefix = ''; Expect = 'from VulkanRT-ARM64-1.4.357.0-Components/vulkan-1.dll' })) {
                $zip = Join-Path $dir "$($case.Arch).zip"
                New-FakeLoaderZip -Path $zip -Arch $case.Arch
                $out = Join-Path $dir "out-$($case.Arch)"
                Expand-VulkanRuntimeComponents -ZipPath $zip -Destination $out -BinPrefix $case.Prefix -BinNames @('vulkan-1.dll', 'vulkaninfo.exe')
                Assert-Equal $case.Expect (Get-Content (Join-Path $out 'vulkan-1.dll') -Raw) "the $($case.Arch) loader won, never the other arch"
                Assert-True (Test-Path (Join-Path $out 'vulkaninfo.exe')) "$($case.Arch) vulkaninfo extracted"
                Assert-True (Test-Path (Join-Path $out 'VulkanRT-License.txt')) "$($case.Arch) licence extracted"
            }
        }
    }

    It 'fails loudly when a wanted entry is absent' {
        Invoke-InTestDir { param($dir)
            $zip = Join-Path $dir 'empty.zip'
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $z = [System.IO.Compression.ZipFile]::Open($zip, 'Create')
            try { $e = $z.CreateEntry('unrelated.txt'); $s = $e.Open(); $s.Dispose() } finally { $z.Dispose() }
            Assert-Throws { Expand-VulkanRuntimeComponents -ZipPath $zip -Destination (Join-Path $dir 'out') } `
                'no matching entry' -MessagePattern 'expected exactly 1'
        }
    }
}

Describe 'Install-Lavapipe: the script reads no variable it never sets' {
    # Under strict mode a stale name throws at that line: 665b4df2 left ${vulkanVersion} behind and the merge stage died there.
    It 'reads only parameters, assigned and loop variables, and automatic ones' {
        $path = Join-Path (Get-RepoRoot) 'windows\scripts\host\Install-Lavapipe.ps1'
        $ast = (Get-TestScriptAst -ScriptPath $path)
        $find = { param($type) $ast.FindAll({ param($n) $n -is $type }.GetNewClosure(), $true) }
        $set = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($p in (& $find ([System.Management.Automation.Language.ParameterAst]))) { [void]$set.Add($p.Name.VariablePath.UserPath) }
        foreach ($f in (& $find ([System.Management.Automation.Language.ForEachStatementAst]))) { [void]$set.Add($f.Variable.VariablePath.UserPath) }
        foreach ($a in (& $find ([System.Management.Automation.Language.AssignmentStatementAst]))) {
            foreach ($v in $a.Left.FindAll({ param($n) $n -is [System.Management.Automation.Language.VariableExpressionAst] }, $true)) { [void]$set.Add($v.VariablePath.UserPath) }
        }
        $automatic = 'true', 'false', 'null', '_', 'PSItem', 'args', 'input', 'LASTEXITCODE', 'PSScriptRoot', 'PSCommandPath', 'MyInvocation', 'Matches', 'ErrorActionPreference', 'ProgressPreference', 'PSBoundParameters'
        $unset = @(& $find ([System.Management.Automation.Language.VariableExpressionAst]) |
            Where-Object { -not ($_.VariablePath.IsDriveQualified -or $_.VariablePath.IsScript -or $_.VariablePath.IsGlobal) } |
            ForEach-Object { $_.VariablePath.UserPath } |
            Where-Object { -not $set.Contains($_) -and $_ -notin $automatic } | Sort-Object -Unique)
        Assert-Equal '' ($unset -join ', ') 'variables read but never set'
    }
}
