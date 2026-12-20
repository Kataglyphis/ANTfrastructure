#requires -Version 7.0
# NOT covered: real containerd access, protected task execution, concurrent image changes or reclaimed bytes.

# Dropping the guarded line must turn the refusal the exercise expects into a silent pass.
function Invoke-DelegationInventoryGuardMutation {
    param([Parameter(Mandatory)][string]$FunctionName, [Parameter(Mandatory)][string]$Find, [string]$Replace = '', [Parameter(Mandatory)][scriptblock]$Body)
    Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Inventory.psm1' -FunctionName $FunctionName -Find $Find -Replace $Replace -Expected 'expected an exception' -IncludeControl -Body $Body
}

Describe 'Delegated immutable image inventory' {
    $script:hostSum = "Set-StrictMode -Version Latest; Import-Module '$(Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsHostMaintenance.Common.psm1')' -ErrorAction Stop"
    Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
    Import-Module (Join-Path $PSScriptRoot 'HostMaintenance.Fixture.psm1') -ErrorAction Stop

    It 'refuses incomplete malformed and repeated raw image identities' {
        $exercise = {
            $good = New-DelegationFixtureImageListing
            $line = $good | ConvertTo-Json -Compress
            $tags = @(ConvertTo-MutDelegatedImageTags @($line))
            Assert-Equal 1 $tags.Count
            $details = @([pscustomobject]@{ Manifest = $good.ID; Config = $good.ID })
            Assert-Equal $good.ID @(ConvertTo-MutDelegatedImageInventory $tags $details)[0].Config
            $untagged = New-DelegationFixtureImageListing -Untagged | ConvertTo-Json -Compress
            Assert-Throws { ConvertTo-MutDelegatedImageTags @($untagged) } -MessagePattern 'Untagged'
            Assert-Throws { ConvertTo-MutDelegatedImageInventory $tags @() } -MessagePattern 'identity is unknown'
            Assert-Throws { ConvertTo-MutDelegatedImageTags @($line, $line) } -MessagePattern 'duplicate tags'
            Assert-DelegationPropertyRefusals -Prototype $good -Fault @(@{ Name = 'two names' }, @{ ID = 'short' }, @{ ID = @($good.ID, $good.ID) }) -MessagePattern 'identity is unknown' -Body {
                param($changed)
                ConvertTo-MutDelegatedImageTags @($changed | ConvertTo-Json -Compress)
            }
            Assert-Throws { ConvertTo-MutDelegatedImageTags @('{"Name":"example/store:current"}') } -MessagePattern 'identity is unknown'
        }
        Invoke-WithFunctionModule -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Inventory.psm1' -FunctionName 'ConvertTo-DelegatedImageTags', 'ConvertTo-DelegatedImageInventory' -Prelude (Get-DelegationHelperPrelude) -Body $exercise
    }

    It 'resolves raw digest-qualified aliases through one immutable manifest lookup' {
        $manifest = 'sha256:' + ('a' * 64)
        $config = 'sha256:' + ('b' * 64)
        $names = @(
            ('example/store:current@' + $manifest)
            ('local/kataglyphis:arm64-acceptance-fixture@' + $manifest)
        )
        $state = [pscustomobject]@{ Manifest = $manifest; Config = $config; Names = $names;
            Details = @([pscustomobject]@{ Id = $config; RepoTags = @(); RepoDigests = @('example/store@' + $manifest) }) }
        $exercise = {
            param($State)
            $problem = ''
            $actual = @()
            try { $actual = @(Get-MutDelegatedContainerdInventory @{} fixture aliases -Kind image) }
            catch { $problem = $_.Exception.Message }
            Assert-Equal '' $problem 'immutable manifest selectors must resolve digest-qualified aliases'
            Assert-Equal 2 $actual.Count
            Assert-Equal ($State.Names -join '|') (($actual | ForEach-Object Tag) -join '|')
            foreach ($row in $actual) {
                Assert-Equal $State.Manifest $row.Manifest
                Assert-Equal $State.Config $row.Config
            }
        }
        $cases = @(
            New-DelegationFixtureMutation 'ForEach-Object Manifest | Sort-Object -Unique' 'ForEach-Object Tag | Sort-Object -Unique' 'immutable manifest selectors'
            New-DelegationFixtureMutation 'ForEach-Object Manifest | Sort-Object -Unique' 'ForEach-Object Manifest' 'immutable manifest selectors'
        )
        Invoke-TestFunctionMutations -ModuleArguments (Get-DelegationModuleArguments ImageInventory $state) -Case $cases -IncludeControl -Body $exercise
        $refusal = {
            param($State)
            Assert-Throws { Get-MutDelegatedContainerdInventory @{} fixture aliases -Kind image } -MessagePattern 'identity is unknown'
        }
        $valid = $state.Details[0]
        foreach ($case in (Get-DelegationFixtureIdentityCases $valid ([pscustomobject]@{ Id = 'short' }))) {
            $state.Details = $case.Entries
            Invoke-DelegationModuleFixture -Kind ImageInventory -State $state -Body $refusal
        }
    }

    It 'inventories build-step leftovers and lists unknown containers only in a report' {
        $nerdctl = New-DelegationFixtureContainer -Labels none
        $odd = New-DelegationFixtureContainer -Id 'probe-1' -Image 'example/odd:1' -Labels none
        $state = [pscustomobject]@{ Ids = @('ng8a4fmpr5hmb23233igwrmfm', $nerdctl.Id); Details = @((New-DelegationFixtureStepContainer), $nerdctl); Odd = $odd;
            Calls = [Collections.Generic.List[string]]::new(); Modules = Join-Path (Get-RepoRoot) 'windows/scripts/modules' }
        Invoke-DelegationModuleFixture -Kind ContainerInventory -State $state -Body {
            param($State)
            $records = @(Get-MutDelegatedContainerdInventory @{} fixture before -Kind container)
            Assert-Equal 'buildkit-step|nerdctl' (($records | ForEach-Object Kind) -join '|')
            $State.Ids += 'probe-1'; $State.Details += $State.Odd
            Assert-Throws { Get-MutDelegatedContainerdInventory @{} fixture before -Kind container } -MessagePattern 'identity is unknown'
            $report = @(Get-MutDelegatedContainerdInventory @{} fixture before -Kind container -Tolerant)
            Assert-Equal 'buildkit-step|nerdctl|unknown' (($report | ForEach-Object Kind) -join '|')
            Assert-Equal 'example/odd:1' $report[2].Image
            $State.Details[0] = New-DelegationFixtureStepContainer -Running
            Assert-Throws { Get-MutDelegatedContainerdInventory @{} fixture before -Kind container } -MessagePattern 'active or unknown'
            Assert-Equal 'running' @(Get-MutDelegatedContainerdInventory @{} fixture before -Kind container -Tolerant)[0].Status
            $State.Ids = @('--all')
            $State.Calls.Clear()
            Assert-Throws { Get-MutDelegatedContainerdInventory @{} fixture before -Kind container -Tolerant } -MessagePattern 'identity is unknown'
            Assert-Equal 1 $State.Calls.Count 'an option-shaped id must never reach the inspect command line'
        }
    }

    It 'summarizes BuildKit usage per record type and counts only private idle bytes as reclaimable' {
        $exercise = {
            $summary = @(Get-MutDelegatedUsageSummary (Get-HostBuildCacheUsage))
            Assert-Equal 'exec.cachemount:1:7:7|regular:3:18:10' (($summary | ForEach-Object { '{0}:{1}:{2}:{3}' -f $_.type, $_.records, $_.bytes, $_.private_unused_bytes }) -join '|')
            Assert-Equal 0 @(Get-MutDelegatedUsageSummary @()).Count
            $held = [pscustomobject]@{ id = 'held'; recordType = 'regular'; size = 5; shared = $false; inUse = $true }
            Assert-Equal 'regular:1:5:0' (@(Get-MutDelegatedUsageSummary @($held)) | ForEach-Object { '{0}:{1}:{2}:{3}' -f $_.type, $_.records, $_.bytes, $_.private_unused_bytes }) 'a store with no idle record left sums to zero'
        }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Inventory.psm1' -FunctionName 'Get-DelegatedUsageSummary' -Body $exercise -Prelude $script:hostSum `
            -Case @(
                @{ Find = '-not $_.shared -and -not $_.inUse'; Replace = '-not $_.shared'; Expected = 'regular:3:18:13' }
                @{ Find = '-not $_.shared -and -not $_.inUse'; Replace = '-not $_.inUse'; Expected = 'regular:3:18:15' }
            ) -IncludeControl
    }

    It 'takes the reclaimable cache of a snapshot from the usage summary, so an in-use record never counts' {
        $state = [pscustomobject]@{ Usage = Get-HostBuildCacheUsage }
        $prelude = $script:hostSum + "`n" + @"
function Wait-DelegatedStoreClients { }
function Assert-DelegatedStoreIdle { param(`$Usage, `$History) throw 'BuildKit is active or unknown.' }
function Get-DelegatedContainerdInventory { param(`$Manifest, `$LogRoot, `$Name, `$Kind, [switch]`$Tolerant) }
function Invoke-DelegatedStoreCommand { param(`$Tool, `$Arguments, `$LogRoot, `$Name) if (`$Arguments -ccontains 'du') { ConvertTo-Json -InputObject `$State.Usage -Compress } }
"@
        $exercise = {
            param($State)
            $identity = New-DelegationFixtureImage 'local/kataglyphis:bk-windows-torch-rocm' 'a'
            $manifest = [pscustomobject]@{ tools = @([pscustomobject]@{ name = 'buildctl.exe'; path = 'buildctl.exe' }); buildkit = 'npipe:fixture'; store_root = [IO.Path]::GetPathRoot([IO.Path]::GetTempPath())
                one_shot = @($identity) }
            $snapshot = Get-MutDelegatedStoreSnapshot $manifest fixture before -Tolerant
            Assert-Equal '10|BuildKit is active or unknown.' ('{0}|{1}' -f $snapshot.UnusedPrivateRegularBytes, ($snapshot.Issues -join ';')) 'an in-use or shared record is not reclaimable cache'
            Assert-Equal $identity.Config (@($snapshot.OneShotImages | ForEach-Object Config) -join '|') 'snapshot identities'
        }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Inventory.psm1' -FunctionName 'Get-DelegatedStoreSnapshot', 'Invoke-DelegatedSnapshotPart', 'Get-DelegatedUsageSummary', 'Read-DelegatedBuildkitState', 'Invoke-DelegatedDaemonCommand' `
            -Prelude $prelude -FixtureState $state -IncludeControl -Body $exercise -Case @(
            @{ Find = "Where-Object type -CEQ 'regular') private_unused_bytes)"; Replace = "Where-Object type -CEQ 'regular') bytes)"; Expected = 'not reclaimable cache' },
            @{ Find = 'if ($Manifest.PSObject.Properties[''one_shot'']) { $oneShot = @($Manifest.one_shot) }'; Replace = ''; Expected = 'snapshot identities' }
        )
    }

    It 'lists snapshot problems in a report and stops a reclaim run on them' {
        Invoke-DelegationInventoryGuardMutation -FunctionName 'Invoke-DelegatedSnapshotPart' -Find 'if (-not $SnapshotTolerant) { throw }; ' -Body {
            $issues = [Collections.Generic.List[string]]::new()
            Assert-Equal 'ok' (Invoke-MutDelegatedSnapshotPart $issues $true { 'ok' })
            Assert-Equal 0 @(Invoke-MutDelegatedSnapshotPart $issues $true { throw 'Container identity is unknown.' }).Count
            Assert-Equal 'Container identity is unknown.' ($issues -join '|')
            Assert-Throws { Invoke-MutDelegatedSnapshotPart $issues $false { throw 'BuildKit is active or unknown.' } } -MessagePattern 'active or unknown'
            Assert-Equal 1 $issues.Count 'a reclaim run must stop, not record and continue'
        }
    }

    It 'restarts buildkitd only for held records once every build has finished, and waits for it' {
        $stubs = @"
function Read-DelegatedBuildkitState { param(`$Manifest, `$LogRoot, `$Name) `$State.Current }
function Restart-Service { [CmdletBinding()] param([string]`$Name, [switch]`$Force) `$State.Calls.Add('restart:' + `$Name) }
"@
        $record = [ordered]@{ 'Wait-DelegatedStoreClients' = 'clients'; 'Wait-DelegatedBuildkitReady' = 'ready' }
        Invoke-DelegationCallFixture -Module Inventory -FunctionName 'Invoke-DelegatedLeakRelease', 'Test-DelegatedLeakedHolds', 'Assert-DelegatedStoreIdle' -Record $record -Prelude $stubs -Body {
            param($State)
            $finished = Get-DelegationFixtureHistory
            $unknown = New-DelegationFixtureUsageRow $true
            $unknown.shared = 'false'
            $releases = @(
                @{ Usage = @((New-DelegationFixtureUsageRow $true), (New-DelegationFixtureUsageRow)); History = @($finished); Calls = 'clients|restart:buildkitd|ready' }
                @{ Usage = @(New-DelegationFixtureUsageRow); History = @($finished); Calls = 'clients' }
                @{ Usage = @(New-DelegationFixtureUsageRow $true); History = @(Get-DelegationFixtureHistory -Open); Calls = 'clients' }
                @{ Usage = @($unknown); History = @($finished); Calls = 'clients' }
            )
            for ($i = 0; $i -lt $releases.Count; $i++) {
                $State.Calls.Clear()
                $State.Current = [pscustomobject]@{ Usage = $releases[$i].Usage; History = $releases[$i].History }
                $restarted = Invoke-MutDelegatedLeakRelease ([pscustomobject]@{}) 'logs'
                Assert-DelegationCalls $State $releases[$i].Calls "release case $i"
                Assert-Equal ($releases[$i].Calls -like '*restart*') $restarted "release result $i"
            }
        }
    }

    It 'lists store husks through the reclaim script and refuses a failed listing' {
        Invoke-DelegationInventoryGuardMutation -FunctionName 'Get-DelegatedHuskInventory' -Find 'if ($LASTEXITCODE -ne 0) { throw "Store husk inventory failed ($LASTEXITCODE)." }' -Body {
            Invoke-InTestDir {
                param($dir)
                $script = Join-Path $dir 'Clear-DiskSpace.ps1'
                Set-Content -LiteralPath $script -Encoding utf8 -Value @'
param([switch]$StoreHusksOnly, [string]$PlanJson)
if (-not $StoreHusksOnly) { exit 3 }
ConvertTo-Json -AsArray @([pscustomobject]@{ Path = 'C:\ProgramData\Docker.bak-20260821-171434'; Store = $true; Eligible = $true; Reason = ''; AgeDays = 113.8 }) | Set-Content -LiteralPath $PlanJson
Write-Host 'listed'
exit 0
'@
                $husks = @(Get-MutDelegatedHuskInventory $dir $dir before)
                Assert-Equal 'C:\ProgramData\Docker.bak-20260821-171434|True' ('{0}|{1}' -f $husks[0].Path, $husks[0].Eligible)
                Assert-Match 'listed' ([IO.File]::ReadAllText((Join-Path $dir 'before-husks.log')))
                Set-Content -LiteralPath $script -Encoding utf8 -Value 'exit 1'
                Assert-Throws { Get-MutDelegatedHuskInventory $dir $dir before } -MessagePattern 'Store husk inventory failed \(1\)'
            }
        }
    }

    It 'records empty successful output and refuses successful commands with diagnostics' {
        $stderrCheck = '[IO.File]::ReadAllText((Join-Path $LogRoot "$Name.stderr.log")).Trim()'
        Invoke-DelegationInventoryGuardMutation -FunctionName 'Invoke-DelegatedStoreCommand' -Find $stderrCheck -Replace '$false' -Body {
            $tool = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
            Invoke-InTestDir {
                param($dir)
                Assert-Equal 0 @(Invoke-MutDelegatedStoreCommand $tool @('-NoProfile', '-Command', 'exit 0') $dir quiet).Count
                Assert-Equal '' ([IO.File]::ReadAllText((Join-Path $dir 'quiet.stdout.log')).Trim())
                Assert-Equal '0' ([IO.File]::ReadAllText((Join-Path $dir 'quiet.exitcode.log')).Trim())
                Assert-Throws {
                    Invoke-MutDelegatedStoreCommand $tool @('-NoProfile', '-Command', '[Console]::Error.WriteLine(''inventory incomplete''); exit 0') $dir noisy
                } -MessagePattern 'probe diagnostics'
                Assert-Match 'inventory incomplete' ([IO.File]::ReadAllText((Join-Path $dir 'noisy.stderr.log')))
            }
        }
    }
}
