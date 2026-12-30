#requires -Version 7.0
# Copyright (c) 2026 Kataglyphis. SPDX-License-Identifier: MIT
# What finished agent work leaves on a Windows host, and what keeps it there; see docs/automatic-reclaim.md § On Windows.
Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'WindowsScripts.Shared.psm1')
Import-Module (Join-Path $PSScriptRoot 'WindowsHostMaintenance.Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'WindowsHostElevation.Common.psm1')

$script:WalkerSource = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Enumeration;
using System.Security;
using System.Text.RegularExpressions;

public sealed class AntTreeFacts {
    public DateTime NewestUtc;
    public bool Young;
    public bool Linked;
    public bool SavedWork;
    public string Unreadable = "";
    public long Bytes;
    public List<string> GitTrees = new List<string>();
    public List<string> Sparse = new List<string>();
}

public static class AntTreeWalker {
    private struct Item { public string Path; public FileAttributes Attributes; public DateTime WrittenUtc; public long Length; }

    private static readonly string[] SavedAs = { ".bundle", ".patch", ".diff" };

    private static Item Convert(ref FileSystemEntry entry) {
        bool named = entry.FileName.SequenceEqual(".git") || entry.FileName.SequenceEqual("HEAD") || (entry.Attributes & FileAttributes.SparseFile) != 0;
        foreach (string end in SavedAs) named |= entry.FileName.EndsWith(end, StringComparison.OrdinalIgnoreCase);
        return new Item { Path = named ? entry.ToFullPath() : null, Attributes = entry.Attributes,
            WrittenUtc = Later(entry.LastWriteTimeUtc.UtcDateTime, entry.CreationTimeUtc.UtcDateTime), Length = entry.IsDirectory ? 0 : entry.Length };
    }

    // A copy keeps its old write time, but it was born today.
    private static DateTime Later(DateTime written, DateTime born) { return written > born ? written : born; }

    // Agents save work that no remote has as a git bundle, or as a patch on top of their folder; a deeper patch belongs to some sources.
    private static bool IsSavedWork(Item item, string root) {
        string end = Path.GetExtension(item.Path).ToLowerInvariant();
        if ((item.Attributes & FileAttributes.Directory) != 0 || Array.IndexOf(SavedAs, end) < 0) return false;
        return end == ".bundle" || Path.GetDirectoryName(item.Path) == Path.TrimEndingDirectorySeparator(root);
    }

    // A bare repository has no .git, yet it may hold the only copy of a branch.
    private static bool IsBare(string folder) {
        char slash = Path.DirectorySeparatorChar;
        return !(folder + slash).Contains(slash + ".git" + slash) && Directory.Exists(Path.Combine(folder, "objects"));
    }

    // Returns true when the walk may stop: one entry written after the limit already keeps the whole tree.
    private static bool Add(AntTreeFacts facts, Item item, DateTime limitUtc, string root) {
        // A link keeps the tree whatever its age, and its target is never read.
        if ((item.Attributes & FileAttributes.ReparsePoint) != 0) { facts.Linked = true; return false; }
        if (item.WrittenUtc > facts.NewestUtc) facts.NewestUtc = item.WrittenUtc;
        facts.Bytes += item.Length;
        if (item.Path != null) {
            string name = Path.GetFileName(item.Path), folder = Path.GetDirectoryName(item.Path);
            if (name == ".git" || (name == "HEAD" && IsBare(folder))) facts.GitTrees.Add(folder);
            if ((item.Attributes & FileAttributes.SparseFile) != 0) facts.Sparse.Add(item.Path);
            facts.SavedWork |= IsSavedWork(item, root);
        }
        facts.Young = item.WrittenUtc > limitUtc;
        return facts.Young;
    }

    public static AntTreeFacts Read(string root, DateTime limitUtc, Action<long> tick) {
        var facts = new AntTreeFacts { NewestUtc = DateTime.MinValue };
        try {
            var attributes = File.GetAttributes(root);
            bool folder = (attributes & FileAttributes.Directory) != 0;
            var self = new Item { Attributes = attributes, WrittenUtc = Later(File.GetLastWriteTimeUtc(root), File.GetCreationTimeUtc(root)), Length = folder ? 0 : new FileInfo(root).Length };
            if (Add(facts, self, limitUtc, root) || facts.Linked || !folder) return facts;
            var options = new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = 0, IgnoreInaccessible = false };
            var items = new FileSystemEnumerable<Item>(root, Convert, options) {
                ShouldRecursePredicate = (ref FileSystemEntry entry) => (entry.Attributes & FileAttributes.ReparsePoint) == 0
            };
            long count = 0, next = Environment.TickCount64 + 10000;
            foreach (var item in items) {
                if (Add(facts, item, limitUtc, root)) return facts;
                if (++count % 4096 == 0 && Environment.TickCount64 > next) { tick(count); next = Environment.TickCount64 + 10000; }
            }
        } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is SecurityException) { facts.Unreadable = e.Message; }
        return facts;
    }

    // Every distinct first group of the pattern in a file that another process may be appending to.
    public static string[] Groups(string path, string pattern) {
        var found = new HashSet<string>();
        var regex = new Regex(pattern, RegexOptions.CultureInvariant);
        using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
        using (var reader = new StreamReader(stream)) {
            for (string line = reader.ReadLine(); line != null; line = reader.ReadLine())
                foreach (Match match in regex.Matches(line)) found.Add(match.Groups[1].Value);
        }
        var result = new string[found.Count];
        found.CopyTo(result);
        return result;
    }
}
'@

