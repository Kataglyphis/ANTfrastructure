#requires -Version 7.0
# LiteRT-LM 0.20+: the WORKSPACE edits and the Dawn DLL every lane ships, wired into the script body; no bazel, real DLLs or Windows.

$script:LlmBazel = 'windows\scripts\build\Build-LitertLmBazel.ps1'

Describe 'Build-LitertLmBazel: WORKSPACE edits for 0.20+' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmBazel -FunctionName 'Set-LitertLmDawnSourcePin', 'Edit-LitertLmAndroidRepository', 'Get-LitertLmAndroidEnvScrub', 'Set-LitertLmHighwayPin', 'Assert-LitertLmPinFormat', 'Get-LitertLmOnlyMatch')
    $sha = '8f2db59ad449043f5c80ac3d397963004c5ffa971bcc4ac50d53a0830aa485c1'
    # The v0.20.1 @litert shape, with a neighbour patch_cmds so the anchor cannot match the wrong archive.
    $litert = "http_archive(`n    name = `"sentencepiece`",`n    patch_cmds = [`n        `"mv src/* .`",`n    ],`n)`n`n" +
        "http_archive(`n    name = `"litert`",`n    patch_cmds = [`n        # upstream's own`n        `"sed -i -e 's|a|b|g' third_party/dawn/dawn.BUILD`",`n    ],`n)`n"
    $bare = "android_sdk_repository(name = `"androidsdk`")`n`nandroid_ndk_repository(name = `"androidndk`")`n"
    $guarded = "maybe(`n    android_sdk_repository,`n    name = `"androidsdk`",`n    path = ANDROID_SDK_PATH,`n)`n`n" +
        "maybe(`n    android_ndk_repository,`n    name = `"androidndk`",`n    path = ANDROID_NDK_PATH,`n)`n"

    # LiteRT-LM v0.20.1 pins Highway 1.3.0, which clang 22+ cannot compile (google/highway#2705); 1.4.0 is the pin, and clang 23 also needs the LiteRT copt.
    $hwyBlock = "http_archive(`n    name = `"highway`",`n    sha256 = `"07b3c1ba2c1096878a85a31a5b9b3757427af963b1141ca904db2f9f4afe0bc2`",`n" +
        "    strip_prefix = `"highway-1.3.0`",`n    url = `"https://github.com/google/highway/archive/refs/tags/1.3.0.tar.gz`",`n)`n"
    $hwySha = 'e72241ac9524bb653ae52ced768b508045d4438726a303f10181a38f764a453c'

    # Each case overrides only the parameter it breaks; the defaults are a pin the function accepts.
    $script:LlmPinRefusal = @{
        'Set-LitertLmDawnSourcePin' = @{
            Default = @{ Workspace = $litert; Expected = $sha }
            Case    = @(
                @{ Why = 'unset'; Expected = ''; Message = 'refusing an unpinned Dawn download' }
                @{ Why = 'upper-case is not the versions.env form'; Expected = 'A' * 64; Message = 'is not a SHA256' }
                @{ Why = 'absent'; Workspace = $litert.Replace('"litert"', '"litert_renamed"'); Message = 'has 0 @litert' }
                @{ Why = 'twice'; Workspace = $litert + $litert; Message = 'has 2 @litert' }
            )
        }
        'Set-LitertLmHighwayPin'    = @{
            Default = @{ Workspace = $litert + $hwyBlock; Version = '1.4.0'; Sha256 = $hwySha }
            Case    = @(
                @{ Why = 'version unset'; Version = ''; Message = 'is not a release' }
                @{ Why = 'digest not 64 lower-case hex'; Sha256 = 'E72241AC'; Message = 'is not a SHA256' }
                @{ Why = 'digest in upper case'; Sha256 = $hwySha.ToUpperInvariant(); Message = 'is not a SHA256' }
                @{ Why = 'no highway archive'; Workspace = $litert; Message = 'has 0 highway http_archive blocks' }
                @{ Why = 'two highway archives'; Workspace = $litert + $hwyBlock + $hwyBlock; Message = 'has 2 highway http_archive blocks' }
                @{ Why = 'no strip_prefix'; Workspace = $litert + $hwyBlock.Replace('    strip_prefix = "highway-1.3.0",', ''); Message = 'shape changed' }
            )
        }
    }

    function Assert-LlmPinRefusal {
        param([string]$Command)
        $refusal = $script:LlmPinRefusal[$Command]
        foreach ($case in $refusal.Case) {
            $arguments = $refusal.Default.Clone()
            foreach ($key in $case.Keys | Where-Object { $_ -notin 'Why', 'Message' }) { $arguments[$key] = $case[$key] }
            Assert-Throws { & $Command @arguments } $case.Why -MessagePattern $case.Message
        }
    }

    It 'adds one patch_cmd to @litert that pins Dawn and greps for the pin, first in its list (mutation)' {
        $patchCmd = "        `"sed -i -e 's|stripPrefix = \`"dawn-\`" + _DAWN_VERSION,|&\\n            sha256 = \`"$sha\`",|' third_party/dawn/workspace.bzl" +
            " && grep -q 'sha256 = \`"$sha\`"' third_party/dawn/workspace.bzl`","
        $upstream = "    patch_cmds = [`n        # upstream's own"
        $want = $litert.Replace($upstream, $upstream.Replace('[', "[`n$patchCmd"))
        Assert-Equal $want (Set-LitertLmDawnSourcePin -Workspace $litert -Expected $sha) 'the Starlark-escaped sed + grep heads @litert''s list, nothing else moves'
        Assert-Equal $want.Replace("`n", "`r`n").Replace("$patchCmd`r`n", "$patchCmd`n") `
            (Set-LitertLmDawnSourcePin -Workspace $litert.Replace("`n", "`r`n") -Expected $sha) 'a CRLF checkout gets the same line'
    }

    It 'refuses an unpinned or malformed pin and a WORKSPACE without exactly one @litert patch_cmds (mutation)' {
        Assert-LlmPinRefusal 'Set-LitertLmDawnSourcePin'
    }

    It 'comments out a pre-0.20 tag''s bare Android rules and leaves 0.20+''s maybe() rules alone (mutation)' {
        $old = Edit-LitertLmAndroidRepository -Workspace $bare
        Assert-Equal "# [bazel-port] android_sdk_repository(name = `"androidsdk`") disabled (no android targets)`n`n# [bazel-port] android_ndk_repository(name = `"androidndk`") disabled (no android targets)`n" $old 'both commented out'
        Assert-Equal $guarded (Edit-LitertLmAndroidRepository -Workspace $guarded) '0.20+ unchanged'
    }

    It 'throws on any other Android shape, never a silent no-op (mutation)' {
        $oneBare = $bare.Replace('android_ndk_repository(name = "androidndk")', '')
        $oneGuarded = $guarded.Replace('path = ANDROID_NDK_PATH,', 'path = "/opt/ndk",')
        foreach ($case in @(@('none', 'x = 1'), @('one bare rule', $oneBare), @('one maybe rule', $oneGuarded), @('both shapes', ($bare + $guarded)))) {
            Assert-Throws { Edit-LitertLmAndroidRepository -Workspace $case[1] } $case[0] -MessagePattern 'shape this script does not know'
        }
    }

    It 'unsets every variable check_android_ndk_env reads' {
        Assert-Equal 'ANDROID_HOME,ANDROID_NDK_HOME,ANDROID_NDK_ROOT,ANDROID_SDK_HOME,ANDROID_SDK_ROOT' (@((Get-LitertLmAndroidEnvScrub).Keys | Sort-Object) -join ',') 'names'
        foreach ($v in (Get-LitertLmAndroidEnvScrub).Values) { Assert-Null $v 'removed, not emptied' }
    }

    It 'versions.env carries the Dawn source pin' {
        $v = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')
        Assert-Equal $sha $v['LITERT_LM_DAWN_SOURCE_SHA256'] 'the pin the tests were written against'
    }

    It 'versions.env carries the Highway pin the WORKSPACE edit writes' {
        $v = ConvertFrom-VersionsEnv -Path (Join-Path (Get-RepoRoot) 'linux\scripts\01-core\versions.env')
        Assert-Equal '1.4.0' $v['LITERT_LM_HIGHWAY_VERSION'] 'the release with the clang 22+ fix'
        Assert-Equal $hwySha $v['LITERT_LM_HIGHWAY_SHA256'] 'the digest of its tag archive'
    }

    It 'moves highway to its 1.4.0 tag, strip prefix and digest, and leaves every other archive alone (mutation)' {
        $want = "http_archive(`n    name = `"highway`",`n    sha256 = `"$hwySha`",`n    strip_prefix = `"highway-1.4.0`",`n" +
            "    url = `"https://github.com/google/highway/archive/refs/tags/1.4.0.tar.gz`",`n)`n"
        $once = Set-LitertLmHighwayPin -Workspace ($litert + $hwyBlock) -Version '1.4.0' -Sha256 $hwySha
        Assert-Equal ($litert + $want) $once 'the highway block moves, the @litert block does not'
        Assert-Equal $once (Set-LitertLmHighwayPin -Workspace $once -Version '1.4.0' -Sha256 $hwySha) 'a second pin changes nothing'
        Assert-Equal (($litert + $want).Replace("`n", "`r`n")) (Set-LitertLmHighwayPin -Workspace (($litert + $hwyBlock).Replace("`n", "`r`n")) -Version '1.4.0' -Sha256 $hwySha) 'a CRLF checkout gets the same block'
    }

    It 'refuses an unpinned Highway, a WORKSPACE without exactly one highway archive, and a block of another shape (mutation)' {
        Assert-LlmPinRefusal 'Set-LitertLmHighwayPin'
    }
}

