#requires -Version 7.0
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT

# Every version ARG of a shared -env stage must be mirrored into ENV, or build scripts read the base image's stale value.


BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'WindowsOrt.SourceFixture.psm1') -ErrorAction Stop
    $script:dfPath = Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'Dockerfile.media-builder'
    $script:stages = Get-TestDockerfileStageFacts -Path $script:dfPath
    # The TensorRT plugin EP and its four seeds, built in the ORT RUN.
    $script:TrtEpKeys = @('ORT_TENSORRT_EP_COMMIT', 'ORT_TENSORRT_EP_SOURCE_SHA256', 'ORT_TENSORRT_EP_PROTOBUF_VERSION', 'ORT_TENSORRT_EP_PROTOBUF_SHA256',
        'ORT_TENSORRT_EP_ONNX_COMMIT', 'ORT_TENSORRT_EP_ONNX_SHA256', 'ORT_TENSORRT_EP_GSL_VERSION', 'ORT_TENSORRT_EP_GSL_SHA256',
        'ORT_TENSORRT_EP_FLATBUFFERS_VERSION', 'ORT_TENSORRT_EP_FLATBUFFERS_SHA256')

    # branch -> env stage and its BK descendant; media-core is partitioned per component and has its own Describe.
    $script:branches = @(
        @{ Env = 'media-litert-env'; Bk = 'media-litert-built' }
        @{ Env = 'media-tvm-env';    Bk = 'media-tvm-built' }
    )

    # Each media-core stage declares exactly its component's keys, so one bump never re-runs the ONNX build.
    $script:coreComponentKeys = @{
        'media-core-built-onnx'   = @('ONNXRUNTIME_VERSION', 'ONNXRUNTIME_WINDOWS_SOURCE_COMMIT', 'CUDA_ARCHITECTURES', 'PYTHON_VERSION', 'ORT_QNN_EP_VERSION', 'ORT_QNN_EP_SOURCE_SHA256', 'ORT_QNN_EP_CORE_COMMIT', 'ORT_DNNL_WINDOWS_VERSION', 'ORT_DNNL_WINDOWS_COMMIT') + $script:TrtEpKeys
        'media-core-built-ffmpeg' = @('FFMPEG_VERSION', 'FFMPEG_SHA256', 'PYAV_VERSION', 'PY_CYTHON_VERSION', 'NV_CODEC_HEADERS_COMMIT',
                                      'AMF_HEADERS_VERSION', 'AMF_HEADERS_SHA256',
                                      'DAV1D_VERSION', 'DAV1D_SHA256', 'X264_MESON_BRANCH', 'X264_MESON_COMMIT',
                                      'X265_VERSION', 'X265_SHA256', 'LIBVPL_VERSION', 'LIBVPL_SHA256')
        'media-core-built-opencv' = @('OPENCV_SOURCE_VERSION', 'OPENCV_VERSION')
        'media-core-built'        = @(Get-OrtSourceFixtureRelease | Where-Object Stage -EQ 'media-core-built' | ForEach-Object { $_.VersionKey; $_.Pin })
    }
    # Cross-component on purpose: every stage mounting windows/qnn-sdk extracts the zip and needs the pin.
    $script:sharedCoreKeys = @('QNN_SDK_ZIP_SHA256', 'QNN_SDK_VERSION')
    $script:qnnMountingCoreStages = @('media-core-built-onnx', 'media-core-built')

    function Assert-StageMirrorsKey {
        param([string]$Stage, [string[]]$Key, [string]$ArgBecause, [string]$EnvBecause)
        foreach ($k in $Key) {
            $script:stages[$Stage].Args | Should -Contain $k -Because ($ArgBecause -f $Stage, $k)
            $script:stages[$Stage].EnvMirrored | Should -Contain $k -Because $EnvBecause
        }
    }
}

