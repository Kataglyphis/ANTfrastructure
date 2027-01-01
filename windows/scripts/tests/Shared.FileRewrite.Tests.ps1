#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# mutation-gate: runs on the Windows lane

Import-Module (Join-Path $PSScriptRoot '..\modules\WindowsFileRewrite.Common.psm1') -Force

Describe 'WindowsFileRewrite joins close ranges' {
    It 'joins over a small gap, keeps a wide one, and packs the copy' {
        $range = Get-RewriteRange -Range @(0, 10, 15, 5, 100, 20) -Gap 5
        Assert-Equal '0,100' ($range.Offset -join ',')
        Assert-Equal '20,20' ($range.Length -join ',')
        Assert-Equal '0,20' ($range.Saved -join ',')
        Assert-Equal 40 $range.Bytes
    }

    It 'reads an empty region as nothing to do' {
        Assert-Equal 0 (Get-RewriteRange -Range @() -Gap 5).Bytes
    }
}

if ($IsWindows) {
    $script:rewriteRoot = Join-Path ([IO.Path]::GetTempPath()) "file-rewrite-$PID"
    $null = New-Item -ItemType Directory -Force $script:rewriteRoot

    function New-ScatteredFile {
        # Four regions of 16 MB; the third holds a comb of 64 KB pieces, the first and the last one piece each.
        param([string]$Name)
        $path = Join-Path $script:rewriteRoot $Name
        [IO.File]::WriteAllBytes($path, [byte[]]::new(0))
        $null = fsutil.exe sparse setflag $path
        $stream = [IO.File]::OpenWrite($path)
        try {
            $stream.SetLength(64MB)
            $noise = [byte[]]::new(4MB)
            [Random]::new(7).NextBytes($noise)
            foreach ($at in 0, 48MB) { $stream.Position = $at; $stream.Write($noise, 0, 4MB) }
            foreach ($i in 0..99) { $stream.Position = 32MB + $i * 128KB; $stream.Write($noise, ($i % 64) * 64KB, 64KB); $stream.Flush($true) }
        } finally { $stream.Dispose() }
        return [pscustomobject]@{ Path = $path; Hash = (Get-FileHash -LiteralPath $path).Hash }
    }

    function Test-Whole { param($File) (Get-FileHash -LiteralPath $File.Path).Hash -ceq $File.Hash }
    function Get-DataRange {
        # The pieces NTFS makes of a range depend on the free space of the drive, the ranges do not.
        param($File, [long]$Offset)
        $handle = [KataFileRegion]::Open($File.Path, 'Open')
        try { return [KataFileRegion]::AllocatedRanges($handle, $Offset, 16MB).Count / 2 } finally { $handle.Dispose() }
    }
    function Get-CombEntry { param($File) @(Get-FileRegionPlan -Path $File.Path -RegionBytes 16MB | Where-Object Offset -EQ 32MB)[0].Entries }
    function Invoke-TestRewrite {
        param($File, [scriptblock]$Enough = { $false }, [int]$Minutes = 5)
        Invoke-FileRewrite -Path $File.Path -RegionBytes 16MB -Enough $Enough -Deadline (Get-Date).AddMinutes($Minutes) -KeepBytes ([long]::MaxValue)
    }

    Describe 'WindowsFileRewrite keeps every byte and joins the pieces' {
        It 'rewrites the most scattered region first and leaves no trace' {
            $comb = New-ScatteredFile 'comb.bin'
            Assert-True ((Get-CombEntry $comb) -ge 200) 'the comb must start scattered'
            Assert-Equal 100 (Get-DataRange $comb 32MB)
            $script:rounds = 0
            Invoke-TestRewrite $comb -Enough { $script:rounds++ -ge 1 }
            Assert-True (Test-Whole $comb) 'every byte is the same'
            Assert-Equal 1 (Get-DataRange $comb 32MB) 'the comb is one range now'
            Assert-Equal 1 @(Get-ChildItem "$($comb.Path)*").Count
        }

        It 'tries a refused write-back again, but not a damaged copy' {
            $module = Get-Module WindowsFileRewrite.Common
            $tries = & $module {
                $script:tried = 0; $script:refusals = 2; $script:kind = 'IO.IOException'
                function Restore-FileRegion { param($Path, $Reserve) if ($script:tried++ -lt $script:refusals) { throw (New-Object $script:kind 'full list') } }
                $script:tried = 0; Restore-FileRegionPatiently -Path 'x' 6>$null; $script:tried
                $script:refusals = 9; $script:tried = 0; try { Restore-FileRegionPatiently -Path 'x' 6>$null } catch { $script:tried }
                $script:kind = 'InvalidOperationException'; $script:tried = 0; try { Restore-FileRegionPatiently -Path 'x' 6>$null } catch { $script:tried }
            }
            Assert-Equal '3,3,1' ($tries -join ',')
        }

        It 'holds the freed room back before it writes a region, and lets go of it at the end' {
            $file = New-ScatteredFile 'held.bin'
            $module = Get-Module WindowsFileRewrite.Common
            $asked = & $module {
                param($File)
                $script:asked = @()
                function Open-FreeRoom { param($Reserve, $Bytes) $script:asked += "$($Bytes -gt 5GB) $(Split-Path $Reserve.Path -Leaf) $(Test-Path -LiteralPath $Reserve.Path)" }
                $script:looks = 0
                Invoke-FileRewrite -Path $File -RegionBytes 16MB -Enough { $script:looks++ -ge 1 } -Deadline (Get-Date).AddMinutes(5) -KeepBytes ([long]::MaxValue)
                $script:asked
            } $file.Path
            Assert-Equal 'True held.bin.room True|True held.bin.room True' ($asked -join '|') 'once for the copy, once for the write-back'
            Assert-True (Test-Whole $file)
            Assert-True (-not (Test-Path -LiteralPath "$($file.Path).room")) 'the held room is free again'
        }

        It 'stops at the deadline before it touches anything' {
            $late = New-ScatteredFile 'late.bin'
            Invoke-TestRewrite $late -Minutes -1
            Assert-True ((Get-CombEntry $late) -ge 200)
        }

        It 'goes on after a crash between freeing and writing back' {
            $crash = New-ScatteredFile 'crash.bin'
            Assert-True (Save-FileRegion -Path $crash.Path -Offset 32MB -Length 16MB)
            $null = fsutil.exe sparse setrange $crash.Path 33554432 16777216
            Assert-True (-not (Test-Whole $crash)) 'the crash must cost data, or this proves nothing'
            Invoke-TestRewrite $crash -Enough { $true }
            Assert-True (Test-Whole $crash) 'the copy brought the data back'
            Assert-True (-not (Test-FileRegionOpen -Path $crash.Path)) 'no region stays open'
        }

        $refusals = @(
            @{ Name = 'a damaged copy'; Pattern = 'copy of the open region is damaged'; Spoil = {
                    param($Path)
                    $bytes = [IO.File]::ReadAllBytes("$Path.region")
                    $bytes[1MB] = $bytes[1MB] -bxor 1
                    [IO.File]::WriteAllBytes("$Path.region", $bytes)
                }
            },
            @{ Name = 'a note that belongs to another file'; Pattern = 'belongs to another file'; Spoil = { param($Path) $null = fsutil.exe file seteof $Path 83886080 } }
        )
        foreach ($case in $refusals) {
            It "refuses $($case.Name) and leaves the file alone" {
                $file = New-ScatteredFile "$($case.Name).bin"
                $null = Save-FileRegion -Path $file.Path -Offset 32MB -Length 16MB
                & $case.Spoil $file.Path
                $file.Hash = (Get-FileHash -LiteralPath $file.Path).Hash
                Assert-Throws { Restore-FileRegion -Path $file.Path } -MessagePattern $case.Pattern
                Assert-True (Test-Whole $file) 'the file was not touched'
                Assert-True (Test-FileRegionOpen -Path $file.Path) 'the note stays for the owner'
            }
        }

        It 'gives back the named ranges only, and counts what they held' {
            $file = New-ScatteredFile 'given.bin'
            $before = [IO.File]::ReadAllBytes($file.Path)
            $held = Clear-FileRange -Path $file.Path -Range @([pscustomobject]@{ Offset = 1MB; Length = 2MB }, [pscustomobject]@{ Offset = 16MB; Length = 1MB }, [pscustomobject]@{ Offset = 80MB; Length = 1MB })
            Assert-Equal 2MB $held 'a hole holds nothing, and a range past the end is skipped'
            $after = [IO.File]::ReadAllBytes($file.Path)
            [Array]::Clear($before, 1MB, 2MB)
            Assert-True ([Linq.Enumerable]::SequenceEqual([byte[]]$before, [byte[]]$after)) 'every other byte is the same'
            Assert-Equal 0 (Clear-FileRange -Path $file.Path -Range @([pscustomobject]@{ Offset = 1MB; Length = 2MB }))
        }

        It 'skips a region without data' {
            $empty = New-ScatteredFile 'empty.bin'
            Assert-Equal $false (Save-FileRegion -Path $empty.Path -Offset 16MB -Length 16MB)
            Assert-True (-not (Test-FileRegionOpen -Path $empty.Path)) 'nothing was noted'
        }
    }

    function Invoke-TestMove { param($File) Move-FileToFresh -Path $File.Path -RegionBytes 16MB -KeepBytes ([long]::MaxValue) 6>$null }
    function Stop-TestMove {
        # Runs a move in which one of the module's own functions fails at its n-th call.
        param($File, [string]$Function, [int]$Call, [scriptblock]$Instead = { throw 'power cut' })
        & (Get-Module WindowsFileRewrite.Common) {
            param($Path, $Function, $Call, $Instead)
            $script:left = $Call; $script:instead = $Instead; $script:real = Get-Content "function:$Function"
            Set-Item "function:script:$Function" { if (--$script:left -eq 0) { return (& $script:instead) }; & $script:real @args }
            try { Move-FileToFresh -Path $Path -RegionBytes 16MB -KeepBytes ([long]::MaxValue) 6>$null } catch { "$_" } finally { Set-Item "function:script:$Function" $script:real }
        } $File.Path $Function $Call $Instead
    }
    function Get-MovedByte { param($File) (Get-Content -LiteralPath "$($File.Path).fresh.json" -Raw | ConvertFrom-Json).Done }

    Describe 'WindowsFileRewrite moves a file into a new one' {
        It 'keeps every byte, hole and access right, and leaves one file with a short list' {
            $file = New-ScatteredFile 'move.bin'
            $null = icacls.exe $file.Path /grant '*S-1-5-32-546:(R)'
            $rights = (Get-Acl -LiteralPath $file.Path).Sddl
            $id = fsutil.exe file queryFileID $file.Path
            Invoke-TestMove $file
            Assert-True (Test-Whole $file) 'every byte is the same'
            Assert-True ((fsutil.exe file queryFileID $file.Path) -cne $id) 'it must be another file, or its list is the old one'
            Assert-Equal 1 (Get-DataRange $file 32MB) 'the comb is one range now'
            Assert-Equal $rights (Get-Acl -LiteralPath $file.Path).Sddl
            Assert-Match 'SparseFile' "$((Get-Item -LiteralPath $file.Path).Attributes)"
            Assert-Equal $false (Save-FileRegion -Path $file.Path -Offset 16MB -Length 16MB) 'the hole takes no room'
            Assert-Equal 1 @(Get-ChildItem "$($file.Path)*").Count
        }

        $cuts = @(
            @{ Name = 'before the first region is noted'; Function = 'Test-RegionDigest'; Call = 1; Done = 0 }
            @{ Name = 'while the third region is copied'; Function = 'Test-RegionDigest'; Call = 2; Done = 32MB }
            @{ Name = 'before the third region is noted'; Function = 'Write-RegionNote'; Call = 4; Done = 32MB }
            @{ Name = 'when everything is moved'; Function = 'Complete-FileMove'; Call = 1; Done = 64MB }
        )
        foreach ($cut in $cuts) {
            It "goes on after a crash $($cut.Name)" {
                $file = New-ScatteredFile "$($cut.Name).bin"
                Assert-Equal 'power cut' (Stop-TestMove $file -Function $cut.Function -Call $cut.Call)
                Assert-Equal $cut.Done (Get-MovedByte $file)
                Assert-True (Test-FileMoveOpen -Path $file.Path)
                Assert-Equal ($cut.Done -lt 64MB) ((Get-DataRange $file $cut.Done) -gt 0) 'what the note does not name is still in the old file'
                Invoke-TestMove $file
                Assert-True (Test-Whole $file) 'every byte is the same'
                Assert-Equal 1 @(Get-ChildItem "$($file.Path)*").Count
            }
        }

        It 'frees what the note names when the crash came between the note and the freeing' {
            $file = New-ScatteredFile 'unfreed.bin'
            $null = Stop-TestMove $file -Function 'Complete-FileMove' -Call 1
            $stream = [IO.File]::OpenWrite($file.Path)
            try { $stream.Position = 48MB; $stream.WriteByte(1) } finally { $stream.Dispose() }
            Invoke-TestMove $file
            Assert-True (Test-Whole $file)
        }

        It 'keeps both files while the old one holds data' {
            $file = New-ScatteredFile 'undrained.bin'
            $null = Stop-TestMove $file -Function 'Complete-FileMove' -Call 1
            $stream = [IO.File]::OpenWrite($file.Path)
            try { $stream.Position = 48MB; $stream.WriteByte(1) } finally { $stream.Dispose() }
            Assert-Throws { & (Get-Module WindowsFileRewrite.Common) { param($Path) Complete-FileMove -Path $Path } $file.Path } -MessagePattern 'still holds data'
            Assert-True ((Test-Path -LiteralPath $file.Path) -and (Test-Path -LiteralPath "$($file.Path).fresh"))
        }

        It 'only drops the note when the new file has the name already' {
            $file = New-ScatteredFile 'named.bin'
            [IO.File]::WriteAllText("$($file.Path).fresh.json", '{"Size":67108864,"Done":67108864}')
            Invoke-TestMove $file
            Assert-True (Test-Whole $file) 'nothing was freed'
            Assert-True (-not (Test-FileMoveOpen -Path $file.Path))
        }

        It 'frees nothing when the new file reads back wrong' {
            $file = New-ScatteredFile 'wrong.bin'
            Assert-Match 'copy of a region differs' (Stop-TestMove $file -Function 'Test-RegionDigest' -Call 1 -Instead { $false })
            Assert-True (Test-Whole $file)
        }

        $strays = @(
            @{ Name = 'a new file without a note'; Pattern = 'has no note'; Note = ''; Fresh = $true }
            @{ Name = 'a note of another file'; Pattern = 'belongs to another file'; Note = '{"Size":5,"Done":0}'; Fresh = $true }
            @{ Name = 'a new file that is gone'; Pattern = 'is gone'; Note = '{"Size":67108864,"Done":16777216}'; Fresh = $false }
        )
        foreach ($stray in $strays) {
            It "refuses $($stray.Name)" {
                $file = New-ScatteredFile "$($stray.Name).bin"
                if ($stray.Fresh) { [IO.File]::WriteAllText("$($file.Path).fresh", 'x') }
                if ($stray.Note) { [IO.File]::WriteAllText("$($file.Path).fresh.json", $stray.Note) }
                Assert-Throws { Invoke-TestMove $file } -MessagePattern $stray.Pattern
                Assert-True (Test-Whole $file) 'the file was not touched'
            }
        }
    }

    [IO.Directory]::Delete($script:rewriteRoot, $true)
}
