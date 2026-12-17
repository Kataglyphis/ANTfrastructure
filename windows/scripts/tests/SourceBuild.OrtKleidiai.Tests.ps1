#requires -Version 7.0
# Metadata, wrapper and archive checksum fixtures do not fetch, extract or build upstream KleidiAI.

$script:ortScript = 'windows\scripts\build\Build-OnnxFromSource.ps1'
$script:sourceModule = 'windows\scripts\modules\WindowsSourceBuild.Common.psm1'
$script:asmProbe = 'windows\scripts\diagnostics\Test-LlvmAssemblers.ps1'

Describe 'ORT dependency archive SHA1 pin' {
    It 'returns the computed lowercase digest and rejects a mismatched pin through the caller diagnostic (mutation)' {
        Invoke-TestFunctionMutations -ScriptPath $script:sourceModule -FunctionName Assert-OrtDependencyArchiveSha1 -IncludeControl `
            -Find 'if ($actual -ne $Expected)' -Replace 'if ($false)' -Expected 'expected an exception but none was thrown' -Body {
                Invoke-InTestDir -Files @{ 'archive.zip' = 'abc' } -Body { param($dir)
                    $path = Join-Path $dir archive.zip
                    Assert-Equal a9993e364706816aba3e25717850c26c9cd0d89d (Assert-MutOrtDependencyArchiveSha1 -Path $path `
                        -Expected A9993E364706816ABA3E25717850C26C9CD0D89D -FailureMessage { throw 'matching hash must not invoke the diagnostic' })
                    Assert-Throws { Assert-MutOrtDependencyArchiveSha1 -Path $path -Expected ('0' * 40) -FailureMessage {
                        param($actual, $expected)
                        "archive $actual does not match $expected"
                    } } -MessagePattern 'archive a9993e364706816aba3e25717850c26c9cd0d89d does not match 0{40}'
                }
            }
    }
}

Describe 'Get-OrtKleidiaiDepsEntry' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:sourceModule -FunctionName 'Get-OrtDepsRow', 'Get-OrtKleidiaiDepsEntry')
    $script:row = 'kleidiai;https://github.com/ARM-software/kleidiai/archive/refs/tags/v1.30.0.tar.gz;36aebdd5bd28c40b1943eb93498ae42e703510e5'

    It 'reads the one kleidiai row (the real v1.31.0 line), not the qmx fork beside it' {
        $e = Get-OrtKleidiaiDepsEntry -DepsLine @('dawn;https://x;0000000000000000000000000000000000000000', $script:row,
            'kleidiai-qmx;https://github.com/qualcomm/kleidiai/archive/2f10c9a8.zip;5e855730a2d69057a569f43dd7532db3b2d2a05c')
        Assert-Equal 'https://github.com/ARM-software/kleidiai/archive/refs/tags/v1.30.0.tar.gz' $e.Url
        Assert-Equal '36aebdd5bd28c40b1943eb93498ae42e703510e5' $e.Sha1
    }

    It 'refuses a missing or duplicated row, a foreign URL and a non-SHA1 pin (mutation)' {
        Assert-Throws { Get-OrtKleidiaiDepsEntry -DepsLine @('dawn;u;s') } -MessagePattern "0 'kleidiai;' rows"
        Assert-Throws { Get-OrtKleidiaiDepsEntry -DepsLine @($script:row, $script:row) } -MessagePattern "2 'kleidiai;' rows"
        Assert-Throws { Get-OrtKleidiaiDepsEntry -DepsLine @('kleidiai;https://evil.example/kai.tar.gz;6895e72b3d5cf1173358164cb3d64c9d7d33cc84') } -MessagePattern 'not an ARM-software/kleidiai release tag'
        Assert-Throws { Get-OrtKleidiaiDepsEntry -DepsLine @('kleidiai;https://github.com/ARM-software/kleidiai/archive/refs/tags/v1.20.0.tar.gz;abc') } -MessagePattern 'not a SHA1'
    }
}