Describe 'Build-LitertLmBazel: every lane pins Dawn' {
    Import-Module (Join-Path $PSScriptRoot 'WindowsSourceBuild.OrderFixture.psm1') -ErrorAction Stop
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmBazel -FunctionName 'Get-LitertLmGpuPayload')
    $script:LlmAst = Get-TestScriptAst -ScriptPath $script:LlmBazel
    $script:LlmWorkspaceEdit = @{
        'Edit-LitertLmAndroidRepository' = 'Edit-LitertLmAndroidRepository -Workspace $ws'
        'Set-LitertLmDawnSourcePin'      = 'Set-LitertLmDawnSourcePin -Workspace $ws -Expected $env:LITERT_LM_DAWN_SOURCE_SHA256'
        'Set-LitertLmHighwayPin'         = 'Set-LitertLmHighwayPin -Workspace $ws -Version $env:LITERT_LM_HIGHWAY_VERSION -Sha256 $env:LITERT_LM_HIGHWAY_SHA256'
    }

    function Get-LlmScriptCall {
        param([string]$Name)
        @($script:LlmAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq $Name }, $true))
    }

    # A WORKSPACE edit inside a function would run only where that function is called, so the body's own call counts.
    function Get-LlmWorkspaceEdit {
        param([string]$Name)
        $calls = @(Select-TestScriptCall -Ast $script:LlmAst -Name $Name -TopLevel)
        Assert-TestAstCommand -Command $calls -Text $script:LlmWorkspaceEdit[$Name] -Assignment '$ws'
        $calls[0]
    }

    function Get-LlmWorkspaceWrite {
        @(Get-LlmScriptCall 'Set-Content' | Where-Object { $_.Extent.Text -like '*C:\llm\WORKSPACE*' })
    }

    It 'is only the pinned Dawn DLL on the cpu and nvidia lanes, whose exe delay-loads it (mutation)' {
        foreach ($t in @($null, '', 'cpu', 'nvidia')) {
            $entries = @(Get-LitertLmGpuPayload -GpuType $t -PrebuiltDir 'p' -DxcDir 'd' -BazelBin 'b')
            Assert-Equal 1 $entries.Count "GPU_TYPE='$t'"
            Assert-Equal 'webgpu_dawn.dll|bin|LITERT_LM_WEBGPU_DAWN_SHA256' ("{0}|{1}|{2}" -f (Split-Path -Leaf $entries[0].Source), $entries[0].Dir, $entries[0].PinKey) "GPU_TYPE='$t'"
        }
    }

    It 'edits WORKSPACE before bazel on every lane: the Android rules, then the Dawn source pin, then the write (mutation)' {
        $bazel = @(Get-LlmScriptCall 'Invoke-BazelLogged')
        Assert-Equal 1 $bazel.Count 'one bazel build'
        $edits = @('Edit-LitertLmAndroidRepository', 'Set-LitertLmDawnSourcePin' | ForEach-Object { Get-LlmWorkspaceEdit $_ })
        $write = @(Get-LlmWorkspaceWrite)
        Assert-Equal 1 $write.Count 'WORKSPACE written once'
        foreach ($call in $edits) {
            Assert-Null (Get-TestAstAncestor -Node $call -First -Type ([System.Management.Automation.Language.IfStatementAst])) "$($call.GetCommandName()) has no lane condition"
        }
        Assert-TestCallOrder -Call ($edits + $write[0] + $bazel[0])
    }

    It 'hides ANDROID_* from bazel on every lane, before its server starts (mutation)' {
        $scrub = @(Get-LlmScriptCall 'Set-BazelProcessEnv' | Where-Object { $_.Extent.Text -ceq 'Set-BazelProcessEnv -Values (Get-LitertLmAndroidEnvScrub)' })
        Assert-TestAstCommand -Command $scrub -Text 'Set-BazelProcessEnv -Values (Get-LitertLmAndroidEnvScrub)' -Assignment '$null'
        Assert-Null (Get-TestAstAncestor -Node $scrub[0] -First -Type ([System.Management.Automation.Language.IfStatementAst])) 'no lane condition'
        Assert-TestAstOrder -Before $scrub[0] -After @(Get-LlmScriptCall 'Invoke-BazelLogged')[0]
    }

    It 'runs the Highway pin after the Dawn pin and before the WORKSPACE write (mutation)' {
        Assert-TestCallOrder -Call (@('Set-LitertLmDawnSourcePin', 'Set-LitertLmHighwayPin' | ForEach-Object { Get-LlmWorkspaceEdit $_ }) + @(Get-LlmWorkspaceWrite)[0])
    }
}