function Import-TreeWalker {
    if (-not ('AntTreeWalker' -as [type])) { Add-Type -TypeDefinition $script:WalkerSource }
}

function Get-ReclaimTreeFacts {
    <# .SYNOPSIS One walk that follows no link: newest write or birth, links, git trees, saved work and size on disk; it stops at the first entry younger than YoungerThan. #>
    param([Parameter(Mandatory)][string]$Path, [datetime]$YoungerThan = [datetime]::MaxValue)
    Import-TreeWalker
    $tick = [Action[long]] { param($count) Write-HostMaintenanceMessage "  ... $count entries read in $Path" 'DarkGray' }
    $facts = [AntTreeWalker]::Read($Path, $YoungerThan.ToUniversalTime(), $tick)
    if ($facts.Young) { return $facts }
    foreach ($file in $facts.Sparse) { $facts.Bytes += (Get-FileAllocatedBytes -Path $file) - [IO.FileInfo]::new($file).Length }
    return $facts
}

function Get-ReclaimDiskRefusal {
    <# .SYNOPSIS '' for a path on the system drive with no link on the way; else why no reclaim may go there. #>
    param([Parameter(Mandatory)][string]$Path)
    $full = [IO.Path]::GetFullPath($Path)
    if (($IsWindows -or $env:SystemDrive) -and [IO.Path]::GetPathRoot($full).TrimEnd('\') -ine $env:SystemDrive) { return "it is not on the system drive $env:SystemDrive" }
    for ($dir = $full; $dir; $dir = Split-Path -Parent $dir) {
        $item = Get-Item -LiteralPath $dir -Force -ErrorAction Ignore
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return "$dir is a link" }
    }
    return ''
}

function Get-OutermostCheckout {
    param([Parameter(Mandatory)][string]$Path)
    $top = ''
    for ($dir = $Path; $dir; $dir = Split-Path -Parent $dir) { if (Test-Path -LiteralPath (Join-Path $dir '.git')) { $top = $dir } }
    return $top
}

function Get-FamilyFolder {
    <# .SYNOPSIS The folders that hold this user's checkouts: the given ones, else the one around this checkout and the usual GitHub folders. #>
    param([AllowNull()][string[]]$Given, [string]$StartPath = $PSScriptRoot)
    $top = Get-OutermostCheckout -Path $StartPath
    $around = if ($top) { (Split-Path -Parent $top) -replace '[\\/]_agents([\\/].*)?$', '' }
    $folders = if ($Given) { $Given } else { $around, "$env:SystemDrive\GitHub", "$env:USERPROFILE\GitHub" }
    $folders | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Sort-Object -Unique | ForEach-Object {
        $why = Get-ReclaimDiskRefusal -Path $_
        if (-not $why) { $_ } elseif ($Given) { Write-HostMaintenanceMessage "KEEP - ${why}: $_" 'Yellow' }
    }
}

function Invoke-ReclaimGit {
    <# .SYNOPSIS One git call about Repo; stderr comes back as error records. It ignores a repository that the caller's environment names, starts no file watcher, fetches nothing into a partial clone, and reads UTF-8, as git writes it. #>
    param([Parameter(Mandatory)][string]$Repo, [Parameter(Mandatory)][string[]]$Arguments)
    $console = [Console]::OutputEncoding
    $before = Set-ProcessEnvironmentValue -Values @{ GIT_NO_LAZY_FETCH = '1'; GIT_DIR = $null; GIT_WORK_TREE = $null; GIT_INDEX_FILE = $null; GIT_COMMON_DIR = $null; GIT_OBJECT_DIRECTORY = $null }
    try {
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        # Without the optional locks, or "git status" rewrites the index and the folder never looks old again.
        & git --no-optional-locks -c core.fsmonitor=false -C $Repo @Arguments 2>&1
    } finally {
        [Console]::OutputEncoding = $console
        $null = Set-ProcessEnvironmentValue -Values $before
    }
}

function Get-HubLogsFolder {
    <# .SYNOPSIS The git-ignored logs folder of each hub checkout directly in a family folder. #>
    param([Parameter(Mandatory)][string]$FamilyFolder)
    foreach ($repo in Get-ChildItem -LiteralPath $FamilyFolder -Directory -Force) {
        $logs = Join-Path $repo.FullName 'logs'
        if (-not (Test-Path -LiteralPath (Join-Path $repo.FullName '.git')) -or -not (Test-Path -LiteralPath $logs -PathType Container)) { continue }
        $origin = "$(Invoke-ReclaimGit -Repo $repo.FullName -Arguments @('remote', 'get-url', 'origin'))"
        if ($origin -notmatch '[/:]Kataglyphis/ANTfrastructure(\.git)?$') { continue }
        $null = Invoke-ReclaimGit -Repo $repo.FullName -Arguments @('check-ignore', '-q', 'logs')
        if ($LASTEXITCODE -eq 0 -and -not (Get-ReclaimDiskRefusal -Path $logs)) { $logs }
    }
}

function Find-GitWord {
    <# .SYNOPSIS The words git grep finds in the hub's documents; throws on any complaint, since git passes over a file it cannot read and then answers "none". #>
    param([Parameter(Mandatory)][string]$Hub, [Parameter(Mandatory)][string[]]$Arguments)
    # Not a bare *.md: pwsh on Linux would put its own folder's files in its place.
    $answer = @(Invoke-ReclaimGit -Repo $Hub -Arguments (@('grep', '-h', '-o', '-i', '-w', '-F') + $Arguments + @('--', ':(glob)**/*.md', 'docs')))
    $complaint = @($answer | Where-Object { $_ -is [Management.Automation.ErrorRecord] })
    if ($LASTEXITCODE -gt 1 -or $complaint.Count) { throw "git grep: $($complaint -join '; ')" }
    $answer
}

function Get-NamedLogFolder {
    <# .SYNOPSIS The names a document of the hub holds as a whole word, on disk or on any branch; $null when git cannot tell. #>
    param([Parameter(Mandatory)][string]$Hub, [AllowEmptyCollection()][string[]]$Name = @())
    $branches = @(Invoke-ReclaimGit -Repo $Hub -Arguments @('for-each-ref', '--format=%(objectname)', 'refs/heads', 'refs/remotes') | Where-Object { $_ -is [string] } | Sort-Object -Unique)
    if ($LASTEXITCODE -ne 0) { return $null }
    try {
        $found = for ($i = 0; $i -lt $Name.Count; $i += 100) {
            $words = @($Name[$i..([math]::Min($i + 99, $Name.Count - 1))] | ForEach-Object { '-e'; $_ })
            Find-GitWord -Hub $Hub -Arguments (@('--untracked') + $words)
            if ($branches.Count) { Find-GitWord -Hub $Hub -Arguments ($words + $branches) }
        }
    } catch { return $null }
    return , @($found | Sort-Object -Unique)
}

function Get-LiveSession {
    <# .SYNOPSIS The scratch names of the Claude sessions that run now, and since when one runs that names none; $null when the list cannot be read. #>
    param([string]$ClaudeHome = $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }))
    Import-TreeWalker
    $live = [pscustomobject]@{ Names = [Collections.Generic.HashSet[string]]::new(); UnnamedSince = [datetime]::MaxValue }
    try {
        foreach ($file in Get-ChildItem -LiteralPath (Join-Path $ClaudeHome 'sessions') -Filter '*.json' -File -ErrorAction Stop) {
            $session = Get-Content -Raw -LiteralPath $file.FullName -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            if (-not (Get-Process -Id $session.pid -ErrorAction Ignore)) { continue }
            $null = $live.Names.Add($session.sessionId)
            $records = @(Get-ChildItem -Path (Join-Path $ClaudeHome "projects/*/$($session.sessionId).jsonl") -File -ErrorAction Stop)
            $scratch = @($records | ForEach-Object { [AntTreeWalker]::Groups($_.FullName, 'claude[\\/]+s[\\/]+(\d{12})(?!\d)') })
            foreach ($name in $scratch) { $null = $live.Names.Add($name) }
            $started = [DateTimeOffset]::FromUnixTimeMilliseconds($session.startedAt).LocalDateTime
            if (-not $scratch.Count -and $started -lt $live.UnnamedSince) { $live.UnnamedSince = $started }
        }
    } catch { return $null }
    return $live
}

