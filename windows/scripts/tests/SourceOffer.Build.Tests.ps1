#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# NOT covered: a real FFmpeg build; fake source trees, archives and a DLL stand in for its outputs.
Import-Module (Join-Path (Get-RepoRoot) 'windows/scripts/modules/WindowsSourceOffer.Build.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'WindowsSourceOffer.Fixture.psm1') -Force -DisableNameChecking

# TestHarness has no BeforeAll: a helper inside one never loads and the suite counts 0 tests.
function script:Invoke-WithSourceOffer([scriptblock]$Body) {
    Invoke-InTestDir { param($dir)
        $offer = New-SourceOfferFixture -Dir $dir
        & $Body $offer $offer.Root $dir
    }
}

function script:Assert-IntactOffer([string]$Root, [string]$Because) {
    Assert-Equal 0 @(Get-NativeSourceOfferFinding -Root $Root -Owner 'ffmpeg' -RequiredFile 'bin\avcodec-63.dll').Count $Because
}

Describe 'Publish-NativeSourceOffer: texts, sources and a manifest beside the binaries' {
    It 'ships every component''s licence and archive, names them in the offer, and the finding catches each change' {
        Invoke-WithSourceOffer { param($offer, $root)
            $manifest = Publish-NativeSourceOffer @offer
            Assert-Equal (Join-Path $root 'provenance\ffmpeg.json') $manifest
            foreach ($rel in 'licenses\ffmpeg\COPYING.GPLv3', 'licenses\x264\COPYING.GPLv3', 'share\sources\ffmpeg\ffmpeg-1.0.tar.gz',
                'share\sources\ffmpeg\x264-1.0.tar.gz', 'share\sources\ffmpeg\build\Build-Demo.ps1', 'share\sources\ffmpeg\SOURCE-OFFER.txt') {
                Assert-True (Test-Path -LiteralPath (Join-Path $root $rel) -PathType Leaf) "$rel is shipped"
            }
            Assert-False (Test-Path -LiteralPath (Join-Path $root 'licenses\ffmpeg\README')) 'only licence texts are copied'
            $entry = (Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).entries[0]
            Assert-Equal 'ffmpeg' $entry.source.name 'the first component is the binary''s own source'
            Assert-True (@($entry.notices.path) -contains 'share\sources\ffmpeg\SOURCE-OFFER.txt') 'the offer travels with the notices'
            Assert-Match 'x264 1\.0\s+file:\s+share/sources/ffmpeg/x264-1\.0\.tar\.gz' (Get-Content -LiteralPath (Join-Path $root 'share\sources\ffmpeg\SOURCE-OFFER.txt') -Raw)
            Assert-IntactOffer -Root $root -Because 'an intact offer has no finding'

            # Each change after the build, with the finding it must raise.
            $changes = @(
                @{ Expect = 'offered share/sources/ffmpeg/x264-1.0.tar.gz: not the archived bytes'; Do = { Set-Content -LiteralPath (Join-Path $root 'share\sources\ffmpeg\x264-1.0.tar.gz') -Value 'other' } },
                @{ Expect = 'offered share/sources/ffmpeg/build/Build-Demo.ps1: absent'; Do = { Remove-Item -LiteralPath (Join-Path $root 'share\sources\ffmpeg\build\Build-Demo.ps1') } },
                @{ Expect = 'COPYING.GPLv3'; Do = { Set-Content -LiteralPath (Join-Path $root 'licenses\x264\COPYING.GPLv3') -Value 'edited' } },
                @{ Expect = 'no source offer at'; Do = { Remove-Item -LiteralPath (Join-Path $root 'share\sources\ffmpeg\sources.json') } })
            foreach ($change in $changes) {
                $null = Publish-NativeSourceOffer @offer
                & $change.Do
                Assert-Match ([regex]::Escape($change.Expect)) (@(Get-NativeSourceOfferFinding -Root $root -Owner 'ffmpeg') -join '; ')
            }
        }
    }

    It 'refuses a component without a licence text, without its archive or with an unsafe archive name' {
        Invoke-WithSourceOffer { param($offer, $root, $dir)
            $broken = @(
                @{ Expect = 'has no licence text'; Edit = { param($c) Remove-Item -LiteralPath (Join-Path $c.NoticeDir 'COPYING.GPLv3') } },
                @{ Expect = 'archive of x264 is missing'; Edit = { param($c) $c.Archive = Join-Path $dir 'absent.tar.gz' } },
                @{ Expect = 'archive name is unsafe'; Edit = { param($c) $c.ArchiveName = '..\escape.tar.gz' } },
                @{ Expect = 'lacks Url'; Edit = { param($c) $c.Remove('Url') } },
                @{ Expect = 'names Build-Demo\.ps1 twice'; Edit = { param($c) $c.ArchiveName = 'Build-Demo.ps1' } })
            foreach ($case in $broken) {
                $fresh = New-SourceOfferFixture -Dir (Join-Path $dir ([guid]::NewGuid().ToString('N')))
                & $case.Edit $fresh.Component[1]
                Assert-Throws { Publish-NativeSourceOffer @fresh } -MessagePattern $case.Expect
            }
            $none = $offer.Clone(); $none.Owner = 'FFmpeg'
            Assert-Throws { Publish-NativeSourceOffer @none } -MessagePattern 'owner must be lower-case kebab'
        }
    }

    It 'ships a named extra notice beside the licence texts, and refuses one the tree lacks' {
        Invoke-WithSourceOffer { param($offer, $root)
            $x264 = $offer.Component[1]
            Set-Content -LiteralPath (Join-Path $x264.NoticeDir 'third-party-programs.txt') -Value 'third-party notices'
            $x264.ExtraNotice = 'third-party-programs.txt'
            $manifest = Publish-NativeSourceOffer @offer
            Assert-True (Test-Path -LiteralPath (Join-Path $root 'licenses\x264\third-party-programs.txt') -PathType Leaf) 'the extra notice ships beside the licence text'
            $listed = @((Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).entries[0].notices.path) | ForEach-Object { $_ -replace '/', '\' }
            Assert-True ($listed -contains 'licenses\x264\third-party-programs.txt') 'the manifest lists the extra notice'
            Assert-IntactOffer -Root $root -Because 'an intact offer with an extra notice has no finding'
            $x264.ExtraNotice = 'absent.txt'
            Assert-Throws { Publish-NativeSourceOffer @offer } -MessagePattern 'names no notice file absent\.txt'
        }
    }
}
