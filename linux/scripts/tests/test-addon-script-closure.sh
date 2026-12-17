#!/usr/bin/env bash
# verify_addon_script_closure.py on throwaway roots: an add-on RUN never reads :latest's baked libraries; see docs/addon-images.md#the-addon-closure-gate
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
PY="${PREFLIGHT_PYTHON:-python3}"
GATE="${TESTS_DIR}/../verify_addon_script_closure.py"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

_gate() { "${PY}" "${GATE}" --root "$1"; }

# _tree <name>: a root whose installer sources two core libraries, one of which reads a pin file.
_tree() {
  local d="${_work}/$1"
  mkdir -p "${d}/linux/scripts/01-core" "${d}/linux/scripts/06-packaging"
  printf '%s\n' 'echo lib' > "${d}/linux/scripts/01-core/downloads.sh"
  printf '%s\n' '# never sourced: ignored.sh' ': "${VERSIONS_ENV:=${TR_CORE_DIR}/versions.env}"' > "${d}/linux/scripts/01-core/load-versions-env.sh"
  printf '%s\n' 'A=1' > "${d}/linux/scripts/01-core/versions.env"
  printf '%s\n' 'X=1' > "${d}/linux/scripts/01-core/ignored.sh"
  printf '%s\n' 'for lib in downloads.sh load-versions-env.sh; do source "${TR_CORE_DIR}/${lib}"; done' \
    > "${d}/linux/scripts/06-packaging/install-x.sh"
  printf '%s\n' 'source "${BASH_SOURCE[0]%/*}/smoke-common.sh"' > "${d}/linux/scripts/06-packaging/smoke-x.sh"
  printf '%s\n' 'true' > "${d}/linux/scripts/06-packaging/smoke-common.sh"
  printf '%s' "${d}"
}

_m() { printf -- '--mount=type=bind,source=linux/scripts/%s,target=%s,ro' "$1" "$2"; }
_core_mounts() {
  printf '%s %s %s' "$(_m 01-core/downloads.sh /tmp/x/core/downloads.sh)" \
    "$(_m 01-core/load-versions-env.sh /tmp/x/core/load-versions-env.sh)" "$(_m 01-core/versions.env /tmp/x/core/versions.env)"
}

# _df <root> <run line>...: an add-on Dockerfile on the published :latest, plus a chain stage the gate leaves alone.
_df() {
  local root="$1"; shift
  { printf '%s\n' 'ARG SOURCE_IMAGE=ghcr.io/example/image:latest' 'ARG CHAIN_IMAGE=local/image:sdk' \
      'FROM ${SOURCE_IMAGE} AS addon'
    printf '%s\n' "$@"
    printf '%s\n' 'FROM ${CHAIN_IMAGE} AS chain' 'RUN TR_CORE_DIR=/opt/scripts/core bash /opt/scripts/x.sh'
  } > "${root}/linux/Dockerfile.x"
}

_good_run="RUN $(_m 06-packaging/install-x.sh /tmp/x/install-x.sh) $(_core_mounts) TR_CORE_DIR=/tmp/x/core bash /tmp/x/install-x.sh"

t_case "an installer with its core libraries and pins mounted beside it passes"
fix="$(_tree green)"; _df "${fix}" "${_good_run}"
t_assert_eq 0 "$(t_rc _gate "${fix}")" "the gate must be able to be green, or the reds below prove nothing"
t_assert_contains "$(t_out _gate "${fix}")" "1 RUN(s) graded, 0 finding(s)"

t_case "an installer mounted alone, its default 01-core beside it unmounted, FAILS (the :latest-esp exit 127)"
fix="$(_tree nodir)"; _df "${fix}" "RUN $(_m 06-packaging/install-x.sh /tmp/x/install-x.sh) $(_core_mounts) bash /tmp/x/install-x.sh"
t_assert_eq 1 "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "reads /tmp/01-core/downloads.sh, which is not mounted"

t_case "unset, TR_CORE_DIR is 01-core beside the installer's directory, as in a checkout: mounted there, it passes"
fix="$(_tree layout)"; _df "${fix}" "RUN $(_m 06-packaging/install-x.sh /tmp/x/06-packaging/install-x.sh) $(_m 01-core/downloads.sh /tmp/x/01-core/downloads.sh) $(_m 01-core/load-versions-env.sh /tmp/x/01-core/load-versions-env.sh) $(_m 01-core/versions.env /tmp/x/01-core/versions.env) bash /tmp/x/06-packaging/install-x.sh"
t_assert_eq 0 "$(t_rc _gate "${fix}")" "$(t_out _gate "${fix}")"

t_case "TR_CORE_DIR pointed at the baked /opt/scripts/core FAILS"
fix="$(_tree baked)"; _df "${fix}" "${_good_run/TR_CORE_DIR=\/tmp\/x\/core/TR_CORE_DIR=/opt/scripts/core}"
t_assert_eq 1 "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "TR_CORE_DIR=/opt/scripts/core points a script at the parent's baked copy"
t_assert_contains "$(t_out _gate "${fix}")" "install-x.sh reads its libraries from /opt/scripts/core, the parent's baked copy"

t_case "a core library the installer sources but the RUN does not mount FAILS, and names it"
fix="$(_tree nolib)"; _df "${fix}" "${_good_run/$(_m 01-core/downloads.sh /tmp/x/core/downloads.sh)/}"
t_assert_eq 1 "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "reads /tmp/x/core/downloads.sh, which is not mounted from linux/scripts/01-core/downloads.sh"