function Get-LiveSessionReason {
    <# .SYNOPSIS '' when the scratch folder belongs to no running session. #>
    param([Parameter(Mandatory)][string]$Path, [AllowNull()]$Live)
    if ($null -eq $Live) { return 'the running sessions cannot be listed' }
    if ($Live.Names.Contains((Split-Path -Leaf $Path))) { return 'its session still runs' }
    if ((Get-Item -LiteralPath $Path -Force).CreationTime -ge $Live.UnnamedSince) { return 'a running session that names no scratch may own it' }
    return ''
}

function New-AgentFolderRule {
    <# .SYNOPSIS The rule for every folder in Root that an agent session made; More holds what else keeps one. #>
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][int]$AgeDays, [Parameter(Mandatory)][string]$What, [hashtable]$More = @{})
    @{ What = $What; MinAgeDays = $AgeDays; Kind = 'Directory'; Leaf = '*'; Root = $Root } + $More
}

function Get-SessionTempRule {
    <# .SYNOPSIS The rules for what Claude sessions and WSL crashes leave in the user's temp folder. #>
    param([AllowEmptyString()][string]$Temp, [int]$AgeDays = 7)
    if (-not $Temp) { return }
    foreach ($dumps in 'wslc-crashes', 'wsl-crashes') {
        @{ Root = [IO.Path]::Combine($Temp, $dumps); Leaf = 'wsl-crash-*.dmp'; Kind = 'File'; MinAgeDays = 1; What = 'WSL crash dump' }
    }
    $claude = [IO.Path]::Combine($Temp, 'claude')
    if (-not (Test-Path -LiteralPath $claude -PathType Container)) { return }
    $live = Get-LiveSession
    # Only the two layouts Claude Code uses; anything else in there is not a session's scratch.
    foreach ($folder in @(Get-ChildItem -LiteralPath $claude -Directory -Force | Where-Object Name -CMatch '^(s|[0-9a-f]{16})$')) {
        New-AgentFolderRule -Root $folder.FullName -AgeDays $AgeDays -What 'session scratch' -More @{ Live = $live }
    }
}

