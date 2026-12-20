#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# NOT covered: live SYSTEM registration, UAC, daemon access, installed file ACLs or real non-admin execution.

function Assert-DelegationCallOrder {
    param([string]$Source, [string]$StartMarker, [string]$ApprovalMarker, [string[]]$SideEffectMarkers, [string]$Message)
    $start = $Source.IndexOf($StartMarker, [StringComparison]::Ordinal)
    Assert-True ($start -ge 0) $Message
    $approval = $Source.IndexOf($ApprovalMarker, $start, [StringComparison]::Ordinal)
    Assert-True ($approval -gt $start) $Message
    $previous = $approval
    foreach ($marker in $SideEffectMarkers) {
        $position = $Source.IndexOf($marker, $start, [StringComparison]::Ordinal)
        Assert-True ($position -gt $previous) $Message
        $previous = $position
    }
}

function Assert-DelegationOneShotTask {
    param($Definition, $Layout, [string]$Hash, [string]$Prefix = '')
    Assert-Match ([regex]::Escape('-OneShotApprovalSha256 ' + $Hash)) $Definition.Actions.Item(1).Arguments 'one-shot action carries approval'
    Assert-False $Definition.Settings.Enabled
    $taskName = "Get-$($Prefix)DelegatedMaintenanceTaskName"
    Assert-Equal $Layout.OneShotTask (& $taskName $Layout -OneShotApprovalSha256 $Hash) 'one-shot task name'
    Assert-Equal $Layout.Task (& $taskName $Layout) 'recurring task name'
}

function Write-DelegationApprovalFixture {
    param($Root, $Manifest, $Preview, [string]$PreviewPath, [switch]$WrongReceipt, [string]$WrongField = '')
    $previewHash = Get-MutDelegatedOneShotPreviewApprovalHash $Manifest $Preview.run_id
    $Preview.one_shot_preview_approval_sha256 = $previewHash
    Write-DelegationFixturePreviewReceipt $PreviewPath $Preview
    $created = [datetime]::UtcNow.AddMinutes(-5)
    $approval = New-MutDelegatedOneShotOwnerApproval $Manifest $Preview $PreviewPath $created.ToString('o') $created.AddMinutes(10).ToString('o')
    if ($WrongReceipt) { $approval.preview_sha256 = '0' * 64 }
    if ($WrongField -ceq 'Preview') { $approval.preview_approval_sha256 = '0' * 64 }
    if ($WrongField -ceq 'Identity') { $approval.identity_approval_sha256 = '0' * 64 }
    $approvalPath = Get-MutDelegatedOneShotOwnerApprovalPath $Root $Preview.run_id
    Write-DelegationFixtureOwnerApproval $approvalPath $approval
    return $approvalPath
}

function Update-DelegationApprovalReceiptHash {
    param([string]$ApprovalPath, [string]$PreviewPath)
    $approval = Get-Content -LiteralPath $ApprovalPath -Raw | ConvertFrom-Json
    $approval.preview_sha256 = Get-MutDelegatedOneShotPreviewReceiptHash $PreviewPath
    Write-DelegationFixtureOwnerApproval $ApprovalPath $approval
}

function Assert-DelegatedWorkerApprovalBoundary {
    Invoke-InTestDir -Files @{ 'logs\.keep' = '' } -Body {
        param($dir)
        $manifest = New-DelegationApprovalManifest -Tag 'docker.io/local/kataglyphis:bk-windows-torch-rocm'
        $hash = Get-MutDelegatedOneShotApprovalHash $manifest
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest } -MessagePattern 'recurring worker refuses'
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'needs a successful preview'
        $path = Join-Path $dir 'logs\latest-preview.json'
        $preview = New-DelegationFixturePreviewReceipt $hash
        Write-DelegationFixturePreviewReceipt $path $preview
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'elevated owner approval'
        $approvalPath = Write-DelegationApprovalFixture $dir $manifest $preview $path
        Assert-Equal $approvalPath (Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash) 'owner approval path'
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 ('0' * 64) } -MessagePattern 'does not match'
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -ReportOnly -OneShotApprovalSha256 $hash } -MessagePattern 'preview cannot carry'
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest ([pscustomobject]@{ installed_utc = $manifest.installed_utc; one_shot = @() }) -OneShotApprovalSha256 $hash } -MessagePattern 'no installed plan'
        $preview.raw_exit = 1
        Write-DelegationFixturePreviewReceipt $path $preview
        Update-DelegationApprovalReceiptHash $approvalPath $path
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'successful preview'
        $preview.raw_exit = 0
        $preview.started_utc = '2026-12-18T00:00:00Z'
        Write-DelegationFixturePreviewReceipt $path $preview
        Update-DelegationApprovalReceiptHash $approvalPath $path
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'predates the installed plan'
        $preview.started_utc = '2026-12-19T00:30:00Z'
        $preview.run_id = 'preview-two'
        Write-DelegationFixturePreviewReceipt $path $preview
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'elevated owner approval'
        $approvalPath = Write-DelegationApprovalFixture $dir $manifest $preview $path -WrongReceipt
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'does not match the reviewed preview'
        $null = Write-DelegationApprovalFixture $dir $manifest $preview $path -WrongField 'Preview'
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'does not match the reviewed preview'
        $null = Write-DelegationApprovalFixture $dir $manifest $preview $path -WrongField 'Identity'
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'does not match the reviewed preview'
        $null = Write-DelegationApprovalFixture $dir $manifest $preview $path
        $preview.one_shot_preview_approval_sha256 = '0' * 64
        Write-DelegationFixturePreviewReceipt $path $preview
        Update-DelegationApprovalReceiptHash $approvalPath $path
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'does not match the reviewed preview'
        $null = Write-DelegationApprovalFixture $dir $manifest $preview $path
        $approval = Get-Content -LiteralPath $approvalPath -Raw | ConvertFrom-Json
        $approval.expires_utc = ([datetimeoffset]$approval.created_utc).AddMinutes(11).ToString('o')
        Write-DelegationFixtureOwnerApproval $approvalPath $approval
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'exceeds ten minutes'
        $approval.expires_utc = '2020-01-01T00:00:00Z'
        Write-DelegationFixtureOwnerApproval $approvalPath $approval
        Assert-Throws { Assert-MutDelegatedWorkerOneShotApproval -Root $dir -Manifest $manifest -OneShotApprovalSha256 $hash } -MessagePattern 'stale or predates'
    }
}

