#requires -Version 7.0
# Both drivers consume these media helpers: a drifting key rebuilds hours of cached layers or starves the merge of a pin.

# FFmpeg's archive and static codec pins: media-core keys, never the merge's.
$script:WbtCodecPins = @{
    FFMPEG_SHA256 = 'ffsha-19'
    DAV1D_VERSION = 'dav1d-20'; DAV1D_SHA256 = 'dav1dsha-21'; X264_MESON_BRANCH = 'x264b-22'
    X264_MESON_COMMIT = 'x264c-23'; X265_VERSION = 'x265-24'; X265_SHA256 = 'x265sha-25'
}
# The bazel builds' pins (LiteRT-LM tools, hub #185; the ai-edge-litert wheel, CON91): media-litert keys, never the merge's.
$script:WbtBazelToolPins = @{
    LITERT_LM_BAZEL_WINDOWS_VERSION = 'bzl-30'; LITERT_LM_BAZEL_WINDOWS_AMD64_SHA256 = 'bzlsha-31'; TEMURIN_JDK_WINDOWS_VERSION = 'jdk-32'
    TEMURIN_JDK_WINDOWS_X64_SHA256 = 'jdksha-33'; GIT_LFS_WINDOWS_VERSION = 'lfs-34'; GIT_LFS_WINDOWS_AMD64_SHA256 = 'lfssha-35'
    LITERT_WINDOWS_SOURCE_COMMIT = 'lrtc-36'; LITERT_BAZEL_WINDOWS_VERSION = 'bzl-37'; LITERT_BAZEL_WINDOWS_AMD64_SHA256 = 'bzlsha-38'
    LITERT_WINDOWS_ACCELERATOR_WHEEL_URL = 'accurl-39'; LITERT_WINDOWS_ACCELERATOR_WHEEL_SHA256 = 'accsha-40'
    LITERT_WINDOWS_WEBGPU_ACCELERATOR_SHA256 = 'webgpusha-41'
}
# The TensorRT plugin EP and its seeds: media-core keys built in the ORT RUN, never the merge's.
$script:WbtTrtEpPins = @{
    ORT_TENSORRT_EP_COMMIT = 'trtc-42'; ORT_TENSORRT_EP_SOURCE_SHA256 = 'trtsha-43'
    ORT_TENSORRT_EP_PROTOBUF_VERSION = 'trtpb-44'; ORT_TENSORRT_EP_PROTOBUF_SHA256 = 'trtpbsha-45'
    ORT_TENSORRT_EP_ONNX_COMMIT = 'trtonnx-46'; ORT_TENSORRT_EP_ONNX_SHA256 = 'trtonnxsha-47'
    ORT_TENSORRT_EP_GSL_VERSION = 'trtgsl-48'; ORT_TENSORRT_EP_GSL_SHA256 = 'trtgslsha-49'
    ORT_TENSORRT_EP_FLATBUFFERS_VERSION = 'trtfb-50'; ORT_TENSORRT_EP_FLATBUFFERS_SHA256 = 'trtfbsha-51'
}

$script:WbtSourcePins = @{
    ONNXRUNTIME_WINDOWS_SOURCE_COMMIT = 'ort-commit-52'
    ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT = 'genai-commit-53'
    ORT_DNNL_WINDOWS_VERSION = 'dnnl-tag-54'
    ORT_DNNL_WINDOWS_COMMIT = 'dnnl-commit-55'
}

