#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

# The module-interface cache key (CON336) on fixture trees: it follows the *.ixx files, not other sources or build trees.

Import-Module (Join-Path (Get-RepoRoot) 'windows' 'scripts' 'modules' 'WindowsModuleCacheKey.Common.psm1') -Force -DisableNameChecking

# SHA-256 of no bytes: what a tree without module interfaces gets.
$script:EmptyBuster = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'

Describe 'WindowsModuleCacheKey.Common: the module-interface buster' {
    It 'is the same on every call; an edit, a restored edit and an added interface move it as they should' {
        Invoke-InTestDir -Files @{ 'src/a.ixx' = 'export module a;' } { param($dir)
            $base = Get-ModuleInterfaceBuster -SourceRoot $dir
            Assert-Equal $base (Get-ModuleInterfaceBuster -SourceRoot $dir) 'an unchanged tree gives the same key'
            Write-TestFileTree -Root $dir -Files @{ 'src/a.ixx' = "export module a;`nexport int x = 1;" }
            Assert-False ((Get-ModuleInterfaceBuster -SourceRoot $dir) -eq $base) 'the edited interface changes the key'
            Write-TestFileTree -Root $dir -Files @{ 'src/a.ixx' = 'export module a;' }
            Assert-Equal $base (Get-ModuleInterfaceBuster -SourceRoot $dir) 'the original bytes give the original key'
            Write-TestFileTree -Root $dir -Files @{ 'src/c.ixx' = 'export module c;' }
            Assert-False ((Get-ModuleInterfaceBuster -SourceRoot $dir) -eq $base) 'the added interface changes the key'
        }
    }

    It 'keeps the key when an interface is touched but its bytes stay the same' {
        Invoke-InTestDir -Files @{ 'src/a.ixx' = 'export module a;' } { param($dir)
            $base = Get-ModuleInterfaceBuster -SourceRoot $dir
            (Get-Item -LiteralPath (Join-Path $dir 'src/a.ixx')).LastWriteTime = (Get-Date).AddDays(1)
            Assert-Equal $base (Get-ModuleInterfaceBuster -SourceRoot $dir) 'the key depends on contents, not modification times'
        }
    }

    It 'keeps the key when other sources change' {
        Invoke-InTestDir -Files @{ 'src/a.ixx' = 'export module a;'; 'src/main.cpp' = 'int main() { return 0; }' } { param($dir)
            $base = Get-ModuleInterfaceBuster -SourceRoot $dir
            Write-TestFileTree -Root $dir -Files @{ 'src/main.cpp' = 'int main() { return 1; }' }
            Assert-Equal $base (Get-ModuleInterfaceBuster -SourceRoot $dir) 'a .cpp edit leaves the key alone'
        }
    }

    It 'skips build* directories and .git' {
        Invoke-InTestDir -Files @{ 'src/a.ixx' = 'export module a;' } { param($dir)
            $base = Get-ModuleInterfaceBuster -SourceRoot $dir
            Write-TestFileTree -Root $dir -Files @{ 'build-clangcl-debug/gen.ixx' = 'export module gen;'; '.git/hidden.ixx' = 'export module hidden;' }
            Assert-Equal $base (Get-ModuleInterfaceBuster -SourceRoot $dir) 'build* and .git interfaces are skipped'
        }
    }

    It 'hashes nothing for a tree without module interfaces' {
        Invoke-InTestDir -Files @{ 'src/main.cpp' = 'int main() { return 0; }' } { param($dir)
            Assert-Equal $script:EmptyBuster (Get-ModuleInterfaceBuster -SourceRoot $dir) 'no interfaces, the SHA-256 of no bytes'
        }
    }
}
