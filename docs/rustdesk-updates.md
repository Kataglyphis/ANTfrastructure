<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# RustDesk updates in the fleet

This page owns the Ansible update path for RustDesk already installed on Linux and Windows hosts.
Initial installation and unattended-access configuration stay on the platform setup pages.

## Release selection

The existing *Update the fleet* and *Update Windows* Semaphore lanes query GitHub's RustDesk releases.
The selector ignores drafts and prereleases. It chooses the highest numeric version with the exact
installer for the host, rather than using a floating `releases/latest/download` URL.

| Platform | Installed package | Selected asset |
| --- | --- | --- |
| Linux | `rustdesk` | `rustdesk-<version>-<arch>.deb` |
| Linux | `rustdesk-unattended-wayland` | `rustdesk-unattended-wayland-<version>-<arch>.deb` |
| Windows | the installed MSI | `rustdesk-<version>-<arch>.msi` |

The architecture is detected on the host. Supported asset names include `x86_64`, `aarch64`, and
`riscv64` where upstream publishes them. An unsupported architecture or a missing asset fails loudly.

The lanes follow full release pages until a short page ends the list. The configured page limit is a
safety bound, not a silent truncation: reaching it with another full page fails the lane. This keeps
an older matching asset from winning merely because it appeared on the first page.

If the newest release lacks the installed Linux variant, the selector uses the newest stable release
that contains that variant. It never replaces unattended Wayland with the plain package.

## Version gates

Equal upstream versions do not reinstall. Numeric comparison handles trailing zeroes and numeric
Debian revisions. An epoch blocks crossing to a different numeric release, so a packaged epoch cannot
be discarded to justify a downgrade. Packaging metadata for the same numeric release does not cause a
reinstall.

At the same numeric version, an unrecognized suffix such as a prerelease marker is treated as newer
rather than as equality with the stable release. A newer installed version is left alone instead of
being downgraded. The same comparator checks the version after installation, so a valid Debian
revision is not reported as a failed upgrade.

## Install and safety gates

1. Hosts without an installed RustDesk package or MSI are skipped after the installation probes.
   Windows establishes a trusted PowerShell bootstrap before those native probes, then checks its
   service and uninstall registrations. A positive preprobe that cannot be read again fails rather
   than becoming a successful no-op.
2. GitHub's asset `digest` must contain a SHA-256. Download and pre-install checks verify it;
   Windows also verifies it inside `win_package`.
3. The Windows lane starts from the stable protected `rustdesk_pwsh_trusted_runtime`. An owner-trusted
   absolute `rustdesk_pwsh_executable` or an MSIX `ansible_pwsh_interpreter` can override it.
   Discovery never executes a PATH candidate or falls back to bare `pwsh`; every candidate must return
   the exact `ready` token from PowerShell 7.
4. An active `--cm` session stops the upgrade unless `rustdesk_force: true` is set for that run.
   An unreadable Windows process command line also stops it; unknown state never counts as closed.
5. Linux installs the local `.deb` through `apt`, which resolves dependencies and package conflicts.
6. Windows requires nonempty service configuration files for backup. It copies those files and the
   user configurations found in Windows profiles, then checks the copied file counts and service label.
7. Windows refuses to run while the legacy `RustDesk Update (choco)` task is running. After the
   release and session gates pass, it disables that task, rechecks its state, and checks it again
   immediately before MSI installation. A terminating CIM presence query distinguishes confirmed
   absence from access/query errors; an error never counts as an absent or disabled task.
8. A failed Windows lane re-enables a legacy task that it disabled. A successful lane leaves it
   disabled so Chocolatey cannot race the next Ansible run. `rustdesk_update: false` changes neither
   the task nor the installation.
9. Linux uses `apt` and Windows uses `win_package`. Windows honors MSI return code 3010 through the
   trusted reboot task. Its controller-side bounded poll retries expected SSH disconnects and succeeds
   only when a protected read returns a nonempty `LastBootUpTime` different from the pre-reboot value.
   An old-boot answer or a persistent disconnect fails at the configured attempt limit. The derived
   batch size caps the recursive include depth at 16.
10. The lane fails unless the resulting version matches through the shared comparator and the
    RustDesk service is running. Both service checks allow a bounded startup interval. Temporary
    installer directories are removed after success or failure.

