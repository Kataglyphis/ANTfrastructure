# NOT covered: a live daemon or the contents of its reported inventory.

. (Join-Path (Get-RepoRoot) 'windows/scripts/host/Get-StevedoreInventory.ps1')

function Get-StevedoreInventoryFixturePlan {
    param([string]$Namespace = 'sample-space')
    Get-StevedoreInventoryPlan -StevedoreNamespace $Namespace -BuildkitAddress 'npipe:////./pipe/test' -ContainerdAddress 'test-pipe' -NerdctlPath 'custom-nerdctl' -BuildctlPath 'custom-buildctl'
}

Describe 'Stevedore inventory' {
    It 'plans only read-only probes in the requested namespace' {
        $plan = @(Get-StevedoreInventoryFixturePlan)
        Assert-Equal 4 $plan.Count
        Assert-Equal 'custom-buildctl' $plan[0].Executable
        Assert-Equal '--addr|npipe:////./pipe/test|du|-v' ($plan[0].Arguments -join '|')
        Assert-Equal 'custom-nerdctl' $plan[1].Executable
        Assert-Equal '--address|test-pipe|--namespace|sample-space|images|--no-trunc' ($plan[1].Arguments -join '|')
        Assert-Equal '--address|test-pipe|--namespace|sample-space|ps|-a|--no-trunc' ($plan[2].Arguments -join '|')
        Assert-Equal 'custom-nerdctl' $plan[3].Executable
        Assert-Equal '--address|test-pipe|--namespace|sample-space|ps|-a|--no-trunc|--format|{{json .}}' ($plan[3].Arguments -join '|')
    }

    It 'prints each container as JSON so its id format, image, status and labels are readable' {
        $plan = @(Get-StevedoreInventoryFixturePlan 'buildkit')
        $details = @($plan | Where-Object Title -Match 'Container details')
        Assert-Equal 1 $details.Count
        Assert-True ($details[0].Arguments -notcontains 'rm') 'the details probe only reads'
    }

    It 'rejects namespace option injection' {
        Assert-Throws { Get-StevedoreInventoryFixturePlan '--help' } -MessagePattern 'StevedoreNamespace'
    }

    It 'writes probe output to a stream that a log file can capture' {
        $exe = (Get-Process -Id $PID).Path
        $captured = & { Invoke-StevedoreInventoryProbe -Executable $exe -Arguments @('-NoProfile', '-Command', 'Write-Output inventory-marker-41') } *>&1 | Out-String
        Assert-Match 'inventory-marker-41' $captured
    }

    It 'never sends output past the streams with Out-Host' {
        $script = Join-Path (Get-RepoRoot) 'windows/scripts/host/Get-StevedoreInventory.ps1'
        Assert-False ([bool](Select-String -LiteralPath $script -Pattern 'Out-Host' -SimpleMatch -Quiet)) 'an elevated run is read from its Tee-Object log file'
    }

    It 'fails when a probe exits nonzero' {
        $exe = (Get-Process -Id $PID).Path
        Invoke-StevedoreInventoryProbe -Executable $exe -Arguments @('-NoProfile', '-Command', 'exit 0')
        Assert-Throws { Invoke-StevedoreInventoryProbe -Executable $exe -Arguments @('-NoProfile', '-Command', 'exit 7') } -MessagePattern 'exit code 7'
    }
}
