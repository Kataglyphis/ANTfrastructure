# sccache standard

Every host that compiles with sccache runs the same two levels. Use this page to set up a new host and to check an existing one. The mechanisms are documented on the pages listed at the end.

## The two levels

Level 0 is the host's own cache. On Linux it is a disk directory. On Windows it is the host's dufs WebDAV server.

Level 1 is the shared S3 bucket that every host uses. A hit there is a compile another host already ran.

A host with level 0 but no level 1 is not configured. The probe and the Windows host check both report it.

Every compiler uses sccache, GCC included.

## Per-host checklist

| Host | Level 0 | Level 1 | Install | Verify |
|---|---|---|---|---|
| Linux amd64 | `SCCACHE_DIR`, default `/var/cache/sccache` | key file from `set-sccache-s3-level.sh` | `linux/host-config/install-sccache.sh` | `probe-sccache.sh` prints `S3 level: ok` |
| Linux arm64 | as amd64 | as amd64 | as amd64; the aarch64 release is pinned too | as amd64 |
| Linux riscv64 | as amd64 | as amd64 | as amd64; the riscv64 release is pinned too | as amd64 |
| Windows amd64 | dufs WebDAV server, port 5000 | `Set-SccacheS3Level.ps1` | `Install-NewHost.ps1` | `Test-HostSetup.ps1` reports the level reachable |
| Build containers | the cache mount | the host's key file, as a BuildKit secret | the image | the RUN log prints `sccache-s3-check| ok` |
| Native builds on a developer host | the host's own disk | the stored key, added while the bucket answers | `sccache-host-server.sh --install`, `Set-SccacheHostServer.ps1 -Install` | `--status` or `-Status` prints `s3` |
| Local container runs (`run-in-ci-image.sh`) | the named volume `<checkout>-sccache` | with `KATAGLYPHIS_SCCACHE_S3=on`, the host's key file at `/run/secrets/sccache_s3` | the image | the start line reads `S3 level on`; the run ends with `sccache-s3-check| ok` |

Windows on Arm is not covered by this page yet.

## Local container runs

`linux/scripts/run-in-ci-image.sh` gives every local run level 0, and level 1 when asked, since CI has no level 1 and a server the runner starts changes what a cache test sees. Level 0 is the named volume `<checkout directory, lowercased>-sccache` at `SCCACHE_DIR`, unless the caller mounts its own there. With `KATAGLYPHIS_SCCACHE_S3=on` level 1 comes from the host's key file: the runner mounts it, starts the server with the level, and drains the uploads when the command ends. Cargo reaches the cache too, since `RUSTC_WRAPPER` points at the guarded launcher.

The first line on stderr names what the run got: `sccache: disk level volume <name> at /var/cache/sccache (default), S3 level off (as in CI; …)`. `--secret-file` asks for level 1 too; `--no-s3-level` or `KATAGLYPHIS_SCCACHE_S3=off` leaves it out, and `--no-sccache-volume` leaves the volume out. A key file that is not mode 600 fails the run. Through wslc on a Windows host level 1 is off, and the line says why. The C++ consumers' wrappers need only the hub pin bump. The options are in [`shared-script-libraries.md`](shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image).

## Native builds on the host

A plain `cargo build` or CMake build outside a container talks to the host's own sccache server. Without this setup that server has one level: disk on Linux, WebDAV on Windows.

| Host | Install | State | Remove |
|---|---|---|---|
| Linux, WSL | `bash linux/host-config/sccache-host-server.sh --install` | `--status` | `--uninstall` |
| Windows | `windows\scripts\host\Set-SccacheHostServer.ps1 -Install` | `-Status` | `-Unregister` |

Store the S3 key first, as in the host sections below. The install starts the server and checks it again at logon and every 5 minutes. In WSL, logon means the start of the distribution. Each check does one of three things:

- The bucket answers: the server runs on `disk,s3`. A server on disk alone waits for a quiet moment to restart.
- The bucket does not answer: the server restarts at once on disk alone.
- The server already has the right level: nothing changes.

Do not write the S3 level into sccache's own config file. sccache 0.21.0 waits about 30 s for a dead bucket at start and on every miss, while the client gives up after 10 s, so every compile fails. The config these scripts write names disk alone, and only the running server gets S3 and the key.

