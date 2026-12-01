#!/usr/bin/env bash
# Writes what node_exporter cannot read itself for its textfile collector: `fast` the Pi's throttling and a pending reboot, `apt` the pending upgrades.
set -euo pipefail

dir="${FLEET_TEXTFILE_DIR:-/var/lib/node_exporter/textfile}"
mode="${1:?usage: fleet-textfile.sh fast|apt}"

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

out="${dir}/fleet-${mode}.prom"
tmp="$(mktemp "${dir}/.fleet-${mode}.XXXXXX")"
trap 'rm -f "${tmp}"' EXIT
case "${mode}" in
  fast) fast > "${tmp}" ;;
  apt) apt_pending > "${tmp}" ;;
  *) echo "fleet-textfile.sh: unknown mode ${mode}" >&2; exit 2 ;;
esac
chmod 0644 "${tmp}"
# A rename, so node_exporter never reads half a file.
mv "${tmp}" "${out}"
