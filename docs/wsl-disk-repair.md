# Repairing the WSL disk file

`windows/scripts/host/Repair-WslDisk.ps1` reports and repairs the `ext4.vhdx` of the default distro.
Without a switch it changes nothing.

## Writes fail while C: has room

**Symptom.** The guest's kernel log shows `I/O error, dev sdd` and `potential data loss`. A build may
report `invalid character '\x00'` for a file it just wrote. Windows logs event 161 for `ext4.vhdx` in
`Microsoft-Windows-Ntfs/Operational`.

**Cause.** NTFS keeps a list of a file's pieces, and that list holds 256 KB at most. A sparse vhdx gets
new pieces with every build and every reclaim. The list fills up before the pieces run out, because its
records are only partly used. A full list also stops `defrag`, which then runs on without moving anything.

**Fix.** Compact the list. That takes seconds, needs no elevation and moves no data:

```powershell
pwsh -File windows\scripts\host\Repair-WslDisk.ps1            # how full the list is, and the verdict
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -Compact
```

One long image build can fill the list from 72 % to 97 %. Run the watch beside every build. It
compacts from 75 % on and ends by itself once nothing has run in WSL for some minutes:

```powershell
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -Watch
```

If the list stays above 75 %, join pieces too. Install the task once from an elevated PowerShell 7. It
can only run `defrag` on this one file:

```powershell
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -Install   # once, elevated
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -Apply     # stops WSL, defragments for -BudgetMinutes
```

`-Apply` refuses while a build or an image transfer runs in WSL. It compacts the list as it goes.
Do not clear the sparse flag instead: that writes into every hole and needs new pieces itself.

To keep the images' churn off this disk for good, give them [a disk of their own](wsl-image-disk.md).

A big free area in the distro does not help. The distro mounts `/` with `discard`, so WSL hands freed blocks
back to Windows. The next write needs new room, in pieces of 1 MB. Unpacking 31 GB of image layers took the
list from 81 % to 97 % in twelve minutes. Plan about half a percent for each GB written.

Compacting has a floor: with 1.3 million pieces the list stays at 85 % right after it. Defragment then,
before the next image build. A nearly full C: makes it worse, because new data lands in small gaps.
Deleting an image needs room in the list as well: one delete took it from 91 % to 100 %.
Do not pause a build to gain time. BuildKit cancels a build whose client stays silent for minutes.

## A compaction hangs: error 809

**Symptom.** `fsutil file optimizeMetadata` answers with error 809, a compaction is already running, for
hours. `queryOptimizeMetadata` counts one active compaction, and the list stays at 100 %.

**Cause.** Unknown. Only this one file is affected; other files compact at once. It was seen after a script
ended `fsutil` by a timeout on a full list, so never put a timeout on it.

Stopping WSL and closing the file did not end it. A restart of Windows should, but that is not tested.

**Fix without a restart.** Rewrite the most scattered parts of the disk. It needs no elevation:

```powershell
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -Rewrite    # stops WSL; -TargetPercent 50, -BudgetMinutes 120
```

The script takes 10 GB of the file at a time. It copies that region and proves the copy, frees the region in
one piece, writes it back in one go and reads it again. NTFS drops the list records of a region that is freed
in one piece. A few regions hold most of the records, so the script starts with those.

- **After a crash, run `-Rewrite` again.** It goes on from the copy beside the disk. Until then the file is
  called `ext4.vhdx.rewriting`, so WSL cannot start on a half written disk. Never rename it by hand.
- **It needs room on the drive** for one region and 5 GB more.
- **Join the free room of the drive first.** When it is scattered, the regions come back in as many pieces and the list rises
  again. Measure it, and run `defrag C: /X` from an elevated shell if 10 GB lie in thousands of pieces:

  ```powershell
  fsutil file createnew C:\probe.bin 10737418240; (fsutil file queryextents C:\probe.bin).Count; del C:\probe.bin
  ```

  `defrag` makes several passes over hours. Stop it once 100 GB lie in a few thousand pieces.
- **Other ways do not shorten the list.** `-Apply` joins pieces, but the list keeps its length. So does
  removing images, because their files lie between others.

## WSL does not start: ERROR_FILE_CORRUPT

**Symptom.** `Wsl/Service/CreateInstance/MountDisk/HCS/ERROR_FILE_CORRUPT`, often after failed writes.

**Cause.** Two entries of the vhdx block table name the same place in the file, and at least one of
them belongs to a block the guest had freed. Windows refuses such a table, although no data is lost.

**Fix.** Stop WSL, then clear the freed entries. The old table is saved first:

```powershell
wsl --shutdown
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -FixTable -BackupPath D:\vhdx-table.bin
```

The script never changes an entry of a block with data. It refuses when two such blocks share a place,
or when the vhdx was not closed cleanly. To undo it, write the saved bytes back to the start of the file.
Afterwards run `sudo fstrim -v /` in the distro.

## C: loses tens of GB during a build and gets them back

**Symptom.** C: loses 20 GB and more within minutes, no disk file grows, and Windows programs run out of memory.

**Cause.** Linux fills the VM's memory with file cache, and Windows grows `pagefile.sys` to make room.

**Fix.** Drop the cache in the distro. It costs only a second read, and C: has its room back within minutes:

```bash
free -g; echo 1 | sudo tee /proc/sys/vm/drop_caches
```

## No `wsl` call returns

**Symptom.** Every `wsl.exe` call blocks, `wsl --list` and `wsl --shutdown` too.

**Cause.** The service `WSLService` hangs. It was seen after dozens of `wsl.exe` calls piled up while WSL
was down. On Windows the unit suites make such calls: Python starts `bash`, and Windows finds WSL's
`bash.exe` in `System32` first. So never push or run the suites while WSL is stopped or its disk is repaired.

**Fix without a restart of Windows.** Restart that one service. Install the task once from an elevated
PowerShell 7. It can only end and start `WSLService`:

```powershell
pwsh -File windows\scripts\host\Restart-WslService.ps1 -Install   # once, elevated
pwsh -File windows\scripts\host\Restart-WslService.ps1 -Apply     # no elevation
```

`-Apply` restarts nothing while WSL answers. After a restart, attach extra disks again and look for errors:
`cat /sys/fs/ext4/*/errors_count` must print only zeros.
