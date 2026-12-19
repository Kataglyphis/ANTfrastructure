# Devices

The Tasmota devices in the inventory report their own health to Prometheus. They are the stock plugs in
`stock_tasmota_devices` and the bitShake reader at `bitshake_device_url`, both in pi-1's gitignored host_vars. The
blackbox probes only say whether a device answers. This page covers what it says about itself.

## How it is read

The JSON exporter runs beside the blackbox exporter on pi-1 (`json-exporter` in
[`../homeassistant/compose.yaml`](../homeassistant/compose.yaml), on `127.0.0.1:7979`). For each device Prometheus asks
it to fetch `http://<device>/cm?cmnd=Status%200`, Tasmota's full status, which needs no login. The mapping from JSON to
metrics is [`json-exporter/json-exporter.yml`](json-exporter/json-exporter.yml).

The server playbook writes the targets from the inventory, nightly. A device takes the name of its probe in
`monitoring_probes`, so `ServiceDown` and the device alerts name the same instance. A device without a probe keeps its
address as its name.

| Metric | From the status | Meaning |
| --- | --- | --- |
| `tasmota_uptime_seconds` | `StatusSTS.UptimeSec` | seconds since the last start |
| `tasmota_wifi_signal_dbm` | `StatusSTS.Wifi.Signal` | Wi-Fi signal in dBm |
| `tasmota_wifi_link_count` | `StatusSTS.Wifi.LinkCount` | Wi-Fi connections since the start |
| `tasmota_mqtt_count` | `StatusSTS.MqttCount` | MQTT connections since the start |
| `tasmota_heap_kilobytes` | `StatusSTS.Heap` | free heap in kB |
| `tasmota_boot_count` | `StatusPRM.BootCount` | starts since the firmware was flashed |
| `tasmota_info` | `StatusFWR` | firmware version and chip, as labels |

## Alerts

The rules are in [`prometheus/rules/devices.yml`](prometheus/rules/devices.yml), and each has a unit test.

| Alert | When |
| --- | --- |
| `DeviceRestarted` | the uptime started again in the last 15 minutes |
| `DeviceWifiWeak` | the signal stayed below -80 dBm for an hour |
| `DeviceWifiReconnects` | three or more Wi-Fi connections within an hour |
| `DeviceHeapLow` | under 10 kB of free heap for 15 minutes; an ESP8266 plug runs at about 22 kB |

A device that does not answer raises `ServiceDown` from its probe, not a device alert.

## Dashboard

*Devices (Tasmota)* in Grafana's Fleet folder
([`grafana/dashboards/devices.json`](grafana/dashboards/devices.json)) shows each device with its chip, firmware,
uptime and boots. It also charts the signal, heap and reconnects of the last 7 days.

## A new device

A Tasmota device gets its address in `stock_tasmota_devices` and a probe in `monitoring_probes`. The next nightly
server run picks it up. A device with other firmware needs its own module in the exporter's config.
