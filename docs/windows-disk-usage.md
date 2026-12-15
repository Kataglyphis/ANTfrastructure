# Windows: where the disk space goes

Part of [Windows host setup](windows-host-setup.md). Read this when a Windows build host's system
drive runs low, before anything is deleted. The procedure is the same on every PC; the numbers in
the last section are one machine's snapshot and only illustrate the pattern.

On a WSL host, the distro's daily reclaim watches C: and runs the unelevated part of
`Clear-DiskSpace.ps1` below 100 GB free
([linux-host-setup.md § B7a](linux-host-setup.md#b7a-automatic-reclaim)). The procedure below
is for what it leaves.

## Procedure

1. **Measure first, read-only.** Run the report as Administrator. It deletes nothing:

   ```powershell
   pwsh -File windows\scripts\diagnostics\Get-DiskUsageReport.ps1 -OutFile $env:USERPROFILE\Desktop\disk-usage.txt
   ```

   Add `-SkipDism` for a quick run; the WinSxS analysis alone can take 15 to 30 minutes.
   Without Administrator rights, `ProgramData`, `System Volume Information` and WinSxS stay
   invisible, and the report says so. A large gap between "belegt" and the folders it lists is
   the signal to elevate, not to guess.

2. **Find the owner of the bytes.** Work down the tree in this order, because the big
   consumers are almost always container and virtual-disk stores, not user files:
   - `C:\ProgramData\containerd\root\io.containerd.snapshotter.v1.windows`
   - `C:\ProgramData\docker`
   - VHDX files under `AppData\Local\wsl`, `wslc`, `rancher-desktop`
   - `AppData\Local` and the user profile
   - `C:\Windows` (`Panther`, `LiveKernelReports`, WinSxS)

3. **Ask the daemon first.** Daemon levers reclaim space through the store's own bookkeeping,
   which stays consistent. Use them before any filesystem delete:
   `docker image prune`, `buildctl prune --free-storage`, and the store-GC sequence in
   [windows-build-lanes.md § Store GC](windows-build-lanes.md#store-gc).

4. **Reclaim only through the sanctioned script.** `windows/scripts/host/Clear-DiskSpace.ps1`
   is allow-listed and dry by default (`-Apply` deletes). It is the only filesystem reclaim path.
   Read its header first. Its allowlist covers dead `*.bak-<stamp>` store husks (for example
   `Docker.bak-*`), rotated host-tool logs, and age-gated temp files. `-UserScopeOnly` keeps to
   what needs no elevation: user temp, this checkout's scratch, and the stale build trees of each
   `-BuildTreeRoot` checkout (`-BuildTreeLeaf`, default `build-clangcl-*`; aged by the newest file,
   `-BuildTreeOlderThanDays`, default 3). `-File` binds a list as one string, so several roots or
   leaves are joined with `;`.

5. **Compact virtual disks after freeing space.** A VHDX keeps the space it once used. Shrink it
   with `windows/scripts/host/Optimize-HostVhdx.ps1` (Administrator, WSL and Docker stopped).
   A WSL distro's disk takes `Compact-WslDisk.ps1` once, and stays sparse from then on
   ([§ Getting disk space back from WSL](rancher-desktop-linux-containers.md#getting-disk-space-back-from-wsl)).
   Deleting files inside a running distro does not give the bytes back to C:.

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
- **Snapshotter data without metadata.** If `ctr -n moby snapshots ls` is empty but
  `io.containerd.snapshotter.v1.windows` is huge, the layers are orphaned. Reclaim them through the
  documented store reset, with the daemons stopped and the images that must survive pulled or
  rebuilt first. Never remove the directory by hand.
- **Measurements from a non-elevated shell undercount.** A folder that reads 9 GB in a user shell
  can hold 1,100 GB once the protected subtree is visible. Compare with an elevated run before
  drawing conclusions.

## Snapshot: one build host, 2026-12-11

Recorded to show the pattern, not as a target. Numbers come from the report above.

| Location | Size | Finding |
|---|---|---|
| `ProgramData\containerd\root\...snapshotter.v1.windows` | 873 GB | No snapshots or images registered in the `moby` namespace; orphaned layers |
| `ProgramData\containerd\root\...content.v1.content` | 70 GB | Blobs without referencing images |
| `ProgramData\docker` | 125 GB | Live Docker store, holds the two surviving images |
| `ProgramData\Docker.bak-20260821-171434` | 17,8 GB | Dead husk from an earlier Docker store, allowlisted by `Clear-DiskSpace.ps1` |
| `Users\jonas\AppData\Local\rancher-desktop\distro-data\ext4.vhdx` | 392 GB | Needs a compact after the store reset |
| `Users\jonas\AppData\Local\wslc\sessions\*\storage.vhdx` | 73 GB | Unclear whether still used; check before touching |
| `Windows\Panther` | 47,7 GB | Setup logs; user decision |
| `Windows\LiveKernelReports` | 21,4 GB | Kernel crash reports; user decision |
| `Windows\WinSxS` | 20,7 GB (8,2 GB reclaimable, 12,4 GB backups) | `Dism /StartComponentCleanup`, run by the user |
| Shadow copies | 7,8 GB used, 37,2 GB limit | Limit is adjustable |

Lesson from this run: the largest single item was invisible until the report ran elevated, and
the sum of the visible folders explained about half of the used space. Measure elevated before
deciding anything.

## Related

- [windows-host-setup.md § Host disk reclaim](windows-host-setup.md#host-disk-reclaim): the rules
  for the sanctioned reclaim script and the protected roots.
- [linux-host-setup.md § B7a](linux-host-setup.md#b7a-automatic-reclaim): the automatic reclaim
  from WSL, its Windows step and its dry run.
- [windows-script-reference.md](windows-script-reference.md): the per-script reference.
