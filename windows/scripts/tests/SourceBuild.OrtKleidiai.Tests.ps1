#requires -Version 7.0
# Metadata, wrapper and archive checksum fixtures do not fetch, extract or build upstream KleidiAI; stub tools stand in for LLVM.

$script:ortScript = 'windows\scripts\build\Build-OnnxFromSource.ps1'

Describe 'ORT dependency archive SHA1 pin' {
    It 'returns the computed lowercase digest and rejects a mismatched pin through the caller diagnostic (mutation)' {
        Invoke-TestFunctionMutations -ScriptPath $script:ortScript -FunctionName Assert-OrtDependencyArchiveSha1 -IncludeControl `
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
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ortScript -FunctionName 'Get-OrtDepsRow', 'Get-OrtKleidiaiDepsEntry')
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
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ortScript -FunctionName 'Edit-KleidiaiMarmasmRule')
    # KleidiAI v1.30.0's lines 13-17 (v1.20.0's too), the anchor and its neighbours.
    $script:cml = "project(KleidiAI)`n`nif(MSVC)`n    enable_language(ASM_MARMASM)`nelse()`n    enable_language(ASM)`nendif()`n"

    It 'sets the rule on the line right after enable_language(ASM_MARMASM), indented alike, forward slashes' {
        $out = Edit-KleidiaiMarmasmRule -CMakeText $script:cml -WrapperPath 'C:\temp\kleidiai\src\kai-asm.ps1'
        $lines = $out -split "`n"
        $at = [array]::IndexOf($lines, '    enable_language(ASM_MARMASM)')
        Assert-Equal '    set(CMAKE_ASM_MARMASM_COMPILE_OBJECT "pwsh -NoProfile -NonInteractive -File C:/temp/kleidiai/src/kai-asm.ps1 <SOURCE> <OBJECT>")' $lines[$at + 1]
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

Describe 'Get-KleidiaiAsmWrapper' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ortScript -FunctionName 'Get-KleidiaiAsmWrapper')
    # Stub tools log their argv; clang-cl writes what KleidiAI's GNU macros expand to, clang copies its input.
    $script:stubClangCl = @'
$Rest = [string[]]$args
Add-Content -LiteralPath $env:KAI_STUB_LOG -Value ("clang-cl " + ($Rest -join ' '))
$fi = ($Rest | Where-Object { $_ -like '/Fi*' }).Substring(3)
Set-Content -LiteralPath $fi -Value @('.text', '.global k_a; .type k_a, %function', 'k_a:', '    ret', '    .size k_a, .-k_a', '.global k_b ;.type k_b, %function ;.size k_b, .-k_b')
exit [int]$env:KAI_STUB_EXIT
'@
    $script:stubClang = @'
$Rest = [string[]]$args
Add-Content -LiteralPath $env:KAI_STUB_LOG -Value ("clang " + ($Rest -join ' '))
Copy-Item -LiteralPath $Rest[-3] -Destination $Rest[-1]
'@

    $script:stubTools = @{ 'clang-cl.ps1' = $script:stubClangCl; 'clang.ps1' = $script:stubClang; 'k.S' = '' }

    function Invoke-KaiWrapper([string]$Dir, [int]$PreprocessExit = 0) {
        $wrapper = Join-Path $Dir 'kai-asm.ps1'
        [IO.File]::WriteAllText($wrapper, (Get-KleidiaiAsmWrapper -Triple 'aarch64-pc-windows-msvc'))
        $env = @{ PATH = "$Dir$([IO.Path]::PathSeparator)$env:PATH"; KAI_STUB_LOG = (Join-Path $Dir 'argv.log'); KAI_STUB_EXIT = "$PreprocessExit" }
        Invoke-WithProcessEnvironment -Environment $env -ScriptBlock {
            & pwsh -NoProfile -NonInteractive -File $wrapper (Join-Path $Dir 'k.S') (Join-Path $Dir 'k.obj') | Out-Null
        }
        return $LASTEXITCODE
    }

    It 'preprocesses the GNU branch, drops only .type/.size, and assembles with clang for the target (mutation)' {
        Invoke-InTestDir -Files $script:stubTools -Body { param($dir)
            Assert-Equal 0 (Invoke-KaiWrapper $dir)
            $argv = @(Get-Content -LiteralPath (Join-Path $dir 'argv.log'))
            Assert-Equal 2 $argv.Count 'one preprocess, one assemble'
            Assert-Match '^clang-cl --target=aarch64-pc-windows-msvc /nologo /P /EP /TC /U_MSC_VER /Fi\S+k\.obj\.i \S+k\.S$' $argv[0]
            Assert-Match "^clang --target=aarch64-pc-windows-msvc -march=armv9\.2-a\+sve2p1\+sme2\+i8mm\+bf16\+fp16\+dotprod -c \S+k\.obj\.s -o \S+k\.obj$" $argv[1]
            $asm = @(Get-Content -LiteralPath (Join-Path $dir 'k.obj'))
            Assert-Equal '.text|.global k_a;|k_a:|    ret||.global k_b ;;' ($asm -join '|') 'an emptied statement stays as a bare ;'
        }
    }

    It 'stops at a failed preprocess with its exit code, before clang runs' {
        Invoke-InTestDir -Files $script:stubTools -Body { param($dir)
            Assert-Equal 3 (Invoke-KaiWrapper $dir -PreprocessExit 3)
            Assert-Equal 1 @(Get-Content -LiteralPath (Join-Path $dir 'argv.log')).Count 'clang never ran'
        }
    }

    It 'leaves armasm64 out of the rule' {
        Assert-False ((Get-KleidiaiAsmWrapper -Triple 'aarch64-pc-windows-msvc') -match 'armasm') 'the MSVC assembler is gone from KleidiAI'
    }
}
