# The WSL disk file is in too many pieces

**Symptom.** Writes in the distro fail while C: still has room. The guest's kernel log shows
`I/O error, dev sdd` and `potential data loss`. A build may report `invalid character '\x00'` for a
file it just wrote. Windows logs event 161 for `ext4.vhdx` in `Microsoft-Windows-Ntfs/Operational`.

**Cause.** NTFS keeps a list of a file's pieces, and that list has a size limit. A sparse vhdx gets
new pieces with every build and every reclaim. One host hit the limit at about 1.27 million.

**Fix.** Install the repair once from an elevated PowerShell 7. It registers a SYSTEM task that can
only run `defrag` on this one file. After that no step needs elevation:

```powershell
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -Install   # once, elevated
pwsh -File windows\scripts\host\Repair-WslDisk.ps1            # pieces and verdict, changes nothing
pwsh -File windows\scripts\host\Repair-WslDisk.ps1 -Apply     # stops WSL, defragments, counts again
```

`-Apply` refuses while a build or an image transfer runs in WSL. Keep WSL closed until it ends.
Do not clear the sparse flag instead: that writes into every hole and needs new pieces itself.
