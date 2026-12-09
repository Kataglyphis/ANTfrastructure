#requires -Version 7.0
# LiteRT-LM 0.20+: the WORKSPACE edits and the Dawn DLL every lane ships, wired into the script body; no bazel, real DLLs or Windows.

$script:LlmBazel = 'windows\scripts\build\Build-LitertLmBazel.ps1'

Describe 'Build-LitertLmBazel: WORKSPACE edits for 0.20+' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmBazel -FunctionName 'Set-LitertLmDawnSourcePin', 'Edit-LitertLmAndroidRepository', 'Get-LitertLmAndroidEnvScrub')
    $sha = '8f2db59ad449043f5c80ac3d397963004c5ffa971bcc4ac50d53a0830aa485c1'
    # The v0.20.1 @litert shape, with a neighbour patch_cmds so the anchor cannot match the wrong archive.
    $litert = "http_archive(`n    name = `"sentencepiece`",`n    patch_cmds = [`n        `"mv src/* .`",`n    ],`n)`n`n" +
        "http_archive(`n    name = `"litert`",`n    patch_cmds = [`n        # upstream's own`n        `"sed -i -e 's|a|b|g' third_party/dawn/dawn.BUILD`",`n    ],`n)`n"
    $bare = "android_sdk_repository(name = `"androidsdk`")`n`nandroid_ndk_repository(name = `"androidndk`")`n"
    $guarded = "maybe(`n    android_sdk_repository,`n    name = `"androidsdk`",`n    path = ANDROID_SDK_PATH,`n)`n`n" +
        "maybe(`n    android_ndk_repository,`n    name = `"androidndk`",`n    path = ANDROID_NDK_PATH,`n)`n"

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
        $refusals = @(
            @{ Why = 'unset'; Workspace = $litert; Pin = ''; Message = 'refusing an unpinned Dawn download' }
            @{ Why = 'upper-case is not the versions.env form'; Workspace = $litert; Pin = 'A' * 64; Message = 'is not a SHA256' }
            @{ Why = 'absent'; Workspace = $litert.Replace('"litert"', '"litert_renamed"'); Pin = $sha; Message = 'has 0 @litert' }
            @{ Why = 'twice'; Workspace = $litert + $litert; Pin = $sha; Message = 'has 2 @litert' }
        )
        foreach ($r in $refusals) {
            Assert-Throws { Set-LitertLmDawnSourcePin -Workspace $r.Workspace -Expected $r.Pin } $r.Why -MessagePattern $r.Message
        }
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
}

Describe 'Build-LitertLmBazel: every lane pins Dawn' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:LlmBazel -FunctionName 'Get-LitertLmGpuPayload')
    $script:LlmAst = Get-TestScriptAst -ScriptPath $script:LlmBazel

    function Get-LlmScriptCall {
        param([string]$Name)
        @($script:LlmAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq $Name }, $true))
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
        $android = @(Get-LlmScriptCall 'Edit-LitertLmAndroidRepository' | Where-Object { -not (Get-TestAstAncestor -Node $_ -Type ([System.Management.Automation.Language.FunctionDefinitionAst]) -First) })
        Assert-TestAstCommand -Command $android -Text 'Edit-LitertLmAndroidRepository -Workspace $ws' -Assignment '$ws'
        $dawn = @(Get-LlmScriptCall 'Set-LitertLmDawnSourcePin' | Where-Object { -not (Get-TestAstAncestor -Node $_ -Type ([System.Management.Automation.Language.FunctionDefinitionAst]) -First) })
        Assert-TestAstCommand -Command $dawn -Text 'Set-LitertLmDawnSourcePin -Workspace $ws -Expected $env:LITERT_LM_DAWN_SOURCE_SHA256' -Assignment '$ws'
        $write = @(Get-LlmScriptCall 'Set-Content' | Where-Object { $_.Extent.Text -like '*C:\llm\WORKSPACE*' })
        Assert-Equal 1 $write.Count 'WORKSPACE written once'
        foreach ($call in $android[0], $dawn[0]) {
            Assert-Null (Get-TestAstAncestor -Node $call -First -Type ([System.Management.Automation.Language.IfStatementAst])) "$($call.GetCommandName()) has no lane condition"
        }
        Assert-TestAstOrder -Before $android[0] -After $dawn[0]
        Assert-TestAstOrder -Before $dawn[0] -After $write[0]
        Assert-TestAstOrder -Before $write[0] -After $bazel[0]
    }

    It 'hides ANDROID_* from bazel on every lane, before its server starts (mutation)' {
        $scrub = @(Get-LlmScriptCall 'Set-BazelProcessEnv' | Where-Object { $_.Extent.Text -ceq 'Set-BazelProcessEnv -Values (Get-LitertLmAndroidEnvScrub)' })
        Assert-TestAstCommand -Command $scrub -Text 'Set-BazelProcessEnv -Values (Get-LitertLmAndroidEnvScrub)' -Assignment '$null'
        Assert-Null (Get-TestAstAncestor -Node $scrub[0] -First -Type ([System.Management.Automation.Language.IfStatementAst])) 'no lane condition'
        Assert-TestAstOrder -Before $scrub[0] -After @(Get-LlmScriptCall 'Invoke-BazelLogged')[0]
    }
}