function Assert-DelegatedOwnerApprovalWriteBoundary {
    Invoke-InTestDir -Files @{ 'logs\.keep' = '' } -Body {
        param($dir)
        $manifest = New-DelegationApprovalManifest
        $identityHash = Get-MutDelegatedOneShotApprovalHash $manifest
        $runId = 'preview-one'
        $previewHash = Get-MutDelegatedOneShotPreviewApprovalHash $manifest $runId
        $preview = New-DelegationFixturePreviewReceipt $identityHash -RunId $runId
        $preview.one_shot_preview_approval_sha256 = $previewHash
        $path = Join-Path $dir 'logs\latest-preview.json'
        Write-DelegationFixturePreviewReceipt $path $preview
        $approvalPath = Write-MutDelegatedOneShotOwnerApproval $dir $manifest $previewHash $runId
        $approval = Get-Content -LiteralPath $approvalPath -Raw | ConvertFrom-Json
        Assert-Equal $runId $approval.preview_run_id 'the approval names the preview run'
        Assert-Equal $previewHash $approval.preview_approval_sha256 'the approval names the preview hash'
        Assert-Equal $identityHash $approval.identity_approval_sha256 'the approval names the identity hash'
        Assert-Equal (Get-MutDelegatedOneShotPreviewReceiptHash $path) $approval.preview_sha256 'the receipt hash is sealed'
        Assert-True ([datetimeoffset]$approval.created_utc -ge [datetimeoffset]$preview.completed_utc) 'approval follows the preview'
        Assert-Equal 10 (([datetimeoffset]$approval.expires_utc - [datetimeoffset]$approval.created_utc).TotalMinutes) 'the approval lasts ten minutes'
        $created = $approval.created_utc
        Assert-Equal $approvalPath (Write-MutDelegatedOneShotOwnerApproval $dir $manifest $previewHash $runId) 'the approval is idempotent'
        Assert-Equal $created (Get-Content -LiteralPath $approvalPath -Raw | ConvertFrom-Json).created_utc 'a retry preserves the original approval'
        Remove-Item -LiteralPath $approvalPath
        $preview.run_id = 'preview-two'
        $preview.one_shot_preview_approval_sha256 = Get-MutDelegatedOneShotPreviewApprovalHash $manifest $preview.run_id
        Write-DelegationFixturePreviewReceipt $path $preview
        Assert-Throws { Write-MutDelegatedOneShotOwnerApproval $dir $manifest $previewHash $runId } -MessagePattern 'different preview run'
        Assert-Throws { Write-MutDelegatedOneShotOwnerApproval $dir $manifest ('0' * 64) $preview.run_id } -MessagePattern 'does not match the reviewed preview'
        $newHash = Get-MutDelegatedOneShotPreviewApprovalHash $manifest $preview.run_id
        $newPath = Write-MutDelegatedOneShotOwnerApproval $dir $manifest $newHash $preview.run_id
        Assert-True (Test-Path -LiteralPath $newPath) 'a fresh preview gets a fresh owner approval'
    }
}

function Assert-DelegatedPreviewConsumptionBoundary {
    Invoke-InTestDir -Files @{ 'logs\.keep' = ''; 'run\.keep' = ''; 'retry\.keep' = ''; 'retry-two\.keep' = '' } -Body {
        param($dir)
        $manifest = New-DelegationApprovalManifest
        $hash = Get-MutDelegatedOneShotApprovalHash $manifest
        $path = Join-Path $dir 'logs\latest-preview.json'
        $preview = New-DelegationFixturePreviewReceipt $hash
        $null = Write-DelegationApprovalFixture $dir $manifest $preview $path
        $result = [ordered]@{ one_shot_approval_consumed = $false; one_shot_preview_approval_sha256 = $null; one_shot_preview_run_id = $null }
        Move-MutDelegatedOneShotPreview $result $dir $manifest $hash (Join-Path $dir 'run')
        Assert-True $result.one_shot_approval_consumed 'preview marks consumed'
        Assert-False (Test-Path -LiteralPath $path) 'preview is consumed'
        Assert-True (Test-Path -LiteralPath (Join-Path $dir 'run\owner-approval.json')) 'owner approval is preserved'
        $approved = Get-Content -LiteralPath (Join-Path $dir 'run\approval-preview.json') -Raw | ConvertFrom-Json
        Assert-Equal 'preview' $approved.state 'the validated preview is preserved'
        Assert-Equal $preview.run_id $result.one_shot_preview_run_id 'the approved run ID is retained'
        $preview.raw_exit = 1
        $null = Write-DelegationApprovalFixture $dir $manifest $preview $path
        $retry = [ordered]@{ one_shot_approval_consumed = $false }
        Assert-Throws { Move-MutDelegatedOneShotPreview $retry $dir $manifest $hash (Join-Path $dir 'retry') } -MessagePattern 'successful preview'
        Assert-False $retry.one_shot_approval_consumed 'a replaced failed preview is not consumed'
        Assert-True (Test-Path -LiteralPath $path) 'a refused replacement remains for diagnosis'
        Assert-False (Test-Path -LiteralPath (Join-Path $dir 'retry\approval-preview.json')) 'a refused replacement is not preserved as approval'
        $preview.raw_exit = 0
        $preview.run_id = 'preview-two'
        Write-DelegationFixturePreviewReceipt $path $preview
        Assert-Throws { Move-MutDelegatedOneShotPreview $retry $dir $manifest $hash (Join-Path $dir 'retry-two') } -MessagePattern 'elevated owner approval'
        $null = Write-DelegationApprovalFixture $dir $manifest $preview $path -WrongReceipt
        Assert-Throws { Move-MutDelegatedOneShotPreview $retry $dir $manifest $hash (Join-Path $dir 'retry-two') } -MessagePattern 'does not match the reviewed preview'
        Assert-False (Test-Path -LiteralPath (Join-Path $dir 'retry-two\owner-approval.json')) 'a substituted preview is not consumed'
    }
}

