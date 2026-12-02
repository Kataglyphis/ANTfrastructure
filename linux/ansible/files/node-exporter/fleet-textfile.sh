#!/usr/bin/env bash
# Writes what node_exporter cannot read itself for its textfile collector: `fast` throttling and a pending reboot, `apt` upgrades, `fritzbox` the router's WAN.
set -euo pipefail

dir="${FLEET_TEXTFILE_DIR:-/var/lib/node_exporter/textfile}"
mode="${1:?usage: fleet-textfile.sh fast|apt|fritzbox}"

# gauge <name> <help> <value>
gauge() { printf '# HELP %s %s\n# TYPE %s gauge\n%s %s\n' "$1" "$2" "$1" "$1" "$3"; }

fast() {
  # vcgencmd's bits (raspberrypi.com, vcgencmd get_throttled): 0-3 now, 16-19 since boot.
  if command -v vcgencmd > /dev/null; then
    local flags names=(undervoltage freq_capped throttled soft_temp_limit) i
    flags="$(( $(vcgencmd get_throttled | sed -n 's/^throttled=//p') ))"
    for i in 0 1 2 3; do
      gauge "fleet_rpi_${names[i]}_now" "vcgencmd get_throttled bit ${i}" "$(( (flags >> i) & 1 ))"
      gauge "fleet_rpi_${names[i]}_since_boot" "vcgencmd get_throttled bit $(( i + 16 ))" "$(( (flags >> (i + 16)) & 1 ))"
    done
  fi
  local since=0
  if [ -e /var/run/reboot-required ]; then since="$(stat -c %Y /var/run/reboot-required)"; fi
  gauge fleet_reboot_required_since_seconds "When the OS asked for a reboot (/var/run/reboot-required); 0 when it does not" "${since}"
}

apt_pending() {
  local pending
  pending="$(apt-get -s -o Debug::NoLocking=1 upgrade 2> /dev/null | grep -c '^Inst ' || true)"
  gauge fleet_apt_upgrades_pending "Packages apt would upgrade" "${pending}"
}

# soap <control path> <service> <action>: one UPnP call to the router, answered without a login; prints its New* fields as name=value.
soap() {
  curl -s -m 5 -H 'Content-Type: text/xml; charset="utf-8"' -H "SoapAction: urn:schemas-upnp-org:service:$2#$3" \
    -d "<?xml version=\"1.0\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:$3 xmlns:u=\"urn:schemas-upnp-org:service:$2\"/></s:Body></s:Envelope>" \
    "http://${FRITZBOX_ADDRESS:?FRITZBOX_ADDRESS is not set}:49000/igdupnp/control/$1" | sed -n 's/.*<New\([A-Za-z0-9_]*\)>\([^<]*\)<.*/\1=\2/p'
}

# field <soap answer> <name>: one field of an answer of soap().
field() { sed -n "s/^$2=//p" <<< "$1" | head -n 1; }

fritzbox() {
  local link addon conn
  link="$(soap WANCommonIFC1 WANCommonInterfaceConfig:1 GetCommonLinkProperties || true)"
  addon="$(soap WANCommonIFC1 WANCommonInterfaceConfig:1 GetAddonInfos || true)"
  conn="$(soap WANIPConn1 WANIPConnection:1 GetStatusInfo || true)"
  if [ -z "${link}" ] || [ -z "${conn}" ]; then
    gauge fleet_fritzbox_up "The router answered its UPnP status" 0
    return 0
  fi
  gauge fleet_fritzbox_up "The router answered its UPnP status" 1
  gauge fleet_fritzbox_link_up "The DSL or cable link is up" "$([ "$(field "${link}" PhysicalLinkStatus)" = Up ] && echo 1 || echo 0)"
  gauge fleet_fritzbox_connected "The internet connection is up" "$([ "$(field "${conn}" ConnectionStatus)" = Connected ] && echo 1 || echo 0)"
  gauge fleet_fritzbox_connection_uptime_seconds "Seconds since the internet connection came up" "$(field "${conn}" Uptime)"
  printf '# HELP fleet_fritzbox_max_bitrate The link speed the line synced at, in bit/s\n# TYPE fleet_fritzbox_max_bitrate gauge\n'
  printf 'fleet_fritzbox_max_bitrate{direction="up"} %s\nfleet_fritzbox_max_bitrate{direction="down"} %s\n' \
    "$(field "${link}" Layer1UpstreamMaxBitRate)" "$(field "${link}" Layer1DownstreamMaxBitRate)"
  printf '# HELP fleet_fritzbox_bytes_total Bytes through the WAN since the router started\n# TYPE fleet_fritzbox_bytes_total counter\n'
  printf 'fleet_fritzbox_bytes_total{direction="sent"} %s\nfleet_fritzbox_bytes_total{direction="received"} %s\n' \
    "$(field "${addon}" X_AVM_DE_TotalBytesSent64)" "$(field "${addon}" X_AVM_DE_TotalBytesReceived64)"
}

out="${dir}/fleet-${mode}.prom"
tmp="$(mktemp "${dir}/.fleet-${mode}.XXXXXX")"
trap 'rm -f "${tmp}"' EXIT
case "${mode}" in
  fast) fast > "${tmp}" ;;
  apt) apt_pending > "${tmp}" ;;
  fritzbox) fritzbox > "${tmp}" ;;
  *) echo "fleet-textfile.sh: unknown mode ${mode}" >&2; exit 2 ;;
esac
chmod 0644 "${tmp}"
# A rename, so node_exporter never reads half a file.
mv "${tmp}" "${out}"
