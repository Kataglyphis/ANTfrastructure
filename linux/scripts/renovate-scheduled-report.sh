#!/usr/bin/env bash
# Report-only fleet run, started every third day by a Windows task through wsl.exe. It never applies.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
hub="$(cd "${here}/../.." && pwd)"
family="$(dirname "${hub}")"
logdir="${hub}/logs"
mkdir -p "${logdir}"
log="${logdir}/renovate-fleet-$(date -u +%Y%m%dT%H%M%SZ).log"

rc=0
timeout --signal=TERM --kill-after=120 8h \
  bash "${here}/renovate-fleet.sh" --github-owned --checkout-dir "${family}" --timeout 1800 \
  >"${log}" 2>&1 || rc=$?
ln -sfn "$(basename "${log}")" "${logdir}/renovate-fleet-latest.log"
echo "renovate-fleet rc=${rc} log=${log}"

# 2 means every repo completed and an update is waiting: the report did its job.
case "${rc}" in
  0 | 2) exit 0 ;;
  *) exit 1 ;;
esac
