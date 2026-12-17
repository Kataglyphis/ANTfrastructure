#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Stub tools stand in for LLVM, and cmake -P runs the rule's own lines; no ORT or KleidiAI source is fetched.

$script:ortScript = 'windows\scripts\build\Build-OnnxFromSource.ps1'

Describe 'Get-GnuArm64AsmWrapper' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ortScript -FunctionName 'Get-GnuArm64AsmWrapper')
    # One stub plays both clang runs: -E writes what the GNU macros expand to, -c copies its input to the object.
    $script:stubClang = @'
$Rest = [string[]]$args
Add-Content -LiteralPath $env:ASM_STUB_LOG -Value ("clang " + ($Rest -join ' '))
$out = $Rest[[array]::IndexOf($Rest, '-o') + 1]
if ($Rest -contains '-E') {
    Set-Content -LiteralPath $out -Value @('.text', '.global k_a; .type k_a, %function', 'k_a:', '    ret', '    .size k_a, .-k_a', '.global k_b ;.type k_b, %function ;.size k_b, .-k_b')
    exit [int]$env:ASM_STUB_EXIT
}
Copy-Item -LiteralPath $Rest[[array]::IndexOf($Rest, '-c') + 1] -Destination $out
'@
    $script:stubTools = @{ 'clang.ps1' = $script:stubClang; 'k.S' = '' }

    function Invoke-AsmWrapper([string]$Dir, [int]$PreprocessExit = 0) {
        $wrapper = Join-Path $Dir 'gnu-arm64-asm.ps1'
        [IO.File]::WriteAllText($wrapper, (Get-GnuArm64AsmWrapper -Triple 'aarch64-pc-windows-msvc'))
        $env = @{ PATH = "$Dir$([IO.Path]::PathSeparator)$env:PATH"; ASM_STUB_LOG = (Join-Path $Dir 'argv.log'); ASM_STUB_EXIT = "$PreprocessExit" }
        Invoke-WithProcessEnvironment -Environment $env -ScriptBlock {
            & pwsh -NoProfile -NonInteractive -File $wrapper (Join-Path $Dir 'k.S') (Join-Path $Dir 'k.obj') | Out-Null
        }
        return $LASTEXITCODE
    }

    It 'preprocesses the GNU branch as assembler-with-cpp, drops only .type/.size, and assembles for the target (mutation)' {
        Invoke-InTestDir -Files $script:stubTools -Body { param($dir)
            Assert-Equal 0 (Invoke-AsmWrapper $dir)
            $argv = @(Get-Content -LiteralPath (Join-Path $dir 'argv.log'))
            Assert-Equal 2 $argv.Count 'one preprocess, one assemble'
            Assert-Match '^clang --target=aarch64-pc-windows-msvc -E -P -x assembler-with-cpp -U_MSC_VER -o \S+k\.obj\.i \S+k\.S$' $argv[0]
            Assert-Match '^clang --target=aarch64-pc-windows-msvc -march=armv9\.2-a\+sve2p1\+sme2\+i8mm\+bf16\+fp16\+dotprod -c \S+k\.obj\.s -o \S+k\.obj$' $argv[1]
            $asm = @(Get-Content -LiteralPath (Join-Path $dir 'k.obj'))
            Assert-Equal '.text|.global k_a;|k_a:|    ret||.global k_b ;;' ($asm -join '|') 'an emptied statement stays as a bare ;'
        }
    }

    It 'stops at a failed preprocess with its exit code, before the assembler runs' {
        Invoke-InTestDir -Files $script:stubTools -Body { param($dir)
            Assert-Equal 3 (Invoke-AsmWrapper $dir -PreprocessExit 3)
            Assert-Equal 1 @(Get-Content -LiteralPath (Join-Path $dir 'argv.log')).Count 'the assembler never ran'
        }
    }

    It 'leaves no MSVC tool in the rule' {
        Assert-False ((Get-GnuArm64AsmWrapper -Triple 'aarch64-pc-windows-msvc') -match 'armasm|cl\.exe|clang-cl') 'clang alone preprocesses and assembles'
    }
}