Describe 'Dockerfile.media-builder version-env contract' {
    It 'reads continued ENV mirrors and exposes a missing mirror in a later stage' {
        $root = New-TestDir -Prefix 'twin-parity-'
        try {
            $path = Join-Path $root 'Dockerfile'
            [IO.File]::WriteAllText($path, @'
FROM base AS fixture
ARG PIN
ENV PIN="${PIN}" `
    EXTRA="${EXTRA}"
FROM fixture AS child
ARG CHILD
'@)
            $stages = Get-TestDockerfileStageFacts -Path $path
            $stages['fixture'].EnvMirrored | Should -Contain 'PIN'
            $stages['fixture'].EnvMirrored | Should -Contain 'EXTRA'
            $stages['child'].Args | Should -Contain 'CHILD'
            $stages['child'].EnvMirrored | Should -Not -Contain 'CHILD'
        } finally { Remove-TestDir -Path $root }
    }

    It 'defines a shared version-env stage per media branch' {
        foreach ($b in $script:branches) {
            $script:stages.Keys | Should -Contain $b.Env
            @($script:stages[$b.Env].Args).Count | Should -BeGreaterThan 0 `
                -Because "$($b.Env) is the single place the branch's version ARGs are declared"
        }
    }

    It 'mirrors every version ARG into ENV (NAME="${NAME}")' {
        foreach ($b in $script:branches) {
            $s = $script:stages[$b.Env]
            $unmirrored = @($s.Args | Sort-Object -Unique | Where-Object { $_ -notin $s.EnvMirrored })
            $unmirrored | Should -BeNullOrEmpty `
                -Because "$($b.Env) ARG(s) without ENV mirror silently fall back to the base image's baked env: $($unmirrored -join ', ')"
        }
    }

    It 'descends the branch build from the shared env stage' {
        foreach ($b in $script:branches) {
            $script:stages.Keys | Should -Contain $b.Bk
            # The head stage inherits directly; later partitions chain from handoff images built off it.
            $script:stages[$b.Bk].Parent | Should -Be $b.Env `
                -Because 'the branch build must inherit the shared version env, not restate it'
        }
    }

    It 'never re-declares a shared version ARG in a descendant stage' {
        foreach ($b in $script:branches) {
            $shared = @($script:stages[$b.Env].Args | Sort-Object -Unique)
            $redeclared = @($script:stages[$b.Bk].Args | Where-Object { $_ -in $shared })
            $redeclared | Should -BeNullOrEmpty `
                -Because "$($b.Bk) re-declaring $($redeclared -join ', ') shadows the shared env stage and re-keys the branch twice"
        }
    }
}

Describe 'Dockerfile.media-builder media-core per-component contract (#49)' {
    It 'starts the BK partition from common, not the shared env stage' {
        $script:stages['media-core-built-onnx'].Parent | Should -Be 'common' `
            -Because 'descending from media-core-env would make every component bump re-pay the ONNX stage (#49)'
    }

    It 'declares and ENV-mirrors exactly its component keys per BK stage' {
        foreach ($name in $script:coreComponentKeys.Keys) {
            $script:stages.Keys | Should -Contain $name
            Assert-StageMirrorsKey -Stage $name -Key $script:coreComponentKeys[$name] -ArgBecause '{0} consumes {1}' `
                -EnvBecause "an unmirrored ARG silently falls back to the base image's baked env"
            # A foreign key creeping back into an earlier stage re-couples the cache chain.
            $foreign = @($script:coreComponentKeys.Keys | Where-Object { $_ -ne $name } |
                    ForEach-Object { $script:coreComponentKeys[$_] }) | Where-Object { $_ -in $script:stages[$name].Args }
            @($foreign) | Should -BeNullOrEmpty `
                -Because "$name declaring $($foreign -join ', ') re-couples another component's cache key"
        }
    }

    It 'declares the shared QAIRT pin in EVERY media-core stage that mounts the SDK (#154)' {
        # Without the pin Resolve-QnnSdk only warns and extracts unverified.
        foreach ($name in $script:qnnMountingCoreStages) {
            Assert-StageMirrorsKey -Stage $name -Key $script:sharedCoreKeys -ArgBecause '{0} mounts windows/qnn-sdk, so an absent {1} means an unverified extract' `
                -EnvBecause "an unmirrored ARG never reaches Resolve-QnnSdk's -ExpectedSha256"
        }
    }

    It 'covers the driver''s whole media-core version-arg set with the per-stage union (no drift)' {
        # A forwarded key no stage declares is silently dropped, so the union is checked against the driver's own map.
        $table = @{}
        foreach ($k in @('ONNXRUNTIME_VERSION', 'ONNXRUNTIME_WINDOWS_SOURCE_COMMIT', 'ONNXRUNTIME_GENAI_VERSION', 'ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT', 'OPENCV_VERSION',
                         'FFMPEG_VERSION', 'FFMPEG_SHA256', 'PYAV_VERSION', 'PY_CYTHON_VERSION', 'QNN_SDK_ZIP_SHA256', 'QNN_SDK_VERSION', 'ORT_QNN_EP_VERSION', 'ORT_QNN_EP_SOURCE_SHA256', 'ORT_QNN_EP_CORE_COMMIT', 'ORT_DNNL_WINDOWS_VERSION', 'ORT_DNNL_WINDOWS_COMMIT',
                         'NV_CODEC_HEADERS_COMMIT', 'AMF_HEADERS_VERSION', 'AMF_HEADERS_SHA256',
                         'DAV1D_VERSION', 'DAV1D_SHA256', 'X264_MESON_BRANCH', 'X264_MESON_COMMIT', 'X265_VERSION', 'X265_SHA256', 'LIBVPL_VERSION', 'LIBVPL_SHA256',
                         'CUDA_ARCHITECTURES', 'PYTHON_VERSION') + $script:TrtEpKeys) { $table[$k] = 'fixture' }
        $driverKeys = @((Get-MediaBranchVersionArg -Branch 'media-core' -VersionTable $table).Keys) | Sort-Object -Unique
        # Shared keys count toward the union: they live in more than one stage.
        $union      = @(@($script:coreComponentKeys.Values | ForEach-Object { $_ }) + $script:sharedCoreKeys) | Sort-Object -Unique
        ($union -join ',') | Should -Be ($driverKeys -join ',') `
            -Because 'a version the driver forwards but no stage declares falls back to the base image''s baked value, silently'
    }
}
