#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# The host preflight gates run only before a multi-hour build, so a regression in them surfaces only after it is paid for.

function New-FakeGpuRow {
    param([Parameter(Mandatory)][string]$FriendlyName, [string]$Status = 'OK')
    return [pscustomobject]@{ FriendlyName = $FriendlyName; Status = $Status }
}

Describe 'Assert-DiskHeadroom (multi-drive)' {
    It 'asks for the same room to start a chain wherever it is checked' {
        foreach ($file in 'windows/Build-Buildkit.ps1', 'windows/scripts/host/Test-HostSetup.ps1', 'windows/scripts/host/Free-BuildDiskSpace.ps1', 'windows/scripts/modules/WindowsBuildDriver.Common.psm1') {
            $text = Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) $file)
            Assert-Equal '100' ([regex]::Match($text, '\[int\]\$MinFreeGb = (\d+)').Groups[1].Value) $file
        }
    }


    It 'passes when every checked drive clears the floor' {
        # MinFreeGb 0 exercises the success path without depending on the host's free space.
        Assert-DiskHeadroom -MinFreeGb 0
        Assert-DiskHeadroom -Drive @('C') -MinFreeGb 0
    }

    It 'accepts letter, colon and full-path forms for the same drive' {
        # Drivers pass a path, humans pass 'D:'; both must normalize to one letter.
        foreach ($form in @('C', 'C:', 'C:\', "$env:SystemRoot")) {
            Assert-DiskHeadroom -Drive @($form) -MinFreeGb 0
        }
    }

    It 'ignores a drive letter that does not exist on this host' {
        # A bogus letter must not be an error: the gate is about space, not topology.
        Assert-DiskHeadroom -Drive @('Q', 'Z') -MinFreeGb 0
    }

    It 'throws below the floor and names the short drive' {
        # 100 PB: below the floor on any host, so the failure path is testable.
        Assert-Throws -MessagePattern 'C: has .* GB free' -Body {
            Assert-DiskHeadroom -Drive @('C') -MinFreeGb 100000000
        } -Message 'must fail loudly and say which drive is short'
    }

    It 'reports EVERY short drive, not just the first' {
        # A full context drive next to a healthy store drive must show up in the same message.
        $repoDrive = (Get-Item $PSScriptRoot).PSDrive.Name
        $threw = $null
        try { Assert-DiskHeadroom -Drive @($repoDrive) -MinFreeGb 100000000 } catch { $threw = $_.Exception.Message }
        Assert-NotNull $threw 'must throw'
        Assert-Match 'C:' $threw 'store drive must be reported'
        Assert-Match "${repoDrive}:" $threw 'repo drive must be reported'
        Assert-Match 'Free-BuildDiskSpace\.ps1' $threw 'the message must name the one reclaim command'
    }

    It '-Force downgrades the failure to a warning' {
        Assert-DiskHeadroom -Drive @('C') -MinFreeGb 100000000 -Force -WarningAction SilentlyContinue
    }
}

Describe 'Get-StageDiskFloorGb / Assert-StageDiskHeadroom (shared by both lanes)' {

    # The floors live in the module so every lane enforces the same numbers.

    It 'gives heavy stages a higher floor than trimmings' {
        Assert-True ((Get-StageDiskFloorGb -Label 'Dockerfile.nvidia') -gt (Get-StageDiskFloorGb -Label 'Dockerfile.torch')) `
            'CUDA must demand more headroom than the app stage'
        Assert-True ((Get-StageDiskFloorGb -Label 'media-core') -gt (Get-StageDiskFloorGb -Label 'toolchain-builder')) `
            'a media branch must demand more than the toolchain'
    }

    It 'matches BOTH lanes label shapes for the same stage' {
        # A floor matching only one label shape (BK or classic) would silently fall back to the default.
        Assert-Equal (Get-StageDiskFloorGb -Label 'Dockerfile.media-builder:media-core-built-onnx') `
                     (Get-StageDiskFloorGb -Label 'Dockerfile.media-builder-media-core') `
                     'the same stage must get the same floor in either lane'
        Assert-Equal (Get-StageDiskFloorGb -Label 'Dockerfile.media-merge-builder:built') `
                     (Get-StageDiskFloorGb -Label 'Dockerfile.media-merge-builder-merge') `
                     'merge floors must agree across lanes'
    }

    It 'gives Dockerfile.base its cold-solve room and an unknown label the default' {
        Assert-Equal 130 (Get-StageDiskFloorGb -Label 'Dockerfile.base') 'a cold base drains about 115 GB'
        Assert-Equal 40 (Get-StageDiskFloorGb -Label 'Dockerfile.base-extra') 'the pattern names the base stage only'
        Assert-Equal 40 (Get-StageDiskFloorGb -Label 'something-new') 'unknown stages still get a floor'
        Assert-Equal 40 (Get-StageDiskFloorGb -Label '') 'an empty label must not throw'
    }

    It 'passes when the floor is clearable and throws when it is not' {
        # The floor derives from actual free space, not `-FloorGb 0`, so the result never depends on the host's disk.
        $freeGb = [math]::Floor((Get-PSDrive C).Free / 1GB)
        $clearable = [math]::Max(1, $freeGb - 1)
        Assert-StageDiskHeadroom -Label 'test' -FloorGb $clearable

        Assert-Throws -MessagePattern 'REFUSING to start' -Body {
            Assert-StageDiskHeadroom -Label 'test' -FloorGb 100000000
        }
    }

    It '-Force downgrades the refusal to a warning' {
        Assert-StageDiskHeadroom -Label 'test' -FloorGb 100000000 -Force -WarningAction SilentlyContinue
    }
}

