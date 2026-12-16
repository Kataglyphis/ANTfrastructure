# Windows: where the disk space goes

Part of [Windows host setup](windows-host-setup.md). Read this when a Windows build host's system
drive runs low, before anything is deleted. The procedure is the same on every PC; the numbers in
the last section are one machine's snapshot and only illustrate the pattern.

On a WSL host, the distro's daily reclaim watches C: and runs the unelevated part of
`Clear-DiskSpace.ps1` below 100 GB free
([automatic-reclaim.md § The Windows drive](automatic-reclaim.md#the-windows-drive)). The procedure below
is for what it leaves.

## Procedure

1. **Read the container build storage first, without elevation.** On a host with the
   [delegated maintenance](windows-stevedore-and-docker.md#delegated-maintenance-and-new-hosts)
   installed, the preview reads BuildKit, the `buildkit` containerd namespace and the store husks
   as SYSTEM. It prints a JSON receipt and deletes nothing:

   ```powershell
   pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1
   ```

   On a build host that is usually where the space is. Measure the rest of the drive only when the
   receipt does not explain the used space.

2. **Measure the whole drive, read-only.** Run the report as Administrator. It deletes nothing:

   ```powershell
   pwsh -File windows\scripts\diagnostics\Get-DiskUsageReport.ps1 -OutFile $env:USERPROFILE\Desktop\disk-usage.txt
   ```

   Add `-SkipDism` for a quick run; the WinSxS analysis alone can take 15 to 30 minutes.
   Without Administrator rights, `ProgramData`, `System Volume Information` and WinSxS stay
   invisible, and the report says so. A large gap between "belegt" and the folders it lists is
   the signal to elevate, not to guess.

3. **Find the owner of the bytes.** Work down the tree in this order, because the big
   consumers are almost always container and virtual-disk stores, not user files:
   - `C:\ProgramData\containerd\root\io.containerd.snapshotter.v1.windows`
   - `C:\ProgramData\docker`
   - VHDX files under `AppData\Local\wsl` and `wslc`, and what an uninstalled Rancher Desktop left
   - `AppData\Local` and the user profile
   - `C:\Windows` (`Panther`, `LiveKernelReports`, WinSxS)

4. **Reclaim the build storage through the delegated tasks.** `Invoke-StevedoreMaintenance.ps1
   -Apply` removes leftovers and all unused cache, then media branches only below 150 GiB free. It
   needs no elevation and runs the sanctioned script below as SYSTEM. On a host without the
   tasks, use the daemon levers: `docker image prune`, `buildctl prune --free-storage`, and the
   store-GC sequence in [windows-build-lanes.md § Store GC](windows-build-lanes.md#store-gc).

5. **Delete files only through the sanctioned script.** `windows/scripts/host/Clear-DiskSpace.ps1`
   is allow-listed and dry by default (`-Apply` deletes). It is the only filesystem reclaim path.
   Read its header first. Its allowlist covers renamed `*.bak-<stamp>` store husks, rotated
   host-tool logs, and age-gated temp files. A husk goes only after its recovery week, and the
   delete never follows a link inside it. `-UserScopeOnly` keeps to
   what needs no elevation: user temp, this checkout's scratch, and the stale build trees of each
   `-BuildTreeRoot` checkout (`-BuildTreeLeaf`, default `build-clangcl-*`; aged by the newest file,
   `-BuildTreeOlderThanDays`, default 3). `-File` binds a list as one string, so several roots or
   leaves are joined with `;`. Each child of a `-ScratchRoot` folder, such as `C:\GitHub\_agents`,
   is agent scratch. It goes when nothing in it was written for `-ScratchOlderThanDays` (7), no
   running program starts from it, and every git tree in it is finished. Finished means no
   uncommitted or untracked file, no stash, no commit that no remote has, and no worktree
   outside the folder. A git call that fails keeps the folder. The check runs again just before
   the delete.

6. **Compact virtual disks after freeing space.** A VHDX keeps the space it once used. Shrink it
   with `windows/scripts/host/Optimize-HostVhdx.ps1` (Administrator, WSL and Docker stopped).
   A WSL distro's disk takes `Compact-WslDisk.ps1` once, and stays sparse from then on
   ([§ Getting disk space back from WSL](linux-containers-on-windows.md#getting-disk-space-back-from-wsl)).
   Deleting files inside a running distro does not give the bytes back to C:.

## When the agent reclaims on its own

The owner lets an agent free periodic build output without asking. Before a long build, or when
C: runs low, the agent runs these two in order and measures C: after each:

```powershell
pwsh -NoProfile -File .\windows\scripts\host\Clear-DiskSpace.ps1 -UserScopeOnly -ScratchRoot C:\GitHub\_agents -Apply
pwsh -NoProfile -File .\windows\scripts\host\Invoke-StevedoreMaintenance.ps1 -Apply
```

The first takes old temp files and finished agent scratch. The second takes unused BuildKit cache
through the delegated tasks. Both refuse while a build runs. Anything else still needs the owner.

## Not reclaimable by the agent

These are protected, and the reason is the same each time: the space only returns by reaching
into installed programs or the user's own data.

- `C:\Program Files`, `C:\Program Files (x86)`, `C:\Windows`, `C:\ProgramData` outside the container stores
- `C:\Users`, `AppData`, per-user tool directories (`.vscode`, `scoop`, `.codex`, ...)
- `System Volume Information`. Shadow copies and restore points are deleted by the user, for
  example `vssadmin resize shadowstorage /for=C: /on=C: /maxsize=10%` or the System Protection
  dialog.
- Compile caches (`sccache`, `ccache`, `cargo`, `uv`). They read as "cache" but cost the most to
  rebuild.
- Uninstalling software. Suggest it; the user runs it.

`cargo clean` in a project's own `target/` directory is different from the caches above: it removes
regenerable build output of one checkout and leaves the sources untouched.

## Pitfalls seen on a build host

- **`docker system df` fails** with `GetFileAttributesEx ... windowsfilter ... The system cannot
  find the file specified` when a build-cache entry points at a missing layer directory. The
  report prints the error instead of hiding it. The cure is the store-GC path above, not a
  manual delete under `ProgramData\docker`.
- **`vssadmin list shadowstorage` shows two numbers.** "Verwendet" is what is consumed; "Max." is
  the limit. Read the first one.
- **Snapshotter data in another namespace.** An empty `ctr -n moby snapshots ls` does not make a
  huge `io.containerd.snapshotter.v1.windows` orphaned. On a BuildKit host the `buildkit`
  namespace holds the build cache, and `buildctl du` accounts for it. List every namespace before
  you call layers orphaned. Reclaim cache through the delegated tasks or `buildctl prune`, never
  by removing the directory.
- **Measurements from a non-elevated shell undercount.** A folder that reads 9 GB in a user shell
  can hold 1,100 GB once the protected subtree is visible. Compare with an elevated run before
  drawing conclusions.

## Snapshot: one build host, 2026-12-11

Recorded to show the pattern, not as a target. Numbers come from the report above.

| Location | Size | Finding |
|---|---|---|
| `ProgramData\containerd\root\...snapshotter.v1.windows` | 873 GB | BuildKit's build cache in the `buildkit` namespace (`buildctl du`: about 812 GiB); not orphaned |
| `ProgramData\containerd\root\...content.v1.content` | 70 GB | Content blobs; not yet checked against every namespace |
| `ProgramData\docker` | 125 GB | Live Docker store, holds the two surviving images |
| `ProgramData\Docker.bak-20260821-171434` | 17,8 GB | Dead husk from an earlier Docker store, allowlisted by `Clear-DiskSpace.ps1` |
| `Users\jonas\AppData\Local\rancher-desktop\distro-data\ext4.vhdx` | 392 GB | Rancher Desktop is retired for wslc; goes with its uninstall |
| `Users\jonas\AppData\Local\wslc\sessions\*\storage.vhdx` | 73 GB | Unclear whether still used; check before touching |
| `Windows\Panther` | 47,7 GB | Setup logs; user decision |
| `Windows\LiveKernelReports` | 21,4 GB | Kernel crash reports; user decision |
| `Windows\WinSxS` | 20,7 GB (8,2 GB reclaimable, 12,4 GB backups) | `Dism /StartComponentCleanup`, run by the user |
| Shadow copies | 7,8 GB used, 37,2 GB limit | Limit is adjustable |

Lesson from this run: the largest single item was invisible until the report ran elevated, and
the sum of the visible folders explained about half of the used space. Measure elevated before
deciding anything. The delegated preview now reads that item without elevation.

## Related

- [windows-host-setup.md § Host disk reclaim](windows-host-setup.md#host-disk-reclaim): the rules
  for the sanctioned reclaim script and the protected roots.
- [automatic-reclaim.md](automatic-reclaim.md): the automatic reclaim from WSL, its Windows step
  and its dry run.
- [windows-script-reference.md](windows-script-reference.md): the per-script reference.