function Invoke-DelegationOwnerApprovalMutation {
    param([string]$FunctionName, [scriptblock]$Body, [Collections.IDictionary[]]$Case)
    Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' `
        -FunctionName ($script:ownerApprovalFunctions + $FunctionName) -Prelude $script:approvalPrelude -IncludeControl -Body $Body -Case $Case
}

Describe 'Bounded delegated maintenance tasks' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'Stevedore.Delegation.Fixture.psm1') -ErrorAction Stop
        . (Get-DelegationFixtureFunctions Task)
        $script:helperPrelude = Get-DelegationHelperPrelude
        $script:approvalPrelude = $script:helperPrelude + "`n" + @'
function Assert-DelegatedMaintenancePath { param($Path, [switch]$Trusted) }
function New-DelegatedMaintenanceFileStream { param($Destination, $ReaderSid) return [IO.FileStream]::new($Destination, [IO.FileMode]::CreateNew) }
'@
        $script:readerSid = 'S-1-5-21-1-2-3-1001'
        $script:installedRoot = 'C:\Program Files\fixture-maintenance'
        $functionSets = Get-DelegationApprovalFunctionSets
        $script:clientApprovalFunctions = $functionSets.Client
        $script:ownerApprovalFunctions = $functionSets.Owner
    }

    It 'constructs one protected fixed action without triggers or stop-existing behavior' {
        $service = New-DelegationFixtureService
        $definition = New-DelegatedMaintenanceTask $service $script:installedRoot
        Assert-Equal 'SYSTEM' $definition.Principal.UserId
        Assert-Equal 5 $definition.Principal.LogonType
        Assert-Equal 1 $definition.Principal.RunLevel
        Assert-Equal 2 $definition.Settings.MultipleInstances
        Assert-Equal 0 $definition.Triggers.Count
        Assert-Equal 1 $definition.Actions.Count
        Assert-Equal (Join-Path $script:installedRoot 'runtime\pwsh.exe') $definition.Actions.Item(1).Path
        Assert-Equal ('-NoLogo -NoProfile -NonInteractive -File "' + (Join-Path $script:installedRoot 'Invoke-StevedoreMaintenanceWorker.ps1') + '"') $definition.Actions.Item(1).Arguments
        Assert-False $definition.Settings.Enabled
    }

    It 'separates one-shot approval into its own disabled fixed task' {
        $hash = 'a' * 64
        $definition = New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot -OneShotApprovalSha256 $hash
        $layout = Get-DelegatedMaintenanceLayout
        Assert-DelegationOneShotTask $definition $layout $hash
        Assert-Throws { New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot -ReportOnly -OneShotApprovalSha256 $hash } -MessagePattern 'cannot be a report'
        Assert-Throws { New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot -OneShotApprovalSha256 'bad' } -MessagePattern 'full approval hash'
    }

    It 'mutation-tests the separate one-shot action and task selection' {
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' `
            -FunctionName 'New-DelegatedMaintenanceTask', 'Get-DelegatedMaintenanceTaskName' -IncludeControl -Body {
            $hash = 'a' * 64
            $definition = New-MutDelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot -OneShotApprovalSha256 $hash
            $layout = Get-DelegatedMaintenanceLayout
            Assert-DelegationOneShotTask $definition $layout $hash -Prefix 'Mut'
        } -Case @(
            @{ Find = "`$action.Arguments += ' -OneShotApprovalSha256 ' + `$OneShotApprovalSha256"; Replace = "`$action.Arguments += ''"; Expected = 'one-shot action carries approval' },
            @{ Find = 'if ($OneShotApprovalSha256) { return $Layout.OneShotTask }'; Replace = 'if ($false) { return $Layout.OneShotTask }'; Expected = 'one-shot task name' }
        )
    }

    It 'gives the specific user read/execute and refuses group-like or malformed SIDs' {
        $sddl = Get-DelegatedMaintenanceSddl $script:readerSid -Task
        Assert-Match '\(A;;GRGX;;;S-1-5-21-1-2-3-1001\)' $sddl
        foreach ($invalid in @('S-1-1-0', 'S-1-5-32-545', 'SYSTEM', 'S-1-5-21-1-2-3-1001)(A;;GA;;;WD)')) {
            Assert-Throws { Get-DelegatedMaintenanceSddl $invalid -Task } -MessagePattern 'specific'
        }
        $definition = New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot
        $task = New-DelegationFixtureTask $definition $sddl
        Assert-DelegatedMaintenanceTask $task $definition $script:readerSid
        $task.Sddl = $sddl.Replace('GRGX', 'GA')
        Assert-Throws { Assert-DelegatedMaintenanceTask $task $definition $script:readerSid } -MessagePattern 'delegation'
    }

    It 'keeps one-shot status readable but removes TASK_EXECUTE from the delegated reader' {
        $hash = 'a' * 64
        $definition = New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot -OneShotApprovalSha256 $hash
        $sddl = Get-DelegatedMaintenanceSddl $script:readerSid -Task -OneShot
        Assert-Match '\(A;;GR;;;S-1-5-21-1-2-3-1001\)' $sddl
        Assert-False ($sddl.Contains('GRGX')) 'one-shot reader has no generic execute'
        $task = New-DelegationFixtureTask $definition $sddl
        Assert-DelegatedMaintenanceTask $task $definition $script:readerSid -OneShot
        $descriptor = [Security.AccessControl.RawSecurityDescriptor]::new($sddl)
        $reader = @($descriptor.DiscretionaryAcl | Where-Object { $_.SecurityIdentifier.Value -ceq $script:readerSid })[0]
        Assert-Equal 0 ($reader.AccessMask -band 0x20) 'TASK_EXECUTE is absent'
        $task.Sddl = $sddl.Replace('GR', 'GRGX')
        Assert-Throws { Assert-DelegatedMaintenanceTask $task $definition $script:readerSid -OneShot } -MessagePattern 'One-shot task delegation'
        Assert-Throws { Get-DelegatedMaintenanceSddl $script:readerSid -OneShot } -MessagePattern 'task-only'
    }

    It 'mutation-tests the one-shot read-only SDDL' {
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Security.psm1' `
            -FunctionName 'Get-DelegatedMaintenanceSddl' -IncludeControl -Body {
            $sddl = Get-MutDelegatedMaintenanceSddl $script:readerSid -Task -OneShot
            Assert-Match '\(A;;GR;;;S-1-5-21-1-2-3-1001\)' $sddl 'one-shot reader is read-only'
            Assert-False ($sddl.Contains('GRGX')) 'one-shot reader lacks execute'
            Assert-Throws { Get-MutDelegatedMaintenanceSddl $script:readerSid -OneShot } -MessagePattern 'task-only'
        } -Case @(
            @{ Find = '$rights = if ($OneShot) { ''GR'' }'; Replace = '$rights = if ($OneShot) { ''GRGX'' }'; Expected = 'one-shot reader is read-only' },
            @{ Find = "if (`$OneShot -and -not `$Task) { throw 'A one-shot ACL is task-only.' }"; Replace = "if (`$false) { throw 'A one-shot ACL is task-only.' }"; Expected = 'expected an exception' }
        )
    }

    It 'mutation-tests the one-shot task ACL assertion' {
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' `
            -FunctionName 'Assert-DelegatedMaintenanceTaskDefinition', 'Assert-DelegatedMaintenanceTask' -IncludeControl -Body {
            $definition = New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot -OneShotApprovalSha256 ('a' * 64)
            $sddl = Get-DelegatedMaintenanceSddl $script:readerSid -Task -OneShot
            $task = New-DelegationFixtureTask $definition $sddl
            Assert-MutDelegatedMaintenanceTask $task $definition $script:readerSid -OneShot
            $task.Sddl = $sddl.Replace('GR', 'GRGX')
            Assert-Throws { Assert-MutDelegatedMaintenanceTask $task $definition $script:readerSid -OneShot } -MessagePattern 'One-shot task delegation'
        } -Case @(
            @{ Find = '$readerRights = if ($OneShot) { @(0x120089, [int]0x80000000) } else { @(0x1200a9, [int]0xa0000000) }'; Replace = '$readerRights = @(0x120089, [int]0x80000000, 0x1200a9, [int]0xa0000000)'; Expected = 'expected an exception' }
        )
    }

    It 'refuses a changed principal command or extra trigger' {
        foreach ($fault in @('principal', 'command', 'trigger', 'termination', 'timeout', 'battery')) {
            $expected = New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot
            $actual = New-DelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot
            switch ($fault) {
                principal { $actual.Principal.UserId = 'user' }
                command { $actual.Actions.Item(1).Arguments += ' -ArbitraryInput' }
                trigger { $actual.Triggers.Entries.Add([pscustomobject]@{}) }
                termination { $actual.Settings.AllowHardTerminate = $true }
                timeout { $actual.Settings.ExecutionTimeLimit = 'PT1H' }
                battery { $actual.Settings.StopIfGoingOnBatteries = $true }
            }
            $task = New-DelegationFixtureTask $actual (Get-DelegatedMaintenanceSddl $script:readerSid -Task)
            Assert-Throws { Assert-DelegatedMaintenanceTask $task $expected $script:readerSid } -MessagePattern 'differs'
        }
    }

    It 'mutation-tests the fixed principal action and concurrency policy' {
        $cases = @(
            New-DelegationFixtureMutation '$definition.Principal.UserId = ''SYSTEM''' '$definition.Principal.UserId = ''Users''' 'fixed SYSTEM'
            New-DelegationFixtureMutation '$definition.Settings.MultipleInstances = 2' '$definition.Settings.MultipleInstances = 3' 'never stop'
            New-DelegationFixtureMutation '$action.Arguments = ''-NoLogo -NoProfile -NonInteractive -File ' '$action.Arguments = ''-NoLogo -NonInteractive -File ' 'NoProfile'
        )
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' -FunctionName 'New-DelegatedMaintenanceTask' -IncludeControl -Case $cases -Body {
            $definition = New-MutDelegatedMaintenanceTask (New-DelegationFixtureService) $script:installedRoot
            Assert-Equal 'SYSTEM' $definition.Principal.UserId 'fixed SYSTEM principal'
            Assert-Equal 2 $definition.Settings.MultipleInstances 'never stop an existing instance'
            Assert-Match '-NoLogo -NoProfile -NonInteractive' $definition.Actions.Item(1).Arguments 'NoProfile must remain fixed'
        }
    }

    It 'accepts only a fresh completed receipt from the submitted instance' {
        Invoke-DelegationModuleFixture -Kind Completion -State (New-DelegationCompletionState) -Body {
            param($State)
            $result = Read-MutDelegatedMaintenanceCompletion $State.Task fixture $State.Started $State.Instance
            Assert-Equal 0 $result.raw_exit
        }
        foreach ($fault in @('missing', 'active', 'stale', 'foreign', 'scheduler-running')) {
            $state = New-DelegationCompletionState -Fault $fault
            Assert-DelegationPendingCompletion $state
        }
    }

    It 'retains a completed worker failure without converting it to success' {
        $state = New-DelegationCompletionState
        $state.Task.LastTaskResult = 1
        $state.Result.raw_exit = 1
        Invoke-DelegationModuleFixture -Kind Completion -State $state -Body {
            param($State)
            Assert-Equal 1 (Read-MutDelegatedMaintenanceCompletion $State.Task fixture $State.Started $State.Instance).raw_exit
        }
    }

    It 'mutation-tests foreign receipts and scheduler disagreement with healthy controls' {
        $recipes = @(
            @{ Mode = 'raw'; Find = 'if ($task.LastTaskResult -ne $result.raw_exit)'; Replace = 'if ($false)'; Expected = 'expected an exception' }
            @{ Mode = 'foreign'; Find = 'if (([datetimeoffset]$result.started_utc).UtcDateTime -ge $started -and $result.task_instance -ieq $InstanceGuid)'; Replace = 'if ($true)'; Expected = 'foreign receipt must remain pending' }
        )
        foreach ($recipe in $recipes) {
            $state = New-DelegationCompletionState
            $state.ProbeMode = $recipe.Mode
            if ($recipe.Mode -ceq 'raw') { $state.Task.LastTaskResult = 1 } else { $state.Result.task_instance = 'another-instance' }
            $exercise = { param($State)
                if ($State.ProbeMode -ceq 'raw') {
                    Assert-Throws { Read-MutDelegatedMaintenanceCompletion $State.Task fixture $State.Started $State.Instance } -MessagePattern 'raw results differ'
                } else {
                    Assert-Equal $null (Read-MutDelegatedMaintenanceCompletion $State.Task fixture $State.Started $State.Instance) 'foreign receipt must remain pending'
                }
            }
            Invoke-DelegationModuleFixture -Kind Completion -State $state -Body $exercise
            Assert-Throws {
                Invoke-DelegationModuleFixture -Kind Completion -State $state -Body $exercise -Find $recipe.Find -Replace $recipe.Replace
            } -MessagePattern $recipe.Expected
        }
    }

    It 'binds one-shot approval to exact identities and a preview run and refuses automatic Apply' {
        $exercise = {
            $first = New-DelegationFixtureImage 'docker.io/local/kataglyphis:bk-windows-torch-rocm' 'a'
            $second = New-DelegationFixtureImage 'local/kataglyphis:bk-windows-sdk-nvidia' 'b'
            $manifest = [pscustomobject]@{ one_shot = @($first, $second) }
            $runId = 'preview-one'
            $hash = Get-MutDelegatedOneShotApprovalHash $manifest
            $previewHash = Get-MutDelegatedOneShotPreviewApprovalHash $manifest $runId
            Assert-Match '^[0-9a-f]{64}$' $hash
            Assert-Match '^[0-9a-f]{64}$' $previewHash
            Assert-Equal $hash (Get-MutDelegatedOneShotApprovalHash ([pscustomobject]@{ one_shot = @($second, $first) })) 'approval ignores plan order'
            Assert-Equal $previewHash (Get-MutDelegatedOneShotPreviewApprovalHash $manifest $runId) 'preview hash is deterministic'
            Assert-True ($previewHash -cne (Get-MutDelegatedOneShotPreviewApprovalHash $manifest 'preview-two')) 'preview hash binds the run ID'
            $changed = [pscustomobject]@{ one_shot = @($first, $second.PSObject.Copy()) }
            $changed.one_shot[1].Config = 'sha256:' + ('f' * 64)
            Assert-True ($hash -cne (Get-MutDelegatedOneShotApprovalHash $changed)) 'approval binds every identity field'
            Assert-Equal '' (Get-MutDelegatedOneShotApprovalHash ([pscustomobject]@{})) 'no plan has no approval hash'
            Assert-MutDelegatedOneShotApproval $manifest -Apply -ApprovalSha256 $previewHash -PreviewRunId $runId
            Assert-MutDelegatedOneShotApproval $manifest
            Assert-MutDelegatedOneShotApproval ([pscustomobject]@{ one_shot = @() }) -Apply
            Assert-Throws { Assert-MutDelegatedOneShotApproval $manifest -Apply } -MessagePattern 'requires -OneShotApprovalSha256 and -OneShotPreviewRunId'
            Assert-Throws { Assert-MutDelegatedOneShotApproval $manifest -Apply -ApprovalSha256 $previewHash } -MessagePattern 'requires -OneShotApprovalSha256 and -OneShotPreviewRunId'
            Assert-Throws { Assert-MutDelegatedOneShotApproval $manifest -Apply -RecurringOnly -ApprovalSha256 $previewHash -PreviewRunId $runId } -MessagePattern 'Recurring-only'
            Assert-Throws { Assert-MutDelegatedOneShotApproval $manifest -Apply -ApprovalSha256 'bad' -PreviewRunId $runId } -MessagePattern 'malformed'
            Assert-Throws { Assert-MutDelegatedOneShotApproval $manifest -Apply -ApprovalSha256 $previewHash -PreviewRunId 'bad id' } -MessagePattern 'run ID is invalid'
            Assert-Throws { Assert-MutDelegatedOneShotApproval $manifest -ApprovalSha256 $previewHash -PreviewRunId $runId } -MessagePattern 'requires Apply'
            Assert-Throws { Assert-MutDelegatedOneShotApproval ([pscustomobject]@{ one_shot = @() }) -Apply -ApprovalSha256 $previewHash -PreviewRunId $runId } -MessagePattern 'without an installed plan'
        }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' `
            -FunctionName 'Get-DelegatedOneShotApprovalHash', 'Assert-DelegatedOneShotPreviewRunId', 'Get-DelegatedOneShotPreviewApprovalHash', 'Assert-DelegatedOneShotApproval' `
            -Prelude $script:helperPrelude -IncludeControl -Body $exercise -Case @(
            @{ Find = 'if ($RecurringOnly -and $identities.Count)'; Replace = 'if ($false)'; Expected = 'does not match /Recurring-only/' },
            @{ Find = 'if (-not $ApprovalSha256 -or -not $PreviewRunId)'; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = 'Sort-Object -CaseSensitive'; Replace = 'Where-Object { $true }'; Expected = 'approval ignores plan order' },
            @{ Find = '"Tag=$($_.Tag)`nManifest=$($_.Manifest)`nConfig=$($_.Config)"'; Replace = '"Tag=$($_.Tag)"'; Expected = 'approval binds every identity field' },
            @{ Find = '"$canonical`nRunId=$RunId"'; Replace = '$canonical'; Expected = 'preview hash binds the run ID' },
            @{ Find = "if (`$hasApproval) { throw 'One-shot approval was supplied without an installed plan.' }"; Replace = "if (`$false) { throw 'One-shot approval was supplied without an installed plan.' }"; Expected = 'expected an exception' },
            @{ Find = "if (`$hasApproval) { throw 'One-shot approval requires Apply.' }"; Replace = "if (`$false) { throw 'One-shot approval requires Apply.' }"; Expected = 'expected an exception' },
            @{ Find = 'if ($PreviewRunId) { Assert-DelegatedOneShotPreviewRunId $PreviewRunId }'; Replace = 'if ($false) { Assert-DelegatedOneShotPreviewRunId $PreviewRunId }'; Expected = 'expected an exception' }
        )
    }

    It 'checks client and worker approval before any task can run' {
        $text = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1'))
        $clientOrder = { param([string]$Text) Assert-DelegationCallOrder $Text 'function Start-DelegatedMaintenance' 'Assert-DelegatedOneShotApproval -Manifest $manifest' @('Assert-DelegatedMaintenanceAdministrator', 'Write-DelegatedOneShotOwnerApproval', '$instance = $task.Run($null)') 'approval, elevation and owner artifact precede task run' }
        $workerOrder = { param([string]$Text) Assert-DelegationCallOrder $Text 'function Invoke-DelegatedMaintenanceWorker' 'Assert-DelegatedWorkerOneShotApproval -Root $Root' @('Invoke-DelegatedLeakRelease $manifest', 'Complete-DelegatedMaintenanceRun -Root') 'worker approval precedes side effects' }
        & $clientOrder $text
        & $workerOrder $text
        Assert-Throws { & $clientOrder ($text.Replace('Assert-DelegatedOneShotApproval -Manifest $manifest', '')) } -MessagePattern 'approval, elevation and owner artifact precede task run'
        Assert-Throws { & $clientOrder ($text.Replace('Assert-DelegatedMaintenanceAdministrator', '')) } -MessagePattern 'approval, elevation and owner artifact precede task run'
        Assert-Throws { & $clientOrder ($text.Replace('Write-DelegatedOneShotOwnerApproval', '')) } -MessagePattern 'approval, elevation and owner artifact precede task run'
        Assert-Throws { & $workerOrder ($text.Replace('Assert-DelegatedWorkerOneShotApproval -Root $Root', '')) } -MessagePattern 'worker approval precedes side effects'
    }

    It 'previews without one-shot approval and requires an elevated owner before Apply' {
        $prelude = @(
            $script:helperPrelude
            (Get-DelegationTaskStubPrelude)
            @'
function Get-DelegatedMaintenanceConnection { $State.Connection }
function Assert-DelegatedMaintenanceTask { param($Task, $Definition, $ReaderSid, [switch]$OneShot) $State.Definition = $Definition }
function Assert-DelegatedMaintenanceAdministrator { param($Reason) $State.Calls.Add('admin'); if (-not $State.AllowAdmin) { throw $Reason } }
function Write-DelegatedOneShotOwnerApproval { param($Root, $Manifest, $ApprovalSha256, $PreviewRunId) $State.Calls.Add('approval-file') }
function Read-DelegatedMaintenanceCompletion { param($Task, $Latest, $Started, $InstanceGuid) [pscustomobject]@{ state = 'completed'; raw_exit = 0 } }
'@
        ) -join "`n"
        $identity = New-DelegationFixtureImage 'local/kataglyphis:bk-windows-torch-rocm' 'a'
        $manifest = [pscustomobject]@{ one_shot = @($identity); reader_sid = $script:readerSid }
        $task = [pscustomobject]@{ Enabled = $true; State = 3; Calls = [Collections.Generic.List[string]]::new() }
        $task | Add-Member -MemberType ScriptMethod -Name GetInstances -Value { param($Flags) [pscustomobject]@{ Count = 0 } }
        $task | Add-Member -MemberType ScriptMethod -Name Run -Value { param($Argument) $this.Calls.Add('run'); [pscustomobject]@{ InstanceGuid = 'instance' } }
        $folder = [pscustomobject]@{ Task = $task }
        $folder | Add-Member -MemberType ScriptMethod -Name GetTask -Value { param($Name) $this.Task }
        $service = New-DelegationFixtureFolderService $folder
        $layout = New-DelegationFixtureLayout
        $runId = 'preview-one'
        $state = New-TestCallState @{ AllowAdmin = $false; RunId = $runId; Hash = Get-DelegatedOneShotPreviewApprovalHash $manifest $runId; Definition = $null
            Connection = [pscustomobject]@{ Layout = $layout; Manifest = $manifest; Service = $service } }
        $state.Calls = $task.Calls
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' `
            -FunctionName $script:clientApprovalFunctions `
            -Prelude $prelude -FixtureState $state -IncludeControl -Body {
            param($State)
            $State.AllowAdmin = $false
            $State.Calls.Clear()
            $result = Start-MutDelegatedMaintenance -WaitSeconds 0
            Assert-Equal 0 $result.raw_exit
            Assert-True $State.Definition.ReportOnly 'the installed plan still uses the report task'
            Assert-Equal '' $State.Definition.Approval 'preview task carries no one-shot approval'
            Assert-Equal 'run' ($State.Calls -join '|') 'preview needs no elevation or owner artifact'
            $State.Calls.Clear()
            Assert-Throws { Start-MutDelegatedMaintenance -Apply -OneShotApprovalSha256 $State.Hash -OneShotPreviewRunId $State.RunId -WaitSeconds 0 } -MessagePattern 'elevated Owner'
            Assert-Equal 'admin' ($State.Calls -join '|') 'a non-elevated client never reaches task Run'
            $State.Calls.Clear()
            $State.AllowAdmin = $true
            $result = Start-MutDelegatedMaintenance -Apply -OneShotApprovalSha256 $State.Hash -OneShotPreviewRunId $State.RunId -WaitSeconds 0
            Assert-Equal 0 $result.raw_exit
            Assert-False $State.Definition.ReportOnly 'Apply uses the reclaim task'
            Assert-Equal (Get-MutDelegatedOneShotApprovalHash $State.Connection.Manifest) $State.Definition.Approval 'Apply task keeps the canonical identity hash'
            Assert-Equal 'admin|approval-file|run' ($State.Calls -join '|') 'the elevated owner can run the approved task'
        } -Case @(
            @{ Find = "if (`$OneShotApprovalSha256) { Assert-DelegatedMaintenanceAdministrator 'One-shot Apply requires an elevated Owner PowerShell 7.' }"; Replace = ''; Expected = 'expected an exception' },
            @{ Find = 'if ($OneShotApprovalSha256) { $null = Write-DelegatedOneShotOwnerApproval $layout.Root $manifest $OneShotApprovalSha256 $OneShotPreviewRunId }'; Replace = ''; Expected = 'the elevated owner can run the approved task' },
            @{ Find = "if (-not `$Apply) { `$taskApproval = '' }"; Replace = "if (`$false) { `$taskApproval = '' }"; Expected = 'preview task carries no one-shot approval' }
        )
    }

    It 'enforces recurring refusal and a fresh preview bound to the owner artifact in the worker' {
        Invoke-DelegationOwnerApprovalMutation -FunctionName 'Assert-DelegatedWorkerOneShotApproval' `
            -Body { Assert-DelegatedWorkerApprovalBoundary } -Case @(
            @{ Find = "if (`$identities.Count) { throw 'The recurring worker refuses an installed one-shot plan.' }"; Replace = "if (`$false) { throw 'The recurring worker refuses an installed one-shot plan.' }"; Expected = 'expected an exception' },
            @{ Find = "if (`$OneShotApprovalSha256 -cnotmatch '^[0-9a-f]{64}$' -or `$OneShotApprovalSha256 -cne `$expected)"; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = '$Preview.raw_exit -ne 0'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = 'if ($started.UtcDateTime -lt $installed.UtcDateTime)'; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = 'return Read-DelegatedOneShotOwnerApproval $Root $Manifest $preview $previewPath'; Replace = 'return $previewPath'; Expected = 'expected an exception' },
            @{ Find = '$approval.preview_sha256 -cne $receiptHash'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = '$approval.preview_approval_sha256 -cne $previewHash'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = '$approval.identity_approval_sha256 -cne $identityHash'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = '$Preview.one_shot_preview_approval_sha256 -cne $previewHash'; Replace = '$false'; Expected = 'expected an exception' },
            @{ Find = 'if ($expires -gt $created.AddMinutes(10))'; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = 'if ($created -lt $completed -or $created -lt $installed -or $created -gt $now -or $expires -le $created -or $expires -le $now)'; Replace = 'if ($false)'; Expected = 'expected an exception' }
        )
    }

    It 'creates a time-bounded owner artifact only for the reviewed preview receipt' {
        Invoke-DelegationOwnerApprovalMutation -FunctionName 'Write-DelegatedOneShotOwnerApproval' `
            -Body { Assert-DelegatedOwnerApprovalWriteBoundary } -Case @(
            @{ Find = 'if ($preview.run_id -cne $PreviewRunId)'; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = 'if ($ApprovalSha256 -cne $expected)'; Replace = 'if ($false)'; Expected = 'expected an exception' },
            @{ Find = 'preview_approval_sha256 = (Get-DelegatedOneShotPreviewApprovalHash $Manifest $runId)'; Replace = "preview_approval_sha256 = ('0' * 64)"; Expected = 'the approval names the preview hash' },
            @{ Find = 'identity_approval_sha256 = (Get-DelegatedOneShotApprovalHash $Manifest)'; Replace = "identity_approval_sha256 = ('0' * 64)"; Expected = 'the approval names the identity hash' },
            @{ Find = 'preview_sha256 = (Get-DelegatedOneShotPreviewReceiptHash $PreviewPath)'; Replace = "preview_sha256 = ('0' * 64)"; Expected = 'the receipt hash is sealed' },
            @{ Find = "`$now.ToString('o')"; Replace = "'2020-01-01T00:00:00Z'"; Expected = 'approval follows the preview' },
            @{ Find = '$now.AddMinutes(10)'; Replace = '$now.AddMinutes(11)'; Expected = 'the approval lasts ten minutes' }
        )
    }

    It 'revalidates and consumes the preview and owner artifact so they cannot authorize two applies' {
        Invoke-DelegationOwnerApprovalMutation -FunctionName 'Move-DelegatedOneShotPreview' `
            -Body { Assert-DelegatedPreviewConsumptionBoundary } -Case @(
            @{ Find = '$previewPath = Read-DelegatedOneShotPreviewApproval $Root $Manifest $ExpectedHash'; Replace = '$previewPath = Join-Path $Root ''logs\latest-preview.json'''; Expected = 'expected an exception' },
            @{ Find = "Move-Item -LiteralPath `$approvalPath -Destination (Join-Path `$LogRoot 'owner-approval.json') -ErrorAction Stop"; Replace = ''; Expected = 'owner approval is preserved' },
            @{ Find = "Move-Item -LiteralPath `$previewPath -Destination (Join-Path `$LogRoot 'approval-preview.json') -ErrorAction Stop"; Replace = ''; Expected = 'preview is consumed' },
            @{ Find = '$Result.one_shot_approval_consumed = $true'; Replace = ''; Expected = 'preview marks consumed' },
            @{ Find = '$Result.one_shot_preview_run_id = $preview.run_id'; Replace = ''; Expected = 'the approved run ID is retained' }
        )
    }

    It 'forwards recurring and approval options and refuses ambiguous client combinations' {
        $clientText = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows/scripts/host/Invoke-StevedoreMaintenance.ps1'))
        $fake = @'
function Start-DelegatedMaintenance {
    param([switch]$Apply, [switch]$RecurringOnly, [string]$OneShotApprovalSha256 = '', [string]$OneShotPreviewRunId = '', [int]$WaitSeconds = 300)
    [pscustomobject]@{ Apply = $Apply.IsPresent; RecurringOnly = $RecurringOnly.IsPresent; Approval = $OneShotApprovalSha256; RunId = $OneShotPreviewRunId; WaitSeconds = $WaitSeconds } |
        ConvertTo-Json | Set-Content -LiteralPath '__START__'
    return [pscustomobject]@{ state = 'completed'; raw_exit = 0 }
}
function Get-DelegatedMaintenanceStatus { @() }
Export-ModuleMember -Function Start-DelegatedMaintenance, Get-DelegatedMaintenanceStatus
'@
        Invoke-InTestDir -Files @{
            'host\Invoke-StevedoreMaintenance.ps1' = $clientText
            'modules\WindowsStevedoreDelegation.Task.psm1' = $fake
        } -Body {
            param($dir)
            $client = Join-Path $dir 'host\Invoke-StevedoreMaintenance.ps1'
            $startPath = Join-Path $dir 'start.json'
            $modulePath = Join-Path $dir 'modules\WindowsStevedoreDelegation.Task.psm1'
            Set-Content -LiteralPath $modulePath -Value ((Get-Content -LiteralPath $modulePath -Raw).Replace('__START__', $startPath))
            $hash = 'a' * 64
            $runId = 'preview-one'
            & pwsh -NoProfile -File $client -Apply -RecurringOnly -WaitSeconds 17 *> $null
            Assert-Equal 0 $LASTEXITCODE
            $sent = Get-Content -LiteralPath $startPath -Raw | ConvertFrom-Json
            Assert-True $sent.Apply
            Assert-True $sent.RecurringOnly
            Assert-Equal 17 $sent.WaitSeconds
            Assert-Equal '' $sent.Approval
            Assert-Equal '' $sent.RunId
            Remove-Item -LiteralPath $startPath
            & pwsh -NoProfile -File $client -Apply -OneShotApprovalSha256 $hash -OneShotPreviewRunId $runId *> $null
            Assert-Equal 0 $LASTEXITCODE
            $sent = Get-Content -LiteralPath $startPath -Raw | ConvertFrom-Json
            Assert-Equal $hash $sent.Approval
            Assert-Equal $runId $sent.RunId
            Assert-False $sent.RecurringOnly
            Remove-Item -LiteralPath $startPath
            foreach ($arguments in @(
                @('-RecurringOnly'),
                @('-Apply', '-RecurringOnly', '-OneShotApprovalSha256', $hash),
                @('-Apply', '-RecurringOnly', '-OneShotPreviewRunId', $runId),
                @('-OneShotApprovalSha256', $hash),
                @('-OneShotPreviewRunId', $runId),
                @('-Status', '-Apply'),
                @('-Status', '-OneShotPreviewRunId', $runId)
            )) {
                & pwsh -NoProfile -File $client @arguments *> $null
                Assert-Equal 1 $LASTEXITCODE "refused client arguments: $($arguments -join ' ')"
                Assert-False (Test-Path -LiteralPath $startPath) 'a refused client never reaches Start-DelegatedMaintenance'
            }
        }
    }

    It 'serializes approval and receipt publication under the maintenance lock' {
        $stubs = Get-DelegationTaskStubPrelude -Worker
        $state = New-TestCallState @{ Current = $false; FailLock = $false }
        Invoke-TestFunctionMutations -ScriptPath 'windows/scripts/modules/WindowsStevedoreDelegation.Task.psm1' `
            -FunctionName 'Move-DelegatedOneShotPreview', 'Invoke-DelegatedMaintenanceWorker' -Prelude $stubs -FixtureState $state -IncludeControl -Body {
            param($State)
            Invoke-InTestDir -Files @{ 'logs\.keep' = '' } -Body {
                param($dir)
                foreach ($case in @(
                    @{ Preview = $false; Calls = 'lock|approval|idle|release|snapshot:before:False|run|write:result:True|write:temporary:True|move:latest.json:True|unlock' },
                    @{ Preview = $true; Calls = 'lock|approval|idle|snapshot:before:True|preview|write:result:True|write:temporary:True|move:latest-preview.json:True|unlock' }
                )) {
                    $State.Calls.Clear(); $State.Current = $false; $State.FailLock = $false
                    $result = Invoke-MutDelegatedMaintenanceWorker -Root $dir -ReportOnly:$case.Preview
                    Assert-DelegationCalls $State $case.Calls "worker order, preview $($case.Preview)"
                    Assert-Equal (-not $case.Preview) $result.buildkit_restarted "restart receipt, preview $($case.Preview)"
                    Assert-Equal '' $result.one_shot_approval_sha256 'an empty plan has an empty approval receipt'
                    Assert-False $result.ladder_estimate 'only the completed preview marks its ladder as estimated'
                    Assert-False $result.one_shot_approval_consumed 'no approval is consumed without a one-shot preview'
                }
                $State.Calls.Clear(); $State.Current = $false; $State.FailLock = $true
                $result = Invoke-MutDelegatedMaintenanceWorker -Root $dir -ReportOnly
                Assert-DelegationCalls $State 'lock-failed|write:result:False' 'a worker without the lock cannot replace the latest preview'
                Assert-Equal 1 $result.raw_exit
            }
        } -Case @(
            (New-DelegationFixtureMutation "`$lock = Open-ExclusiveFile -LiteralPath (Join-Path `$Root 'maintenance.lock') -Mode OpenOrCreate`n        `$null = Assert-DelegatedWorkerOneShotApproval -Root `$Root -Manifest `$manifest -ReportOnly:`$ReportOnly -OneShotApprovalSha256 `$OneShotApprovalSha256" "`$null = Assert-DelegatedWorkerOneShotApproval -Root `$Root -Manifest `$manifest -ReportOnly:`$ReportOnly -OneShotApprovalSha256 `$OneShotApprovalSha256`n        `$lock = Open-ExclusiveFile -LiteralPath (Join-Path `$Root 'maintenance.lock') -Mode OpenOrCreate" 'worker order'),
            (New-DelegationFixtureMutation '$result.completed_utc = [datetime]::UtcNow.ToString(''o'')' "if (`$null -ne `$lock) { `$lock.Dispose() }; `$result.completed_utc = [datetime]::UtcNow.ToString('o')" 'worker order'),
            (New-DelegationFixtureMutation "if (`$null -ne `$lock) {`n                `$latest = if (`$ReportOnly)" "if (`$true) {`n                `$latest = if (`$ReportOnly)" 'without the lock')
        )
    }
}
