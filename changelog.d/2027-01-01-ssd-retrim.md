# 2027-01-01 — The SSD learns its free blocks between two builds

- `Update-SsdTrim.ps1` reports all free blocks of the system drive to the SSD again. Windows' weekly task does that after
  its defrag, and every one since 24 December was cancelled before that point. The task is installed once as administrator;
  starting it needs no elevation ([how](../docs/wsl-disk-repair.md#the-ssd-gets-slow-after-many-builds)).