Only the RustDesk lane needs the protected runtime. The rest of *Update Windows* (Windows Update,
winget, scoop and its reboot) keeps the host's own shell, so a host without the runtime still gets
those updates. The lane itself does not use the `win_copy` or `win_reboot` action helpers, whose own
helper commands can select an untrusted shell.

The manual Windows installer uses the same fail-closed session and running-task rules. Its `-Force`
option bypasses session detection explicitly, not the running-task refusal. Existing installations
must produce a nonempty service-config backup; fresh installs may have no configuration. Its
Chocolatey child process uses the current trusted runtime's `$PSHOME\pwsh.exe`, never Windows
PowerShell 5.1. The one-time `linux/ansible/scripts/setup-openssh-ansible.ps1` requires pwsh 7,
reuses the protected maintenance layout, checks the runtime ACL and startup version, and persists
that stable path as OpenSSH's default shell instead of a moving MSIX path or a 5.1 fallback.

## Configuration

| Variable | Default and effect |
| --- | --- |
| `rustdesk_update` | `true`; set it to `false` in a host's tracked `main.yml` to skip that host |
| `rustdesk_force` | `false`; permits an upgrade to drop an active or unverifiable remote session |
| `rustdesk_releases_url` | the base GitHub API release-list endpoint in `inventory/group_vars/all/rustdesk.yml` |
| `rustdesk_releases_per_page` | `100`; the GitHub page size used by the fetcher |
| `rustdesk_release_page_limit` | `100`; the maximum pages before an incomplete list fails |
| `rustdesk_pwsh_trusted_runtime` | the stable protected pwsh 7 path the Windows lane and its reboot start from |
| `rustdesk_pwsh_executable` | unset; an optional owner-trusted absolute PowerShell 7 override for the RustDesk lane |
| `trusted_reboot_timeout` | `1800` seconds; the bounded wait for a changed Windows boot time |
| `trusted_reboot_poll_delay` | `2` seconds; the positive interval between controller-side boot reads |

### Turn the Windows lane on

`win-1` sets `rustdesk_update: false`, because it does not have the protected runtime. While the lane
is off it changes nothing on the host: RustDesk stays at its installed version, and an existing
`RustDesk Update (choco)` task keeps its schedule.

1. Install the runtime with the
   [delegated maintenance installer](windows-stevedore-and-docker.md#one-time-setup-on-each-host). It
   needs Stevedore and BuildKit on the host, and keeps the runtime's path stable across MSIX updates.
2. Remove `rustdesk_update: false` from the host's tracked `main.yml`.
3. Run *Update Windows* by hand once and check the installed version and the service.

Another stable trusted launcher can replace `rustdesk_pwsh_trusted_runtime` in host variables;
`rustdesk_pwsh_executable` is an optional per-lane override. With the lane on, a missing or untrusted
interpreter fails before native modules rather than selecting one through PATH.

The release selector is `linux/ansible/scripts/rustdesk_release.py`. The Linux and Windows task files
are included by `playbooks/update.yml` and `playbooks/update-windows.yml`, so no additional Semaphore
schedule is required.

## Verification and limits

Run the offline suite from the repository root:

```bash
bash linux/scripts/tests/test-rustdesk-update.sh
```

It covers asset and architecture selection, stable-release filtering, SHA-256 refusal, version gates,
pagination, trusted PowerShell bootstrap and discovery, fail-closed installation/task probes, a Windows
host without the runtime, and the Ansible safety wiring. Mutation recipes prove those checks can fail.

Run the real-Ansible loopback reboot proofs with a controller executable; its temporary fake
`ansible.windows.win_shell` action raises connection exceptions and returns scripted boot times, and no
Windows host is touched:

```bash
ANSIBLE_PLAYBOOK=/path/to/ansible-playbook bash linux/scripts/tests/test-rustdesk-reboot.sh
```

These six cases prove disconnect and old-boot recovery across batches, final-attempt success, both
failure limits, and the 16-batch depth bound. Neither suite
installs a real `.deb` or MSI, proves a Windows service restart, or verifies the protected runtime's
live presence, ACL, and startup from this Linux host. PowerShell/Pester execution remains a Windows
check. Stage one host before running the fleet lane. The platform pages own the real remote-access checks:
[Linux](linux-host-setup.md#phase-f--remote-access-rustdesk) and
[Windows](windows-host-setup.md#phase-f--remote-access-rustdesk-admin).
