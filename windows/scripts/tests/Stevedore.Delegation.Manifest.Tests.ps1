#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: real file ACLs, signed runtime loading, live task registration or an actual administrator token.

function New-DelegationManifestIdentity {
    param([string]$Tag = 'local/kataglyphis:dev-winamd64', [string]$Suffix = '1', [string]$ConfigSuffix = '2')
    $config = ($ConfigSuffix + '0') * 32
    [pscustomobject]@{ Tag = $Tag; Manifest = "sha256:$($Suffix * 64)"; Config = "sha256:$config" }
}

function Get-DelegationManifestHash {
    param([string]$Path)
    return ConvertTo-HostSha256Hex $Path
}

function New-DelegationManifestState {
    param([switch]$OneShot)
    $root = Join-Path ([IO.Path]::GetTempPath()) 'ant-delegation-manifest-fixture'
    $files = @(Get-DelegatedMaintenancePayload | ForEach-Object {
        $relative = $_
        [pscustomobject]@{ path = $relative; sha256 = Get-DelegationManifestHash (Join-Path $root $relative) }
    })
    $runtime = 'runtime\pwsh.exe'
    $files += [pscustomobject]@{ path = $runtime; sha256 = Get-DelegationManifestHash (Join-Path $root $runtime) }
    $toolsRoot = Join-Path $root 'tools'
    $tools = @('buildctl.exe', 'nerdctl.exe' | ForEach-Object {
        $path = Join-Path $toolsRoot $_
        [pscustomobject]@{ name = $_; path = $path; sha256 = Get-DelegationManifestHash $path }
    })
    $identities = @()
    if ($OneShot) { $identities = @(New-DelegationManifestIdentity) }
    $manifest = [pscustomobject]@{ schema = 3; keep_gib = 150; namespace = 'buildkit'; buildkit = 'npipe:////./pipe/buildkitd';
        containerd = '\\.\pipe\containerd-containerd'; reader_sid = 'S-1-5-21-1-2-3-1001'; files = $files; tools = $tools; one_shot = $identities }
    [pscustomobject]@{ Root = $root; ToolsRoot = $toolsRoot; Manifest = $manifest; OneShotJson = '' }
}

function Get-DelegationManifestCases {
    return @(
            @{Find='if ($manifest.schema -ne 3 -or $manifest.keep_gib -ne 150 -or $manifest.namespace -cne ''buildkit'')';Change={param($x) $x.Manifest.keep_gib=1}},
            @{Find='if ($manifest.buildkit -cne ''npipe:////./pipe/buildkitd'' -or $manifest.containerd -cne ''\\.\pipe\containerd-containerd'')';Change={param($x) $x.Manifest.buildkit='npipe://other'}},
            @{Find='if ($manifest.files.Count -le @(Get-DelegatedMaintenancePayload).Count -or $manifest.tools.Count -ne 2)';Change={param($x) $x.Manifest.files=@($x.Manifest.files|Where-Object path -NE 'runtime\pwsh.exe')}},
            @{Find='Assert-HostDistinct $paths';Replace='$null = $paths #';Change={param($x) $x.Manifest.files+=$x.Manifest.files[0]}},
            @{Find='if ($required -cnotin $paths)';Change={param($x) $x.Manifest.files[0].path='runtime\replacement.exe'; $x.Manifest.files[0].sha256=Get-DelegationManifestHash (Join-Path $x.Root 'runtime\replacement.exe')}},
            @{Find='if (-not $target.StartsWith($Root.TrimEnd(''\'') + ''\'', [StringComparison]::OrdinalIgnoreCase))';Change={param($x) $path=[IO.Path]::GetFullPath((Join-Path $x.Root '../escape')); $x.Manifest.files+=[pscustomobject]@{path='..\escape';sha256=Get-DelegationManifestHash $path}}},
            @{Find='if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -cne $file.sha256)';Change={param($x) $x.Manifest.files[0].sha256='b'*64}},
            @{Find='if ($tool.path -cne (Join-Path $layout.Tools $tool.name))';Change={param($x) $x.Manifest.tools[0].path=Join-Path $x.Root 'other.exe'; $x.Manifest.tools[0].sha256=Get-DelegationManifestHash (Join-Path $x.Root 'other.exe')}},
            @{Find='if ((Get-FileHash -LiteralPath $tool.path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $tool.sha256)';Change={param($x) $x.Manifest.tools[0].sha256='b'*64}}
        )
}

function Assert-DelegationManifestRefusal {
    param($State)
    Assert-Throws { Read-MutDelegatedMaintenanceManifest $State.Root } -MessagePattern 'differs|differ|incomplete|duplicates|missing|escapes|changed|reinstall'
}

