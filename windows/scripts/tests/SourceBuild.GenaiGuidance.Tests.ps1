#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# GenAI with llguidance on every lane: args, DLL gate, stage mounts and the smoke script against a fake binding; NOT covered: a real build or inference.

Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsTargetArch.Common.psm1') -Force
Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsSourceBuild.Common.psm1') -Force -DisableNameChecking
$script:GenaiScript = 'windows\scripts\build\Build-OnnxGenaiFromSource.ps1'
. (Get-ScriptFunctionDefinition -ScriptPath $script:GenaiScript -FunctionName 'Get-GenaiGuidanceCmakeArgs', 'Get-GenaiGuidanceFinding', 'Install-GenaiRustTarget', 'Get-GenaiDepsCommit', 'Get-GenaiLlguidanceUpstreamDir', 'Assert-GenaiLlguidanceLock')

$script:GuidanceCache = @'
USE_GUIDANCE:BOOL=ON
Rust_CARGO_TARGET:UNINITIALIZED=x86_64-pc-windows-msvc
'@
$script:GuidanceDllText = "..Error creating llg_tokenizer: ..deps\llguidance-src\toktrie\src\tokenv.rs.."

function script:Get-GuidanceFindingFor {
    param([string]$Cache = $script:GuidanceCache, [string]$DllText = $script:GuidanceDllText, [string]$Arch = 'amd64')
    Invoke-InTestDir { param($root)
        $dll = Join-Path $root 'onnxruntime-genai.dll'
        [IO.File]::WriteAllText($dll, $DllText)
        @(Get-GenaiGuidanceFinding -CMakeCache $Cache -GenaiDll $dll -TargetArch $Arch)
    }
}

Describe 'GenAI llguidance: the build arguments' {
    It 'turns guidance on and names the Rust target of each lane' {
        Assert-Equal '-DUSE_GUIDANCE=ON|-DRust_CARGO_TARGET=x86_64-pc-windows-msvc' (@(Get-GenaiGuidanceCmakeArgs -TargetArch amd64) -join '|')
        Assert-Equal '-DUSE_GUIDANCE=ON|-DRust_CARGO_TARGET=aarch64-pc-windows-msvc' (@(Get-GenaiGuidanceCmakeArgs -TargetArch arm64) -join '|')
    }
    It 'leaves no switch that turns guidance off' {
        $body = (Get-TestScriptAst -ScriptPath $script:GenaiScript).Extent.Text
        Assert-True ($body -notmatch 'USE_GUIDANCE=OFF') 'USE_GUIDANCE=OFF is gone'
    }
}

Describe 'GenAI llguidance: the DLL gate' {
    It 'passes a configured build whose DLL carries both markers' {
        Assert-Equal 0 @(Get-GuidanceFindingFor).Count 'no finding'
    }
    It 'fails when configure did not enable guidance' {
        Assert-Match 'USE_GUIDANCE=OFF, not ON' ((Get-GuidanceFindingFor -Cache ($script:GuidanceCache -replace 'BOOL=ON', 'BOOL=OFF')) -join ';')
    }
    It 'fails when the Rust target is not the lane''s' {
        Assert-Match 'Rust_CARGO_TARGET=x86_64-pc-windows-msvc, not aarch64-pc-windows-msvc' ((Get-GuidanceFindingFor -Arch arm64) -join ';')
    }
    It 'fails on each missing marker: the C++ guard, the Rust parser' {
        Assert-Match "no 'Error creating llg_tokenizer'" ((Get-GuidanceFindingFor -DllText 'toktrie') -join ';')
        Assert-Match "no 'toktrie'" ((Get-GuidanceFindingFor -DllText 'Error creating llg_tokenizer') -join ';')
    }
    It 'fails when the unused llguidance build outputs reach the install' {
        Invoke-InTestDir { param($root)
            $dll = Join-Path $root 'onnxruntime-genai.dll'
            [IO.File]::WriteAllText($dll, $script:GuidanceDllText)
            [IO.File]::WriteAllText((Join-Path $root 'llguidance.lib'), 'x')
            Assert-Match 'llguidance.lib is in the install' (@(Get-GenaiGuidanceFinding -CMakeCache $script:GuidanceCache -GenaiDll $dll -TargetArch amd64) -join ';')
        }
    }
    It 'fails on an absent DLL and an empty cache' {
        $missing = @(Get-GenaiGuidanceFinding -CMakeCache '' -GenaiDll (Join-Path ([IO.Path]::GetTempPath()) 'no-such-genai.dll') -TargetArch amd64) -join ';'
        Assert-Match 'USE_GUIDANCE=, not ON' $missing
        Assert-Match 'no GenAI DLL at' $missing
    }
}

