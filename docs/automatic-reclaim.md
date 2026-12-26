# Automatic reclaim: work clones and the Windows drive

Part of [Linux host setup § B7a](linux-host-setup.md#b7a-automatic-reclaim), which owns the
reclaim script, its build check and the steps that free the WSL or Linux disk. This page owns
its other steps: finished work clones, leftovers of test runs, and the Windows drive of a WSL
host. They run inside the distro.

```bash
bash linux/host-config/reclaim-build-space.sh --dry-run --work-clones --windows    # what it would remove
bash linux/host-config/reclaim-build-space.sh --work-clones --windows --always --dry-run   # past every floor
```

`--dry-run` reads only. It deletes nothing, writes no transcript, and asks
`Clear-DiskSpace.ps1` for its report instead of `-Apply`.

## Work clones

`work_clones` runs with `--work-clones`, at any free space. A work clone is a git
clone an agent made for one task, such as `~/.cache/<wave>/<clone>`. The
candidates are the folders directly inside each `--clone-root=DIR` (repeatable).
Without one, each folder in `~/.cache` is a root. A clone goes only when all of
these hold:

- its branch is merged into origin's default branch, or deleted on origin;
- nothing is uncommitted, untracked, stashed or unpushed, in submodules too;
- nothing in it was written for 3 days (`--clone-age-days`), by its newest file;
- no process has its working directory or an open file inside it;
- no running container mounts it, or a folder that holds it.

Origin is asked with `git ls-remote`. When the default branch's tip is not in
the clone, the fetch goes into a temporary object store, so the clone's refs,
objects and `FETCH_HEAD` stay as they were. Both stop after
`--clone-fetch-timeout` seconds (60), never prompt, and a failure keeps the
clone. The volumes `<name>-sccache` and `<name>-build`, named as
`run-in-ci-image.sh` names them from the clone's folder, go with it. Another
checkout whose folder maps to the same name, or a running container that
mounts one, keeps them. `~/GitHub` is never touched: not as a root, and not
through a symlink. An origin that wants a password or an unlocked key cannot
answer, so its clones stay. A linked worktree is left to `git worktree`. Each kept clone
is logged with its reason, each removed one with its size and why.

## Leftovers

`leftovers` runs with `--leftovers`, at any free space. It removes what a test run leaves behind:

- a container that ended, or was created and never started, more than 24 hours ago (`--leftover-age-hours`).
  A compose service and a container with a restart policy stay, and so do all volumes.
- the `consumers` checkouts of an image acceptance, once nothing in them was written for that time and
  nothing uses them. The receipt and the logs stay. The runs are in this checkout's `logs/image-acceptance`,
  or in each `--acceptance-root=DIR`.

The daily timer does not pass `--leftovers`, because a stopped container may still be wanted for reading.

## An agent reclaims the space itself

The owner does not want delete commands to copy and paste. An agent that needs space does this:

1. Preview, and read every line that says `would remove`:

   ```bash
   bash linux/host-config/reclaim-build-space.sh --leftovers --dry-run
   ```

2. Run the same command without `--dry-run`. Below the floor of 300 GB (`--min-free-gb=N`) the steps of
   [§ B7a](linux-host-setup.md#b7a-automatic-reclaim) run too, and they remove images and build layers.
3. Report what went and what is free now, on the Windows drive as well: `df -h / /mnt/c`.

A shorter `--leftover-age-hours` needs the owner's word: it can reach the containers of another session.
Any other prune, image, container or volume removal is a question to the owner first.

From Windows, start it with `wsl.exe -d <distro> --cd <checkout> --exec bash ...`. A rootless nerdctl needs
`~/.local/bin` on `PATH`.

### Allow it on a new host

Claude Code's auto mode denies every prune by default. The permission belongs in the owner's user settings
(`~/.claude/settings.json`), not in this repository, so each host needs it once. Keep `$defaults` in
`autoMode.allow` and add one entry that names this script and nothing else:

```text
Reclaiming local build storage through the ANTfrastructure repository's tracked script
linux/host-config/reclaim-build-space.sh (all its options, --leftovers included) is owner-authorized without
asking each time: it stops beside a running build and keeps compile caches, running containers, services and
receipts. This allows no other prune, rmi, container or volume removal.
```

Write it as one JSON string. Leave the deny rules and any delete hook as they are. The stores of the Windows
engines have [their own entry](windows-stevedore-and-docker.md#one-time-setup-on-each-host).

## Rust build trees on a short drive

While the Windows drive is below its floor (`--windows-min-free-gb`, 100), a cargo target folder in a
build volume goes once nothing in it was written for 6 hours (`--rust-tree-age-hours`), not 3 days.
A picture or a log in its top two levels keeps it. So does a container that mounts the volume, and a
running build skips the run: one long build can still fill the drive.

The daily run does this with `--windows`. `reclaim-rust-trees.timer` does only this, each hour, with
`--rust-trees-only`. Enable it like the daily timer.

## The Windows drive

The Windows step runs with `--windows`, after the WSL steps. It has its own floor,
drive and build check, so a Linux container does not stop it:

- It acts only when the drive (`--windows-drive`, default `/mnt/c`) has less
  than `--windows-min-free-gb` free (100). No drive there means no WSL host, and
  the step is skipped.
- It never runs beside a Windows build. A `docker.exe`, `nerdctl.exe`,
  `buildctl.exe` or `buildkitd.exe` process, or any running Windows container
  such as the C++ consumers' persistent build container, skips it. So does a
  `tasklist.exe` that cannot answer.
- It never compacts the WSL disk and never stops WSL: `Compact-WslDisk.ps1` and
  `wsl --shutdown` end every session in the distro.

Then it works cheapest to rebuild first, and measures the drive again after each:

1. `Clear-DiskSpace.ps1 -UserScopeOnly`, through `pwsh.exe`: user temp older than
   7 days, and the build trees (`build-clangcl-*`, or each
   `--windows-build-leaf=PATTERN`) of every `--windows-build-root=DIR`, a Windows
   checkout given by its WSL path. A build tree goes when nothing in it was
   written for `--build-tree-age-days`. Each `--windows-scratch-root=DIR` adds
   finished agent scratch
   ([windows-disk-usage.md § Procedure](windows-disk-usage.md#procedure), step 5).
   It needs no elevation.
2. When `docker.exe` is installed and its engine runs Windows containers:
   dangling images and build cache (`docker.exe image prune -f`,
   `docker.exe builder prune -f`).
3. Then images that no container uses (`docker.exe image prune -a -f`). The
   persistent build container keeps its image.

A systemd unit's `PATH` holds no Windows folders, so the step looks for the tools
where Windows installs them. Without `docker.exe` or a Windows engine it logs that
and skips the images. Its log lines also go to a transcript,
`reclaim-windows-space-<time>.log`, in `--windows-log-dir`. By default that is the
`claude-logs` folder in the Windows profile, where the owner reads script output.

## Exit codes and defaults

Exit code 3 also means the Windows drive is still below its floor after every
Windows step. `disk-hogs.sh` finds what is left in the distro, and
[`windows-disk-usage.md`](windows-disk-usage.md) finds it on Windows.

The timer passes `--work-clones --windows`. To change a default, edit `ExecStart`
in `linux/host-config/reclaim-build-space.service` and install it again, as
[§ B7a](linux-host-setup.md#b7a-automatic-reclaim) shows. A Windows checkout's
build trees need its root, for example
`--windows-build-root=/mnt/c/Users/<user>/GitHub/<checkout>`. On a new host, run
the dry run above once before you enable the timer. The chain preflight passes
neither flag.
