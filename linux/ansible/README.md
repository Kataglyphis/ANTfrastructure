# Ansible on pi-1 — run by Semaphore UI

[Semaphore UI](https://github.com/semaphoreui/semaphore) runs the playbooks on their schedule and
keeps every run's log; it is a container beside Home Assistant and carries its own Ansible
([Semaphore UI](#semaphore-ui)). The venv on the host, installed with pip following the
[official installation guide](https://docs.ansible.com/projects/ansible/latest/installation_guide/intro_installation.html),
stays for runs by hand and for the lanes the update starts on pi-1 itself. The playbooks, inventory
and SSH config for this machine's fleet live here.

## The fleet

| Host | What it is | Connection |
| --- | --- | --- |
| `pi-1` | Raspberry Pi 5 (control node, Home Assistant, Semaphore) | SSH to `127.0.0.1` |
| `pi-2` | Raspberry Pi 3, Debian 13 | SSH |
| `catcam-2` | Raspberry Pi 5 (cat cam), Debian 13 | SSH |
| `srv-1` | Ubuntu 26.04 server, reached over WireGuard | SSH (as root) |
| `sbc-1` | SpacemiT K3 (riscv-class SBC), Ubuntu 26.04 | SSH |
| `himbeergsaelzweckle` | Raspberry Pi 4 (8 GB), Debian 13, root on a USB SSD | SSH |
| `himbeergsaelzlight` | Raspberry Pi Zero 2 W | SSH |
| `win-1` | Windows 11 ARM Pro | SSH + PowerShell (`ansible.windows`) |

## What is installed (2026-10-02)

| Item | Value |
| --- | --- |
| venv | `~/venvs/ansible` (Python 3.13.5, host interpreter) |
| package | `ansible` **community** package, pinned in [`requirements.txt`](requirements.txt) (15.1.0, core 2.22.1) + bundled collections |
| executables | `~/venvs/ansible/bin/{ansible,ansible-playbook,ansible-vault,…}` |
| collections dir | `~/.ansible/collections` (ansible-galaxy default) |
| config discovery | `ansible.cfg` in this directory — **run ansible from here** |

Install commands (the docs' venv path, works because `python3-venv` is present):

```bash
python3 -m venv ~/venvs/ansible
source ~/venvs/ansible/bin/activate
python3 -m pip install --upgrade pip
python3 -m pip install ansible          # community package, NOT bare ansible-core
ansible --version                       # verify
```

Upgrades: `python3 -m pip install --upgrade ansible` inside the venv. Do NOT
use `--break-system-packages` or `--user` on the system pip — Ubuntu 26.04 is
PEP 668 externally-managed, and the venv exists precisely to avoid that.

## What gets updated, and how

**Via apt** (every host): kernel + GPU firmware (the `raspberrypi-kernel`,
`linux-image-rpi-*`, `raspi-firmware` packages), security libraries, the
desktop stack — everything apt tracks, in `upgrade --with-new-pkgs` mode:
new dependencies yes, package removals never. Config files are never
overwritten by package defaults (`--force-confdef --force-confold`).

**Bootloader EEPROM** (Pi 4/5 only — pi-2 has none): apt delivers new
bootloader images, the playbook queries `rpi-eeprom-update` (exit 1 =
available), stages it (`-a`, the bootrom flashes during the reboot) and
treats it as a reboot trigger. The boot-time `rpi-eeprom-update.service`
also exists as a backstop, but nothing else guarantees a reboot ever
happens — that is this playbook's job.

**Containers** (`managed_compose_projects`): the HA and monitoring images are
pulled and the stack recreated weekly. The two tasks report `changed` on
EVERY run: `--force-recreate` is required under nerdctl (it keeps a running
container on its old image after a pull), and it bounces the stack by
design — a few seconds at Sunday 04:30, not a false positive. Semaphore is
left out (`managed_compose_services`): recreating it would end the run it is in.

**Toolchain** (`report_nerdctl_upstream`): report-only, see table above.
**Venv** (`manage_ansible_venv`): runs last. It installs the pin in `requirements.txt`, not the newest release:
Renovate bumps that file, CI lints the playbooks with it, and only a merged bump reaches pi-1.

## Usage

```bash
cd linux/ansible
~/venvs/ansible/bin/ansible-playbook playbooks/ping.yml
```

Or activate the venv first (`source ~/venvs/ansible/bin/activate`). Running
from this directory is required — `ansible.cfg`, `ssh_config` and the
`.ssh/` key paths are all relative.

## The fleet, and keeping it up to date

| Playbook | What it does |
| --- | --- |
| `playbooks/update.yml` | pings hosts, then apt safe-upgrade + autoremove, [RustDesk](../../docs/rustdesk-updates.md) when installed, containers, Garage and venv; reboot only when required |
| `playbooks/update-tasmota.yml` | weekly, the stock Tasmota ESP8266 plugs (`stock_tasmota_devices`): REAL gated updates — the version comparison is OURS (the native `Upgrade 1` re-flashes even at the same version, probed live); flash + wait + MQTT health only when the release differs (a plug that lost its broker host silently stops feeding HA — the `.128` lesson) |
| `playbooks/update-windows.yml` | weekly, win-1: Windows Update, winget/scoop, the [RustDesk MSI lane](../../docs/rustdesk-updates.md); reboot when pending |
| `playbooks/update-bitshake.yml` | weekly, the bitShake SmartMeterReader firmware + SMR app (HTTP-driven): a version gate (flashes only when the manifest differs), a magic-byte check and a post-flash health gate, since a failed flash kills the energy data. Procedure + traps: [HA README § bitShake](../homeassistant/README.md#the-bitshake-smartmeterreader-firmware-updates) |
| `playbooks/backup.yml` | weekly: copies the Nextcloud AIO Borg repo, Home Assistant's newest backup and each host's secrets to the NAS ([Backups to the NAS](#backups-to-the-nas)) |
| `playbooks/backup-github.yml` | daily, writes a set every 3 days: a whole copy of each non-archived GitHub repository of the hub's gh login, the newest 3 sets kept ([GitHub repositories on the NAS](#github-repositories-on-the-nas)) |
| `playbooks/monitoring-agents.yml` | nightly: node_exporter as a container on every Linux host and windows_exporter on Windows, each open to pi-1 only ([monitoring](../monitoring/README.md)) |
| `playbooks/monitoring-server.yml` | nightly, after the exporters: Prometheus, Alertmanager and Grafana beside Home Assistant, the targets written from this inventory |
| `playbooks/bootstrap-fleet.yml` | one-time per new host: passwordless sudo for the ansible user |
| `playbooks/find-reachable.yml` | imported first by `update.yml` and `monitoring-agents.yml`: the hosts that answer go into a group, so one that is off never ends a serial play |
| `playbooks/ping.yml` | lane proof — reach every inventorized host |

**Beyond apt** — per host, set in the tracked `host_vars/<host>/main.yml`. Addresses, users, paths and secrets
are in the gitignored `host_vars/<host>/private.yml` beside it (template: `host_vars/private.yml.example`). Ansible
reads both; once a host has its directory, a plain `host_vars/<host>.yml` is no longer read.

| Flag | Effect |
| --- | --- |
| `managed_compose_projects` | `nerdctl compose pull` + `up -d --force-recreate` per file — updates the HA and monitoring containers (force-recreate is REQUIRED under nerdctl; the stack bounces weekly) |
| `managed_compose_services` | the services that are recreated, `[homeassistant, prometheus, alertmanager, grafana, blackbox, caddy]` on pi-1; empty recreates all of them, Semaphore too, which ends the run |
| `managed_compose_deferred_services` | the services that run the update, `[semaphore]` on pi-1: a timer of the host (`systemd-run --user`) recreates them 90 s later, after the run and before a due reboot |
| `report_nerdctl_upstream` | report-only: installed nerdctl vs latest GitHub release. The upgrade itself stays deliberate — `NERDCTL_INSTALL_CONFIRM=1 linux/host-config/install-nerdctl-full.sh` (it stops both containerd lanes and bounces every container) |
| `update_garage` | the Garage S3 store, a binary outside apt (`tasks/update-garage.yml`): the newest stable release of the installed major version, from Garage's release list and download server. Before the swap a metadata snapshot; after it Garage must report itself healthy, on the new version, with its S3 port open, or the previous binary goes back and the run goes on. A new major is only reported (`GARAGE: v… is out`), since Garage needs its own migration between majors. Garage publishes no checksums, so the check is that the download reports the version it was fetched as. Paths and port: `garage_binary`, `garage_config_file`, `garage_systemd_unit`, `garage_s3_api_port` |
| `journal_persistent_max_use` | keeps the host's journal in `/var/log/journal`, capped at this size (pi-1: `500M`); Raspberry Pi OS keeps it in RAM ([monitoring](../monitoring/README.md#the-exporters)) |
| `monitoring_probes` | on the monitoring host: the services the blackbox exporter checks ([monitoring](../monitoring/README.md#services)) |
| `disabled_units` | units the host must not run, stopped and masked every night by `monitoring-agents.yml` (`tasks/disabled-units.yml`). On pi-1 `nginx.service`: the webserver container holds port 80. On sbc-1 multipathd (no `dm_multipath` in its kernel) and apport's automatic upload (whoopsie is off) |
| `manage_ansible_venv` | the pin in [`requirements.txt`](requirements.txt) into the host's `~/venvs/ansible` (`ansible_venv_dir` moves it), runs LAST so a broken release cannot take down the lanes that use it |

**Adding a new host** (any apt-based Linux; a PC that is not always on:
[`pc-updates.md`](../../docs/pc-updates.md)):

```bash
cd linux/ansible
# 1. a hosts.yml entry, gitignored host_vars:
mkdir inventory/host_vars/<name> && cp inventory/host_vars/private.yml.example inventory/host_vars/<name>/private.yml
# 2. hand out the key:
ssh-copy-id -i .ssh/id_ed25519.pub <user>@<address>
ssh-keyscan -t ed25519 <address> >> .ssh/known_hosts
# 3. passwordless sudo, once:
~/venvs/ansible/bin/ansible-playbook playbooks/bootstrap-fleet.yml --limit <name> -K
# 4. prove it:
~/venvs/ansible/bin/ansible-playbook playbooks/ping.yml
```

**The schedule** is Semaphore's, in Europe/Berlin: on **Sundays** the Tasmota plugs at 03:30, the
bitShake reader at 03:40, Windows at 03:50 and *Update the fleet* at **04:30**; *Back up to the
NAS* on **Saturdays 07:00**. Each night *Deploy the exporters* runs at 02:17. *Deploy the monitoring server* follows at 02:47. *Check for drift*
runs on Saturdays at 06:00, before the backup. The three small lanes were steps inside `update.yml` until 2026-11-29;
as tasks of their own each has its log and its red or green, and they run first because the
fleet's update may reboot pi-1 five minutes after it ends. A run that was due while the Pi was off
is not caught up; start it from the UI.

## Semaphore UI

`https://<pi-1>:3443` through Caddy ([monitoring § Access](../monitoring/README.md#access)); the `semaphore` service in
[`../homeassistant/compose.yaml`](../homeassistant/compose.yaml). The login is `SEMAPHORE_ADMIN`
and `SEMAPHORE_ADMIN_PASSWORD` in the gitignored `../homeassistant/semaphore.env`. The container reads that file
itself, mounted at `/run/secrets/semaphore.env`. With compose's `env_file`, nerdctl would log every value. The weekly
update's log would then carry them.

| In Semaphore | What |
| --- | --- |
| Project **Fleet** | one task at a time, so a backup never copies from a host the update is rebooting |
| Repository `linux/ansible` | this directory as a local path, used in place: a run sees the checkout as it is, gitignored `host_vars` and `.ssh/` included |
| Inventory `fleet` | `inventory/hosts.yml` |
| Variable group `fleet` | turns on `ansible.posix.profile_tasks`, which ends each log with its 10 slowest tasks |
| Task templates | one per playbook, all but `bootstrap-fleet.yml`, which asks for a password. The dry run passes `--check --diff`. |
| Schedules | the nine above |

`scripts/semaphore-setup.sh` creates all of it over Semaphore's API and, run again, updates it in
place: change a schedule or add a playbook in its `templates` list, never only in the UI.
`linux/scripts/tests/test-semaphore-setup.sh` runs it against a fake API; eight mutation
entries prove its checks can fail. Not covered: the real API, and a run.

**How the container reaches the fleet.**

- It runs as root, which in a rootless container is the host's own user. So it reads the deploy
  key through `ansible.cfg` and `ssh_config` like a run by hand, and Semaphore's Key Store holds no key.
- This directory is mounted at its host path. The playbooks hand their own paths to tasks that run
  on pi-1 (the compose file, the backup's helper scripts), and those must mean the same file there.
- pi-1 is no `local` connection any more, because local would be the container. Semaphore uses the
  host's network and logs in to `127.0.0.1` with the deploy key. One-time, on pi-1:
  ```bash
  printf 'from="127.0.0.1,::1" %s\n' "$(cat linux/ansible/.ssh/id_ed25519.pub)" >> ~/.ssh/authorized_keys
  printf '127.0.0.1 %s\n' "$(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)" >> linux/ansible/.ssh/known_hosts
  ```
  and `ansible_host: 127.0.0.1` with `ansible_user` in `host_vars/pi-1/private.yml`.
- The image's Ansible is the full community package and is updated with the image. The tag is
  pinned in the compose file, and Renovate proposes each new one. The weekly update pulls what the
  live checkout pins. The host then recreates Semaphore after the run
  (`managed_compose_deferred_services`). So a merged bump is live after the next Sunday.

**A failed task reaches the phone.** Semaphore posts every finished task to a Home Assistant
webhook (`SEMAPHORE_SLACK_ALERT` and `SEMAPHORE_SLACK_URL` in `semaphore.env`, Slack's format,
and *Allow alerts* on the project). `packages/semaphore_alert.yaml` in the Home Assistant
configuration turns a failed one into a push and a persistent notification. The minimal companion
app gets a push only while it is connected. So the push is sent again every 30 minutes for a
day, until it is swiped away on the phone or that template's next run is green.

**A backup or update that stopped running reaches the phone too.** A run that never starts sends
no failure. The Pi was off at that hour, Semaphore is down, or the schedule is gone. So each green
*Back up to the NAS* and each green *Update the fleet* sets its `input_datetime.semaphore_*_last_ok`.
After 8 days without one, its `binary_sensor.semaphore_*_overdue` turns on. The phone is then told
every morning at 09:00, until that task is green. The package finds both tasks by their names.
`test-semaphore-setup.sh` fails when one is renamed. The three small lanes have no such watchdog.

**Nothing of it is published.** The logs name hosts and print what the hosts answered; they are in
Semaphore's database, the `semaphore-data` volume. The weekly backup takes it along. SQLite's own
backup writes a snapshot (`backup_sqlite_snapshots`). The snapshot is one of pi-1's
`backup_secret_paths`. So it reaches the NAS inside the age bundle.

**A host that is off does not stop the run** (2026-10-16). Under `serial: 1` every host is its own
batch, and Ansible ends a play when a whole batch fails (`playbook_executor.py`): one camera
switched off on a Sunday used to cost every host after it, pi-1 included, its update. `update.yml`
now pings the fleet first, updates only the hosts that answered (`fleet:&update_reachable`, in
inventory order), and fails at the end once per host that did not, so the journal still names it.
A host that answers but fails during its update still stops the run, as before.

**Reboot policy — two traps, both load-bearing:**

- **pi-1 reboots LAST and DELAYED** (`shutdown -r +5`). It is the
  control node: an inline reboot would kill the running playbook mid-report.
  Inventory order is load-bearing for this — keep pi-1 last in `fleet`.
- **The kernel-staleness check compares within the running kernel's FLAVOR.**
  This host runs `v8-16k+` while `ls -1v /lib/modules | tail -1` answers
  `v8-rt+` — a naive cross-flavor comparison would report "stale" forever
  and reboot-loop the Pi every Sunday. Debian Pis have no
  `/var/run/reboot-required` marker; Ubuntu hosts (sbc-1) DO write
  it, and it is the primary reboot signal there — Ubuntu kernel packages
  change the ABI suffix, which the flavor match alone would miss.

Remote hosts reboot inline (`ansible.builtin.reboot` + wait); `serial: 1`
means never two hosts down at once — pi-1 carries Home Assistant.

## Backups to the NAS

Since 2026-10-26, `playbooks/backup.yml` copies what git does not hold to the QNAP NAS every
Saturday. pi-1 is the hub: it mounts the NAS share over SMB for the run only, pulls each source
onto it, and unmounts it again.

| Source | On the NAS share | Encrypted by | Kept |
| --- | --- | --- | --- |
| Nextcloud AIO's Borg repo of srv-1 | `nextcloud/srv-1/borg/`, written there by AIO itself | Borg (the passphrase is in srv-1's secrets bundle) | the newest 3 archives, and the QTS snapshots |
| Home Assistant's newest backup (`config/backups/*.tar`) | `homeassistant/` | Home Assistant's backup key | the newest 8 |
| each host's `backup_secret_paths` | `secrets/<host>/<host>-<stamp>.tar.gz.age` | `age`, for `backup_age_recipients` | the newest 12 |

The host_vars that list the secrets are gitignored, so here is what they hold. srv-1:
`/etc/wireguard`, `/etc/garage`, `/root/sccache-s3-key.txt` (the client key, for
`garage key import` on a rebuilt Garage) and AIO's `configuration.json`. pi-1: the deploy key
(`linux/ansible/.ssh`), the host_vars, Home Assistant's `secrets.yaml` and `.storage/backup`,
and `site.local.env`.

Not copied, on purpose: Garage's buckets (the sccache cache refills; `release-assets` is
re-fetched against its pinned sha256s), the Context Chat index, and the cat cams' frames. Each cam's
settings are in [the Home Assistant README](../homeassistant/README.md#the-cat-cams).

**Nextcloud writes its own.** Since December 2026 srv-1 keeps no backup on its disk. It mounts
`nextcloud/srv-1` of the share at `/mnt/nas-nextcloud` (its fstab, the AutoBackups login in
`/etc/nextcloud-borg/nas.credentials`), and AIO's backup location points there. The empty mount
point is immutable, so an unmounted share fails the backup instead of filling the disk. With
`backup_nextcloud_on_nas: true` the weekly run copies nothing for the host and only reads the repo back.

**Why pi-1 pulls the rest**: srv-1 is on the internet; QTS allows SSH only
for administrators, while SMB takes a user who can see one share; and pi-1 already logs in to
srv-1 as root for the update.

**What fails the run**, each one loudly and after every other source was copied:

- **Nextcloud.** The host does not answer (down, or its SSH host key changed); the other
  sources still go and the share is still unmounted. AIO is writing its repo (`lock.roster`),
  or someone else holds `aio-lockfile`.
  The source is not a Borg repo, or its repo id is not the NAS copy's: a recreated repo mirrored
  with `--delete` would replace the copy's whole history (`-e backup_nextcloud_accept_new_repo=true`
  for a deliberate one). The copy still differs from the locked repo after the mirror, file
  times included: the share is mounted with `closetimeo=0`, because the kernel's deferred close
  lets the NAS stamp every file with its close time. AIO's
  newest archive is older than `backup_max_age_hours` (72).
- **Home Assistant.** The newest archive is not encrypted (it carries every token in `.storage`),
  is older than 72 h, or its NAS copy's sha256 differs.
- **Secrets.** A path is missing, or what `age` wrote is not an age file.
- **The target.** The NAS credentials file is not root's with mode 0600, or the target is not a
  CIFS mount, so a failed mount never fills the Pi's own disk. The mount is retried up to 5 times,
  30 s apart (`backup_nas_mount_retries`, `backup_nas_mount_delay`): a NAS that is waking its disks
  answers the first SMB request late and may close the connection (`mount error(112): Host is
  down`, seen 2026-11-14, when one try was all there was). A share that still does not mount
  ends the run with `BACKUP: FAILED the NAS share at: <step>; nothing was copied`.

**A failed run reaches the phone**, like every failed Semaphore task: [Semaphore UI](#semaphore-ui).
Before 2026-11-17 nothing pushed a failure, and three failed Saturdays went unseen.

**`aio-lockfile` is AIO's off switch.** While it exists, AIO's `backupscript.sh` skips every
daily backup ("Not continuing because aio-lockfile exists"), as AIO's own sync recipe intends.
The run writes `ansible-backup <stamp> <hub>` into it and removes it in an `always:`. A run that
was killed leaves it behind; the next run takes it over, reports it and removes it. A lockfile
without that marker belongs to someone else and stops the copy.

**AIO's daily backup has its own switch, and the copy only sees it a week later.** AIO backs up
at the time in `daily_backup_time`, a file in the mastercontainer's volume
(`/var/lib/docker/volumes/nextcloud_aio_mastercontainer/_data/data/` on srv-1): line 1 is the
time in UTC, an empty line 2 means automatic updates are on. Without the file AIO's `cron.sh`
never starts a backup; *Delete backup time* in the AIO interface removes it. It was gone from
2026-10-27 to 2026-11-17, so Nextcloud had no new archive for three weeks and every Saturday run
failed with `the newest archive is N h old; AIO stopped backing up`. It is `02:00` now: at
`04:00` UTC the backup ran into Sunday's update of srv-1 in winter. To check it and to put it
back (the watcher in the mastercontainer restarts `cron.sh` within seconds):

```bash
ssh -F ssh_config root@<srv-1> 'cat /var/lib/docker/volumes/nextcloud_aio_mastercontainer/_data/data/daily_backup_time'
ssh -F ssh_config root@<srv-1> 'docker exec -u www-data nextcloud-aio-mastercontainer \
  sh -c "printf \"02:00\n\n\" > /mnt/docker-aio-config/data/daily_backup_time"'
```

A backup right now, by AIO's own script (Nextcloud is down while Borg runs, a few minutes):

```bash
ssh -F ssh_config root@<srv-1> 'docker exec --env DAILY_BACKUP=1 --env START_CONTAINERS=1 \
  nextcloud-aio-mastercontainer /daily-backup.sh'
```

**The NAS copy of the repo is for restoring only.** Borg's FAQ: two repos with one id must never
both be written, because that is data loss and AES counter reuse. Never point a running AIO at
the NAS copy while srv-1's AIO still writes the original.

**The snapshots are the history.** The repo is a mirror and the share is writable by pi-1's user,
so only the QTS snapshots protect against a damaged repo mirrored over a good copy, or a hub that
was taken over. That user cannot delete a snapshot.

### One-time setup

1. **The NAS (QTS web UI).** Create a shared folder on a thin or thick volume (a static volume
   takes no snapshots) and a user outside the administrators group with read/write on it. Here
   they are `AutoBackups` and `Auto_Backups`; the user also reads the shares open to everyone
   (`Public`, `Multimedia`), which the owner accepted. Snapshots: Storage & Snapshots →
   Storage/Snapshots → the volume → Snapshot → Snapshot Manager → Schedule Snapshot, weekly on
   Sunday after the Saturday run, retention a fixed number of 8. QTS snapshots the whole volume.
2. **The credentials on pi-1**, root's alone (the run checks), then a test mount that writes:
   ```bash
   sudo install -d -m 700 /etc/ansible-backup
   sudo install -m 600 /dev/null /etc/ansible-backup/nas.credentials
   sudoedit /etc/ansible-backup/nas.credentials   # two lines: username=..., password=...
   sudo mount -t cifs //<nas-address>/AutoBackups /mnt/nas-backup \
     -o credentials=/etc/ansible-backup/nas.credentials,uid=$(id -u),gid=$(id -g)
   touch /mnt/nas-backup/.t && rm /mnt/nas-backup/.t && sudo umount /mnt/nas-backup
   ```
   `mount error(2)` with `BAD_NETWORK_NAME` in `dmesg` is a share name the NAS does not have; a
   wrong password fails earlier, with `error(13)`. Put the share into `backup_nas_share`.
3. **The age key**: `age-keygen` with no `-o` prints the key and writes no file, so pi-1 is fine.
   Copy all three lines into the password manager and put the `age1...` public key into
   `backup_age_recipients` in `host_vars/pi-1/private.yml`. The `AGE-SECRET-KEY-...` line goes nowhere
   else: that one key opens every bundle, and the bundles hold the Borg passphrase and the Home
   Assistant backup key.
4. **Home Assistant encrypts its own backups**: Settings → System → Backups → Backup settings →
   Locations → *This system* → encryption on, and its emergency kit (the backup key) into the
   password manager. Since 2025.2 encryption is chosen per location, and local was off. Older
   archives stay unencrypted and are never copied; Home Assistant's retention of 3 drops them.
5. **Arm it** with `scripts/semaphore-setup.sh`, and start the first copy from Semaphore, *Back up
   to the NAS*. It moves the whole repo over WireGuard; later runs move only new Borg segments.

The host_vars keys: `backup_nas_share`, `backup_nas_credentials`, `backup_nas_mount_opts` (extra
CIFS options, e.g. `seal`), `backup_nas_mount_retries` and `backup_nas_mount_delay` (5 retries,
30 s apart), `backup_age_recipients`, `backup_homeassistant` and
`backup_homeassistant_dir`, `backup_secret_paths`, `backup_nextcloud_on_nas`, `backup_nextcloud_aio_repo` and
`backup_nextcloud_aio_archives_list`, `backup_max_age_hours`, `backup_homeassistant_keep`,
`backup_secrets_keep`, and `backup_sqlite_snapshots` (`src` and `dest` of each database of the hub
that is snapshotted before the bundle; the backup makes each `dest`'s directory). The template is `host_vars/private.yml.example`.

**The monitoring's data.** With `backup_monitoring_data` set in pi-1's `main.yml`, the weekly run stops Prometheus
and Loki. It copies their volumes and starts them again. The start sits in an `always` block, so it runs even if
the copy fails ([`tasks/backup-monitoring.yml`](tasks/backup-monitoring.yml)).

The volumes are in `backup_monitoring_volumes`, and the staging directory is in `backup_monitoring_stage`. Both
are in pi-1's `private.yml`. The two tars are also in `backup_secret_paths`, so they enter the bundle. The run
removes them once bundled.

The test `tests/test-backup-playbook.sh` checks three things with a fake `nerdctl`: the order of stop, copy and
start; the file in the bundle; and the restart after a failed copy.

### Reading the copies back

At the end of each run, with the share still mounted, [`scripts/backup_verify.py`](scripts/backup_verify.py) reads the
newest copy of each source back:

- the age bundle's header names every key of `backup_age_recipients`, and a payload follows it;
- Home Assistant's archive opens, and its `backup.json` has a name and a date;
- the Borg mirror has its `config` and an index.

It needs no key. So it proves a copy whole and current, not that it decrypts; the key stays in the password manager.
node_exporter's textfile collector takes the result. Prometheus raises `BackupCopyBroken` and `BackupCopyStale` on it
([monitoring](../monitoring/README.md#alerts)).

NAS copies retry. The three rsync steps (the Nextcloud mirror, its check, the Home Assistant archive) make three
attempts in all. A minute lies between them: `backup_rsync_retries` and `backup_rsync_retry_delay`. A short NAS
hiccup, such as EAGAIN on the CIFS mount, then no longer ends the run.

### Restoring

- **Nextcloud**: copy `nextcloud/srv-1/borg` (from the share or a snapshot) to the new host,
  start a fresh AIO and choose *Restore former AIO instance from backup* with the folder that
  holds `borg` and the passphrase, `borg_backup_password` in the bundle's `configuration.json`.
  That is AIO's own migration path.
- **Home Assistant**: onboard a fresh instance, choose *Restore from backup*, upload the `.tar`
  and give it the backup key, which is in the password manager and in the bundle's
  `.storage/backup`.
- **Secrets**: `age -d -i backup-key.txt <host>-<stamp>.tar.gz.age | tar -xzf - -C <dir>`. The
  paths inside are the absolute ones without their leading `/`.

### Tests

`linux/scripts/tests/test-ansible-backup.sh` covers the two helpers with a fake `age`: the newest
Home Assistant archive by its own date, its encryption and its age; a bundle that never holds
plaintext and leaves nothing behind when a path is missing or `age` misbehaves. Seven
mutation recipes prove those checks can fail.

`tests/test-backup-playbook.sh` runs the playbook itself against a local fake AIO host, a fake
Home Assistant and a temporary directory standing in for the NAS, with a real `age` key. It needs
the venv and `age`, so it is not one of the auto-discovered suites: run it by hand after a change
to the playbook. It covers the mirror, deletions, retention, `lock.roster`, a foreign and a stale
`aio-lockfile`, a recreated repo, an AIO that stopped backing up, an unreachable AIO host and an
unencrypted archive.

Not covered by any test: the CIFS mount and the QTS snapshots, which live on the NAS, and a
restore. Restore one archive of each kind by hand once a quarter.


## GitHub repositories on the NAS

Since December 2026, `playbooks/backup-github.yml` copies every GitHub repository of the gh login on pi-1 to the NAS.
Archived ones are left out; forks are copied. In 2026-12 that is 22 repositories, about 7 GB.

Semaphore starts it every night at 01:15. It writes a set only once the newest is 71 hours old. So a set comes every
third night, and a missed night is caught up the next. The newest 3 sets stay; an older one is deleted once a new one
is finished.

pi-1 keeps a mirror clone of each repository in its own state directory. The first run cloned it all in 25 minutes; a
later one fetches only what is new, in about 5. Each set is a plain copy of those mirrors in `github/<stamp>/`: every
branch, tag and commit. A set gets its name only once each copy has the same branches and tags as its mirror, with
each one's commit in it. Until then it is marked unfinished, and the next run deletes it. gh hands git the login, so a
private repository is copied too.

Issues, pull requests, releases and wikis are not in a set: they live in GitHub, not in git. The run tells
node_exporter when the newest set was written, and `GitHubBackupStale` fires when it is older than 4 days. To write a
set now, pass github_backup_force=true.

To restore, mount the share and clone the copy from its set. To put a repository back on GitHub, push the copy
with a mirror push.

## Checks

[`.github/workflows/ansible.yml`](../../.github/workflows/ansible.yml) runs when a pull request into
`develop` or `main`, or a push to `develop`, changes this directory, `../monitoring` or a suite that runs a playbook. It
runs the alert rules' tests and [`scripts/check-playbooks.sh`](scripts/check-playbooks.sh) with
[the locked Ansible](../../docs/gates-image.md#the-ansible-lock). The script checks every playbook's syntax, runs
ansible-lint with [`.ansible-lint`](.ansible-lint) and [`.yamllint`](.yamllint), and runs those suites. The playbooks
parse without the gitignored host_vars. On pi-1, run ansible-lint in a throwaway container:

```bash
pi-heavy nerdctl run --rm -v "$PWD:/w:ro" -w /w docker.io/library/python:3.13-slim \
  sh -c 'pip install -q -r requirements.txt -r requirements-lint.txt && ansible-lint playbooks tasks'
```

**Drift.** [`scripts/drift_check.py`](scripts/drift_check.py) runs the two monitoring playbooks with `--check` and
Ansible's JSON callback. It fails when a task would change something. Semaphore runs it as *Check for drift*. A host
changed by hand, or an unfinished run, then reaches the phone like any failed task. `update.yml` is left out:
its dry run always has packages to install.

The config skips two house-style rules (task names that lead with a template, and lower-case ones). It only warns on
the `curl` calls to the Tasmota plugs and the bitShake reader, the venv's `state: latest`, and one Jinja spacing.

## Layout

| Path | What |
| --- | --- |
| `ansible.cfg` | Inventory path, strict host-key checking, ssh_config wiring |
| `ssh_config` | Deploy key + known_hosts for remote hosts |
| `inventory/hosts.yml` | The fleet |
| `playbooks/` | What to run |
| `inventory/group_vars/` | the monitoring's ports and pinned versions |
| `files/` | files the playbooks copy to the hosts (node_exporter's compose file) |
| `tasks/` | Task files the playbooks include (Garage, the backup's sources, nerdctl-full for a host without a runtime) |
| `scripts/` | Semaphore's project setup, the backup's helpers and the host setup scripts |
| `tests/` | `test-backup-playbook.sh`, run by hand |

## Secrets for remote hosts

```bash
ssh-keygen -t ed25519 -f .ssh/id_ed25519     # distribute the .pub to the fleet
ssh-keyscan <host> >> .ssh/known_hosts
```

A host whose key changed fails with `REMOTE HOST IDENTIFICATION HAS CHANGED`. Replace the line
only after the host's own console shows the fingerprint the network now sends:

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub              # on the host itself
ssh-keyscan -t ed25519 <ip> | ssh-keygen -lf -                 # here: must match
ssh-keygen -f .ssh/known_hosts -R <ip> && ssh-keyscan -t ed25519 <ip> >> .ssh/known_hosts
```

Vault-encrypted vars: `ansible-vault create secret-vars.yml`, then run with
`--ask-vault-pass` or `--vault-password-file`. `.ssh/` and retry files are
gitignored.

## Notes worth keeping

- **`ansible` vs `ansible-core`**: the community package (installed here)
  bundles ~90 maintained collections; bare `ansible-core` is just the engine
  plus `ansible.builtin`. Install extra collections into `~/.ansible/collections`
  with `ansible-galaxy collection install <name>`.
- **Upgrade cadence**: the community package follows the
  [Ansible release cycle](https://docs.ansible.com/ansible-community-docs/latest/community/8_release_and_maintenance.html)
  (2 majors per year, e.g. core 2.20/2.21 in the 14.x series); core minors
  land as needed.
- **Devel docs**: upstream lives at
  [github.com/ansible/ansible](https://github.com/ansible/ansible) — the repo
  this stack tracks. It is the engine source, not the thing to install.
- **PyYAML here ships with the C ext** (`pyyaml 6.0.3 (with libyaml)`) — aarch64
  wheels resolved cleanly, no toolchain needed (unlike the riscv64 case).
- The official EE images (`ghcr.io/ansible-community/community-ee-*`) are
  **amd64-only** — unusable on an aarch64 Pi. `semaphoreui/semaphore` is
  published for arm64.
