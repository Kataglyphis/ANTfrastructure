#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT

$script:keyScript = 'windows/scripts/host/Add-SshHostKey.ps1'

Describe 'Add-SshHostKey sends only a plain public key' {
    . (Get-ScriptFunctionDefinition -ScriptPath $script:keyScript -FunctionName @('Get-PublicKey', 'Get-WindowsKeyScript'))
    $file = (New-TemporaryFile).FullName

    It 'takes a key with its comment and refuses a private key or a line that ends the remote quote' {
        try {
            Set-Content -LiteralPath $file -Value 'ssh-ed25519 AAAAC3Nza+/= me@host '
            Assert-Equal 'ssh-ed25519 AAAAC3Nza+/= me@host' (Get-PublicKey -Path $file)
            foreach ($bad in '-----BEGIN OPENSSH PRIVATE KEY-----', "ssh-ed25519 AAAA x'; rm -rf ~; '", 'ssh-ed25519 AAAA $(id)') {
                Set-Content -LiteralPath $file -Value $bad
                Assert-Throws { Get-PublicKey -Path $file } -MessagePattern 'is no public key'
            }
        } finally { Remove-Item -LiteralPath $file -ErrorAction Ignore }
    }

    It 'writes a remote script that parses and gives an administrator the file sshd reads' {
        $text = Get-WindowsKeyScript -Key 'ssh-ed25519 AAAA me@host'
        $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
        Assert-Equal 0 @($errors).Count
        Assert-True $text.Contains("`$key = 'ssh-ed25519 AAAA me@host'")
        Assert-True $text.Contains('$env:ProgramData\ssh\administrators_authorized_keys')
        # sshd ignores that file while other accounts may write it.
        Assert-True $text.Contains("/inheritance:r /grant '*S-1-5-32-544:F' '*S-1-5-18:F'")
    }
}