function New-WbtFakeMediaVersionTable {
    $table = @{
        ONNXRUNTIME_VERSION       = 'ort-1'
        ONNXRUNTIME_GENAI_VERSION = 'genai-2'
        OPENCV_VERSION            = 'cv-3'
        FFMPEG_VERSION            = 'ff-4'
        PYAV_VERSION              = 'av-5'
        NV_CODEC_HEADERS_REF      = 'nv-6'
        AMF_HEADERS_VERSION       = 'amf-15'
        AMF_HEADERS_SHA256        = 'amfsha-16'
        CUDA_ARCHITECTURES        = '89-fake'
        QNN_SDK_ZIP_SHA256        = 'qnnsha-13'
        QNN_SDK_VERSION           = 'qnnver-27'
        ORT_QNN_EP_VERSION        = 'qnnep-28'
        ORT_QNN_EP_SOURCE_SHA256  = 'qnnepsha-29'
        ORT_QNN_EP_CORE_COMMIT = 'qnn-core-commit-29'
        LITERT_VERSION            = 'lrt-7'
        LITERT_LM_VERSION         = 'lm-8'
        TVM_REF                   = 'tvm-9'
        IREE_VERSION              = 'iree-10'
        GSTREAMER_VERSION         = 'gst-11'
        # Lane-shaped decoys that must never leak into version build-args.
        MEMORY_LIMIT_GB           = '999'
        BASE_IMAGE                = 'decoy/image:tag'
        # These travel as build-args too, so a fixture without them fails on the wrong key.
        PYTHON_VERSION            = 'py-12'
        PROTOC_VERSION            = 'protoc-13'
        JRE_VERSION               = 'jre-14'
        # The rocm lane's LiteRT-LM GPU payload pins (media-litert only, never the merge).
        LITERT_LM_WEBGPU_ACCELERATOR_SHA256 = 'lmacc-15'
        LITERT_LM_WEBGPU_SAMPLER_SHA256     = 'lmsmp-16'
        LITERT_LM_WEBGPU_DAWN_SHA256        = 'lmdawn-17'
        LITERT_LM_DXC_ZIP_SHA256            = 'lmdxc-18'
        # The one Cython both branches install into the host CPython (CON80).
        PY_CYTHON_VERSION                   = 'cy-26'
    }
    return $table + $script:WbtCodecPins + $script:WbtBazelToolPins + $script:WbtTrtEpPins + $script:WbtSourcePins
}

Describe 'Get-MediaBranchVersionArg' {

    It 'returns exactly the pinned key set per branch, values from the version table' {
        $table = New-WbtFakeMediaVersionTable
        # Note the deliberate rename OPENCV_VERSION -> OPENCV_SOURCE_VERSION (Dockerfile ARG) on the core branch.
        $cases = @(
            @{ Branch = 'media-core'; Expected = @{
                    ONNXRUNTIME_VERSION       = 'ort-1'
                    ONNXRUNTIME_GENAI_VERSION = 'genai-2'
                    OPENCV_SOURCE_VERSION     = 'cv-3'
                    OPENCV_VERSION            = 'cv-3'
                    FFMPEG_VERSION            = 'ff-4'
                    PYAV_VERSION              = 'av-5'
                    PY_CYTHON_VERSION         = 'cy-26'
                    NV_CODEC_HEADERS_REF      = 'nv-6'
                    CUDA_ARCHITECTURES        = '89-fake'
                    PYTHON_VERSION            = 'py-12'
                    QNN_SDK_ZIP_SHA256        = 'qnnsha-13'
                    QNN_SDK_VERSION           = 'qnnver-27'
                    ORT_QNN_EP_VERSION        = 'qnnep-28'
                    ORT_QNN_EP_SOURCE_SHA256  = 'qnnepsha-29'
        ORT_QNN_EP_CORE_COMMIT = 'qnn-core-commit-29'
                    AMF_HEADERS_VERSION       = 'amf-15'
                    AMF_HEADERS_SHA256        = 'amfsha-16'
                }
            }
            @{ Branch = 'media-litert'; Expected = @{
                    LITERT_VERSION    = 'lrt-7'
                    LITERT_LM_VERSION = 'lm-8'
                    PROTOC_VERSION    = 'protoc-13'
                    JRE_VERSION       = 'jre-14'
                    # This branch mounts windows/qnn-sdk, so without the pin Resolve-QnnSdk extracts unverified.
                    QNN_SDK_ZIP_SHA256 = 'qnnsha-13'
                    QNN_SDK_VERSION    = 'qnnver-27'
                    LITERT_LM_WEBGPU_ACCELERATOR_SHA256 = 'lmacc-15'
                    LITERT_LM_WEBGPU_SAMPLER_SHA256     = 'lmsmp-16'
                    LITERT_LM_WEBGPU_DAWN_SHA256        = 'lmdawn-17'
                    LITERT_LM_DXC_ZIP_SHA256            = 'lmdxc-18'
                }
            }
            @{ Branch = 'media-tvm'; Expected = @{
                    TVM_REF      = 'tvm-9'
                    IREE_VERSION = 'iree-10'
                    # Mounts windows/qnn-sdk, so it needs the same integrity pin as the others.
                    QNN_SDK_ZIP_SHA256 = 'qnnsha-13'
                    QNN_SDK_VERSION    = 'qnnver-27'
                    # The same pin as media-core: the fan-in refuses two Cython versions.
                    PY_CYTHON_VERSION = 'cy-26'
                }
            }
        )
        # media-core also forwards FFmpeg's codec pins, from the one table the fixture merges too.
        $cases[0].Expected += $script:WbtCodecPins + $script:WbtTrtEpPins + $script:WbtSourcePins
        $cases[1].Expected += $script:WbtBazelToolPins
        foreach ($case in $cases) {
            $actual = Get-MediaBranchVersionArg -Branch $case.Branch -VersionTable $table
            $expectedKeys = @($case.Expected.Keys | Sort-Object) -join ','
            $actualKeys = @($actual.Keys | Sort-Object) -join ','
            Assert-Equal $expectedKeys $actualKeys "$($case.Branch): exact key set (no extras, no omissions)"
            foreach ($k in $case.Expected.Keys) {
                Assert-Equal $case.Expected[$k] $actual[$k] "$($case.Branch): value of $k pulled from the version table"
            }
        }
    }

    It 'never leaks lane-shaped args (MEMORY_LIMIT_GB / BASE_IMAGE) even though the table has them' {
        $table = New-WbtFakeMediaVersionTable
        foreach ($branch in 'media-core', 'media-litert', 'media-tvm') {
            $actual = Get-MediaBranchVersionArg -Branch $branch -VersionTable $table
            Assert-False ($actual.Contains('MEMORY_LIMIT_GB')) "$branch must not emit MEMORY_LIMIT_GB"
            Assert-False ($actual.Contains('BASE_IMAGE')) "$branch must not emit BASE_IMAGE"
        }
    }

    It 'throws naming the missing versions.env key' {
        $table = New-WbtFakeMediaVersionTable
        $table.Remove('LITERT_VERSION')
        Assert-Throws { Get-MediaBranchVersionArg -Branch 'media-litert' -VersionTable $table } `
            -MessagePattern 'versions\.env has no key LITERT_VERSION' `
            'a missing pin must fail fast, naming the key'
    }
}

