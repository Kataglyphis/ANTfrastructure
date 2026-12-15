#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# Covers the parsing and ordering only; the elevated nerdctl call is not run here.

Describe 'Get-StevedoreImageInventory: one nerdctl line becomes one row that Clear-DiskSpace can bind to' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Get-StevedoreImageInventory.ps1' -FunctionName 'ConvertFrom-NerdctlImageLine')

    It 'keeps the tag, the full image ID, the size and the creation time as printed' {
        $id = 'sha256:' + ('a' * 64)
        $row = ConvertFrom-NerdctlImageLine -Line "docker.io/local/kataglyphis:bk-windows-base|$id|9.8GB|2026-12-10 19:53:36 +0100 CET"
        Assert-Equal 'docker.io/local/kataglyphis:bk-windows-base' $row.Tag 'the tag is the one -ImageTag takes'
        Assert-Equal $id $row.Id 'the full ID is kept: Clear-DiskSpace compares it exactly with -ExpectedImageId'
        Assert-Equal '9.8GB' $row.Size 'the size is shown as nerdctl prints it'
        Assert-Equal '2026-12-10 19:53:36 +0100 CET' $row.CreatedAt 'the creation time is shown as printed'
        Assert-False $row.Dangling 'a tagged image is not dangling'
    }

    It 'marks an untagged image as dangling, because -ImageTag cannot name it' {
        $row = ConvertFrom-NerdctlImageLine -Line ("<none>:<none>|sha256:" + ('b' * 64) + '|1.2GB|2026-12-09 08:00:00 +0100 CET')
        Assert-True $row.Dangling 'a <none>:<none> row is flagged'
    }

    It 'refuses a line it cannot read, instead of listing a guess' {
        $id = 'sha256:' + ('a' * 64)
        $bad = [ordered]@{
            'no separators' = 'no-separators-here'
            'a field before the tag' = "x|a:1|$id|1GB|2026-12-10 19:53:36 +0100 CET"
            'a field after the size' = "a:1|$id|1GB|x|2026-12-10 19:53:36 +0100 CET"
            'a field after the time' = "a:1|$id|1GB|2026-12-10 19:53:36 +0100 CET|x"
            'a short ID' = "a:1|sha256:$('a' * 63)|1GB|2026-12-10 19:53:36 +0100 CET"
            'an upper-case ID' = "a:1|sha256:$('A' * 64)|1GB|2026-12-10 19:53:36 +0100 CET"
            'no creation time' = "a:1|$id|1GB|yesterday"
        }
        foreach ($case in $bad.GetEnumerator()) {
            Assert-Throws { ConvertFrom-NerdctlImageLine -Line $case.Value } -MessagePattern '^Unexpected nerdctl images line: ' -Message $case.Key
        }
        Assert-Equal '2026-12-10 19:53:36' (ConvertFrom-NerdctlImageLine -Line "a:1|$id|1GB|2026-12-10 19:53:36 +0100 CET").Created.ToString('yyyy-MM-dd HH:mm:ss') 'the stamp parses'
    }
}

Describe 'Get-StevedoreImageInventory: the list is newest first' {
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Get-StevedoreImageInventory.ps1' -FunctionName 'ConvertFrom-NerdctlImageLine')
    . (Get-ScriptFunctionDefinition -ScriptPath 'windows/scripts/host/Get-StevedoreImageInventory.ps1' -FunctionName 'ConvertFrom-NerdctlImageLines')

    It 'sorts by creation time, newest first' {
        $old = "a:1|sha256:$('c' * 64)|1GB|2026-12-01 10:00:00 +0100 CET"
        $new = "b:1|sha256:$('d' * 64)|1GB|2026-12-10 09:00:00 +0100 CET"
        $rows = @(ConvertFrom-NerdctlImageLines -Lines @($old, $new))
        Assert-Equal 'b:1' $rows[0].Tag 'the newer image comes first'
        Assert-Equal 'a:1' $rows[1].Tag 'the older image follows'
    }

    It 'returns an empty list for an empty namespace, not an error' {
        $rows = @(ConvertFrom-NerdctlImageLines -Lines @())
        Assert-Equal 0 $rows.Count 'an empty namespace has no rows'
    }
}