function Get-HubLogRule {
    <# .SYNOPSIS One rule per hub logs folder in the family folders; Named holds the evidence folders among those Asked about, or $null when git could not tell. #>
    param([AllowEmptyCollection()][string[]]$FamilyFolder = @(), [int]$AgeDays = 14)
    foreach ($logs in @($FamilyFolder | ForEach-Object { Get-HubLogsFolder -FamilyFolder $_ })) {
        # The search reads every branch, so it asks only for folders that are not young by their own date.
        $names = @(Get-ChildItem -LiteralPath $logs -Directory -Force | Where-Object LastWriteTime -LT (Get-Date).AddDays(-$AgeDays) | ForEach-Object Name)
        New-AgentFolderRule -Root $logs -AgeDays $AgeDays -What 'agent logs' -More @{ Asked = $names; Named = (Get-NamedLogFolder -Hub (Split-Path -Parent $logs) -Name $names) }
    }
}

Export-ModuleMember -Function Get-ReclaimTreeFacts, Get-ReclaimDiskRefusal, Get-FamilyFolder, Get-HubLogsFolder, Get-NamedLogFolder, Invoke-ReclaimGit,
    Get-LiveSession, Get-LiveSessionReason, New-AgentFolderRule, Get-SessionTempRule, Get-HubLogRule