Describe 'Get-MediaMergeVersionArg' {

    It 'is the branch union minus the core compile-only inputs plus the GStreamer pin' {
        $table = New-WbtFakeMediaVersionTable
        $merge = Get-MediaMergeVersionArg -VersionTable $table
        $expectedKeys = @(
            'FFMPEG_VERSION', 'GSTREAMER_VERSION', 'IREE_VERSION', 'LITERT_LM_VERSION',
            'LITERT_VERSION', 'ONNXRUNTIME_GENAI_VERSION', 'ONNXRUNTIME_VERSION',
            'OPENCV_SOURCE_VERSION', 'PYAV_VERSION', 'TVM_REF'
        ) -join ','
        Assert-Equal $expectedKeys (@($merge.Keys | Sort-Object) -join ',') 'exact merge key set'
        # Compile-only core inputs the merge Dockerfile declares no ARG for:
        Assert-False ($merge.Contains('ONNXRUNTIME_WINDOWS_SOURCE_COMMIT')) 'the source commit is a compile-only input'
        Assert-False ($merge.Contains('ORT_QNN_EP_CORE_COMMIT')) 'the QNN header commit is a compile-only input'
        Assert-False ($merge.Contains('ORT_DNNL_WINDOWS_COMMIT')) 'the oneDNN pin is a compile-only input'
        Assert-False ($merge.Contains('NV_CODEC_HEADERS_REF')) 'NV_CODEC_HEADERS_REF is excluded from the merge env'
        Assert-False ($merge.Contains('CUDA_ARCHITECTURES')) 'CUDA_ARCHITECTURES is excluded from the merge env'
        Assert-False ($merge.Contains('AMF_HEADERS_VERSION')) 'AMF_HEADERS_VERSION is excluded from the merge env'
        Assert-False ($merge.Contains('AMF_HEADERS_SHA256')) 'AMF_HEADERS_SHA256 is excluded from the merge env'
        Assert-False ($merge.Contains('PY_CYTHON_VERSION')) 'PY_CYTHON_VERSION is a branch pin; the merge installs no Cython'
        foreach ($k in @($script:WbtCodecPins.Keys) + @($script:WbtTrtEpPins.Keys)) {
            Assert-False ($merge.Contains($k)) "$k is excluded from the merge env"
        }
        # No lane-shaped leakage:
        Assert-False ($merge.Contains('MEMORY_LIMIT_GB')) 'MEMORY_LIMIT_GB must not leak into the merge env'
        Assert-False ($merge.Contains('BASE_IMAGE')) 'BASE_IMAGE must not leak into the merge env'
        # Values survive the union untouched, and the merge-own pin is present:
        Assert-Equal 'gst-11' $merge['GSTREAMER_VERSION'] 'merge adds its own GStreamer pin'
        Assert-Equal 'ort-1' $merge['ONNXRUNTIME_VERSION'] 'core branch value carried through'
        Assert-Equal 'lm-8' $merge['LITERT_LM_VERSION'] 'litert branch value carried through'
        Assert-Equal 'tvm-9' $merge['TVM_REF'] 'tvm branch value carried through'
    }

    It 'throws when the GStreamer pin is missing (merge-only key)' {
        $table = New-WbtFakeMediaVersionTable
        $table.Remove('GSTREAMER_VERSION')
        Assert-Throws { Get-MediaMergeVersionArg -VersionTable $table } `
            -MessagePattern 'versions\.env has no key GSTREAMER_VERSION' `
            'the merge env must fail fast on a missing GStreamer pin'
    }
}

