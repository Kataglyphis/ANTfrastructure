#requires -Version 7.0
# mutation-gate: runs on the Windows lane

# Exercises formatting-to-uv forwarding; it does not run a native formatter.

BeforeAll {
  Import-Module (Join-Path (Get-RepoRoot) 'windows\scripts\modules\WindowsFormatting.Common.psm1') -Force -DisableNameChecking
}

Describe 'Locked formatting project' {
  BeforeEach {
    Mock -ModuleName WindowsFormatting.Common -CommandName Get-Command { [pscustomobject]@{ Source = 'uv' } }
    Mock -ModuleName WindowsFormatting.Common -CommandName New-UvBuildDelegates { [pscustomobject]@{ LogInfo = $null; LogWarning = $null; CommandRunner = $null } }
    Mock -ModuleName WindowsFormatting.Common -CommandName Initialize-UvVenv { 'C:\venv\Scripts\python.exe' }
    Mock -ModuleName WindowsFormatting.Common -CommandName Install-UvLockedProject { 'installer diagnostic' }
    Mock -ModuleName WindowsFormatting.Common -CommandName Assert-UvLockedProject { if ($ProjectPath -eq 'missing') { throw 'Missing locked uv project file' } }
  }

  It 'returns only the selected interpreter and forwards the locked project path' {
    $result = @(Initialize-UvVenvPython -Context ([pscustomobject]@{}) -WorkspacePath 'C:\work' -UvProjectPath 'C:\hub tools\cmake')
    $result | Should -HaveCount 1
    $result[0] | Should -Be 'C:\venv\Scripts\python.exe'
    Should -Invoke Install-UvLockedProject -ModuleName WindowsFormatting.Common -Times 1 -Exactly -ParameterFilter {
      $VenvPython -eq 'C:\venv\Scripts\python.exe' -and $ProjectPath -eq 'C:\hub tools\cmake'
    }
  }

  It 'rejects conflicting or missing project inputs before creating a venv' {
    $cases = @(
      @{ Requirements = 'old.txt'; Project = 'project'; Error = '*Choose either*' },
      @{ Requirements = ''; Project = 'missing'; Error = '*Missing locked uv project*' }
    )
    foreach ($case in $cases) {
      { Initialize-UvVenvPython -Context ([pscustomobject]@{}) -WorkspacePath 'C:\work' -RequirementsPath $case.Requirements -UvProjectPath $case.Project } | Should -Throw $case.Error
    }
    Should -Invoke Initialize-UvVenv -ModuleName WindowsFormatting.Common -Times 0 -Exactly
  }

  # One call must cover both CMake files, and its cache folder must go although the formatter fails.
  It 'runs <Tool> <Mode> once over every file when the workspace has "<Has>"' -ForEach @(
    @{ Tool = 'gersemi'; Mode = '--check'; Has = '.gersemirc .cmake-format.yaml'; Options = '--cache-dir {0} --warnings-as-errors --config'; Config = '.gersemirc' }
    @{ Tool = 'gersemi'; Mode = '--in-place'; Has = '.gersemirc'; Options = '--cache-dir {0} --warnings-as-errors --config'; Config = '.gersemirc' }
    @{ Tool = 'gersemi'; Mode = '--check'; Has = ''; Options = '--cache-dir {0} --warnings-as-errors --config'; Config = '.gersemirc' }
    @{ Tool = 'cmake-format'; Mode = '--in-place'; Has = '.cmake-format.yaml'; Options = '-c'; Config = '.cmake-format.yaml' }
  ) {
    $work = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    foreach ($name in "gersemi.exe cmake-format.exe $Has".Trim() -split ' ') { New-Item -ItemType File -Path (Join-Path $work $name) | Out-Null }
    Mock -ModuleName WindowsFormatting.Common -CommandName Initialize-UvVenvPython { Join-Path $WorkspacePath 'python.exe' }
    Mock -ModuleName WindowsFormatting.Common -CommandName Get-ProjectCmakeFiles { 'CMakeLists.txt', 'a.cmake' }
    $cache = Join-Path $work 'cache'
    Mock -ModuleName WindowsFormatting.Common -CommandName New-TemporaryDirectory { (New-Item -ItemType Directory -Path $cache).FullName }
    Mock -ModuleName WindowsFormatting.Common -CommandName Invoke-BuildExternal { if (Test-Path $cache) { throw 'drift' } }
    { Invoke-CmakeFormatStep -Context ([pscustomobject]@{}) -WorkspacePath $work -UvProjectPath (Join-Path $work 'gersemi') -Check:($Mode -eq '--check') } | Should -Throw 'drift'
    $cache | Should -Not -Exist
    Should -Invoke Initialize-UvVenvPython -ModuleName WindowsFormatting.Common -Times 1 -Exactly -ParameterFilter {
      $UvProjectPath -eq (Join-Path $work $Tool)
    }
    $expected = "$(Join-Path $work "$Tool.exe") $($Options -f $cache) $(Join-Path $work $Config) $Mode CMakeLists.txt a.cmake"
    Should -Invoke Invoke-BuildExternal -ModuleName WindowsFormatting.Common -Times 1 -Exactly -ParameterFilter { "$File $($Parameters -join ' ')" -ceq $expected }
    Should -Invoke Invoke-BuildExternal -ModuleName WindowsFormatting.Common -Times 1 -Exactly
  }
}