Describe 'Edit-MlasArm64AsmRule' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ortScript -FunctionName 'Edit-SoleRegexMatch', 'Edit-MlasArm64AsmRule')
    # onnxruntime_mlas.cmake's Windows arm64 loop at the pinned ORT, verbatim.
    $script:loop = @(
        '    foreach(asm_filename ${mlas_platform_preprocess_srcs})',
        '      get_filename_component(asm_filename_base ${asm_filename} NAME_WLE)',
        '      set(preprocess_filename ${CMAKE_CURRENT_BINARY_DIR}/${asm_filename_base}.i)',
        '      set(obj_filename ${CMAKE_CURRENT_BINARY_DIR}/${asm_filename_base}.obj)',
        '      add_custom_command(',
        '        OUTPUT ${obj_filename}',
        '          COMMAND',
        '              cl.exe ${PREPROCESS_ARMASM_FLAGS} /P ${asm_filename} /Fi${preprocess_filename}',
        '          COMMAND',
        '              armasm64.exe ${ARMASM_FLAGS} ${preprocess_filename} ${obj_filename}',
        '        DEPENDS ${asm_filename}',
        '        BYPRODUCTS ${preprocess_filename}',
        '      )',
        '      target_sources(onnxruntime_mlas PRIVATE ${obj_filename})',
        '    endforeach()') -join "`n"
    $script:wrapper = 'C:\temp\gnu-arm64-asm\gnu-arm64-asm.ps1'

    It 'swaps cl /P and armasm64 for the wrapper on the GNU twin, and nothing else (mutation)' {
        $out = Edit-MlasArm64AsmRule -CMakeText $script:loop -WrapperPath $script:wrapper
        $lines = $out -split "`n"
        Assert-Equal '              pwsh -NoProfile -NonInteractive -File C:/temp/gnu-arm64-asm/gnu-arm64-asm.ps1 ${asm_gnu_filename} ${obj_filename}' $lines[11]
        Assert-Equal '          COMMAND' $lines[10]
        Assert-Equal '        DEPENDS ${asm_filename}' $lines[12] 'the dependency stays on the listed kernel'
        Assert-False ($out -match 'armasm64|cl\.exe') 'no MSVC tool is left'
        Assert-Equal (($script:loop -split "`n").Count + 2) $lines.Count 'two COMMAND lines become one, four mapping lines come in'
    }

    It 'maps arm64/<k>.asm to aarch64/<k>.S, keeps a listed .S, and fails configure on a missing twin (mutation)' {
        if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) { throw 'cmake is not on PATH, and this case runs the rule with cmake -P' }
        $mapping = @((Edit-MlasArm64AsmRule -CMakeText $script:loop -WrapperPath $script:wrapper) -split "`n")[2..5]
        Invoke-InTestDir -Files @{ 'lib/aarch64/K.S' = ''; 'lib/aarch64/x_sve_asm.S' = ''; 'lib/arm64/K.asm' = ''; 'lib/arm64/M.asm' = '' } -Body { param($dir)
            $root = $dir -replace '\\', '/'
            $verdict = foreach ($kernel in 'arm64/K.asm', 'aarch64/x_sve_asm.S', 'arm64/M.asm') {
                $script = Join-Path $dir 'map.cmake'
                Set-Content -LiteralPath $script -Value (@("set(asm_filename `"$root/lib/$kernel`")") + $mapping + @('message(STATUS "twin=${asm_gnu_filename}")'))
                $printed = ((& cmake -P $script 2>&1) -join ' ') -replace '\s+', ' '
                "$LASTEXITCODE|$printed"
            }
            Assert-Match "^0\|.*twin=$([regex]::Escape("$root/lib/aarch64/K.S"))" $verdict[0]
            Assert-Match "^0\|.*twin=$([regex]::Escape("$root/lib/aarch64/x_sve_asm.S"))" $verdict[1]
            Assert-Match "^[1-9]\d*\|.*MLAS kernel $([regex]::Escape("$root/lib/arm64/M.asm")) has no GNU twin" $verdict[2]
        }
    }

    It 'keeps CRLF files CRLF' {
        $out = Edit-MlasArm64AsmRule -CMakeText ($script:loop -replace "`n", "`r`n") -WrapperPath $script:wrapper
        Assert-Equal 0 ([regex]::Matches($out, "(?<!`r)`n").Count) 'no bare LF introduced'
    }

    It 'refuses a moved command, a moved loop head, or a second pass (mutation)' {
        Assert-Throws { Edit-MlasArm64AsmRule -CMakeText ($script:loop -replace 'armasm64\.exe', 'armasm.exe') -WrapperPath $script:wrapper } -MessagePattern 'has 0 matches'
        Assert-Throws { Edit-MlasArm64AsmRule -CMakeText ($script:loop -replace 'NAME_WLE', 'NAME_WE') -WrapperPath $script:wrapper } -MessagePattern 'has 0 matches'
        Assert-Throws { Edit-MlasArm64AsmRule -CMakeText ($script:loop + "`n" + $script:loop) -WrapperPath $script:wrapper } -MessagePattern 'has 2 matches'
        $once = Edit-MlasArm64AsmRule -CMakeText $script:loop -WrapperPath $script:wrapper
        Assert-Throws { Edit-MlasArm64AsmRule -CMakeText $once -WrapperPath $script:wrapper } -MessagePattern 'already maps arm64 kernels'
    }
}

Describe 'Assert-OrtArm64AsmRoute' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:ortScript -FunctionName 'Assert-OrtArm64AsmRoute')
    $script:route = 'pwsh -NoProfile -NonInteractive -File C:/temp/gnu-arm64-asm/gnu-arm64-asm.ps1'
    $script:mlasLine = "  COMMAND = cmd.exe /C `"cd /D C:\b && $script:route C:/ort/onnxruntime/core/mlas/lib/aarch64/SgemmKernelNeon.S C:/b/SgemmKernelNeon.obj`""
    $script:kaiRule = "rule ASM_MARMASM_COMPILER__kleidiai_unscanned_Release`n  command = $script:route `$in `$out"

    function Invoke-RouteCheck([string]$Ninja, [string]$Rules) {
        Invoke-InTestDir -Files @{ 'build.ninja' = $Ninja; 'CMakeFiles/rules.ninja' = $Rules } -Body { param($dir)
            Assert-OrtArm64AsmRoute -BuildDir $dir -Wrapper 'C:\temp\gnu-arm64-asm\gnu-arm64-asm.ps1' -ConfigureLog 'cfg.log'
        }
    }

    It 'passes a configure whose MLAS kernels and KleidiAI rule both run the wrapper' {
        Invoke-RouteCheck -Ninja $script:mlasLine -Rules $script:kaiRule
    }

    It 'fails any armasm64 left, a KleidiAI rule without the wrapper, and an MLAS loop the edit missed (mutation)' {
        Assert-Throws { Invoke-RouteCheck -Ninja ($script:mlasLine + "`n  COMMAND = armasm64.exe x.i x.obj") -Rules $script:kaiRule } -MessagePattern '1 Ninja line\(s\) still run armasm64'
        Assert-Throws { Invoke-RouteCheck -Ninja $script:mlasLine -Rules 'rule ASM_MARMASM_COMPILER__kleidiai' } -MessagePattern "KleidiAI's ASM_MARMASM rule"
        Assert-Throws { Invoke-RouteCheck -Ninja ($script:mlasLine -replace '/aarch64/', '/arm64/' -replace '\.S ', '.asm ') -Rules $script:kaiRule } -MessagePattern 'assembles no MLAS kernel'
    }
}