t_case "a pin file a mounted library reads, transitively, must be mounted too"
fix="$(_tree nopin)"; _df "${fix}" "${_good_run/$(_m 01-core/versions.env /tmp/x/core/versions.env)/}"
t_assert_eq 1 "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "load-versions-env.sh reads /tmp/x/core/versions.env"

t_case "a library mounted from another file than its own name FAILS"
fix="$(_tree swapped)"; _df "${fix}" "${_good_run/01-core\/downloads.sh,target/01-core/ignored.sh,target}"
t_assert_eq 1 "$(t_rc _gate "${fix}")"

t_case "a file named only in a comment is not required"
t_assert_contains "$(t_out _gate "${_work}/green")" "0 finding(s)" "ignored.sh sits in a comment of load-versions-env.sh"

t_case "a smoke script whose sibling library is not copied beside it FAILS; COPYing both passes"
fix="$(_tree sibling)"; _df "${fix}" 'COPY linux/scripts/06-packaging/smoke-x.sh /tmp/smoke/' 'RUN bash /tmp/smoke/smoke-x.sh'
t_assert_eq 1 "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "reads /tmp/smoke/smoke-common.sh"
_df "${fix}" 'COPY linux/scripts/06-packaging/smoke-x.sh linux/scripts/06-packaging/smoke-common.sh /tmp/smoke/' 'RUN bash /tmp/smoke/smoke-x.sh'
t_assert_eq 0 "$(t_rc _gate "${fix}")"

t_case "a stage built FROM the add-on stage is graded too"
fix="$(_tree child)"; _df "${fix}" "${_good_run}" 'FROM addon AS addon-smoke' "RUN $(_m 06-packaging/install-x.sh /tmp/x/install-x.sh) bash /tmp/x/install-x.sh"
t_assert_eq 1 "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "[addon-smoke]"

t_case "running or sourcing a script from the baked /opt/scripts FAILS"
fix="$(_tree runbaked)"; _df "${fix}" 'RUN bash /opt/scripts/packaging/install-x.sh'
t_assert_contains "$(t_out _gate "${fix}")" "runs /opt/scripts/packaging/install-x.sh, the parent's baked copy"
fix="$(_tree srcbaked)"; printf '%s\n' '. /opt/scripts/core/platform.sh' > "${fix}/linux/scripts/06-packaging/install-x.sh"
_df "${fix}" "${_good_run}"
t_assert_contains "$(t_out _gate "${fix}")" "sources the parent's baked copy"

t_case "the hub-scripts bundle of the Dockerfile's closure profile provides the installer and its libraries"
fix="$(_tree bundle)"; mkdir -p "${fix}/linux/scripts/script-closures"
printf '%s\n' '01-core/downloads.sh|core/downloads.sh' '01-core/load-versions-env.sh|core/load-versions-env.sh' \
  '01-core/versions.env|core/versions.env' '06-packaging/install-x.sh|packaging/install-x.sh' > "${fix}/linux/scripts/script-closures/x.txt"
_bundle_run='RUN --mount=type=bind,from=hub-scripts,source=/${HUB_SCRIPTS_KEY}/files,target=/tmp/hub,ro TR_CORE_DIR=/tmp/hub/core bash /tmp/hub/packaging/install-x.sh'
_df "${fix}" 'LABEL org.kataglyphis.build-script-closure=x' 'ARG HUB_SCRIPTS_KEY' "${_bundle_run}"
t_assert_eq 0 "$(t_rc _gate "${fix}")" "$(t_out _gate "${fix}")"
sed -i '/^01-core\/versions.env/d' "${fix}/linux/scripts/script-closures/x.txt"
t_assert_contains "$(t_out _gate "${fix}")" "reads /tmp/hub/core/versions.env"

t_case "a FROM hub-scripts alias carries the same bundle"
fix="$(_tree alias)"; mkdir -p "${fix}/linux/scripts/script-closures"
printf '%s\n' '01-core/downloads.sh|01-core/downloads.sh' '01-core/load-versions-env.sh|01-core/load-versions-env.sh' \
  '01-core/versions.env|01-core/versions.env' '06-packaging/install-x.sh|06-packaging/install-x.sh' > "${fix}/linux/scripts/script-closures/x.txt"
_df "${fix}" 'LABEL org.kataglyphis.build-script-closure=x' 'ARG HUB_SCRIPTS_KEY' \
  'RUN --mount=type=bind,from=x-scripts,source=/${HUB_SCRIPTS_KEY}/files,target=/x-scripts,ro bash /x-scripts/06-packaging/install-x.sh'
sed -i '1a FROM hub-scripts AS x-scripts' "${fix}/linux/Dockerfile.x"
t_assert_eq 0 "$(t_rc _gate "${fix}")" "$(t_out _gate "${fix}")"

t_case "a RUN whose script no mount provides FAILS: the gate cannot follow what it cannot see"
fix="$(_tree unseen)"; _df "${fix}" 'RUN TR_CORE_DIR=/tmp/x/core bash /tmp/x/install-x.sh'
t_assert_eq 1 "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "runs /tmp/x/install-x.sh, which no context or hub-scripts mount provides"

t_case "a root with no Dockerfile on the published :latest grades nothing and refuses (rc 2)"
fix="$(_tree empty)"; printf '%s\n' 'FROM local/image:sdk AS chain' 'RUN bash /opt/scripts/x.sh' > "${fix}/linux/Dockerfile.x"
t_assert_eq 2 "$(t_rc _gate "${fix}")"

t_case "the REAL tree's add-ons mount every library they source"
t_assert_eq 0 "$(t_rc "${PY}" "${GATE}")"
t_assert_contains "$(t_out "${PY}" "${GATE}")" "Dockerfile.esp"

t_summary