Describe 'GenAI llguidance: wiring' {
    $ast = Get-TestScriptAst -ScriptPath $script:GenaiScript
    # The one unconditional call of a command, for ordering by source offset.
    function script:Get-GuidanceCall {
        param([string]$Name)
        $hits = @(Get-TestAstCommands -Ast $ast -Name $Name | Where-Object { Test-TestAstUnconditional -Node $_ })
        Assert-Equal 1 $hits.Count "one unconditional $Name"
        return $hits[0].Extent
    }
    It 'prepares Rust and the scratch cargo home before configure, and gates after the install, unconditionally' {
        foreach ($order in @{ First = 'Install-GenaiRustTarget'; Then = 'Invoke-CmakeConfigure' }, @{ First = 'Install-GenaiBuiltArtifacts'; Then = 'Assert-GenaiGuidance' }) {
            Assert-True ((Get-GuidanceCall $order.First).EndOffset -lt (Get-GuidanceCall $order.Then).StartOffset) "$($order.First) before $($order.Then)"
        }
        Assert-TestScriptContains -ScriptPath $script:GenaiScript -Literal "CARGO_HOME = Join-Path `$SourceDir 'cargo-home'"
    }
    It 'gives llguidance the lane''s Rust floor before configure, and restores the caller''s value (CON265)' {
        $text = $ast.Extent.Text
        Assert-Match '\$genaiRustFloor = Get-WindowsTargetRustFlags -Arch \$genaiTargetArch' $text 'the floor comes from the lane''s arch, never a literal'
        Assert-Match 'if \(\$genaiRustFloor\) \{ \[Environment\]::SetEnvironmentVariable\(\$genaiRustFlagsVar, \$genaiRustFloor\) \}' $text 'the floor is written only when the lane has one'
        Assert-True ($text.IndexOf('$genaiRustFloor = Get-WindowsTargetRustFlags') -lt $text.IndexOf('Invoke-CmakeConfigure -SourceDir $SourceDir -BuildDir $genaiBuildDir')) 'the floor is set before configure'
        Assert-Match '\[Environment\]::SetEnvironmentVariable\(\$genaiRustFlagsVar, \$genaiRustFlagsBefore\)' $text 'the caller''s value comes back'
    }
    It 'removes llguidance from the install before the gate reads it' {
        Assert-Match "-Filter 'llguidance\*' -File \| Remove-Item -Force" "$(Get-ScriptFunctionDefinition -ScriptPath $script:GenaiScript -FunctionName 'Install-GenaiBuiltArtifacts')"
    }
    It 'throws on a finding (mutation)' {
        Assert-Match 'if \(\$genaiGuidance\.Count -gt 0\) \{ throw ' $ast.Extent.Text
    }
    It 'mounts the Rust leaf and its sibling on the two RUNs that add a Rust target, never in buildmods' {
        $dockerfile = Get-TestRepoText 'windows\Dockerfile.media-builder'
        foreach ($leaf in 'WindowsRustToolchain.Common.psm1', 'WindowsScripts.Shared.psm1') {
            Assert-TestScriptContains -ScriptPath 'windows\Dockerfile.media-builder' -Literal "source=windows/scripts/modules/$leaf,target=C:\bkmnt\rustmods\$leaf"
        }
        $carriers = @($dockerfile -split '(?m)^RUN ' | Where-Object { $_.Contains('rustmods\WindowsRustToolchain') })
        Assert-Equal 2 $carriers.Count 'two RUNs carry it'
        Assert-True ($carriers[0].Contains("-ResumeFrom 'ONNX GenAI'")) 'the GenAI RUN'
        Assert-True ($carriers[1].Contains('Build-LitertAll.ps1')) 'the LiteRT-LM RUN'
        Assert-False ($dockerfile.Contains('windows\scripts\modules\WindowsRustToolchain')) 'not COPYd into buildmods'
    }
    It 'ships the smoke script with the shared fixture and calls it from the Base group' {
        $image = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\Dockerfile'))
        Assert-Match 'genai-guidance-smoke\.py' $image
        Assert-Match 'linux\\scripts\\lib\\tiny-genai-model\.py' $image 'the shared fixture ships beside it'
        $smoke = [IO.File]::ReadAllText((Join-Path (Get-RepoRoot) 'windows\scripts\build\Test-Container.ps1'))
        Assert-Match "Resolve-SmokeCompanion -ScriptRoot \`$PSScriptRoot -Name 'genai-guidance-smoke\.py'" $smoke
        Assert-Match "Resolve-SmokeCompanion -ScriptRoot \`$PSScriptRoot -Name 'tiny-genai-model\.py'" $smoke
        Assert-Match 'genai-guidance-schema-ok 7' $smoke
    }
}

