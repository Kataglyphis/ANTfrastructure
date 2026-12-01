# Monitoring the fleet: Prometheus, Alertmanager, Grafana

Every host in the [Ansible inventory](../ansible/inventory/hosts.yml) serves metrics, and pi-1 collects them, shows them and
sends alerts to the phone. Ansible sets up both sides from Semaphore every night, so a host added to the inventory is
monitored the next morning.

| Part | Where | Port | Set up by |
| --- | --- | --- | --- |
| node_exporter | every Linux host (`linux` group), a container `prom/node-exporter` | 9100 | [`monitoring-agents.yml`](../ansible/playbooks/monitoring-agents.yml) |
| windows_exporter | every Windows host (`windows` group), a service from the MSI | 9182 | [`monitoring-agents.yml`](../ansible/playbooks/monitoring-agents.yml) |
| Prometheus | pi-1 (`monitoring` group), a container beside Home Assistant | 9090 | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |
| Alertmanager | pi-1 | 9093 | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |
| Grafana | pi-1 | 3001 (3000 is Semaphore's) | [`monitoring-server.yml`](../ansible/playbooks/monitoring-server.yml) |

Open `http://<pi-1>:3001` for Grafana as `admin`. The first password is in the gitignored
`../homeassistant/grafana-admin-password`. The server playbook writes that file once, and Grafana's first start makes the
login from it. Change the password in Grafana; after that the file no longer holds it, and Grafana never reads it again. Prometheus is `http://<pi-1>:9090` and Alertmanager
`http://<pi-1>:9093`. All three are open to the trusted networks only.

## The exporters

**Linux.** node_exporter runs from the image pinned in
[`../ansible/files/node-exporter/compose.yaml`](../ansible/files/node-exporter/compose.yaml). It runs under Docker where the
host has it (srv-1), and under rootful nerdctl everywhere else. The host network and PID namespace make it report the
host, and `/` is mounted read-only at `/host`. The systemd collector reads the host's D-Bus for the `SystemdUnitFailed`
alert. A host with neither Docker nor nerdctl gets nerdctl-full in `/usr/local`, the release in
`nerdctl_full_version`, with rootful containerd as pi-2 has it (catcam-2 got it this way). Upgrades of nerdctl itself
stay with [`install-nerdctl-full.sh`](../host-config/install-nerdctl-full.sh). The container has no memory cap. The
Raspberry Pi firmware turns the memory cgroup off by default, and runc then refuses to start a capped container.

**Windows.** windows_exporter comes from the release's MSI, arm64 or amd64 as the host is. A new
`windows_exporter_version` upgrades it in place. The MSI's own firewall rule would open the port to every machine, so
the playbook makes one for the monitoring host and disables any other inbound rule on that port. A host that runs IIS
or MSSQL gets more collectors through `windows_exporter_collectors` in its host_vars, for example `[defaults],iis`.

**The firewall.** 9100 answers the monitoring host only: an allow from it and a deny for the rest, inserted first in
ufw. A host without a firewall (pi-2 and catcam-2 had none) gets ufw. It keeps SSH open to everyone and everything else
open to `monitoring_trusted_networks`, as it was before, and routed traffic stays allowed so containers keep their
network. The monitoring host's address and the trusted networks are `monitoring_address` and
`monitoring_trusted_networks` in its gitignored host_vars.

**Units a host must not run.** `disabled_units` in a host's host_vars lists them, and the nightly run stops and masks
them and clears their failed state, so `SystemdUnitFailed` names only real failures. The first alerts on 2026-12-01
found three: nginx on pi-1, multipathd and apport's crash upload on sbc-1 (the fleet's README says why).

## The server

The three containers are services in [`../homeassistant/compose.yaml`](../homeassistant/compose.yaml) on the host
network, each with a memory cap. Their configuration is this directory, mounted read-only:

| Path | What |
| --- | --- |
| `prometheus/prometheus.yml` | scrape every 30 s, the target files, the rules, Alertmanager; 30 days of data |
| `prometheus/rules/hosts.yml` | the alerts |
| `alertmanager/alertmanager.yml` | one route to Home Assistant, a resolved message, a firing alert sent again every 4 hours |
| `grafana/provisioning/` | Prometheus as the datasource, and the folder *Fleet* with the dashboards |
| `generated/` (gitignored) | what the server playbook writes: the targets, the webhook's URL, the dashboards |

**The targets come from the inventory.** The playbook writes one entry per host into `generated/targets/node.json`
and `windows.json`. The address is the one Ansible reaches the host at, and the `instance` label is the inventory
name. Prometheus rereads the files when they change. The playbook then waits until every inventory host is a target.

The weekly update pulls and recreates the three containers with Home Assistant (`managed_compose_services` in pi-1's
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

Alertmanager posts each alert to a Home Assistant webhook. The webhook's id is `alertmanager_webhook_id` in
Home Assistant's `secrets.yaml`, and the server playbook reads it from there. The package
[`prometheus_alert.yaml`](../homeassistant/config/packages/prometheus_alert.yaml) turns a firing alert into a push and
a persistent notification, and its end into a push that replaces it. A repeat every 4 hours does not ring again.

To silence an alert, for example during work on a host, open Alertmanager at `http://<pi-1>:9093`, choose *New
Silence* and match on `instance`.

## Dashboards

The server playbook downloads two dashboards from grafana.com at a pinned revision. They are *Node Exporter Full*
(1860) and *Windows Server Status Dashboard* (16523). It gives them the one datasource there is. windows_exporter 0.30
renamed two metrics the Windows dashboard reads, and the playbook rewrites those. A few of its panels still read
metrics that windows_exporter no longer has (the CPU's frequency in MHz, virtual memory, processes), so those stay empty.

## Backup

The weekly *Back up to the NAS* takes a snapshot of Grafana's database, with its users, its password and what was
changed in its UI, into pi-1's encrypted bundle (`backup_sqlite_snapshots` in pi-1's host_vars). The dashboards and all
configuration are in this repository. Prometheus' 30 days of data are not backed up.

## Versions

The images are pinned in the compose files, and Renovate proposes each new one. `windows_exporter_version` and
`nerdctl_full_version` in [`group_vars/all/monitoring.yml`](../ansible/inventory/group_vars/all/monitoring.yml) and the
dashboards' revisions are pinned by hand.

## Adding a host

Add it to the inventory as in [the fleet's README](../ansible/README.md#the-fleet-and-keeping-it-up-to-date). The next
night *Deploy the exporters* (02:17) sets it up and *Deploy the monitoring server* (02:47) adds it to Prometheus.
Or start the two templates in Semaphore by hand, in that order.

## Not covered

Logs, traces, application metrics, and TLS or basic auth on the exporters; the firewall is their only protection.
ansible-lint has not run on the playbooks: the CI image does not carry it.
