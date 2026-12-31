# Free disk space: one command per host

Every session and every host frees disk space with the same command. It reports first, deletes only what is
finished, and says what stayed and why.

| Host | Report | Free the space |
|---|---|---|
| Windows, with its WSL | `pwsh -File windows/scripts/host/Free-BuildDiskSpace.ps1` | the same with `-Apply` |
| Linux, or inside WSL | `bash linux/host-config/reclaim-build-space.sh --agent --dry-run` | the same without `--dry-run` |

Run it from a hub checkout; a consumer has one in `third_party/ANTfrastructure`. Neither needs elevation, and either
one covers both sides of a Windows host.

1. Run the report and read what would go.
2. Run it again to free the space. Exit code 0 means every disk has its floor. `RESULT` names the free room
   before and after, and the lines above it what went and what stayed.
3. Still short? Ask the owner. Any other delete, prune or volume removal is the owner's too, and so is an option that
   lowers an age. Only [finished containers](#stopped-containers) and [unused images](#unused-images) are yours to
   remove. Never hand the owner delete commands to paste.

A line that starts with `NOTE` or `MISSING` names a part this host lacks ([on a new host](#on-a-new-host)). On Windows,
`NOT DONE` names a part that did not finish.

## What goes, and what always stays

| What | Goes when | Side |
|---|---|---|
| Work clones in `~/.cache` | merged and unwritten for 3 days ([rules](#work-clones)) | Linux |
| Stopped containers | ended 24 hours ago ([rules](#stopped-containers)) | Linux |
| Checkouts of an image acceptance | unwritten for 24 hours; the receipt stays | Linux |
| Build trees in a `*-build` volume | unwritten for 3 days | Linux |
| Agent folders in a hub checkout's ignored `logs` | unwritten for 14 days ([rules](#old-agent-logs)) | both |
| Agent folders in `_agents` beside the checkouts | unwritten for 7 days, git work finished | Windows |
| Scratch folders of ended Claude sessions in temp | unwritten for 7 days, git work finished | Windows |
| WSL crash dumps in temp | one day old | Windows |
| Other temp files | unwritten for 7 days | Windows |
| Images, build layers and cache exports | only below a disk's floor, through the [existing ladder](linux-host-setup.md#b7a-automatic-reclaim) | Linux |
| wslc and Stevedore storage | as their own [maintenance](linux-containers-on-windows.md) [tasks](windows-stevedore-and-docker.md) decide | Windows |

Git work is finished when every checkout in the folder, submodules included, is clean, has no stash and no commit that
is on no remote, and has no linked worktree outside the folder. A folder that was copied or unpacked counts as written
on that day, whatever its files say.

These always stay: compile caches and named volumes, whatever a running session, program or container uses,
unfinished git work, a bare repository, a git bundle, a patch on top of an agent folder, a folder with a link in it, and
anything the script cannot read. When git fails, the folder stays; on Linux a git call that hangs fails after 10
minutes. Neither command touches a network drive, a share, or a second or removable disk, not even through a link or a
mount. To keep one container, start it with `--label kataglyphis.keep=why`.

## On a new host

Four steps, once per host, as your own user and without elevation.

1. Get a hub checkout that stays, and run every command below in it. Linux needs Git and Python 3. Windows needs
   [Git](windows-host-setup.md#b1-git-for-windows--clone), [PowerShell 7](windows-host-setup.md#b2-powershell-7-pwsh)
   and [Python](windows-host-setup.md#b4-python-for-preflightsync--dodge-the-windows-store-stub).

   ```bash
   git clone https://github.com/Kataglyphis/ANTfrastructure.git
   cd ANTfrastructure
   ```

2. Start the daily run. On Windows:

   ```pwsh
   pwsh -File windows/scripts/host/Install-Wslc.ps1
   ```

   This also sets up [Linux containers](windows-host-setup.md#b8-linux-containers-wsl-containers-wslc). A host that needs
   none runs `Install-DiskSpaceTask.ps1` from the same folder instead: `-ReportOnly` shows what it would do, and
   `-Unregister` takes the task off. The task handles only files, from a copy that the installer refreshes.

   On Linux, and in the WSL of a Windows host, the first command writes the units, and the second starts their timers:

   ```bash
   bash linux/host-config/apply-host-config.sh --reclaim-only
   systemctl --user daemon-reload && systemctl --user enable --now reclaim-build-space.timer reclaim-rust-trees.timer
   ```

3. Let agents free space. Claude Code's auto mode denies every prune until the owner allows it. The owner runs this in
   a terminal of their own; an agent never runs it for itself.

   | Host | Command | Only show the change |
   |---|---|---|
   | Windows | `pwsh -File windows/scripts/host/Grant-ReclaimPermission.ps1` | `-ReportOnly` |
   | Linux, or inside WSL | `python3 shared/python/grant_reclaim_permission.py` | `--dry-run` |

   It adds [one text](../shared/contracts/reclaim-permission.json) to `autoMode.allow` in `~/.claude/settings.json`,
   replaces an older version of it, and keeps a copy of the old file. Windows and WSL have settings of their own, so run
   it on each side where Claude Code runs. Leave the deny rules and any delete hook as they are.

4. Check. Each check names what is missing, with the command that adds it. The other lines of the Windows check are about
   image builds.

   | Host | Command | Complete when it prints |
   |---|---|---|
   | Windows | `pwsh -File windows/scripts/host/Test-HostSetup.ps1` | `[PASS] the daily disk reclaim is set up` |
   | Linux, or inside WSL | `bash linux/host-config/verify-host-config.sh --reclaim` | nothing |

## The disks it watches

The Linux command measures the disk that holds the build cache, the image store in `~/.local/share/containerd` when
[that is a disk of its own](wsl-image-disk.md), and the Windows drive. A disk below its floor gets the cache steps:

| Disk | Floor | Option |
|---|---|---|
| Main disk | 300 GB, at most 30 % of its size | `--min-free-gb` |
| Image store | 20 % of its size, at most 300 GB | `--image-store-min-free-gb` |
| Windows drive | 100 GB | `--windows-min-free-gb` |

With a store of its own, the image steps follow that disk and all others the main one. Exit code 3 means a disk is
still short. `disk-hogs.sh` then shows what fills the distro, and [windows-disk-usage.md](windows-disk-usage.md) what
fills the drive.

## Beside running work

A build, push or pull stops the whole Linux run. A running container, or the `nerdctl run` that belongs to one, stops
only the floor-driven steps; whatever its arguments or mounts name is in use. A sign the check does not know counts as
a build. A dry run reports even then, and says that a real run would touch nothing. A second run beside the first does
nothing either, and still names a short disk.

Without nerdctl, docker or podman names the mounts. Without any engine the folder steps run as long as no container
process does, and the image, volume and container steps are skipped.

On Windows a running `docker.exe`, `nerdctl.exe` or `buildctl.exe` stops the file part, and the report says so. A
folder is renamed before it is deleted. Windows refuses that while a file inside is open, so a folder in use stays whole.
Windows does not see a program in WSL that works in a folder, nor a Linux container that mounts it. So the script asks
each running distribution first, and keeps agent folders and session scratch while any wslc container runs.

## Work clones

A work clone is a git clone an agent made for one task, such as `~/.cache/<wave>/<clone>`. The candidates are the
folders directly inside each `--clone-root=DIR`, or inside each folder of `~/.cache`. A clone goes only when all of
these hold:

- its branch is merged into origin's default branch, or deleted on origin;
- its git work is finished, and the clone is no link and on the disk of the home folder;
- nothing in it was written for 3 days (`--clone-age-days`), by its newest file;
- no process works in it, and no running container mounts it.

Origin is asked with `git ls-remote`, and a missing tip is fetched into a temporary object store, so the clone stays
as it was. Both stop after `--clone-fetch-timeout` seconds (60), never prompt, and a failure keeps the clone. The
volumes `<name>-sccache` and `<name>-build` of `run-in-ci-image.sh` go with it, unless another checkout or a running
container uses them. `~/GitHub` is never touched, and a linked worktree is left to `git worktree`.

## Stopped containers

The daily run on Linux removes them:

- A container that ended, or never started, goes after 24 hours (`--leftover-age-hours`). All volumes stay.
- After a WSL restart nerdctl no longer knows when a container ended. It then stays for 72 hours after the last thing
  it wrote.
- A compose service, a restart policy or the label `kataglyphis.keep` keeps it.

An agent need not wait for that. It removes a container itself, with the `rm` of `docker`, `nerdctl` or `wslc`, when all
of these hold:

- it is the agent's own, or the session that made it says that nothing in it is needed;
- it does not run;
- the command gives its exact name, without `-f` and without `-v`, so its volumes stay.

Run that plain command directly. The [delete guard](windows-host-setup.md#host-disk-reclaim) refuses a script text that
holds a delete and also names a path in the user profile.

## Unused images

An agent removes an image itself, with the `rmi` of `docker`, `nerdctl` or `wslc`, when all of these hold:

- it is the agent's own, or a registry still has it: `docker manifest inspect <name>:<tag>` answers;
- no container uses it, running or not: `ps -a` does not name it;
- no running session needs it. Ask the sessions that build or test images first;
- the command gives its exact name and tag, without `-f`.

The room comes back on the disk of the image store, and only for layers that no other image and no build cache holds.
During a build of the image chain the stricter
[lever order](linux-host-setup.md#b7-reclaiming-disk-without-losing-the-compile-caches) counts.

## Old agent logs

A session leaves clones, test packages and logs in the hub checkout's git-ignored `logs` folder. A folder there goes
when nothing in it was written for 14 days, its git work is finished, it holds no link, bundle or patch, nothing works in
it, and no Markdown file or page in `docs` names it, on any branch. So a backlog row keeps its proof by naming the folder.
That does not hold for a folder in `_agents`. Loose files stay: they are receipts and settings. So does everything beside a checkout that git cannot search in full, such
as a partial clone.

## On Windows

`Clear-DiskSpace.ps1 -UserScopeOnly -AgentWork` does the file part. It finds the checkouts around its own one, in
`GitHub` on the system drive and in the profile's `GitHub` folder; `-FamilyFolder` replaces that. A session counts as
running while the process in its record under `~/.claude/sessions` lives. When that list cannot be read, all scratch
stays.

From WSL, `--windows` runs the same script when the drive is below its floor, and `--agent` runs it at any free room.
Below the floor it also removes, through `docker.exe`, unused Windows images and build cache. On a host with
Stevedore it leaves those to the delegated tasks. `--windows-build-root=DIR` adds the build trees of a Windows
checkout. The lines also go to `reclaim-windows-space-<time>.log` in the profile's `claude-logs`. The run never compacts
the WSL disk and never stops WSL.

## Rust build trees on a short drive

While the Windows drive is below its floor, a cargo target folder in a build volume goes once nothing in it was
written for 6 hours (`--rust-tree-age-hours`). A picture or a log in its top two levels keeps it.
`reclaim-rust-trees.timer` does only this, each hour, with `--rust-trees-only`.
