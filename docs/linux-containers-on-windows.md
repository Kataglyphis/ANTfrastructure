# Linux containers on Windows: WSL containers (`wslc`)

**On a Windows host, Linux containers run in WSL containers (`wslc.exe`).** That runs the Linux CI
image on the dev box, so a CI failure is reproduced locally instead of guessed at.

A Linux host runs the same image with rootless `nerdctl` from the nerdctl-full bundle:
[`linux-host-setup.md` § B3b](linux-host-setup.md#b3b-install-or-upgrade-nerdctl-full). Windows
containers still go through Stevedore: [`windows-builds.md`](windows-builds.md). The engines
coexist, with different images for different jobs.

## Install

`wslc.exe` ships with WSL 3.0 and later and needs no admin. One script sets up a host
([`windows-host-setup.md` § B8](windows-host-setup.md#b8-linux-containers-wsl-containers-wslc)):

```pwsh
pwsh -File windows\scripts\host\Install-Wslc.ps1            # add -PullImage for the CI image
wslc run --rm alpine:3.20 uname -a                            # by hand: Linux ... x86_64 Linux
```

Each session is its own utility VM, so wslc leaves Stevedore's Windows containers and your WSL
distros alone.

## Which tool drives which engine

- `run-in-ci-image.sh` picks `wslc.exe` by itself from Git Bash when no `--engine` is given
  ([the option](shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image)).
  From a WSL distro it takes the distro's own `nerdctl`, then `docker`, whichever answers
  `info` first, and `wslc.exe` only when neither does. The distro's engine mounts a checkout on
  its ext4 disk, which wslc cannot, and passes the sccache S3 key file, so a local run keeps both
  cache levels. An explicit `--engine` always wins.
- `Invoke-InLinuxContainerBuild -Engine wslc` (`WindowsBuildSweep.Common`) is
  [the PowerShell runner](#the-powershell-runner).
- `Resolve-NerdctlExe` (`WindowsContainerBuild.Reuse`) finds a Linux `nerdctl` for a Linux host:
  `-Override`, `NERDCTL_EXE`, then `PATH`. It skips `Stevedore\bin\nerdctl.exe`, which drives
  the Windows containerd.

`docker.exe info` on this host reports `OSType=windows`: the default docker context is the
Stevedore engine, not Linux.

### The PowerShell runner

`Invoke-InLinuxContainerBuild` binds the repo at `/workspace`, sets `KATAGLYPHIS_IN_CONTAINER=1` as
CI does, and leaves the exit code in `$LASTEXITCODE`. Four options need care (`Get-Help` lists all):

- `-ArgumentList` takes a program and its arguments. No shell reads them, so lanes get CI's own.
- `-Name lane -Replace` first removes a container of that name, and its own after an interrupt. Only
  for a name no other run has.
- Without `-User`, a run on a rootless Linux engine
  [is root](linux-build-basics.md#a-lane-under-a-rootless-engine-on-a-linux-host-runs-as-root).
- `-NamedVolumes` change their owner once. What root adds later stays root's. A `:ro` is refused.

## What wslc cannot run

wslc has no `--privileged`, `--platform`, `--device` or `--memory-swap`. Both drivers refuse the
first three by name before any engine call, because dropping a flag would run another container
than the one asked for. `--memory` alone already limits without swap, so the swap cap is left
out. These lanes run on a Linux host:

| Needs | Lanes |
| --- | --- |
| `--privileged` | the native lane, ObservANT's packages, `binfmt` registration (microsoft/WSL#41545) |
| `--platform` other than the host's arch | emulated arm64 and riscv64 (#41123) |
| `--device` | cameras, `/dev/dri`, `/dev/kvm` for the Android emulator (#40988) |
| `--secret-file` | the shared sccache S3 level; `run-in-ci-image.sh` does not pass it through wslc |

## The image: always `:latest`

**Use `ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest` for Linux builds, in CI and
locally.**

`:latest` is the default multi-arch manifest for `linux/amd64`, `linux/arm64` and
`linux/riscv64`. The per-arch wrappers behind it (`:latest-amd64`, `:latest-arm64`,
`:latest-riscv64`) are internal build tags, and variant manifests are `:latest-<variant>`
(`nvidia`, `rocm`). The amd64 and arm64 wrappers carry Hailo, so there is no Hailo tag.
`:latest-cross` is retired; move any lane still naming it to `:latest`.

`.github/workflows/python-ci-linux.yml` runs its containerized steps in `:latest` on the x64 and
arm64 runners (`CONTAINER_IMAGE` in the job's `env`). **Keep local runs on the same tag**, or
reproducing a CI failure locally proves nothing. `:latest` is not pinned by digest, so it still
floats.

## Reproducing a CI step locally

The Linux workflow mounts the repository at `/workspace` and runs the scripts in
`scripts/linux/`. The same shape works locally:

```bash
bash third_party/ANTfrastructure/linux/scripts/run-in-ci-image.sh . -- \
  bash ./scripts/linux/cmake-configure-build.sh --preset linux-debug-clang --build-dir /tmp/build
```

- **The image is large.** The first pull moves several GB, and the store keeps a ~30 GB copy on
  `C:`. `wslc settings` opens the settings file; its `session.storagePath` moves the store.
- **Build outputs land in the mounted tree.** Keep the Linux build directory apart from the
  Windows ones (`build-linux`, `build-asan-clang`), or the two toolchains fight over one CMake
  cache.
- **Logins live in Windows Credential Manager**: `wslc login ghcr.io`.

### An empty mount is not a missing drive

Give wslc the Windows path form, `C:\path` or `C:/path`. It shares each bind source with the
session VM itself. A path on no Windows drive, such as a `\\wsl.localhost\...` checkout, has
nothing to share, and `run-in-ci-image.sh` refuses it rather than bind an empty directory. Move
that checkout to a Windows drive. A `D:` Dev Drive bind is untested here; before blaming ReFS
for an empty mount, bind a directory you know has contents, such as the checkout's `docs`, and
compare.

### An image pull hangs before the first byte

`nerdctl pull` stands still, with no error and no progress, while `curl` reaches the registry. `~/.docker/config.json` in WSL
names a `credsStore`, often `wincred.exe`, and `nerdctl` waits for that Windows program. Public images need no login, so
give the pull an empty configuration:

```bash
mkdir -p ~/.cache/empty-docker-config && echo '{}' > ~/.cache/empty-docker-config/config.json
DOCKER_CONFIG=~/.cache/empty-docker-config nerdctl pull ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest
```

Leave the real file as it is: Docker on Windows may need it.

## When to reach for this

- A CI step fails and the logs are not enough.
- Something is suspected to be toolchain-specific: the Linux lane runs ASan/UBSan fuzzing that
  the Windows box does not.

Bind mounts are 2–5x faster than Rancher Desktop's 9p were, and still 25–30x slower than
container-local disk. Warm, on one checkout and image:

| Dart-only step | wslc | Rancher nerdctl |
| --- | --- | --- |
| `dart format` + `flutter test` | 23 s | 32 s |
| `flutter analyze` (whole workspace) | 146 s | 371 s |

## Persisting the cargo cache

The `:latest` image runs as uid 1001, but the crate registry and every build's target tree live
in the throwaway container, so a fresh container rebuilds every Rust dependency. Point it at a
named volume instead:

```bash
wslc volume create cargo-cache        # once
# once: a new volume is root's, and the image runs as uid 1001
MSYS_NO_PATHCONV=1 wslc run --rm --user root --entrypoint chown \
  --mount type=volume,source=cargo-cache,target=/cargo-cache \
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest -R 1001:1001 /cargo-cache

MSYS_NO_PATHCONV=1 wslc run --rm \
  --mount type=volume,source=cargo-cache,target=/cargo-cache \
  -v 'C:\path\to\repo:/workspace' -w /workspace \
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest \
  bash -c 'bash scripts/linux/cmake-configure-build.sh \
     --preset linux-debug-clang --build-dir /tmp/build --cargo-cache-dir /cargo-cache'
```

- **`--build-dir` must be container-native** (`/tmp/...`). CMake's FetchContent `file RENAME` and
  cargo's temp-file cleanup both fail on the bind-mounted tree.
- The build driver redirects `CARGO_TARGET_DIR` onto the same volume, for the same reason.
- **The family image does the chown**: one image to pull and trust.
- The long `--mount` form reads the same on every engine; the short `-v name:/path` was a silent
  bind under Windows nerdctl.
- `MSYS_NO_PATHCONV=1` stops Git Bash from rewriting the container side of `-v` and `target=`
  into a Windows path.

## Persisting the compiler cache

A fresh container starts with an empty sccache and ccache. A named volume keeps them. The hub's
runner mounts it and hands it to the image's user:

```bash
bash third_party/ANTfrastructure/linux/scripts/run-in-ci-image.sh . \
  --volume myrepo-compiler-cache:/compiler-cache \
  --env SCCACHE_DIR=/compiler-cache/sccache --env CCACHE_DIR=/compiler-cache/ccache -- \
  bash scripts/linux/cmake-configure-build.sh --preset linux-debug-clang --build-dir /tmp/build
```

- The build driver uses `SCCACHE_DIR` and `CCACHE_DIR` only when the container can write to them.
  Otherwise it logs `not writable in this image; using /tmp/...`, so check that line after the
  first run.
- `SCCACHE_CACHE_SIZE` caps the volume; pass it with `--env` when the disk is tight.
- The volume is level 0 only. The shared S3 level needs `--secret-file`, so a Linux host
  ([`sccache-standard.md`](sccache-standard.md)).
- Keep the image's sccache. Releases up to 0.18 can hand back a stale object after a module
  interface edit ([§ sccache on a C++23 modules build](windows-container-build-performance.md#sccache-on-a-c23-modules-build)).

## Emulated arm64 cannot run bubblewrap or static-PIE

This applies on a Linux host with `binfmt` registered. Under `qemu-user`, two packaging formats
fail for reasons that have nothing to do with this repository or the image:

- `bwrap: Creating new namespace failed, likely because the kernel does not support user
  namespaces`. The kernel does support them; `qemu-user` does not carry `unshare(CLONE_NEWUSER)`
  through, and flatpak-builder sandboxes every module with bubblewrap.
- `/usr/local/bin/appimagetool: cannot execute binary file: Exec format error`. The binary is
  the right architecture (`ELF aarch64, static-pie linked`); `qemu-user` cannot load static-PIE
  executables.

Real arm64 runners are unaffected, so a green CI arm64 row proves nothing about the emulated
path, and the reverse. Treat a failing flatpak or AppImage step on emulated arm64 as expected
and check for those two messages first.

## Long-running work: detached containers + tmux

Start the container detached, then use tmux inside it:

```bash
wslc run -d -it --name work -v "C:\path\to\repo:/workspace" -w /workspace \
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest
wslc exec -it work bash
tmux new -s build          # start the job, then Ctrl+B D to detach
```

Reconnect with `wslc exec -it work bash` and `tmux attach -t build`. `wslc list`, `wslc stop work`
and `wslc start work` manage it. A Linux host uses the same verbs through `nerdctl`.

## Fixing file ownership after a container writes to a bind mount

A container running as a different uid than your host user leaves files you cannot edit. Chown
them from inside the container, where you have root, to the uid that `id -u` and `id -g` print
on the host:

```bash
chown -R 1000:1000 /workspace/some/path
```

The reverse bites too: a fresh Windows-side clone shows as `0:0` in the container, so the
image's uid 1001 cannot `chmod` its files. Chown the clone to `1001:1001` once from a root
container of the same image, leaving its submodules alone if another lane mounts them. The same
trick sets up a named volume: [§ Persisting the cargo cache](#persisting-the-cargo-cache).

## Freeing wslc storage

Each wslc session keeps its images, containers and volumes in one virtual disk:
`wslc\sessions\<session>\storage.vhdx` under the local app-data folder. That disk only grows. A
removed image frees space inside it, not on C:. Two things give the space back without you:

- The disk is a sparse file, so space the guest trims becomes a hole Windows can reuse.
  `Install-WslcMaintenance.ps1` sets the flag once, while no container runs.
- A daily task, `ANTfrastructure-WslcMaintenance`, removes what nothing needs, then runs `fstrim`
  inside the session.

Install it once per user, without admin. `Install-Wslc.ps1` installs it too.

```powershell
pwsh -File windows\scripts\host\Install-WslcMaintenance.ps1              # install; idempotent
pwsh -File windows\scripts\host\Invoke-WslcMaintenance.ps1               # preview one pass
pwsh -File windows\scripts\host\Install-WslcMaintenance.ps1 -Unregister  # take the task off
```

The task runs daily at 04:30 and 30 minutes after logon. It runs its own copy of the scripts, so a
branch switch cannot break it. Its logs, `last-run.json` and `history.log`, sit beside that copy.

A pass plans from one snapshot and removes by exact ID or reference, never forced:

| What goes | When |
|---|---|
| A container that is not running | created at least 7 days ago |
| A dangling image | always |
| An unused image from another registry | below 150 GiB free on the disk's drive |
| An unused family image (`ghcr.io/kataglyphis/`) | below 60 GiB free; the next CI-image run pulls it again |
| An anonymous volume no container mounts | always |

A named volume is a cache and always stays. An image a container uses stays, whatever the free
space. A refused removal is recorded, the pass goes on, and the run exits 1. wslc warns on
stderr about its settings and carries on. So wslc's exit code fails a pass, and its stderr goes
into the report.

The task reaches only its own user's session. wslc started from an elevated shell keeps a second
session, `wslc-cli-admin-<user>`, with its own disk. A pass names it in its warnings. Run wslc
from a normal shell. Empty that second session from an elevated shell with `wslc images` and
`wslc rmi` once it is no longer needed.

## Moving off Rancher Desktop

wslc replaces Rancher Desktop on Windows. Take it off through Settings → Apps. The uninstaller
keeps its two WSL distros, `rancher-desktop` and `rancher-desktop-data`. The data distro's disk
held about 390 GB here. `wsl --unregister` on each deletes its disk for good. Then run
`Install-Wslc.ps1` or `Test-HostSetup.ps1`: both name every distro and folder still left.

## Setting up WSL2 itself

wslc needs no distro of its own. A distro is still wanted for a Linux-side toolchain, or to run
`run-in-ci-image.sh` from a Linux shell.

### Installing without the Microsoft Store

```powershell
dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
```

Reboot, then import a rootfs tarball from [Ubuntu Cloud Images](https://cloud-images.ubuntu.com/wsl/):

```powershell
mkdir C:\WSL\Ubuntu24.04
wsl --import Ubuntu24.04 C:\WSL\Ubuntu24.04 .\ubuntu-24.04-wsl-rootfs.tar.gz
wsl -d Ubuntu24.04
```

An imported distro starts as root with no user account:

```bash
passwd
adduser <youruser>
usermod -aG sudo <youruser>
```

```powershell
wsl -d Ubuntu24.04 -u <youruser>
wsl --set-default Ubuntu24.04
```

### Stop Windows executables shadowing Linux ones

By default WSL appends the whole Windows `PATH`, so `python`, `node` or `cmake` can resolve to a
Windows binary inside a Linux shell. In `/etc/wsl.conf`:

```ini
[interop]
enabled=true
appendWindowsPath=false
```

Windows executables stay callable by full path. Run `wsl --shutdown` for it to take effect. The
`wslc.exe` fallback in `run-in-ci-image.sh` then needs the WSL install folder on `PATH`.

### Sizing the VM for container builds

All WSL2 distros run in one VM. The editor's remote server, its language servers and every
build in a distro share its `memory=` cap. A build that reaches the cap makes the VM swap, and a
swapping VM freezes the Windows host with it.

Size the VM in `.wslconfig` in your Windows user folder, then run `wsl --shutdown`:

```ini
[wsl2]
# Host RAM minus what Windows keeps: 20GB on a 32 GB host, 16GB if models run on Windows too.
memory=20GB
# One core fewer than the host has, so the desktop stays responsive.
processors=7
# A buffer for peaks, not working memory.
swap=8GB

[experimental]
autoMemoryReclaim=gradual
sparseVhd=true
```

Four guards stop one build from taking the host down.

- earlyoom kills the largest build process in a distro before the VM swaps:

  ```bash
  sudo apt-get install -y earlyoom
  echo "EARLYOOM_ARGS=\"-m 8 -s 20 --prefer '(cc1plus|clang|rustc|ld|lld|cargo|chrome)' --avoid '(node|code|claude|systemd|init)'\"" \
    | sudo tee /etc/default/earlyoom
  sudo systemctl enable --now earlyoom
  ```

- Cap each container. The CI-image driver takes `--memory` and `--cpus`, and reads
  `RUN_IN_CI_IMAGE_MEMORY` and `RUN_IN_CI_IMAGE_CPUS`
  ([flags](shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image)). A
  container at its cap is killed alone.
- Run one heavy job at a time. Two parallel builds double the peak; serialise them with `flock`
  on one lock file.
- Keep the editor lean. Every extension's language server runs in the same VM; an idle Java pack
  held about 2.8 GB. Give rust-analyzer its own target directory
  (`"rust-analyzer.cargo.targetDir": true`) and two threads (`"rust-analyzer.numThreads": 2`).

A headless browser on a software GPU takes every core and grows until the cap. Leave that run to
CI.

### Getting disk space back from WSL

A distro's `ext4.vhdx` grows as the guest writes. Space freed inside the guest
returns to Windows only while the file is sparse. Work through three steps.

1. Find the space. In the distro, `bash linux/host-config/disk-hogs.sh` lists the
   largest folders and names the tool that owns each kind
   ([§ B7](linux-host-setup.md#b7-reclaiming-disk-without-losing-the-compile-caches)).
   On the C++ consumers' hosts, finished build trees in the `-build` volumes are the
   usual answer.
2. Free it in the guest. `reclaim-build-space.sh` removes stale build trees and,
   below its floor, more. Its timer automates it
   ([§ B7a](linux-host-setup.md#b7a-automatic-reclaim)) and [frees C:](automatic-reclaim.md#the-windows-drive).
3. Return it to Windows. Check the file first, from an Administrator shell:

   ```powershell
   fsutil sparse queryflag "$env:LOCALAPPDATA\wsl\<distro-guid>\ext4.vhdx"
   ```

   A sparse file needs nothing more: the guest mounts ext4 with `discard`, so a
   freed block returns to C: at once. A file that is not sparse needs one compact:

   ```powershell
   powershell -ExecutionPolicy Bypass -File windows\scripts\host\Compact-WslDisk.ps1
   ```

   Run from a local Windows drive in PowerShell 5.1 as Administrator for 5 to 20 minutes.
   WSL UNC paths (`\\wsl.localhost\`, `\\wsl$\`) are refused before module import:
   reading the script can restart its own distro after shutdown. It finds the default distro's
   vhdx in the registry (`-Distro` picks another), logs to `%USERPROFILE%\claude-logs`; `-WhatIf` changes
   nothing. Shutdown, sparse clearing, `diskpart compact vdisk`, compaction and sparse
   restoration print allocated size and free space.

`sparseVhd=true` in `.wslconfig` applies only to a distro created after it was set.
An older file stays dense until `wsl --manage <distro> --set-sparse true`.

Traps:

- Setting the flag alone, then `sudo fstrim -v /`, gives back almost nothing. A dense
  file already discarded its freed blocks; the host marked them unmapped, so later
  trims cannot release them. Only compaction does.
- Clearing the sparse flag writes zeros into every hole. The drive needs that much
  free space, plus a reserve. The script checks it before it clears the flag.
- `wsl --manage --set-sparse` writes "Sparse VHDs are experimental" to stderr. With
  `$ErrorActionPreference = 'Stop'` and `2>&1`, PowerShell 5.1 makes that line terminating
  despite exit 0. Native stderr is output; the exit code decides.
- PowerShell variables are case-insensitive and dynamically scoped: `$name` resolves to
  `Invoke-NativeStep`'s `$Name` label. The final `wsl --manage` uses `$distroName`; the
  fake-`wsl.exe` regression pins its arguments.
- The script omits `#requires -Version 7.0`, unlike the hub's other scripts: a fresh
  Administrator shell is 5.1. Its suite keeps it 5.1-parsable.

### No network inside WSL once a VPN connects

A known WSL networking interaction rather than a VPN misconfiguration. Install the latest WSL
from [its releases](https://github.com/microsoft/WSL/releases) rather than the inbox version:

```powershell
Add-AppxPackage .\Microsoft.WSL_<version>_x64_ARM64.msixbundle
```

Then set the networking mode in WSL Settings. Microsoft's
[troubleshooting note](https://learn.microsoft.com/en-us/windows/wsl/troubleshooting#wsl-has-no-network-connectivity-once-connected-to-a-vpn)
covers the remaining cases.

### USB passthrough (cameras, probes, boards)

Needed whenever a device has to be visible to a Linux toolchain in a distro; see
[Microsoft's guide](https://learn.microsoft.com/en-us/windows/wsl/connect-usb):

```powershell
usbipd list
usbipd attach --wsl --busid 1-1.2
```

Attaching is not the whole story: the kernel module still has to claim the device. For a UVC
camera that shows up with no `/dev/video*`:

```bash
sudo modprobe uvcvideo videodev
lsmod | grep -E 'uvcvideo|videodev'
ls -l /dev/video*
v4l2-ctl --list-devices
dmesg | tail -n 40
```

If the device is listed but still unbound, bind its interfaces by hand; replace the vendor id
with your own from `lsusb`:

```bash
for d in /sys/bus/usb/devices/*; do
  [ -f "$d/idVendor" ] || continue
  [ "$(cat "$d/idVendor")" = "174f" ] || continue
  for iface in "$d"/*:*; do
    [ -e "$iface" ] || continue
    echo -n "$(basename "$iface")" | sudo tee /sys/bus/usb/drivers/uvcvideo/bind
  done
done
```