Describe 'Assert-SccacheEndpoint' {

    It 'returns without probing when no compile stage is requested (endpoint absent)' {
        Assert-SccacheEndpoint -Stages @('base', 'toolchain', 'merge') -SccacheEndpoint ''
        Assert-True $true 'non-media stages never require the endpoint'
    }

    It '-NoSccache bypasses the gate even for the media stage' {
        Assert-SccacheEndpoint -Stages @('media') -SccacheEndpoint '' -NoSccache
        Assert-True $true 'a deliberate cache-less build passes without an endpoint'
    }

    It 'media endpoint failures retain their required diagnostics' {
        foreach ($case in @(
                @{ Endpoint = ''; Pattern = 'scoop install dufs'; Why = 'the failure must carry the dufs setup recipe, not just "missing endpoint"' }
                @{ Endpoint = 'http://127.0.0.1:1'; Pattern = 'not reachable'; Why = 'a dead endpoint must fail the gate before hours of uncached compiling' }
            )) {
            Assert-Throws { Assert-SccacheEndpoint -Stages @('media') -SccacheEndpoint $case.Endpoint } `
                -MessagePattern $case.Pattern $case.Why
        }
    }
}

Describe 'Get-MediaMemoryBudget' {

    # Host RAM comes from CIM inside the function, so these cases read the same value; a Linux pwsh has none, so it reads a fixed 32 GB.
    if (-not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) {
        function global:Get-CimInstance { param($ClassName) [pscustomobject]@{ TotalPhysicalMemory = 32GB } }
    }

    It 'an explicit -RequestedGb always wins' {
        Assert-Equal 12 (Get-MediaMemoryBudget -RequestedGb 12) 'explicit request bypasses auto-detect'
        Assert-Equal 2 (Get-MediaMemoryBudget -RequestedGb 2 -HostReserveGb 0) 'explicit request wins even below the auto-detect floor'
    }

    It 'auto-detect never goes below the 8 GB floor (absurd host reserve)' {
        Assert-Equal 8 (Get-MediaMemoryBudget -HostReserveGb 100000) 'floor of 8 GB when reserve exceeds host RAM'
    }

    It 'auto-detect subtracts the host reserve from total physical RAM' {
        $totalGb = [int][math]::Floor((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
        Assert-Equal ([math]::Max(8, $totalGb)) (Get-MediaMemoryBudget -HostReserveGb 0) 'reserve 0: full host RAM (floored at 8)'
        Assert-Equal ([math]::Max(8, $totalGb - 5)) (Get-MediaMemoryBudget -HostReserveGb 5) 'reserve 5: total minus reserve (floored at 8)'
    }
}
