#!/usr/bin/env bash
# replace-library.sh over stand-ins for readelf and nm; the build itself needs the network and is run by the image.
set -uo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
DIR="${TESTS_DIR}/../03-media/build/rocdxg"
work="$(mktemp -d)"; trap 'rm -rf "${work}"' EXIT
mkdir "${work}/bin"
# A stand-in library is a text file: its soname, then one exported symbol a line.
printf '#!/usr/bin/env bash\nprintf " 0x0e (SONAME)  Library soname: [%%s]\\n" "$(head -n 1 "${@: -1}")"\n' > "${work}/bin/readelf"
printf '#!/usr/bin/env bash\ntail -n +2 "${@: -1}" | sed "s/^/0000 T /"\n' > "${work}/bin/nm"
chmod +x "${work}/bin/"*
replace() { PATH="${work}/bin:${PATH}" bash "${DIR}/replace-library.sh" "${work}/built" "${work}/shipped" 2>&1; }
library() { printf '%s\n' "${@:2}" > "${work}/$1"; }

t_case "a build with every shipped symbol takes the library's place"
library shipped librocdxg.so.1 b a; library built librocdxg.so.1 a b c
t_assert_ok replace
t_assert_eq "$(cat "${work}/built")" "$(cat "${work}/shipped")"

t_case "a build that lacks a shipped symbol is refused and named"
library shipped librocdxg.so.1 a gone; library built librocdxg.so.1 a
_out="$(replace)"; t_assert_eq 1 "$?"
t_assert_contains "${_out}" gone
t_assert_eq "librocdxg.so.1 a gone" "$(paste -sd' ' "${work}/shipped")"

t_case "another soname is refused"
library shipped librocdxg.so.1 a; library built librocdxg.so.2 a
t_assert_fails replace

t_case "a shipped library without symbols is refused"
library shipped librocdxg.so.1; library built librocdxg.so.1 a
t_assert_fails replace

t_case "a published image's library is built in a container and checked for"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" > "%s/run"\n[ -n "${NO_LIBRARY:-}" ] || touch "%s/out/librocdxg.so.1"\n' "${work}" "${work}" > "${work}/bin/nerdctl"
chmod +x "${work}/bin/nerdctl"
host() { PATH="${work}/bin:${PATH}" bash "${TESTS_DIR}/../build-rocdxg.sh" "${work}/out" "$@"; }
t_assert_ok host
t_assert_contains "$(cat "${work}/run")" ":latest-rocm -c"
t_assert_fails host
rm -r "${work}/out"
t_assert_fails env NO_LIBRARY=1 PATH="${work}/bin:${PATH}" bash "${TESTS_DIR}/../build-rocdxg.sh" "${work}/out"

t_case "the pin belongs to the image's ROCm"
versions="${TESTS_DIR}/../01-core/versions.env"
t_assert_eq "$(sed -n 's/^ROCM_VERSION=//p' "${versions}")" "$(sed -n 's/^ROCDXG_ROCM_VERSION=//p' "${versions}")"

t_summary
