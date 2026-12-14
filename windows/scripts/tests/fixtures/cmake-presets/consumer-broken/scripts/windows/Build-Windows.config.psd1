# One defect per row check: a wrong BuildDir, a shared one, a missing preset, a Linux preset.
@{
  Build = @{
    Configurations = @{
      'clangcl-debug' = @{ Preset = 'x64-ClangCL-Windows-Debug'; BuildDir = 'build-clangcl-debug' }
      'clangcl-profile' = @{ Preset = 'x64-ClangCL-Windows-Profile'; BuildDir = 'build-clangcl-profile' }
      'clangcl-release' = @{ Preset = 'x64-ClangCL-Windows-Release'; BuildDir = 'build-release' }
      'clangcl-again' = @{ Preset = 'x64-ClangCL-Windows-Debug'; BuildDir = 'build-clangcl-debug' }
      'gone' = @{ Preset = 'x64-Gone'; BuildDir = 'build-gone' }
      'linux' = @{ Preset = 'linux-debug-clang'; BuildDir = 'build' }
    }
  }
}