The disk level holds 30 GiB unless `SCCACHE_HOST_CACHE_GIB` (Linux) or `-CacheGiB` (Windows) says otherwise at install. A sccache config that these scripts did not write is left as it is. Neither install needs elevation.

The compilers still need the launcher: `rustc-wrapper = "sccache"` in Cargo's `config.toml`, and `CMAKE_C_COMPILER_LAUNCHER` and `CMAKE_CXX_COMPILER_LAUNCHER` set to `sccache`.

## Set up a Linux host

One command runs steps 1 to 5 and stops at the first failure: `bash linux/host-config/init-sccache.sh --endpoint <url> --access-key-id <id>`. Without a key file yet it needs both flags; with one it needs neither. `--dry-run` prints the plan first. The steps below are what it runs.

1. Install the pinned sccache with `linux/host-config/install-sccache.sh`. It verifies the release against the SHA256 in `linux/scripts/01-core/versions.env`.
2. Point `SCCACHE_DIR` at persistent storage. A cache under `/tmp` is lost at the next reboot.
3. Store the key with `linux/host-config/set-sccache-s3-level.sh --endpoint <url> --access-key-id <id>`. The script asks for the secret without echo. It checks the key against the bucket and writes `~/.config/kataglyphis/sccache-s3.env` with mode 600.
4. Stop a server that started before step 3 with `sccache --stop-server`. A running server keeps the levels it started with.
5. Run `PROBE_STRICT=1 bash linux/scripts/02-toolchain/probe-sccache.sh`. It must print `S3 level: ok`.
6. Build the same tree twice in the same build directory. The second pass must hit nearly every compile. Zero hits means the setup failed.

## Set up a Windows host

