#requires -Version 7.0
# NOT covered: what callers do with the result; SourceBuild.GstreamerWebRtc, Rocm.Install, Rocm.OrtWebGpu.Check and SourceBuild.IreeTvmRocm own that.

$leafModules = @(
    @{
        Module   = 'WindowsFolderList.Common'
        Function = 'Get-FolderListFile'
        Claim    = 'lists the matching files in name order, skips other files and folders, and refuses an empty list'
        Body     = {
            Invoke-InTestDir { param($dir)
                Write-TestFileTree -Root $dir -Files ([ordered]@{ '002-b.patch' = 'x'; '001-a.patch' = 'x'; 'notes.txt' = 'x' })
                $null = New-Item -ItemType Directory -Path (Join-Path $dir '003-dir.patch')
                $got = @(Get-MutFolderListFile -Dir $dir -Filter '*.patch' -Owner 'probe' | ForEach-Object Name)
                Assert-Equal '001-a.patch,002-b.patch' ($got -join ',') 'name order, files only'
                Remove-Item -LiteralPath (Join-Path $dir '001-a.patch'), (Join-Path $dir '002-b.patch')
                Assert-Throws { Get-MutFolderListFile -Dir $dir -Filter '*.patch' -Owner 'probe' } -MessagePattern ('^probe: no \*\.patch in ' + [regex]::Escape($dir) + '$')
            }
        }
        Cases    = @(
            @{ Find = '-Filter $Filter -File'; Replace = '-File'; Expected = 'notes\.txt' }
            @{ Find = '-Filter $Filter -File'; Replace = '-Filter $Filter'; Expected = '003-dir\.patch' }
            @{ Find = ' | Sort-Object Name'; Replace = ' | Sort-Object Name -Descending'; Expected = '002-b\.patch,001-a\.patch' }
            @{ Find = 'if ($files.Count -eq 0) {'; Replace = 'if ($false) {'; Expected = 'expected an exception' }
        )
    }
    @{
        Module   = 'WindowsRocmMarker.Common'
        Function = 'Read-RocmFeatureMarker'
        Claim    = 'reads digit keys and backslash values verbatim, skips comments, and returns null without a marker'
        Body     = {
            Invoke-InTestDir { param($dir)
                $path = Join-Path $dir 'ROCM-FEATURES.txt'
                Write-TestFileTree -Root $dir -Files @{ 'ROCM-FEATURES.txt' = "# written by the build`nDXCOMPILER_SHA256= abc `nUSE_ROCM=C:\rocm\7.1`n" }
                $got = Read-MutRocmFeatureMarker -Path $path
                Assert-Equal 'DXCOMPILER_SHA256=abc|USE_ROCM=C:\rocm\7.1' (($got.Keys | Sort-Object | ForEach-Object { "$_=$($got[$_])" }) -join '|')
                Assert-Null (Read-MutRocmFeatureMarker -Path (Join-Path $dir 'absent.txt')) 'no marker'
            }
        }
        Cases    = @(
            @{ Find = '([A-Z][A-Z0-9_]*)'; Replace = '([A-Z_]+)'; Expected = 'DXCOMPILER_SHA256' }
            @{ Find = '=\s*(.*?)\s*$'; Replace = '=(.*)$'; Expected = 'abc ' }
            @{ Find = 'if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }'; Replace = ''; Expected = 'absent|not find|nicht' }
        )
    }
)

foreach ($leaf in $leafModules) {
    Describe $leaf.Function {
        It "$($leaf.Claim) (mutation)" {
            Invoke-TestFunctionMutations -ScriptPath "windows/scripts/modules/$($leaf.Module).psm1" -FunctionName $leaf.Function -Case $leaf.Cases -IncludeControl -Body $leaf.Body
        }
    }
}