function Set-DelegationManifestPlanJson {
    param($State, [int]$Schema, [AllowEmptyCollection()][object[]]$Identities)
    $State.OneShotJson = @{ schema = $Schema; images = @($Identities) } | ConvertTo-Json -Depth 5
}

function Set-DelegationManifestPayloadFile {
    param($State, [AllowEmptyCollection()][object[]]$Identities)
    $State.Manifest.files += [pscustomobject]@{ path = 'one-shot-images.json'; sha256 = Get-DelegationManifestHash (Join-Path $State.Root 'one-shot-images.json') }
    Set-DelegationManifestPlanJson $State 1 $Identities
}

function Assert-DelegationManifestMutation {
    param($State, [Parameter(Mandatory)][scriptblock]$Body, [Parameter(Mandatory)][string]$Find, [AllowEmptyString()][string]$Replace = '', [string]$MessagePattern = 'expected an exception', [switch]$Control)
    if ($Control) { Invoke-DelegationModuleFixture -Kind Manifest -State $State -Body $Body }
    Assert-Throws { Invoke-DelegationModuleFixture -Kind Manifest -State $State -Body $Body -Find $Find -Replace $Replace } -MessagePattern $MessagePattern
}

Describe 'Delegated maintenance closure and policy manifest' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Manifest)
    }

    It 'loads the complete fixed policy through the same production reader' {
        Invoke-DelegationModuleFixture -Kind Manifest -State (New-DelegationManifestState) -Body {
            param($State)
            $manifest = Read-MutDelegatedMaintenanceManifest $State.Root
            Assert-Equal 150 $manifest.keep_gib
            Assert-Equal 11 $manifest.files.Count
            Assert-Equal 2 $manifest.tools.Count
        }
    }

    It 'binds every installed hash to its own path' {
        $state = New-DelegationManifestState
        Invoke-DelegationModuleFixture -Kind Manifest -State $state -Body { param($State) Read-MutDelegatedMaintenanceManifest $State.Root }
        Assert-DelegationManifestMutation $state -Find 'Get-FileHash -LiteralPath $target -Algorithm SHA256' `
            -Replace 'Get-FileHash -LiteralPath (Join-Path $Root ''runtime\pwsh.exe'') -Algorithm SHA256' `
            -Body { param($State) Read-MutDelegatedMaintenanceManifest $State.Root } -MessagePattern 'Installed maintenance file changed'
    }

    It 'tells an operator with a schema 2 installation to reinstall with -Replace' {
        $state = New-DelegationManifestState
        $state.Manifest.schema = 2
        $upgrade = {
            param($State)
            Assert-Throws { Read-MutDelegatedMaintenanceManifest $State.Root } -MessagePattern 'schema 2 is older; reinstall it with Install-StevedoreMaintenance\.ps1 -Apply -Replace'
        }
        Assert-DelegationManifestMutation $state -Find 'if ($manifest.schema -lt 3)' -Replace 'if ($false)' -Body $upgrade -MessagePattern 'does not match' -Control
    }

    It 'refuses widened policy endpoints omitted files duplicates traversal and hash drift' {
        foreach ($recipe in Get-DelegationManifestCases) {
            $state = New-DelegationManifestState
            & $recipe.Change $state
            Invoke-DelegationModuleFixture -Kind Manifest -State $state -Body { param($State) Assert-DelegationManifestRefusal $State }
        }
    }

    It 'mutation-tests that policy endpoint and mandatory-closure guards can fail' {
        $recipes = @(Get-DelegationManifestCases)
        foreach ($recipe in $recipes) {
            $state=New-DelegationManifestState
            & $recipe.Change $state
            Assert-DelegationManifestMutation $state -Find $recipe.Find -Replace ($recipe['Replace'] ?? 'if ($false)') -Body {
                param($State)
                Assert-DelegationManifestRefusal $State
            }
        }
    }

    It 'validates one-shot identities and the plan schema' {
        Invoke-DelegationModuleFixture -Kind Manifest -State (New-DelegationManifestState) -Body {
            param($State)
            $identity = New-DelegationManifestIdentity
            $null = Assert-MutDelegatedMaintenanceOneShotIdentities @($identity)
            Assert-Throws { Assert-MutDelegatedMaintenanceOneShotIdentities @($identity, $identity) } -MessagePattern 'duplicate tags'
            $alias = $identity.PSObject.Copy()
            $alias.Tag = 'docker.io/' + $identity.Tag
            Assert-Throws { Assert-MutDelegatedMaintenanceOneShotIdentities @($identity, $alias) } -MessagePattern 'duplicate tags'
            $invalid = $identity.PSObject.Copy()
            $invalid.Manifest = 'sha256:invalid'
            Assert-Throws { Assert-MutDelegatedMaintenanceOneShotIdentities @($invalid) } -MessagePattern 'manifest ID is invalid'
            Set-DelegationManifestPlanJson $State 1 @($identity)
            $read = @(Read-MutDelegatedMaintenanceOneShotPlan 'one-shot-images.json')
            Assert-Equal 1 $read.Count
            Assert-Equal $identity.Config $read[0].Config
            Set-DelegationManifestPlanJson $State 2 @($identity)
            Assert-Throws { Read-MutDelegatedMaintenanceOneShotPlan 'one-shot-images.json' } -MessagePattern 'plan schema differs'
        }
    }

    It 'checks the installed one-shot payload against the manifest identities' {
        $state = New-DelegationManifestState -OneShot
        $identity = $state.Manifest.one_shot[0]
        Set-DelegationManifestPayloadFile $state @($identity)
        Invoke-DelegationModuleFixture -Kind Manifest -State $state -Body {
            param($State)
            $manifest = Read-MutDelegatedMaintenanceManifest $State.Root
            Assert-Equal 1 $manifest.one_shot.Count
            Assert-Equal 12 $manifest.files.Count
        }
        Set-DelegationManifestPlanJson $state 1 @(New-DelegationManifestIdentity -Suffix '2')
        Assert-Throws {
            Invoke-DelegationModuleFixture -Kind Manifest -State $state -Body { param($State) Read-MutDelegatedMaintenanceManifest $State.Root }
        } -MessagePattern 'plan and manifest differ'
        Assert-DelegationManifestMutation $state -Find "Assert-HostIdentityEqual @(Get-DelegatedMaintenanceOneShotIdentities `$manifest) `$identities @('Tag', 'Manifest', 'Config') 'Installed one-shot plan and manifest differ.'" -Body {
            param($State) Assert-Throws { Read-MutDelegatedMaintenanceManifest $State.Root } -MessagePattern 'plan and manifest differ'
        }
    }

    It 'requires a plan payload exactly when identities are installed' {
        $state = New-DelegationManifestState -OneShot
        $body = { param($State) Assert-Throws { Read-MutDelegatedMaintenanceManifest $State.Root } -MessagePattern 'one-shot payload differs' }
        Invoke-DelegationModuleFixture -Kind Manifest -State $state -Body $body
        Assert-DelegationManifestMutation $state -Body $body -Find '$identities.Count -gt 0' -Replace '$false'
        $empty = New-DelegationManifestState
        Set-DelegationManifestPayloadFile $empty @()
        $emptyBody = { param($State) Assert-Throws { Read-MutDelegatedMaintenanceManifest $State.Root } -MessagePattern 'one-shot payload differs' }
        Invoke-DelegationModuleFixture -Kind Manifest -State $empty -Body $emptyBody
        Assert-DelegationManifestMutation $empty -Body $emptyBody -Find '$identities.Count -eq 0' -Replace '$false'
    }

    It 'mutation-tests one-shot identity, schema and payload guards' {
        $identity = New-DelegationManifestIdentity
        $invalid = $identity.PSObject.Copy()
        $invalid.Manifest = 'sha256:invalid'
        $recipes = @(
            @{ Find = 'if ($identity.Manifest -isnot [string] -or $identity.Manifest -cnotmatch ''^sha256:[0-9a-f]{64}$'')'; Identity = $invalid; Pattern = 'manifest ID is invalid' },
            @{ Find = 'if (@($tags | Group-Object -CaseSensitive | Where-Object { $_.Count -ne 1 }).Count)'; Identity = $identity; Pattern = 'duplicate tags'; Duplicate = $true }
        )
        foreach ($recipe in $recipes) {
            $state = New-DelegationManifestState
            $body = {
                param($State)
                $identities = if ($State.Duplicate) { $alias = $State.Identity.PSObject.Copy(); $alias.Tag = 'docker.io/' + $State.Identity.Tag; @($State.Identity, $alias) } else { @($State.Identity) }
                Assert-Throws { Assert-MutDelegatedMaintenanceOneShotIdentities $identities } -MessagePattern $State.Pattern
            }
            $state | Add-Member -NotePropertyName Identity -NotePropertyValue $recipe.Identity
            $state | Add-Member -NotePropertyName Pattern -NotePropertyValue $recipe.Pattern
            $state | Add-Member -NotePropertyName Duplicate -NotePropertyValue ($recipe['Duplicate'] -eq $true)
            Assert-DelegationManifestMutation $state -Find $recipe.Find -Replace 'if ($false)' -Body $body -Control
        }
        $state = New-DelegationManifestState
        Set-DelegationManifestPlanJson $state 2 @($identity)
        $body = { param($State) Assert-Throws { Read-MutDelegatedMaintenanceOneShotPlan 'one-shot-images.json' } -MessagePattern 'plan schema differs' }
        Assert-DelegationManifestMutation $state -Find '$plan.schema -ne 1' -Replace '$false' -Body $body -Control
    }
}
