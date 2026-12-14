#!/usr/bin/env bash
# GenieX's pins, its one install RUN in the arm64 wrapper, and the installer's shape: static. Does not fetch the release, run the installer or build the image; the rebuild proves the CLI.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
INSTALL="${SCRIPTS}/06-packaging/install-geniex-cli.sh"
VENV="${SCRIPTS}/01-core/versions.env"
TORCHF="${SCRIPTS}/../Dockerfile.torch"
PKGF="${SCRIPTS}/../Dockerfile.package"
_pin() { sed -n "s/^$1=//p" "${VENV}" | head -1; }
# The line directly above a key: Renovate's customManager matches an annotation only when it sits there.
_above() { awk -v k="$1=" 'index($0, k) == 1 { print prev; exit } { prev = $0 }' "${VENV}"; }

t_case "the version and tarball pins: a plain X.Y.Z version and a lowercase sha256"
t_assert_eq 1 "$(_pin GENIEX_VERSION | grep -cxE '[0-9]+\.[0-9]+\.[0-9]+')" "GENIEX_VERSION is a plain X.Y.Z, with no leading v"
t_assert_eq 1 "$(_pin GENIEX_LINUX_ARM64_CPU_SHA256 | grep -cxE '[0-9a-f]{64}')" "GENIEX_LINUX_ARM64_CPU_SHA256 is a 64-hex sha256"

t_case "the Windows setup, LICENSE and NOTICE pins are lowercase sha256s"
for _k in GENIEX_WINDOWS_ARM64_SETUP_SHA256 GENIEX_LICENSE_SHA256 GENIEX_NOTICE_SHA256; do
  t_assert_eq 1 "$(_pin "${_k}" | grep -cxE '[0-9a-f]{64}')" "${_k} is a 64-hex sha256"
done

t_case "LICENSE and NOTICE are checked against their pins and land beside the binary and in the doc dir"
t_assert_eq 1 "$(grep -c 'pin_format_ok GENIEX_LICENSE_SHA256 ' "${INSTALL}")" "it format-checks the LICENSE sha256"
t_assert_eq 1 "$(grep -c 'pin_format_ok GENIEX_NOTICE_SHA256 ' "${INSTALL}")" "it format-checks the NOTICE sha256"
t_assert_eq 1 "$(grep -c 'download_verified_file "https://raw.githubusercontent.com/qualcomm/GenieX/v${version}/${name}" "${pin}"' "${INSTALL}")" "each text is checked against its pin"
t_assert_eq 1 "$(grep -c '"${GENIEX_DOC_DIR}/"$' "${INSTALL}")" "the texts land in the doc dir"
t_assert_eq 1 "$(grep -c '"${GENIEX_PREFIX}/"$' "${INSTALL}")" "the texts land beside the binary"

t_case "the version line sits directly under its Renovate annotation"
t_assert_eq '# renovate: datasource=github-releases depName=qualcomm/GenieX extractVersion=^v(?<version>.*)$' \
  "$(_above GENIEX_VERSION)" "the annotation names the GitHub release tags"

t_case "the install step is one RUN in the arm64 wrapper's final stage, before the runtime USER"
_final="$(grep -n '^FROM torch AS final$' "${TORCHF}" | cut -d: -f1)"
_label="$(grep -n '^LABEL kataglyphis.step=geniex-cli$' "${TORCHF}" | cut -d: -f1)"
_run="$(grep -n 'source=linux/scripts/06-packaging/install-geniex-cli.sh' "${TORCHF}" | cut -d: -f1)"
_user="$(grep -n '^USER kataglyphis$' "${TORCHF}" | cut -d: -f1)"
t_assert_eq 1 "$(grep -c 'source=linux/scripts/06-packaging/install-geniex-cli.sh' "${TORCHF}")" "one bind mount of the installer in Dockerfile.torch"
t_assert_eq 1 "$(grep -c 'bash /tmp/gx/install-geniex-cli.sh' "${TORCHF}")" "one RUN executes it"
t_assert_eq 0 "$(grep -c 'install-geniex-cli' "${PKGF}")" "Dockerfile.package installs nothing from it"
# Each anchor must exist: an empty one would make the order checks pass vacuously.
t_assert_ok test -n "${_final}"
t_assert_ok test -n "${_user}"
t_assert_ok test "${_run:-0}" -gt "${_final:-0}"
t_assert_ok test "${_run:-0}" -lt "${_user:-0}"
t_assert_eq "$((${_run:-0} - 1))" "${_label:-x}" "the kataglyphis.step label sits on the line above the RUN"

t_case "the installer is a bash entry point that reads the pins and checks the tarball download"
t_assert_eq '#!/usr/bin/env bash' "$(head -1 "${INSTALL}")" "the installer starts with its shebang"
t_assert_eq 1 "$(grep -c '^set -euo pipefail$' "${INSTALL}")" "its entry point is the only place that sets strict mode"
t_assert_eq 1 "$(grep -c 'load_versions_env "${VERSIONS_ENV}"' "${INSTALL}")" "it loads versions.env, the one pin source"
t_assert_eq 1 "$(grep -c 'pin_format_ok GENIEX_VERSION ' "${INSTALL}")" "it format-checks GENIEX_VERSION"
t_assert_eq 1 "$(grep -c 'pin_format_ok GENIEX_LINUX_ARM64_CPU_SHA256 ' "${INSTALL}")" "it format-checks the sha256"
t_assert_eq 1 "$(grep -c 'download_verified_file "${url}" "${sha}"' "${INSTALL}")" "its tarball download is checked against the pinned sha256"
t_assert_eq 0 "$(grep -cE 'curl|wget|\| *sh\b' "${INSTALL}")" "it fetches nothing itself and never pipes into a shell"

t_case "the launcher also opens llama_cpp/: libgeniex.so dlopens its plugin by name"
t_assert_eq 1 "$(grep -cF 'llama_cpp\${LD_LIBRARY_PATH' "${INSTALL}")" "the launcher adds llama_cpp/ to LD_LIBRARY_PATH"

t_case "no literal version appears in the installer"
t_assert_eq 0 "$(grep -cE 'v?[0-9]+\.[0-9]+\.[0-9]+' "${INSTALL}")" "the installer takes every version from versions.env"

t_summary
