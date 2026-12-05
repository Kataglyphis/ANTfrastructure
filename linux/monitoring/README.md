# Monitoring the fleet: Prometheus, Alertmanager, Grafana

Every host in the [Ansible inventory](../ansible/inventory/hosts.yml) serves metrics, and pi-1 collects them, shows them and
sends alerts to the phone. Ansible sets up both sides from Semaphore every night, so a host added to the inventory is
monitored the next morning.

| Part | Where | Port | Set up by |
| --- | --- | --- | --- |
| node_exporter | every Linux host (`linux` group), a container `prom/node-exporter` | 9100 | [`monitoring-agents.yml`](../ansible/playbooks/monitoring-agents.yml) |
| windows_exporter | every Windows host (`windows` group), a service from the MSI | 9182 | [`monitoring-agents.yml`](../ansible/playbooks/monitoring-agents.yml) |
| Prometheus | pi-1 (`monitoring` group), a container beside Home Assistant | 9090 on localhost, HTTPS 9443 | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |
| Alertmanager | pi-1 | 9093 on localhost, HTTPS 9444 | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |
| Grafana | pi-1 | 3001 on localhost, HTTPS 3444 ([Access](#access)) | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |
| Caddy | pi-1, HTTPS in front of the four pages | 3443, 3444, 9443, 9444 | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |
| smartctl_exporter | each host with `smart_device` in its `main.yml` (pi-1's SSD), a privileged container | 9633 | [`monitoring-agents.yml`](../ansible/playbooks/monitoring-agents.yml) |
| blackbox_exporter | pi-1, for the [services](#services) | 9115, localhost only | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |

## Access

Every page is HTTPS through Caddy ([`caddy/Caddyfile`](caddy/Caddyfile)), a container beside the others. Each service
itself listens on `127.0.0.1` only, so the plain ports no longer answer from the network.

| Page | Address | Login |
| --- | --- | --- |
| Semaphore | `https://<pi-1>:3443` | Semaphore's own |
| Grafana | `https://<pi-1>:3444` | Grafana's own, `admin` |
| Prometheus | `https://<pi-1>:9443` | `admin` and the password in the gitignored `../homeassistant/monitoring-web-password` |
| Alertmanager | `https://<pi-1>:9444` | the same |

The four ports are open to `monitoring_trusted_networks` only. The certificates come from Caddy's own CA, which lives
in the `caddy-data` volume: nothing is asked of Let's Encrypt, and nothing leaves the home network. A browser warns once
per device. To end the warning, install Caddy's root on the device; it is
`.../volumes/default/homeassistant_caddy-data/_data/caddy/pki/authorities/local/root.crt` in nerdctl's data on pi-1.
The server playbook writes the password once and hashes it with Caddy, on stdin. A new password in the file makes the
next run hash it again. The phone's alert messages name these ports.

Grafana's first password is in the gitignored `../homeassistant/grafana-admin-password`. The server playbook writes that
file once, and Grafana's first start makes the login from it. Change the password in Grafana; after that the file no
longer holds it, and Grafana never reads it again.

## The exporters

**Linux.** node_exporter runs from the image pinned in
[`../ansible/files/node-exporter/compose.yaml`](../ansible/files/node-exporter/compose.yaml). It runs under Docker where the
host has it (srv-1), and under rootful nerdctl everywhere else. The host network and PID namespace make it report the
host, and `/` is mounted read-only at `/host`. The systemd collector reads the host's D-Bus for the `SystemdUnitFailed`
alert. A host with neither Docker nor nerdctl gets nerdctl-full in `/usr/local`, the release in
`nerdctl_full_version`, with rootful containerd as pi-2 has it (catcam-2 and himbeergsaelzweckle got it this way). Upgrades of nerdctl itself
stay with [`install-nerdctl-full.sh`](../host-config/install-nerdctl-full.sh). The container has no memory cap. The
Raspberry Pi firmware turns the memory cgroup off by default, and runc then refuses to start a capped container.

**What node_exporter cannot read itself.** [`fleet-textfile.sh`](../ansible/files/node-exporter/fleet-textfile.sh)
writes it for the textfile collector, from two timers. Every minute it writes the Pi's throttling from `vcgencmd
get_throttled`: under-voltage, a capped clock, throttling and the soft temperature limit, each now and since boot. It
also writes since when `/var/run/reboot-required` has asked for a reboot. Every hour it writes how many packages apt
would upgrade. Debian on the Pis writes no reboot marker; `update.yml` decides those reboots from the kernel itself.
On a host with `fritzbox_address` in its private.yml (pi-1), it also asks the router every minute over UPnP, which
needs no login. It writes whether the link and the connection are up, the connection's uptime, the line's synced
speed and the bytes through the WAN.

**The disks' health.** A host with `smart_device` in its tracked `host_vars/<host>/main.yml` runs the SMART exporter
from [`../ansible/files/smartctl-exporter/compose.yaml`](../ansible/files/smartctl-exporter/compose.yaml). It reads that
one device every 5 minutes; a USB bridge needs its type after a semicolon (pi-1 and himbeergsaelzweckle, each on a USB SSD: `/dev/sda;sat`). pi-1's bridge
reports the SSD asleep when it is not, so the exporter skips its power-mode check. The image is built for amd64 and
arm64 only, so sbc-1 (riscv64) has none. srv-1 is a virtual machine and the other Pis run from SD cards, and none of
them report SMART. Both exporters start through [`tasks/compose-service.yml`](../ansible/tasks/compose-service.yml),
which recreates a container only on a new file, a new pin or a stop.

**The journal on disk.** A host with `journal_persistent_max_use` in its host_vars keeps its journal in
`/var/log/journal`, capped at that size (pi-1: 500M). Raspberry Pi OS keeps it in RAM, so after a watchdog reboot
`journalctl -b -1` used to be empty.

**Windows.** windows_exporter comes from the release's MSI, arm64 or amd64 as the host is. A new
`windows_exporter_version` upgrades it in place, and the installers of earlier versions are deleted. The MSI's own firewall rule would open the port to every machine, so
the playbook makes one for the monitoring host and disables any other inbound rule on that port. A host that runs IIS
or MSSQL gets more collectors through `windows_exporter_collectors` in its host_vars, for example `[defaults],iis`.

**The firewall.** 9100 answers the monitoring host only: an allow from it and a deny for the rest, inserted first in
ufw. A host without a firewall (pi-2, catcam-2 and himbeergsaelzweckle had none) gets ufw. It keeps SSH open to everyone and everything else
open to `monitoring_trusted_networks`, as it was before, and routed traffic stays allowed so containers keep their
network. The monitoring host's address and the trusted networks are `monitoring_address` and
`monitoring_trusted_networks` in its gitignored host_vars.

**Units a host must not run.** `disabled_units` in a host's host_vars lists them, and the nightly run stops and masks
them and clears their failed state, so `SystemdUnitFailed` names only real failures. The first alerts on 2026-12-01
found three: nginx on pi-1, multipathd and apport's crash upload on sbc-1 (the fleet's README says why).

## The server

The four containers are services in [`../homeassistant/compose.yaml`](../homeassistant/compose.yaml) on the host
network, each with a memory cap. Their configuration is this directory, mounted read-only:

| Path | What |
| --- | --- |
| `prometheus/prometheus.yml` | scrape every 30 s, the target files, the rules, Alertmanager; 30 days of data |
| `prometheus/rules/` | the alerts: `hosts.yml` (down, disk, memory, CPU, units), `health.yml`, `services.yml`, `monitoring.yml` |
| `prometheus/tests/rules_test.yml` | the alerts' unit tests ([Tests](#tests)) |
| `blackbox/blackbox.yml` | how the services are checked |
| `alertmanager/alertmanager.yml` | one route to Home Assistant, a resolved message, a firing alert sent again every 4 hours |
| `grafana/provisioning/` | Prometheus as the datasource, and the folder *Fleet* with the dashboards |
| `generated/` (gitignored) | what the server playbook writes: the targets and probes, the webhook's URL, Semaphore's metrics password, the dashboards |

**The targets come from the inventory.** The playbook writes one entry per host into `generated/targets/node.json`
and `windows.json`. The address is the one Ansible reaches the host at, and the `instance` label is the inventory
name. Prometheus rereads the files when they change. The playbook then waits until every inventory host is a target.

The weekly update pulls and recreates the containers with Home Assistant (`managed_compose_services` in pi-1's
host_vars).

## Alerts

| Alert | When | For |
| --- | --- | --- |
| `HostDown` | an exporter does not answer | 5 min |
| `DiskAlmostFull` | a filesystem is over 90 % full | 10 min |
| `MemoryHigh` | memory is over 90 % used | 15 min |
| `CpuHigh` | CPU is over 90 % busy | 15 min |
| `SystemdUnitFailed` | a systemd unit is failed | 5 min |
| `WindowsServiceNotRunning` | `sshd` on Windows is not running; Ansible reaches Windows only through it | 5 min |
| `PiUnderVoltage` | a Pi runs on too little power | 5 min |
| `PiThrottled` | a Pi caps or throttles its CPU, mostly from heat | 15 min |
| `TemperatureHigh` | a sensor reads over 80 °C; over 150 °C is a broken sensor (sbc-1 has one) and is ignored | 15 min |
| `ControlNodeMemoryLow` | pi-1 has under 1.5 GB available, the line in `~/AGENTS.md` | 3 min |
| `SwapThrashing` | over 200 pages a second move through swap | 10 min |
| `OomKill` | the kernel ended a process for want of memory | at once |
| `HostRebooted` | a host rebooted outside the Sunday update (02:00–06:00 UTC) | at once |
| `DiskFillsUp` | a filesystem under half free is full in under three days at its 6-hour rate | 1 h |
| `FilesystemReadOnly` | a filesystem went read-only | 5 min |
| `RebootPendingLong` | a host has asked for a reboot for over 8 days | at once |
| `DiskSmartFailing` | a disk's own SMART verdict is failed | 10 min |
| `DiskSectorsReallocated` | a disk moved sectors away from bad ones within a day | at once |
| `DiskWornOut` | an SSD's wear value is within 20 of its vendor's threshold | at once |
| `DiskHot` | a disk is over 60 °C | 30 min |
| `ServiceDown` | a [probed service](#services) does not answer | 5 min |
| `InternetDown` | the router reports the link or the connection down | 3 min |
| `RouterUnreachable` | the router does not answer its UPnP status | 5 min |
| `InternetReconnected` | the connection came up again (the line may do so once a night by itself) | at once |
| `CertificateExpiresSoon` | a probed certificate expires in under 36 hours | 1 h |
| `BackupCopyBroken` | the newest copy of a source on the NAS did not read back whole ([fleet README](../ansible/README.md#reading-the-copies-back)) | at once |
| `BackupCopyStale` | the newest copy of a source on the NAS is over 8 days old | at once |
| `Watchdog` | always; [srv-1](#watchdog) looks for it, the phone never gets it | always |
| `AlertDeliveryFailing` | Alertmanager cannot deliver; since it delivers this one the same way, look in Grafana | 15 min |
| `AlertRulesFailing`, `MonitoringConfigNotLoaded` | a rule cannot be evaluated, or a new config did not load | 5 min |
| `SemaphoreTaskHangs` | a Semaphore task has run over 3 hours and blocks the project's one slot | 3 h |

A short-lived Let's Encrypt certificate lasts under 7 days, and Caddy renews it at about 2.2 days left. So 36 hours
means its renewal failed, and a 90-day certificate is still reported a day and a half ahead.

Alertmanager posts each alert to a Home Assistant webhook. The webhook's id is `alertmanager_webhook_id` in
Home Assistant's `secrets.yaml`, and the server playbook reads it from there. The package
[`prometheus_alert.yaml`](../homeassistant/config/packages/prometheus_alert.yaml) turns a firing alert into a push and
a persistent notification, and its end into a push that replaces it. A repeat every 4 hours does not ring again.

**One outage, one alert.** Every target carries a `host` label: the inventory name for an exporter, and for a probe
the host that serves it (`host` in `monitoring_probes`; a device without one is its own host). While `HostDown` fires
for a host, Alertmanager holds back every other alert with the same `host`. While `ControlNodeMemoryLow` fires, it holds
back pi-1's `ServiceDown` alerts, which a starved pi-1 causes. While `InternetDown` fires, it holds back the probes
of `host: internet` (`internet-dns`, `internet-https`). A held-back alert still shows at port 9093.

**Warnings wait for the morning.** An alert with `severity: warning` is not sent between 22:00 and 07:00 Berlin
time; if it still fires at 07:00 it is sent then. A critical alert (a host or service down, power, memory on pi-1, a
read-only disk) is sent at any hour.

To silence an alert, for example during work on a host, open Alertmanager at `https://<pi-1>:9444`, choose *New
Silence* and match on `instance`.

## Services

The blackbox exporter checks what the hosts serve, from pi-1: web pages over HTTP or HTTPS, and ports over TCP. The
list is `monitoring_probes` in the monitoring host's gitignored host_vars, since it names home addresses. Each probe
has a `name` (its `instance` label), a `target` (a URL, or `host:port`), a `module`, and the `host` that serves it:

| Module | Checks |
| --- | --- |
| `http_2xx` (default) | the page answers 2xx after redirects; an HTTPS certificate must be valid |
| `http_self_signed` | the same, the certificate's chain unchecked; its expiry still counts (the webserver) |
| `https_local_ca` | the Caddy pages: the chain is checked against Caddy's root (`generated/trust/`, written by the server run); 200 or 401 where a login is asked |
| `tcp_connect` | the port accepts a connection (the NAS share, Garage, MQTT) |
| `dns_external` | a resolver outside the home network answers a name (`internet-dns`) |

On 2026-12-01 these are Home Assistant, Semaphore, Grafana, the webserver, the three cat cams, the three Tasmota plugs,
the bitShake reader, Nextcloud, the NAS share, Garage and MQTT. A new probe is a line in the list; the next night's
server run picks it up.

## Semaphore

Semaphore serves `/api/metrics` behind a login of its own, `SEMAPHORE_METRICS_USERNAME` and
`SEMAPHORE_METRICS_PASSWORD` in the gitignored `../homeassistant/semaphore.env`. The server playbook hands the password
to Prometheus as a file. Semaphore 2.20 reports little there: the tasks running, which `SemaphoreTaskHangs` reads.
A failed task already reaches the phone through Semaphore's own alert.

## Dashboards

**Fleet overview** ([`grafana/dashboards/fleet-overview.json`](grafana/dashboards/fleet-overview.json)) is kept in this
repository and is the page to open first. It shows the hosts and services up, the alerts firing, the internet and the
backups at a glance. Below come each host's CPU, memory, temperatures, disks, swap and throttling, the WAN traffic
against the line's speed, and the power Home Assistant measures. Red marks show each reboot, orange
marks each Semaphore task's start (updates, backups, deploys), so a rise in a graph can be set against them. A task
shorter than Prometheus' 30-second scrape may leave no mark. A change to the JSON goes live with the next server
run. Grafana does not save edits made in its UI to a provisioned dashboard: save them as a copy, or change the JSON.

The server playbook also downloads two dashboards from grafana.com at a pinned revision. They are *Node Exporter Full*
(1860) and *Windows Server Status Dashboard* (16523). It gives them the one datasource there is. windows_exporter 0.30
renamed two metrics the Windows dashboard reads, and the playbook rewrites those. A few of its panels still read
metrics that windows_exporter no longer has (the CPU's frequency in MHz, virtual memory, processes), so those stay empty.

## Home Assistant

[`prometheus_export.yaml`](../homeassistant/config/packages/prometheus_export.yaml) has Home Assistant serve its power
and energy sensors at `/api/prometheus`: the Tasmota and TP-Link plugs, the bitShake reader, the solar inverter, and
the grid's import and export. Phones and every other sensor stay out. The endpoint needs a long-lived token. Make one
in Home Assistant under your profile, *Security*, *Long-lived access tokens*. Then, on pi-1:

```bash
 ~/ANTfrastructure/linux/monitoring/set-homeassistant-token.sh '<token>'   # the leading space keeps it out of the history
```

[`set-homeassistant-token.sh`](set-homeassistant-token.sh) asks Home Assistant once whether it accepts the token, and
stores nothing if it does not: a few refused logins get an address banned, 127.0.0.1 too. It writes the gitignored
`../homeassistant/prometheus-token`, runs the server playbook, and waits until Prometheus reads the sensors. Until then
the `homeassistant` job has no target and the energy panel stays empty.

## Backup

The weekly *Back up to the NAS* takes a snapshot of Grafana's database, with its users, its password and what was
changed in its UI, into pi-1's encrypted bundle (`backup_sqlite_snapshots` in pi-1's host_vars). The dashboards and all
configuration are in this repository. The weekly run also copies Prometheus' and Loki's volumes (about 150 MB, 30 days)
into the same encrypted bundle: both stores stop for that copy, which takes about a minute on Saturdays at 07:00, and
start again even when the copy fails ([`tasks/backup-monitoring.yml`](../ansible/tasks/backup-monitoring.yml)).
A restore is by hand: unpack the two tars into the volumes' directories while the stores are stopped.

## Versions

node_exporter's image is pinned in its compose file, the other containers in theirs, and Renovate proposes new ones. windows_exporter and nerdctl-full are host tools: their pins are `WINDOWS_EXPORTER_VERSION` and `NERDCTL_FULL_VERSION` in [`tool-pins.env`](../scripts/01-core/tool-pins.env), which Renovate reads. Ansible reads them through Semaphore's mount of that file. The dashboards' revisions are pinned by hand.

## Adding a host

Add it to the inventory as in [the fleet's README](../ansible/README.md#the-fleet-and-keeping-it-up-to-date). The next
night *Deploy the exporters* (02:17) sets it up and *Deploy the monitoring server* (02:47) adds it to Prometheus.
Or start the two templates in Semaphore by hand, in that order.

## Logs

Loki on pi-1 keeps the systemd journal of each host for 30 days ([`loki/loki.yml`](loki/loki.yml)). It runs beside
Prometheus and is reached through Caddy on port 3445, with the monitoring login. Grafana reads it through the Loki
datasource (Explore, then Loki). The labels are `host`, `unit` and `level`, for example `{job="journal", host="srv-1"}`.

Each host with `logs_to_loki` (by default amd64 and arm64) runs Alloy from [`files/alloy/`](../ansible/files/alloy/).
Alloy reads `/var/log/journal` and `/run/log/journal` and pushes them to Loki. It checks Caddy's certificate against
Caddy's own root, copied to `/etc/alloy/caddy-root.crt` by the agents run, so the login never goes to an unverified server.

**Not in Loki:** the output of containers. Their logs are written as JSON files by the container engine, not to the
journal, so Home Assistant's, Semaphore's, Caddy's and Prometheus' logs stay in their own places. sbc-1 has no Alloy
image (riscv64), and pi-2 runs without it on purpose: Alloy took about 200 MB of its 1 GB.

## Tests

Each case in `prometheus/tests/rules_test.yml` feeds made-up series to the alerts and names the ones it expects. The
cases cover windows_exporter 0.32's names, the broken sensor, pi-1's memory line, the Sunday reboot window and the
short-lived certificates. On pi-1:
`nerdctl exec prometheus promtool test rules /etc/prometheus/config/tests/rules_test.yml`. CI runs them too
([Checks](../ansible/README.md#checks)).

## Watchdog

Everything above runs on pi-1, so a pi-1 that hangs could raise no alert about itself. srv-1 watches it:
[`fleet-watchdog.sh`](../ansible/files/fleet-watchdog/fleet-watchdog.sh) runs every 5 minutes from a timer. It asks
Alertmanager, behind Caddy with the web login, for the `Watchdog` alert. That alert always fires (`rules/monitoring.yml`)
and goes to no receiver, so it never reaches the phone. Found, it proves Prometheus evaluates the rules and Alertmanager
holds them. The script also asks Home Assistant, which carries the phone's push.

After three misses in a row, about 15 minutes, it sends one Nextcloud notification with `occ notification:generate`. The
Nextcloud app pushes it to the phone, also away from home; no account outside the house is needed. When both answer
again it says so once. The host is the one with `fleet_watchdog: true` in its `main.yml`; the Nextcloud user is
`fleet_watchdog_nextcloud_user` in its `private.yml`. pi-1 watches srv-1 the other way, through `HostDown`.

A power cut or an internet outage at home silences both hosts at once; only a watcher outside the house would see it.

## Not covered

Traces, application metrics, and TLS or a login on the exporters; the firewall is their only protection.
A power cut or internet outage at home silences pi-1 and its [watchdog](#watchdog) together.