Describe 'Edit-KleidiaiMarmasmRule' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ortScript -FunctionName 'Edit-SoleRegexMatch', 'Edit-KleidiaiMarmasmRule')
    # KleidiAI v1.30.0's lines 13-17 (v1.20.0's too), the anchor and its neighbours.
    $script:cml = "project(KleidiAI)`n`nif(MSVC)`n    enable_language(ASM_MARMASM)`nelse()`n    enable_language(ASM)`nendif()`n"

    It 'sets the rule on the line right after enable_language(ASM_MARMASM), indented alike, forward slashes' {
        $out = Edit-KleidiaiMarmasmRule -CMakeText $script:cml -WrapperPath 'C:\temp\gnu-arm64-asm\gnu-arm64-asm.ps1'
        $lines = $out -split "`n"
        $at = [array]::IndexOf($lines, '    enable_language(ASM_MARMASM)')
        Assert-Equal '    set(CMAKE_ASM_MARMASM_COMPILE_OBJECT "pwsh -NoProfile -NonInteractive -File C:/temp/gnu-arm64-asm/gnu-arm64-asm.ps1 <SOURCE> <OBJECT>")' $lines[$at + 1]
        Assert-Equal 'else()' $lines[$at + 2] 'nothing else moves'
        Assert-Equal ($script:cml.Length + $lines[$at + 1].Length + 1) $out.Length 'exactly one line added'
    }

    It 'keeps CRLF files CRLF' {
        $crlf = $script:cml -replace "`n", "`r`n"
        $out = Edit-KleidiaiMarmasmRule -CMakeText $crlf -WrapperPath 'C:\w.cmd'
        Assert-Match "enable_language\(ASM_MARMASM\)`r`n    set\(CMAKE_ASM_MARMASM_COMPILE_OBJECT" $out
        Assert-Equal 0 ([regex]::Matches($out, "(?<!`r)`n").Count) 'no bare LF introduced'
    }

    It 'refuses a file with no anchor, two anchors, or a rule already set (mutation)' {
        Assert-Throws { Edit-KleidiaiMarmasmRule -CMakeText "project(x)`nenable_language(ASM)`n" -WrapperPath 'C:\w.cmd' } -MessagePattern 'has 0 enable_language\(ASM_MARMASM\)'
        Assert-Throws { Edit-KleidiaiMarmasmRule -CMakeText ($script:cml + $script:cml) -WrapperPath 'C:\w.cmd' } -MessagePattern 'has 2 enable_language\(ASM_MARMASM\)'
        $once = Edit-KleidiaiMarmasmRule -CMakeText $script:cml -WrapperPath 'C:\w.cmd'
        Assert-Throws { Edit-KleidiaiMarmasmRule -CMakeText $once -WrapperPath 'C:\w.cmd' } -MessagePattern 'already sets CMAKE_ASM_MARMASM_COMPILE_OBJECT'
    }
}

Describe 'Save-OrtKleidiaiArchive' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:sourceModule -FunctionName 'Get-OrtDepsRow', 'Get-OrtKleidiaiDepsEntry', 'Assert-OrtDependencyArchiveSha1', 'Save-OrtKleidiaiArchive')
    function Invoke-DownloadWithRetry { param($Url, $DestinationPath, $Description) [IO.File]::WriteAllText($DestinationPath, 'abc') }
    $script:kaiUrl = 'https://github.com/ARM-software/kleidiai/archive/refs/tags/v1.30.0.tar.gz'

    It 'keeps the archive whose SHA1 is the ORT tree''s deps.txt pin, and refuses any other (mutation)' {
        Invoke-InTestDir -Files @{ 'ort/cmake/deps.txt' = "kleidiai;$script:kaiUrl;a9993e364706816aba3e25717850c26c9cd0d89d" } -Body { param($dir)
            $kai = Save-OrtKleidiaiArchive -OrtSourceDir (Join-Path $dir ort) -Destination (Join-Path $dir kai.tar.gz)
            Assert-Equal $script:kaiUrl $kai.Url
            Assert-Equal 'a9993e364706816aba3e25717850c26c9cd0d89d' $kai.Sha1
            Assert-Equal (Join-Path $dir kai.tar.gz) $kai.Archive
            Set-Content -LiteralPath (Join-Path $dir 'ort/cmake/deps.txt') -Value "kleidiai;$script:kaiUrl;$('0' * 40)"
            Assert-Throws { Save-OrtKleidiaiArchive -OrtSourceDir (Join-Path $dir ort) -Destination (Join-Path $dir kai.tar.gz) } `
                -MessagePattern "KleidiAI archive SHA1 a9993e364706816aba3e25717850c26c9cd0d89d is not ORT's deps.txt pin 0{40}"
        }
    }
}

Describe 'Test-LlvmAssemblers fetches only pinned sources' {
    $script:probeAst = Get-TestScriptAst -ScriptPath $script:asmProbe
    $script:probeCalls = @($script:probeAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true))

    It 'never downloads past a verifying helper (mutation)' {
        $raw = @($script:probeCalls | Where-Object { $_.GetCommandName() -in @('Invoke-WebRequest', 'iwr', 'Invoke-RestMethod', 'irm', 'Start-BitsTransfer', 'curl', 'curl.exe', 'wget') })
        Assert-Equal 0 $raw.Count "unverified fetch: $(($raw | ForEach-Object { $_.Extent.Text }) -join '; ')"
    }

    It 'clones ORT by its full commit pin and takes KleidiAI by deps.txt''s SHA1 (mutation)' {
        $clone = @($script:probeCalls | Where-Object { $_.GetCommandName() -eq 'Invoke-OrtSourceClone' })
        Assert-Equal 1 $clone.Count 'ORT comes from Invoke-OrtSourceClone'
        Assert-Match '-ExpectedCommit \$commit' $clone[0].Extent.Text
        Assert-Match "\['ONNXRUNTIME_WINDOWS_SOURCE_COMMIT'\]" $script:probeAst.Extent.Text
        Assert-Equal 1 @($script:probeCalls | Where-Object { $_.GetCommandName() -eq 'Save-OrtKleidiaiArchive' }).Count 'KleidiAI comes from Save-OrtKleidiaiArchive'
    }

    It 'gets the mirror pin it reads from Dockerfile.probe' {
        Assert-Match "C:\\bkmnt\\tool-pins\.env" $script:probeAst.Extent.Text
        Assert-Match 'source=linux/scripts/01-core/tool-pins\.env,target=C:\\bkmnt\\tool-pins\.env' (Get-Content -Raw -LiteralPath (Join-Path (Get-RepoRoot) 'windows/Dockerfile.probe'))
    }
}