Describe 'GenAI llguidance: the smoke script against a fake binding' {
    $python = (Get-Command python, python3 -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    $smokeScript = Join-Path (Get-RepoRoot) 'windows\scripts\build\genai-guidance-smoke.py'
    $fixtureScript = Join-Path (Get-RepoRoot) 'linux\scripts\lib\tiny-genai-model.py'
    function script:Invoke-GuidanceSmoke {
        param([string]$Control, [string]$Answer, [string]$Extra = 'pass')
        Invoke-InTestDir { param($root)
            [IO.File]::WriteAllText((Join-Path $root 'onnxruntime_genai.py'), @"
import json, pathlib
last = ''
class Model:
    def __init__(self, path): assert (pathlib.Path(path) / 'model.onnx').stat().st_size > 0
class Tokenizer:
    def __init__(self, model): pass
    def decode(self, tokens): return last
class GeneratorParams:
    guided = False
    def __init__(self, model): pass
    def set_search_options(self, **options): pass
    def set_guidance(self, kind, data):
        assert kind == 'json_schema' and json.loads(data)
        self.guided = True
        $Extra
class Generator:
    def __init__(self, model, params):
        global last
        last = '$Answer' if params.guided else '$Control'
        self.done = False
    def append_tokens(self, tokens): pass
    def is_done(self): return self.done
    def generate_next_token(self): self.done = True
    def get_next_tokens(self): return [0]
"@)
            $previous = $env:PYTHONPATH
            $env:PYTHONPATH = $root
            try {
                $out = @(& $python $smokeScript --fixture $fixtureScript 2>&1 | ForEach-Object { "$_" }) -join "`n"
                [pscustomobject]@{ Exit = $LASTEXITCODE; Output = $out }
            } finally { $env:PYTHONPATH = $previous }
        }
    }
    It 'prints the sentinel for the one answer the schema allows, after a control that follows the model' {
        $run = Invoke-GuidanceSmoke -Control 'defg' -Answer '7'
        Assert-Equal 0 $run.Exit $run.Output
        Assert-Match 'genai-guidance-schema-ok 7' $run.Output
    }
    It 'goes red when the mask does nothing, as a build without guidance answers like the control (mutation)' {
        $run = Invoke-GuidanceSmoke -Control 'defg' -Answer 'defg'
        Assert-True ($run.Exit -ne 0) 'a nonzero exit'
        Assert-True ($run.Output -notmatch 'genai-guidance-schema-ok') 'no sentinel'
    }
    It 'goes red on valid JSON the schema forbids, and on a control that did not follow the model' {
        foreach ($case in @{ Control = 'defg'; Answer = '8' }, @{ Control = '7'; Answer = '7' }) {
            $run = Invoke-GuidanceSmoke @case
            Assert-True ($run.Exit -ne 0) "$($case.Answer): nonzero exit"
            Assert-True ($run.Output -notmatch 'genai-guidance-schema-ok') "$($case.Answer): no sentinel"
        }
    }
    It 'goes red when set_guidance refuses, as an unsupported build does' {
        $run = Invoke-GuidanceSmoke -Control 'defg' -Answer '7' -Extra "raise RuntimeError('guidance is unavailable')"
        Assert-True ($run.Exit -ne 0) 'a nonzero exit'
        Assert-Match 'guidance is unavailable' $run.Output
    }
}

Describe 'GenAI llguidance: the security bumps of its Cargo.lock (CON333)' {
    $upstream = Join-Path (Get-RepoRoot) 'shared\upstream\llguidance'
    $python = (Get-Command python, python3 -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    function script:Test-LlguidanceLock {
        param([string]$Lock)
        Invoke-InTestDir { param($root)
            [IO.File]::WriteAllText((Join-Path $root 'Cargo.lock'), $Lock)
            Assert-GenaiLlguidanceLock -LlguidanceDir $root -UpstreamDir $upstream -PythonExe $python 6>$null
        }
    }
    It 'reads the llguidance row of deps.txt, from Microsoft only' {
        $url = 'https://github.com/microsoft/llguidance.git'
        $row = "llguidance;$url;94fa39128ef184ffeda33845f6d333f332a34b4d"
        Assert-Equal '94fa39128ef184ffeda33845f6d333f332a34b4d' (Get-GenaiDepsCommit -DepsLine @('other;u;h', $row) -Name llguidance -RepoUrl $url -Label llguidance)
        Assert-Throws { Get-GenaiDepsCommit -DepsLine @($row.Replace('microsoft', 'example')) -Name llguidance -RepoUrl $url -Label llguidance } -MessagePattern 'upstream repository'
    }
    It 'finds the pins beside the script in the container and in the repo otherwise' {
        Assert-Equal (Resolve-Path $upstream).Path (Resolve-Path (Get-GenaiLlguidanceUpstreamDir -ScriptRoot (Join-Path (Get-RepoRoot) 'windows\scripts\build') -AssetRoot (Join-Path (Get-RepoRoot) 'windows\scripts'))).Path
        Invoke-InTestDir { param($root)
            $null = New-Item -ItemType Directory -Force -Path (Join-Path $root 'llguidance')
            Set-Content -LiteralPath (Join-Path $root 'llguidance\security-pins.txt') -Value 'x'
            Assert-Equal (Join-Path $root 'llguidance') (Get-GenaiLlguidanceUpstreamDir -AssetRoot $root -ScriptRoot $root)
        }
    }
    It 'passes the fixed versions and throws on a vulnerable one (mutation)' {
        $fixed = "version = 4`n[[package]]`nname = `"anyhow`"`nversion = `"1.0.103`"`n[[package]]`nname = `"crossbeam-epoch`"`nversion = `"0.9.20`"`n"
        Test-LlguidanceLock -Lock $fixed
        Assert-Throws { Test-LlguidanceLock -Lock $fixed.Replace('1.0.103', '1.0.98') } -MessagePattern 'security pin refuses'
    }
    It 'patches and checks the lock before configure, and checks it again after the install' {
        $ast = Get-TestScriptAst -ScriptPath $script:GenaiScript
        $at = { param($Name) @(Get-TestAstCommands -Ast $ast -Name $Name | Where-Object { Test-TestAstUnconditional -Node $_ })[0].Extent }
        Assert-True ((& $at 'Get-GenaiLlguidanceCmakeArgs').EndOffset -lt (& $at 'Invoke-CmakeConfigure').StartOffset) 'source override before configure'
        Assert-True ((& $at 'Install-GenaiBuiltArtifacts').EndOffset -lt (& $at 'Assert-GenaiLlguidanceLock').StartOffset) 'check after the install'
        Assert-TestScriptContains -ScriptPath 'windows\Dockerfile.media-builder' -Literal 'source=shared/upstream/llguidance,target=C:\bkmnt\llguidance,readonly'
    }
}