Describe 'Get-StageDiskFloorGb per SUB-stage (refined after a 1.5 GB false refusal)' {

    # One floor for every media-* label would refuse sub-stages an order of magnitude lighter than ONNX.

    It 'gives ONNX the highest media floor and FFmpeg a lower one' {
        $onnx = Get-StageDiskFloorGb -Label 'Dockerfile.media-builder:media-core-built-onnx'
        $ffm  = Get-StageDiskFloorGb -Label 'Dockerfile.media-builder:media-core-built-ffmpeg'
        Assert-True ($onnx -gt $ffm) 'the 25 GB ONNX image must demand more than the FFmpeg sub-stage'
    }

    It 'does not let the generic media rule swallow the specific sub-stages' {
        # A generic 'media-core' rule placed first would catch 'media-core-built-onnx' and under-protect it.
        Assert-Equal 55 (Get-StageDiskFloorGb -Label 'Dockerfile.media-builder:media-core-built-onnx')
        Assert-Equal 45 (Get-StageDiskFloorGb -Label 'Dockerfile.media-builder:media-core-built-opencv')
    }

    It 'still covers the branches and the merge' {
        Assert-Equal 45 (Get-StageDiskFloorGb -Label 'media-litert-built')
        Assert-Equal 40 (Get-StageDiskFloorGb -Label 'media-tvm-built')
        Assert-Equal 45 (Get-StageDiskFloorGb -Label 'Dockerfile.media-merge-builder:built')
    }
}

Describe 'Assert-BuildkitdStepLogEnv (step-log clip preflight, backlog 0a)' {

    It 'passes when BUILDKIT_STEP_LOG_MAX_SIZE=-1 is present' {
        Assert-BuildkitdStepLogEnv -EnvironmentOverride @('BUILDKIT_STEP_LOG_MAX_SIZE=-1', 'BUILDKIT_STEP_LOG_MAX_SPEED=-1')
    }

    It 'refuses when the env was wiped (the 2026-08-10 Stevedore-repair drift)' {
        Assert-Throws -MessagePattern 'BUILDKIT_STEP_LOG_MAX_SIZE' -Body {
            Assert-BuildkitdStepLogEnv -EnvironmentOverride @()
        } -Message 'a wiped service env must refuse before a multi-hour build loses its logs'
    }

    It 'names the elevated remediation in the refusal' {
        Assert-Throws -MessagePattern 'Restart-Service buildkitd' -Body {
            Assert-BuildkitdStepLogEnv -EnvironmentOverride @('SOME_OTHER=1')
        }
    }

    It '-Force downgrades to a warning (SkipHostChecks path)' {
        Assert-BuildkitdStepLogEnv -EnvironmentOverride @() -Force -WarningAction SilentlyContinue
    }

    It 'survives the REAL registry read on a key with no Environment value (run-13 regression)' {
        # Winmgmt has no Environment value: the gate must refuse, never hit a StrictMode PropertyNotFound.
        Assert-Throws -MessagePattern 'BUILDKIT_STEP_LOG_MAX_SIZE' -Body {
            Assert-BuildkitdStepLogEnv -ServiceName 'Winmgmt'
        } -Message 'missing value must produce the gate refusal, not a property error'
        Assert-BuildkitdStepLogEnv -ServiceName 'Winmgmt' -Force -WarningAction SilentlyContinue
    }

    It 'returns silently when the service does not exist at all' {
        Assert-BuildkitdStepLogEnv -ServiceName 'NoSuchServiceKataglyphis'
    }
}

Describe 'Get-Rdna4HazardDevice (single-source hazard set, backlog #1)' {

    $rdna4On   = New-FakeGpuRow 'AMD Radeon RX 9070 XT'
    $rdna4Off  = New-FakeGpuRow 'AMD Radeon RX 9060 XT' 'Error'
    $aipro     = New-FakeGpuRow 'AMD Radeon AI PRO R9700'
    $igpu      = New-FakeGpuRow 'AMD Radeon(TM) Graphics'

    It 'returns every hazard SKU and nothing else' {
        $r = @(Get-Rdna4HazardDevice -Devices @($rdna4On, $rdna4Off, $aipro, $igpu))
        Assert-Equal 3 $r.Count 'RX 9070 XT + RX 9060 XT + AI PRO R9700, but never the iGPU'
    }

    It '-ActiveOnly filters to enabled devices' {
        $r = @(Get-Rdna4HazardDevice -Devices @($rdna4On, $rdna4Off, $aipro, $igpu) -ActiveOnly)
        Assert-Equal 2 $r.Count 'only the Status=OK hazards'
    }

    It 'returns empty for a hazard-free host' {
        Assert-Equal 0 @(Get-Rdna4HazardDevice -Devices @($igpu)).Count
    }
}