1. Run `windows\scripts\host\Install-NewHost.ps1`. It sets up the dufs server that serves level 0.
2. Store the key with `windows\scripts\host\Set-SccacheS3Level.ps1 -Endpoint <url> -AccessKeyId <id>`. Use `-ReportOnly` to see what is stored and `-Clear` to remove it.
3. Open a new shell, then run `windows\scripts\host\Test-HostSetup.ps1`. The S3 line must read PASS, not WARN.
4. Set `TcpMaxDataRetransmissions` to 8 and restart, so a busy uplink does not break uploads: [the section below](#keep-uploads-alive-on-a-busy-uplink-windows).

## Keep uploads alive on a busy uplink (Windows)

A cold build sends hundreds of objects at once and fills the uplink, so packets get lost. Windows resends a lost packet five times, about 19 s in total, and then drops the connection. sccache does not repeat the upload, so the object never reaches the bucket. The server log says `An existing connection was forcibly closed by the remote host. (os error 10054)`, although the bucket's server closed nothing.

The build stays green and the object stays in level 0. Only another host has to compile it again. In cold builds this hit 1 to 2 % of the uploads.

Raise the limit once per Windows host. No script does it. In an elevated shell:

```pwsh
Set-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters TcpMaxDataRetransmissions 8 -Type DWord
Restart-Computer    # a shutdown is not enough while fast startup is on
```

- Why 8: the wait doubles with each attempt, starting at 300 ms. Five attempts end after about 19 s, eight after about 153 s.
- The cost: the value holds for every program on the host. A dead connection is noticed after about two and a half minutes.
- Containers use the host's TCP stack ([`TcpTimedWaitDelay`](windows-host-setup.md#c6-tcptimedwaitdelay--30-s-required-for-a-chain-without-idle-tails) works the same way), so the value should reach them. That is not measured.
- To undo it, run `Remove-ItemProperty` with the same path and name, then restart.

The test on 2026-12-21 ran 120 parallel uploads on a full uplink. Half of the connections kept the Windows limit. The other half had 150 s set on the socket (`TCP_MAXRT`).

| Host value | Uploads broken with the Windows limit | With 150 s on the socket |
|---|---|---|
| Not set | 14 of 419 | 0 of 461 |
| Set to 8, not restarted yet | 19 of 441 | 0 of 467 |

The value does nothing before the restart. The test after the restart is still open. [Microsoft's article](https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/modify-tcp-ip-maximum-retransmission-time-out) covers Windows Server and does not name Windows 11.

Linux needs no change. It resends 15 times, and about 2,270 test uploads from WSL lost none.

## Best practices

- Keep the build directory the same between runs. The cache key includes the path, so a new path misses nearly every compile.
- Keep the key out of the build's environment. The sccache server receives it when it starts. Scripts must not export it.
- Drain before a RUN or a container exits, with `bash linux/scripts/01-core/sccache-s3-level.sh drain`. The drain waits for the uploads that the server still holds.
- Store the key only with the two scripts above. They refuse a secret that holds whitespace and accept piped input.
- Install the pinned release, not the distro package. The distro build lacks `SCCACHE_BASEDIRS`, so lanes stop sharing their cache.

## Traps

| What you see | Cause | Fix |
|---|---|---|
| `S3 level: fail the server reports no per-level stats (no multi-level chain)` | The server started without level 1, because the bucket refused a connection at that moment. | Check the route to the bucket, stop the server, and run the probe again. |
| `S3 level: not configured, disk only` | There is no key file and no mount. | Store the key, as in step 3 above. |
| `GNU GCC is used, using ccache instead of sccache.` | The repo's pin of ANTfrastructure predates the rule that GNU compilers use sccache too. | Bump the `third_party/ANTfrastructure` pin in that repo. |
| `L1 (s3) write failures` on Windows, with `forcibly closed by the remote host. (os error 10054)` in the server log | Windows gives up on lost packets after about 19 s, and sccache does not repeat an upload. The build is fine; the object is missing in the bucket. | Set `TcpMaxDataRetransmissions` to 8 and restart: [the section below](#keep-uploads-alive-on-a-busy-uplink-windows). |
| A server that started before the key was stored | It keeps running without level 1. | Run `sccache --stop-server`. |
| `S3 level: fail` with no level 1, right after `sccache --stop-server`, while the bucket answers | The socket file the stopped server left behind looked like a running server, so the start skipped level 1. Fixed in `sccache-s3-level.sh` by hub #703. | Use the fixed hub, stop the server, and run the probe again. |
| `cache full (… of … MiB) with … hits … the cap is below this build's working set`, or `Cache size` equal to `Max cache size` with no hits | One run's entries outgrow `SCCACHE_CACHE_SIZE`, so LRU evicts the build's first entries before the run ends and the next run finds none. | Run the lane once uncapped, read `Cache size`, and set the cap above it within the repository's cache quota: [build-cache-tiers](build-cache-tiers.md#a-full-cache-that-misses-is-a-cap-below-the-working-set). |
| `this server cannot chain levels (no SCCACHE_SERVER_UDS)` in the log, or a build that talks to the default TCP port 4226 | `SCCACHE_SERVER_UDS` was exported inside a `$(...)` subshell, which cannot export to the build's shell. | Call `compiler_cache_launcher_env` in the shell that runs the compiles, before any `$(compiler_cache_launcher)`. The mechanism: [build-cache-tiers](build-cache-tiers.md#the-server-address-must-be-exported-where-the-compiles-run). |
| cerbero's `vvdec` recipe compiles nothing for 30 minutes on an idle host, then goes on | vvdec's CMake launches `ccache` on top of cerbero's, so `ccache ccache clang++` wants two [compile slots](build-parallelism-memory-tuning.md#the-compile-governor). The outer launchers hold them all until the wait limit. The warning stays in cerbero's recipe log. | The `ccache` shim in `build-android-from-source.sh` drops the second `ccache`, and a launcher under a launcher shares its parent's slot. Only a cold cerbero state compiles vvdec, so a warm run never shows this. |

## Known gaps

- Windows on Arm has no entry in this page yet.
- An image built before the pin was raised carries an older sccache. Rebuild the image to get the pinned release.
- The probe was checked against the live bucket on the build host only. A live check from every other host is still open.

## Where each mechanism is documented

- [`build-cache-tiers.md`](build-cache-tiers.md#the-shared-s3-level): how the Linux level reaches a build.
- [`linux-host-setup.md`](linux-host-setup.md#b9-the-shared-s3-level-for-sccache): the Linux host steps in full.
- [`windows-build-resources.md`](windows-build-resources.md#two-cache-levels): the Windows levels and the upload drain.
- [`linux/sccache-s3/README.md`](../linux/sccache-s3/README.md): the runbook for the bucket's server.
