# Rows that agree with the presets: each names a visible Windows preset and its binaryDir.
@{
  Build = @{
    Configurations = @{
      'clangcl-debug' = @{ Preset = 'x64-ClangCL-Windows-Debug'; BuildDir = 'build-clangcl-debug' }
      'clangcl-profile' = @{ Preset = 'x64-ClangCL-Windows-Profile'; BuildDir = 'build-clangcl-profile' }
      'clangcl-release' = @{ Preset = 'x64-ClangCL-Windows-Release'; BuildDir = 'build-clangcl-release' }
    }
  }
}
