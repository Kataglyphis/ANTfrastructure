# Container images on a disk of their own

On a Windows host, `ext4.vhdx` of the WSL distro collects pieces with every image that is loaded and removed, until
[writes fail](wsl-disk-repair.md#writes-fail-while-c-has-room). A second vhdx for `~/.local/share/containerd` keeps
that churn away from the distro's own disk. BuildKit's cache, the compiler caches and the checkouts stay on the main disk.

## Set it up

1. On Windows, create the file. It needs no elevation and grows only as images arrive:

   ```powershell
   pwsh -File windows\scripts\host\New-WslImageDisk.ps1          # report: path, size, free room
   pwsh -File windows\scripts\host\New-WslImageDisk.ps1 -Apply   # -Path and -SizeGB change the defaults
   ```

2. In the distro, stop the engine, hook the disk up with the command the script printed, and start the engine:

   ```bash
   systemctl --user stop buildkit containerd
   sudo bash linux/host-config/image-disk.sh install --vhdx 'C:\...\images.vhdx' --size-gb 220
   systemctl --user daemon-reload && systemctl --user start containerd buildkit
   ```

Images from before stay on the main disk, hidden below the mount. Remove the ones you no longer need before step 2.

## Make it larger

The images stay where they are. WSL must stop once, so ask everyone who runs something in it first.

1. In the distro, `systemctl --user stop buildkit containerd`. On Windows, stop WSL and enlarge the file:

   ```powershell
   pwsh -File windows\scripts\host\New-WslImageDisk.ps1 -Grow -SizeGB 350          # report
   wsl --shutdown
   pwsh -File windows\scripts\host\New-WslImageDisk.ps1 -Grow -SizeGB 350 -Apply
   ```

2. Start the distro and let the file system fill the new room, with containerd running or not:

   ```bash
   sudo bash linux/host-config/image-disk.sh grow
   ```

While WSL holds the disk, the first script changes nothing. The disk cannot be made smaller again.

## What happens at every start

WSL forgets an attached vhdx when it stops. `image-disk.service` asks Windows for it again and mounts it. containerd
waits for the mount and fails without it, because it would otherwise fill the main disk unseen.

| Question | Command |
|---|---|
| Is it mounted, and how full is it? | `/usr/local/sbin/image-disk status` |
| Why is it missing? | `systemctl status image-disk` |
| Attach it by hand | `sudo systemctl restart image-disk` |
| Go back to the main disk | `sudo systemctl disable image-disk`, then `wsl --shutdown` |

## What to know

- **Only a blank disk is formatted.** The script looks for the one disk of exactly `--size-gb` and refuses a disk with
  data, a mounted one, or two of that size. A disk it formatted before is recognized by its label `ant-images`.
- **The file never shrinks by itself.** The mount has no `discard`, since each freed hole would add pieces. To give the
  room back, stop the engine and WSL, delete the file and set it up again; the images come from the registry.
- **Keep the drive's room in mind.** The file may grow to its full size, whatever the drive has left.
- **It has a floor of its own.** The [reclaim](automatic-reclaim.md#the-disks-it-watches) measures this disk and reports it.
- **After a change to the script, run `install` again.** The unit runs a copy in `/usr/local/sbin`.
