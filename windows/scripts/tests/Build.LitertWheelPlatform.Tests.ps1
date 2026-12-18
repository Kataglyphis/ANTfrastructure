#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# The LiteRT v2.5.0 re-anchors of the wheel build; NOT covered: that bazel resolves the clang-cl toolchain, which only the Windows chain proves.

$script:WheelText = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\scripts\build\Build-LitertWheelBazel.ps1'))
$script:PatchDir = Join-Path (Get-RepoRoot) 'windows\scripts\patches\litert'

Describe 'Build-LitertWheelBazel: the clang-cl platform comes from our patch, not TensorFlow' {
    It 'names the platform 004 declares, with the clang-cl constraint the toolchain needs (mutation)' {
        $patch = [IO.File]::ReadAllText((Join-Path $script:PatchDir '004-platforms-windows-clang-cl.patch'))
        Assert-Match '\+\+\+ b/platforms/BUILD' $patch 'it edits LiteRT''s platforms package'
        Assert-Match '\+    name = "x64_windows-clang-cl",' $patch 'the platform name'
        Assert-Match '\+        "@bazel_tools//tools/cpp:clang-cl",' $patch 'the constraint @local_config_cc''s clang-cl toolchain matches'
        Assert-Match "Get-BazelClangClArg -Platform '//platforms:x64_windows-clang-cl'" $script:WheelText 'the build passes that label'
        Assert-False ($script:WheelText -match '@org_tensorflow//tensorflow/tools/toolchains') 'the shim @org_tensorflow holds no toolchains'
    }

    It 'drops the rewrites v2.5.0 no longer needs: absl is patched upstream, highwayhash and snappy are not fetched' {
        foreach ($gone in 'ABSL_OPTION_USE_STD_SOURCE_LOCATION', 'highwayhash', 'external/snappy') {
            Assert-False ($script:WheelText.Contains($gone)) $gone
        }
        Assert-False (Test-Path -LiteralPath (Join-Path $script:PatchDir '001-wheel-windows-drop-openvino.patch')) 'v2.5.0 ships no OpenVINO plugin in the Windows wheel'
    }
}
