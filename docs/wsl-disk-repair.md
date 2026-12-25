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

Compacting has a floor: with 1.3 million pieces the list stays at 85 % right after it. Defragment then,
before the next image build. A nearly full C: makes it worse, because new data lands in small gaps.
Deleting an image needs room in the list as well: one delete took it from 91 % to 100 %.
Do not pause a build to gain time. BuildKit cancels a build whose client stays silent for minutes.

## A compaction hangs: error 809

**Symptom.** `fsutil file optimizeMetadata` answers with error 809, a compaction is already running, for
hours. `queryOptimizeMetadata` counts one active compaction, and the list stays at 100 %.

**Cause.** Unknown. Only this one file is affected; other files compact at once. It was seen after a script
ended `fsutil` by a timeout on a full list, so never put a timeout on it.

**Fix.** Run `-Apply`. Defrag does not need the compaction to end, and the script goes on without it. That
joins pieces, but the list keeps its length. Freeing one large area inside WSL shortens it: delete big
files that lie together, such as an unused image, not many small ones. Removing two images of 147 GB
together took a full list to 57 %, while Windows still counted the old compaction as running.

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
