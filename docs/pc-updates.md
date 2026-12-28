<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Updates for PCs that are not always on

*Update my PCs* in Semaphore updates every Windows PC that is on at that moment. It has no schedule:
start it by hand when a PC runs. Nothing has to be typed on the PC.

## What one run does

1. It asks every host of the inventory group `pcs` whether it answers. A PC that is off is named and
   skipped. When no PC answers, the run fails and says so.
2. It refuses a PC with less than 20 GB free on its system drive (`DISK FULL on <PC>`) and goes on
   with the others.
3. It runs the same steps as *Update Windows* on the others: Windows Update, the Store apps, winget,
   scoop and [RustDesk](rustdesk-updates.md).
4. It restarts a PC only when an update needs that and nobody is signed in. A locked screen or a
   disconnected session counts as signed in. Otherwise the log ends with `RESTART DUE on <PC>`.

winget updates every app it knows, silently. An installer can close its own app while it runs, so
save your work in open apps first.

The group `pcs` is separate from `windows`, whose hosts are updated on a schedule and monitored. A PC
that is off therefore never raises an alert.

## Add a PC

On the PC, once, in PowerShell as administrator. `<public key>` is the content of
`linux/ansible/.ssh/id_ed25519.pub` on the control node:

```pwsh
Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0
Set-Service sshd -StartupType Automatic; Start-Service sshd
$keys = "$env:ProgramData\ssh\administrators_authorized_keys"
Add-Content -Path $keys -Value "`r`n<public key>"
icacls $keys /inheritance:r /grant '*S-1-5-32-544:F' /grant '*S-1-5-18:F'
whoami
ssh-keygen -lf "$env:ProgramData\ssh\ssh_host_ed25519_key.pub"
```

The account must be an administrator. RustDesk updates also need PowerShell from the Microsoft Store.

On the control node, in `linux/ansible`:

1. Add the PC to `pcs` in `inventory/hosts.yml` under a neutral name such as `pc-2`, and copy
   `inventory/host_vars/pc-1/main.yml` to its directory.
2. Put its real address and user into the ignored `inventory/host_vars/pc-2/private.yml`. A name from
   the router survives a new IP address.
3. Read the host key with `ssh-keyscan -t ed25519 <address>`, compare its fingerprint with the PC's
   last output line, and append it to `.ssh/known_hosts`.
4. Prove it: `ansible pc-2 -m ansible.windows.win_ping`.

Semaphore needs no change for another PC. `scripts/semaphore-setup.sh` creates the template once.

## Tests

`bash linux/scripts/tests/test-pc-updates.sh` plays the real playbooks against fake Windows modules: a
PC that is off, a full disk, a signed-in user, an unused PC, and no PC at all. It does not run a real update.
