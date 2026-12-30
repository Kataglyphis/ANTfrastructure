#!/usr/bin/env bash
# Runs in the runtime-image suite's shared fixture shell.

# Consumer contract; _CC_SHIPPED is probe output measured in a shipped image, not invented
_CC_SHIPPED='WHO 1001 kataglyphis
WRITE ccache-dir no
ENV ccache-dir /workspace/.ccache
WRITE sccache-dir no
ENV sccache-dir /workspace/.sccache
WRITE rustup-tmp no
ENV rustup-tmp /usr/local/rustup/tmp
WRITE cargo-home no
ENV cargo-home /usr/local/cargo
WRITE dart-tool no
ENV dart-tool /opt/flutter/packages/flutter_tools/.dart_tool
ENV android-home
ENV android-sdk-root
DIR android-platform-tools yes
FACT android-path no
FACT android-payload-off no
FACT flutter-foreign 37
FACT flutter-foreign-examples /opt/flutter/.git/FETCH_HEAD /opt/flutter/.git/refs/tags
CCPROBE_DONE'

# The same image once every lane has landed.
_CC_FIXED='WHO 1001 kataglyphis
WRITE ccache-dir yes
ENV ccache-dir /var/cache/ccache
WRITE sccache-dir yes
ENV sccache-dir /var/cache/sccache
WRITE rustup-tmp yes
ENV rustup-tmp /usr/local/rustup/tmp
WRITE cargo-home yes
ENV cargo-home /usr/local/cargo
WRITE dart-tool yes
ENV dart-tool /opt/flutter/packages/flutter_tools/.dart_tool
ENV android-home /opt/android-sdk
ENV android-sdk-root /opt/android-sdk
DIR android-platform-tools yes
FACT android-path yes
FACT android-payload-off no
FACT flutter-foreign 0
FACT flutter-foreign-examples
CCPROBE_DONE'

# Rows are read from the smoke itself, so the tests never assert a stale copy.
_CC_ROWS_SRC="$(sed -n '/^_CONSUMER_CONTRACT_ROWS=/p' "${SMOKE}")"
t_assert_contains "${_CC_ROWS_SRC}" "ccache-dir" "the row list moved -- every case below reads nothing"
eval "${_CC_ROWS_SRC}"

_CC_FACT_PARTS="$(_extract _consumer_contract_fact)
$(_extract _consumer_collect_required_facts)
$(_extract _consumer_tooling_verdict)
$(_extract _consumer_required_facts_continue)"

_CC_PARTS="${_CC_ROWS_SRC}
$(_extract _consumer_contract_exempt)
$(_extract _consumer_exempt_fact)
${_CC_FACT_PARTS}
$(_extract _consumer_dir_verdict)
$(_extract _consumer_exempt_verdict)
$(_extract _consumer_android_verdict)
$(_extract _consumer_owner_verdict)
$(_extract _consumer_probe_verdict)
$(_extract _consumer_versioned_verdict)
$(_extract _consumer_contract_row_verdict)
$(_extract _consumer_contract_verdicts)"
# The probe exactly as check_consumer_contract sends it: the main body and both fragments it calls.
_CC_PROBE_FNS="$(_extract _consumer_contract_probe)
$(_extract _consumer_ort_env_probe)
$(_extract _consumer_test_runtimes_probe)
$(_extract _consumer_gnu_time_probe)
$(_extract _consumer_image_tools_probe)
$(_extract _consumer_app_tools_probe)
$(_extract _consumer_esp32_probe)"

_CC_HOST_TOOL_BIN="${_FN_CACHE}/host tool bin"
_CC_HOST_TOOL_MARK="${_FN_CACHE}/host-tool-executed"
mkdir -p "${_CC_HOST_TOOL_BIN}"
t_write_exec_stub "${_CC_HOST_TOOL_BIN}/cargo-audit"
printf 'printf touched > "%s"\nprintf "cargo-audit fixture\\n"\n' "${_CC_HOST_TOOL_MARK}" >> "${_CC_HOST_TOOL_BIN}/cargo-audit"
t_write_exec_stub "${_CC_HOST_TOOL_BIN}/cargo"
printf 'printf touched > "%s"\nprintf "cargo fixture\\n"\n' "${_CC_HOST_TOOL_MARK}" >> "${_CC_HOST_TOOL_BIN}/cargo"

# Probe execution stays real while fixture tool discovery remains independent of the host.
_cc_host_probe() {
  local fixture_bin="$1" probe_path="/usr/bin:/bin"
  shift
  [ -z "${fixture_bin}" ] || probe_path="${fixture_bin}:${probe_path}"
  env "$@" "PATH=${probe_path}" bash -c "${_CC_PROBE_FNS}"$'\n'"_consumer_contract_probe | bash"
}

# Verdict lines for one probe capture on one arch. $3 overrides the row table.
_cc_verdicts() {
  CC_PROBE="$1" CC_ROWS="${3-}" bash -c '
    '"${_CC_PARTS}"'
    [ -z "${CC_ROWS}" ] || _CONSUMER_CONTRACT_ROWS="${CC_ROWS}"
    _consumer_contract_verdicts "$1" "${CC_PROBE}"' _ "$2" 2>&1
}

t_case "the shipped image fails every row the consumer reported"
_CC_OUT="$(_cc_verdicts "${_CC_SHIPPED}" amd64)"
t_assert_contains "${_CC_OUT}" "BAD ccache-dir points into the bind-mounted checkout: /workspace/.ccache" \
  "defect 1: the cache lands in the consumer's own repository"
t_assert_contains "${_CC_OUT}" "BAD sccache-dir points into the bind-mounted checkout: /workspace/.sccache" \
  "defect 1, second half"
t_assert_contains "${_CC_OUT}" "BAD rustup-tmp not writable by the image user: /usr/local/rustup/tmp" \
  "defect 2: rustup cannot write its temp files"
t_assert_contains "${_CC_OUT}" "BAD cargo-home not writable by the image user: /usr/local/cargo" \
  "defect 2, second half"
t_assert_contains "${_CC_OUT}" "BAD android-home ANDROID_HOME=<unset>" \
  "defect 3: the SDK ships but nothing points at it"
t_assert_contains "${_CC_OUT}" "BAD dart-tool not writable by the image user" \
  "defect 4: flutter pub get cannot write package_config.json"
t_assert_contains "${_CC_OUT}" "BAD flutter-owner 37 path(s) under /opt/flutter are not owned by the runtime uid" \
  "defect 4, second half -- and the count must survive to the message"
t_assert_contains "${_CC_OUT}" "ASSERTED 0" "a wholly non-compliant image asserts nothing"

t_case "with only the ENV half of the fix, today's bytes leave exactly the two ownership rows red"
# Derived from _CC_FIXED so the two captures cannot drift; only the ownership facts differ.
_CC_ENVFIX="$(printf '%s\n' "${_CC_FIXED}" \
  | sed -e 's#^WRITE rustup-tmp yes#WRITE rustup-tmp no#' \
        -e 's#^WRITE cargo-home yes#WRITE cargo-home no#' \
        -e 's#^WRITE dart-tool yes#WRITE dart-tool no#' \
        -e 's#^FACT flutter-foreign 0#FACT flutter-foreign 37#')"
_CC_ENVFIX="$(_cc_verdicts "${_CC_ENVFIX}" amd64)"
t_assert_contains "${_CC_ENVFIX}" "OK ccache-dir /var/cache/ccache" "defect 1 needs no chown, only the bake"
t_assert_contains "${_CC_ENVFIX}" "OK sccache-dir /var/cache/sccache" "defect 1, second half"
t_assert_contains "${_CC_ENVFIX}" "OK android-home /opt/android-sdk" \
  "defect 3: both variables, the directory and both PATH entries -- exactly what Dockerfile.package appends, no more"
t_assert_contains "${_CC_ENVFIX}" "BAD rustup-tmp" "defect 2 still needs the COPY --chown to be built"
t_assert_contains "${_CC_ENVFIX}" "BAD flutter-owner 37 path(s)" "defect 4 still needs the same-RUN handover to be built"
t_assert_contains "${_CC_ENVFIX}" "ASSERTED 3" "three of the seven rows hold on today's bytes"

t_case "a cache dir inside the checkout fails even when it IS writable"
# /workspace is a writable bind mount for every consumer, so writability alone proves nothing.
t_assert_contains "$(_cc_verdicts 'WRITE ccache-dir yes
ENV ccache-dir /workspace/.ccache
CCPROBE_DONE' amd64 ccache-dir)" "BAD ccache-dir points into the bind-mounted checkout" \
  "location and writability are two separate assertions"

t_case "a dir outside the checkout that cannot be written fails"
t_assert_contains "$(_cc_verdicts 'WRITE ccache-dir no
ENV ccache-dir /var/cache/ccache
CCPROBE_DONE' amd64 ccache-dir)" "BAD ccache-dir not writable" "moving the cache out is only half the fix"

t_case "an unset directory variable fails instead of being skipped"
t_assert_contains "$(_cc_verdicts 'WRITE cargo-home no
ENV cargo-home
CCPROBE_DONE' amd64 cargo-home)" "BAD cargo-home the variable is unset" \
  "an empty value is a defect, not an absent row"

t_case "a row the probe never reported fails instead of passing"
t_assert_contains "$(_cc_verdicts 'CCPROBE_DONE' amd64 cargo-home)" "NOFACT cargo-home" \
  "no WRITE line means the gate could not judge the row"
t_assert_contains "$(_cc_verdicts 'CCPROBE_DONE' amd64 flutter-owner)" "NOFACT flutter-owner" \
  "the ownership row must not read a missing count as zero"
t_assert_contains "$(_cc_verdicts 'CCPROBE_DONE' amd64 android-home)" "NOFACT android-home" \
  "a missing DIR line must not read as an existing platform-tools"

# _cc_android <platform-tools dir> <on PATH> [payload-off, default no]: yes/no facts
_cc_android() {
  _cc_verdicts "ENV android-home /opt/android-sdk
ENV android-sdk-root /opt/android-sdk
DIR android-platform-tools $1
FACT android-path $2
FACT android-payload-off ${3:-no}
CCPROBE_DONE" amd64 android-home
}

t_case "ANDROID_HOME set at a path with no platform-tools fails"
t_assert_contains "$(_cc_android no yes)" "platform-tools does not exist" \
  "an exported variable is not an SDK"

t_case "an SDK that is set and present but not on PATH still fails"
# flutter finds the SDK by variable, but sdkmanager, adb and avdmanager by PATH.
t_assert_contains "$(_cc_android yes no)" "is on PATH" "half a wiring is not the contract"

t_case "a payload-off image SKIPs the row instead of failing it"
# The NDK is linux-x86_64 only, and arm64/riscv64 prune the SDK (HOST_PAYLOAD=off): empty directories, no variables.
t_assert_contains "$(_cc_verdicts "ENV android-home
ENV android-sdk-root
DIR android-platform-tools no
FACT android-path no
FACT android-payload-off yes
CCPROBE_DONE" arm64 android-home)" "SKIP android-home" \
  "an image that RECORDED why the SDK is absent must not be judged as if it hid it"

t_case "a payload-off image that still advertises ANDROID_HOME fails"
t_assert_contains "$(_cc_android no no yes)" "says the image ships no SDK" \
  "an ANDROID_HOME over an empty /opt/android-sdk is the consumer's 'No Android SDK found' again"

t_case "a MISSING payload-off fact is NOFACT, never a silent grant"
# An absent fact is unknown, not false, so an old probe cannot restore the old verdict by omission.
t_assert_contains "$(_cc_verdicts "ENV android-home /opt/android-sdk
ENV android-sdk-root /opt/android-sdk
DIR android-platform-tools yes
FACT android-path yes
CCPROBE_DONE" amd64 android-home)" "NOFACT android-home" \
  "no FACT android-payload-off line means the gate could not judge, not that it passed"

t_case "the android row asserts exactly the two PATH entries Dockerfile.package appends"
t_assert_contains "$(_cc_android yes yes)" "OK android-home" \
  "platform-tools + cmdline-tools/latest/bin is the whole claim -- build-tools and the NDK are deliberately off PATH"

# The riscv64 flutter stage creates .dart_tool owned by the runtime uid, so the row is checked, not exempt.
t_case "the riscv64 flutter rows: dart-tool is checked, flutter-owner is ASSERTED"
_CC_RV="$(_cc_verdicts 'WRITE ccache-dir yes
ENV ccache-dir /var/cache/ccache
WRITE dart-tool yes
ENV dart-tool /opt/flutter/packages/flutter_tools/.dart_tool
FACT flutter-foreign 0
FACT flatpak-runtimes 0
FACT appimage-runtime no
CCPROBE_DONE' riscv64)"
t_assert_contains "${_CC_RV}" "OK dart-tool" "the stage's writable .dart_tool passes the row"
t_assert_contains "${_CC_RV}" "OK flutter-owner" \
  "an SDK owned by the runtime uid is the row PASSING, not a row to skip"
t_assert_eq 0 "$(printf '%s\n' "${_CC_RV}" | grep -c '^EXEMPT dart-tool')" \
  "no riscv64 exemption hides the dart-tool row"
t_assert_contains "${_CC_RV}" $'EXEMPT flatpak-runtimes\nEXEMPT appimage-runtime\n' \
  "a riscv64 image that ships Flutter still has neither Flathub's runtimes nor the AppImage one"
t_assert_eq 1 "$(_cc_verdicts 'WRITE dart-tool no
ENV dart-tool /opt/flutter/packages/flutter_tools/.dart_tool
CCPROBE_DONE' riscv64 dart-tool | grep -c '^BAD dart-tool')" \
  "an absent riscv64 .dart_tool is a defect: flutter pub get dies without it"

t_case "a root-owned riscv64 /opt/flutter is a DEFECT there too"
# A root-owned riscv64 SDK is a defect whatever the dart-tool row says.
t_assert_contains "$(_cc_verdicts 'FACT flutter-foreign 37
FACT flutter-foreign-examples /opt/flutter/bin
CCPROBE_DONE' riscv64 flutter-owner)" "BAD flutter-owner 37 path(s)" \
  "the ownership row must be able to go red on every arch"

_CC_CONTRACT="${SMOKE%/*}/runtime-consumer-contract.sh"
# "<arch>:<row>" per arm, so the cases below judge the whole table and a new arm without an edit here.
_CC_ARMS="$(_extract _consumer_contract_exempt | grep -oE '(amd64|arm64|riscv64):[a-z0-9-]+' | LC_ALL=C sort -u)"
t_assert_contains "${_CC_ARMS}" "riscv64:flatpak-runtimes" "the exemption table moved -- the cases below judge nothing"

# _cc_arms <own values> <value of every other row's fact>: "<value> <arch> <verdict>" per arm, judged in one shell; "-" leaves the arm's own fact out.
_cc_arms() {
  NL=$'\n' bash -c 'source "$1"
    facts() { local k; for k in "$1" "$1-present" "$1-readable"; do probe+="FACT ${k} $2${NL}"; done; }
    for arch in amd64 arm64 riscv64; do
      for row in $2; do
        _consumer_contract_exempt "${arch}" "${row}" || continue
        for value in $3; do
          probe=""
          for other in $2; do [ "${other}" = "${row}" ] || facts "${other}" "$4"; done
          [ "${value}" = - ] || facts "${row}" "${value}"
          _CONSUMER_CONTRACT_ROWS="${row}"
          verdict="$(_consumer_contract_verdicts "${arch}" "${probe}")"
          printf "%s %s %s\n" "${value}" "${arch}" "${verdict%%"${NL}"*}"
        done
      done
    done' _ "${_CC_CONTRACT}" "${_CONSUMER_CONTRACT_ROWS}" "$1" "$2"
}

# _cc_arms_are <own values> <other rows' value> <verdict, \1 the arch and \2 the row> <why>: every arm gives it, reading a fact named after its row.
_cc_arms_are() {
  local value
  t_assert_eq "" "$(diff <(for value in $1; do sed -E "s/^([a-z0-9]+):(.*)/${value} \\1 $3/" <<<"${_CC_ARMS}"; done | LC_ALL=C sort) \
    <(_cc_arms "$1" "$2" | sed -E 's/ FACT ([a-z0-9-]+)-(present|readable)([ ,])/ FACT \1\3/' | LC_ALL=C sort))" "$4"
}

t_case "an exemption whose own fact says present, or counts 1 or more, is STALE whatever the other rows say"
_cc_arms_are "yes 1 7 12" no 'STALE \2 FACT \2 says it IS present on \1 -- delete the \1:\2 arm from _consumer_contract_exempt' \
  "a table that cannot rot: the arm names itself for deletion"

t_case "an exemption whose own fact says absent, or counts 0, is EXEMPT whatever the other rows say"
_cc_arms_are "no 0" yes 'EXEMPT \2' "a tool of another row ends no exemption"

t_case "an exemption whose own fact is missing or no answer is NOFACT, never a grant"
for _o in no yes; do
  _cc_arms_are "- unknown" "${_o}" 'NOFACT \2 no FACT \2, so the exemption cannot be re-checked' "the other rows say ${_o}"
done

t_case "an exempt row without a fact of its own fails the gate, whatever the probe says"
_CC_NOMAP="$(bash -c '
    '"${_STUBS}"'
    source "$1"
    _CONSUMER_CONTRACT_ROWS="libsecret no-such-tool"
    _consumer_contract_exempt() { [ "$2" = no-such-tool ]; }
    _consumer_contract_probe() { :; }
    _rt_image_config_value() { printf kataglyphis; }
    _rt_run_shell_probe() { printf "%s\n" "WHO 1001 kataglyphis" "FACT libsecret yes" "FACT no-such-tool no" "FACT no-such-tool-present no" CCPROBE_DONE; }
    check_consumer_contract img riscv64' _ "${_CC_CONTRACT}" 2>&1)"
t_assert_contains "${_CC_NOMAP}" "FAIL CONSUMER CONTRACT no-such-tool (riscv64): no FACT , so the exemption cannot be re-checked" \
  "an arm added to one table only must not pass as an exemption"

t_case "the fixed image asserts every row"
_CC_OK="$(_cc_verdicts "${_CC_FIXED}" amd64)"
t_assert_contains "${_CC_OK}" "ASSERTED 7" "all seven rows must be provable at once"
t_assert_eq 0 "$(printf '%s\n' "${_CC_OK}" | grep -c '^BAD ')" "and none of them may fail"

# The gate around the verdicts: CC_USER is what the image's Config.User says.
_cc_gate() {
  CC_PROBE="$1" CC_USER="${2-kataglyphis}" CC_ROWS="${4-}" bash -c '
    '"${_STUBS}"'
    inspect_image_config() { printf "%s" "${CC_USER}"; }
    _rt_run() { printf "%s\n" "${CC_PROBE}"; }
    '"${_CC_PARTS}"'
    '"${_CC_PROBE_FNS}"'
    '"$(_extract _consumer_contract_symptom)"'
    '"$(_extract _rt_image_config_value)"'
    '"$(_extract _rt_run_shell_probe)"'
    '"$(_extract check_consumer_contract)"'
    [ -z "${CC_ROWS}" ] || _CONSUMER_CONTRACT_ROWS="${CC_ROWS}"
    check_consumer_contract img '"${3:-amd64}"'
    printf "FAILURES=%s\n" "${FAILURES}"' 2>&1
}

t_case "the probe is one program and reports every verb the verdicts read"
# Run on the host: the probe's shell is the code under test, not the image.
_CC_TMP="$(mktemp -d)"
# The fixture, not the probe, creates the dirs: a missing dir is one the consumer's `[ -w ]` calls false.
mkdir -p "${_CC_TMP}"/{cc,sc,ru/tmp,ca,sdk/platform-tools,ort,home,staged/.local/share/appimagekit}
: > "${_CC_TMP}/ort/libonnxruntime.so"
: > "${_CC_TMP}/staged/.local/share/appimagekit/runtime-x86_64"
_CC_RAW="$(HOME="${_CC_TMP}/home" CCACHE_DIR="${_CC_TMP}/cc" SCCACHE_DIR="${_CC_TMP}/sc" RUSTUP_HOME="${_CC_TMP}/ru" \
  CARGO_HOME="${_CC_TMP}/ca" ANDROID_HOME="${_CC_TMP}/sdk" ANDROID_SDK_ROOT="${_CC_TMP}/sdk" \
  ORT_LIB_LOCATION="${_CC_TMP}/ort" ORT_DYLIB_PATH="${_CC_TMP}/ort/libonnxruntime.so" ORT_SKIP_DOWNLOAD=1 CARGO_NET_OFFLINE='' \
  _cc_host_probe "" -u ORT_LIB_PATH 2>&1)"
t_assert_contains "${_CC_RAW}" "CCPROBE_DONE" "exit status is not evidence; the sentinel is"
t_assert_contains "${_CC_RAW}" "WHO " "the gate refuses to judge a probe that did not say who it ran as"
for _r in ccache-dir sccache-dir rustup-tmp cargo-home dart-tool; do
  t_assert_contains "${_CC_RAW}" "WRITE ${_r} " "the probe must report writability for ${_r}"
  t_assert_contains "${_CC_RAW}" "ENV ${_r} " "the probe must report the resolved path for ${_r}"
done
t_assert_contains "${_CC_RAW}" "DIR android-platform-tools " "the android row reads a directory, not a variable"
t_assert_contains "${_CC_RAW}" "FACT android-path " "the android row also reads PATH, where adb and sdkmanager are found"
t_assert_contains "${_CC_RAW}" "FACT flutter-foreign " "the ownership count must be emitted"
# G3: the ort crate env as set, where it resolves, the linker name, and the completion fact.
for _f in "ENV ort-lib-location ${_CC_TMP}/ort" "FACT ort-lib-real $(readlink -e -- "${_CC_TMP}/ort")" \
          "FACT ort-link-lib yes" "ENV ort-skip-download 1" "ENV ort-lib-path <unset>" "FACT ort-probe yes"; do
  t_assert_contains "${_CC_RAW}" "${_f}" "the ort-crate-env row reads it"
done
t_assert_eq 1 "$(printf '%s\n' "${_CC_RAW}" | grep -cx -e 'ENV cargo-net-offline ' || true)" "set-but-empty is set: ort-sys reads it"
t_assert_contains "${_CC_RAW}" "FACT gnu-time " "the gnu-time row reads it"

t_case "what the probe really prints answers every exemption, so no arm is NOFACT on a real image"
for _a in arm64 riscv64; do
  _rows="$(sed -n "s/^${_a}://p" <<<"${_CC_ARMS}")"
  _judged="$(_cc_verdicts "${_CC_RAW}" "${_a}" "${_rows}")"
  t_assert_eq "$(grep -c . <<<"${_rows}")" "$(grep -cE '^(EXEMPT|STALE) ' <<<"${_judged}")" "${_a}: ${_judged}"
done

t_case "host tools cannot enter a consumer probe fixture"
_CC_HOST_RAW="$(HOME="${_CC_TMP}/staged" PATH="${_CC_HOST_TOOL_BIN}:${PATH}" _cc_host_probe "" 2>&1)"
t_assert_contains "${_CC_HOST_RAW}" "CCPROBE_DONE" "the real probe must still finish"
t_assert_ok test ! -e "${_CC_HOST_TOOL_MARK}"

t_case "the probe answers for an AppImage runtime in the image user's home, there or not"
t_assert_contains "${_CC_RAW}" "FACT appimage-runtime no"
t_assert_contains "${_CC_HOST_RAW}" "FACT appimage-runtime yes"

t_case "the probe answers YES only where it really wrote"
t_assert_contains "${_CC_RAW}" "WRITE ccache-dir yes" "a writable directory must read as writable"
t_assert_eq "" "$(ls -A "${_CC_TMP}/cc")" "and the probe must leave nothing behind in it"
: > "${_CC_TMP}/notadir"
t_assert_contains "$(CARGO_HOME="${_CC_TMP}/notadir/x" _cc_host_probe "" 2>&1)" \
  "WRITE cargo-home no" "a path the probe cannot create a file in must read as unwritable, for root too"
t_assert_contains "$(CARGO_HOME="${_CC_TMP}/absent" _cc_host_probe "" 2>&1)" \
  "WRITE cargo-home no" "a MISSING directory is what the consumer's [ -w ] calls false; a probe that creates it reports green where they fail"
rm -rf "${_CC_TMP}"

t_case "a red row names the symptom the consuming repo actually saw"
_CC_G="$(_cc_gate "${_CC_SHIPPED}")"
t_assert_contains "${_CC_G}" "Permission denied (os error 13)" "the rustup row must quote what the consumer's log says"
t_assert_contains "${_CC_G}" "No Android SDK found" "the android row must name the flutter failure, not our path"
t_assert_contains "${_CC_G}" "package_config.json" "the .dart_tool row must name pub get"
t_assert_contains "${_CC_G}" "tmpfs" "the ownership row must say why a consumer cannot fix it themselves"

t_case "a probe that never ran fails instead of passing empty"
t_assert_contains "$(_cc_gate "bash: line 1: id: command not found")" "asserted NOTHING" \
  "no CCPROBE_DONE marker means the gate proved nothing"

t_case "a probe that ran as root proves nothing and fails"
# Every directory is writable to uid 0.
t_assert_contains "$(_cc_gate "$(printf '%s\n' "${_CC_FIXED}" | sed 's/^WHO .*/WHO 0 root/')")" \
  "not the image's own USER" "a root probe is not a consumer"

t_case "an image that declares no USER fails"
t_assert_contains "$(_cc_gate "${_CC_FIXED}" "")" "declares no USER" \
  "nothing pins who a consumer runs as"

t_case "an emptied row table is a vacuous pass, not a green image"
t_assert_contains "$(_cc_gate "${_CC_FIXED}" kataglyphis amd64 " ")" "asserted NOTHING" \
  "the gate reduces to its table, so an empty table must fail rather than print PASS all 0"

t_case "a verdict verb no arm handles fails instead of being dropped"
t_assert_contains "$(_cc_gate "${_CC_FIXED}")" "" "gate ran"
_CC_UNK="$(CC_V="WHAT ccache-dir x" bash -c '
    '"${_STUBS}"'
    _consumer_contract_verdicts() { printf "%s\nASSERTED 1\n" "${CC_V}"; }
    inspect_image_config() { printf "kataglyphis"; }
    _rt_run() { printf "WHO 1001 kataglyphis\nCCPROBE_DONE\n"; }
    '"$(_extract _consumer_contract_symptom)"'
    '"$(_extract _rt_image_config_value)"'
    '"$(_extract _rt_run_shell_probe)"'
    '"$(_extract check_consumer_contract)"'
    check_consumer_contract img amd64' 2>&1)"
t_assert_contains "${_CC_UNK}" "unknown verdict" "an unhandled verb is a silently dropped row"

t_case "the compliant image passes the gate"
_CC_PASS="$(_cc_gate "${_CC_FIXED}")"
t_assert_contains "${_CC_PASS}" "PASS CONSUMER CONTRACT: 7 row(s) hold as kataglyphis" "what a fixed image prints"
t_assert_contains "${_CC_PASS}" "FAILURES=0" "and nothing else may go red"

t_case "the appimagetool row: executable is not the same as usable"
_toolv() { bash -c '
    '"${_CC_FACT_PARTS}"'
    '"$(_extract _consumer_tool_verdict)"'
    _consumer_tool_verdict appimagetool "$1"' _ "$1" 2>&1; }
t_assert_contains "$(_toolv "ENV appimagetool /usr/local/bin/appimagetool
FACT appimagetool-readable no")" "is not readable by the image user" \
  "mode 711 runs for root and fails for uid 1001, which is who ships"
t_assert_contains "$(_toolv "ENV appimagetool
FACT appimagetool-readable no")" "not on PATH at all" "an absent tool is a different failure than an unreadable one"
t_assert_contains "$(_toolv "ENV appimagetool /usr/local/bin/appimagetool
FACT appimagetool-readable yes")" "OK appimagetool" "the fixed shape"
t_assert_contains "$(_toolv "ENV appimagetool /x")" "NOFACT appimagetool" "a probe with no readability fact proves nothing"

t_case "the JDK row: Gradle reads JAVA_HOME, so java on PATH alone is not enough"
_jdkv() { bash -c '
    '"${_CC_FACT_PARTS}"'
    '"$(_extract _consumer_jdk_verdict)"'
    _consumer_jdk_verdict jdk "$1"' _ "$1" 2>&1; }
t_assert_contains "$(_jdkv "FACT java-on-path no
FACT javac no")" "BAD jdk no java on PATH" "the shipped image today: the SDK without its JDK"
t_assert_contains "$(_jdkv "FACT java-on-path yes
FACT javac yes
ENV java-home ")" "JAVA_HOME is unset" "Gradle reads the variable, not the PATH entry"
t_assert_contains "$(_jdkv "FACT java-on-path yes
FACT javac no
ENV java-home /usr/lib/jvm/default-java")" "has no bin/javac" "a JRE cannot compile"
t_assert_contains "$(_jdkv "FACT java-on-path yes
FACT javac yes
ENV java-home /usr/lib/jvm/default-java")" "OK jdk" "the fixed shape"
t_assert_contains "$(_jdkv "ENV java-home /x")" "NOFACT jdk" "a probe that emitted no java facts proves nothing"

# CON50's browser and emulator rows; the pins come from the env, which _rt_versions_env_pin reads first.
_CC_TR_PARTS="${_CC_PARTS}
$(_extract _rt_env_pin)
$(_extract _rt_versions_env_pin)
$(_extract _consumer_require_fact)
$(_extract _consumer_version_matches)
$(_extract _consumer_chrome_verdict)
$(_extract _consumer_emulator_verdict)
$(_extract _consumer_cargo_qa_verdict)
$(_extract _consumer_versioned_contract_verdict)
$(_extract _consumer_free_threaded_verdict)
$(_extract _consumer_gnu_time_verdict)
$(_extract _rt_tool_pin)
$(_extract _rt_flutter_pin)
$(_extract _consumer_image_tool_want)
$(_extract _consumer_esp32_payload_verdict)
$(_extract _consumer_image_tool_verdict)"
# _cc_tr <probe> <arch> <row>
_cc_tr() {
  CC_PROBE="$1" CHROME_FOR_TESTING_VERSION=154.0.8037.92 ANDROID_EMULATOR_VERSION=37.2.12 ANDROID_EMULATOR_API=35 \
    ANDROID_EMULATOR_SYSIMG_REVISION=9 CARGO_AUDIT_VERSION=0.22.2 CARGO_DENY_VERSION=0.20.2 CARGO_TARPAULIN_VERSION=0.37.2 CARGO_MUTANTS_VERSION=27.1.0 PYTHON_VERSION=3.14.7 bash -c '
    '"${_CC_TR_PARTS}"'
    _CONSUMER_CONTRACT_ROWS="$2"
    _consumer_contract_verdicts "$1" "${CC_PROBE}"' _ "$2" "$3" 2>&1
}
_CC_CHROME='ENV chrome-executable /usr/local/bin/chrome
FACT chrome yes
FACT chrome-version 154.0.8037.92
FACT chromedriver-version 154.0.8037.92
FACT chrome-headless yes'
_CC_EMU='FACT android-payload-off no
FACT android-emulator yes
FACT android-emulator-version 37.2.12
FACT android-emulator-runs yes
FACT android-system-image android-35;google_apis;x86_64;r9
FACT android-avd yes'
_cc_edit() { printf '%s\n' "$1" | sed -e "$2"; }

t_case "CON50: the pinned browser rendering headless holds the chrome row on amd64 and arm64"
for _a in amd64 arm64; do
  t_assert_contains "$(_cc_tr "${_CC_CHROME}" "${_a}" chrome)" "OK chrome Chrome for Testing 154.0.8037.92 renders headless" "${_a}"
done

t_case "CON50: a browser that renders nothing, runs off the pin or lacks its chromedriver is BAD (mutation)"
t_assert_contains "$(_cc_tr "$(_cc_edit "${_CC_CHROME}" 's/^FACT chrome-headless yes/FACT chrome-headless no/')" amd64 chrome)" \
  "BAD chrome headless chrome rendered no page"
t_assert_contains "$(_cc_tr "$(_cc_edit "${_CC_CHROME}" 's/^FACT chrome-version .*/FACT chrome-version 153.0.1.1/')" amd64 chrome)" \
  "BAD chrome chrome reports 153.0.1.1, the pin is 154.0.8037.92"
t_assert_contains "$(_cc_tr "$(_cc_edit "${_CC_CHROME}" '/^FACT chromedriver-version/d')" amd64 chrome)" \
  "BAD chrome chromedriver reports nothing"
t_assert_contains "$(_cc_tr 'ENV chrome-executable
FACT chrome no' arm64 chrome)" "BAD chrome CHROME_EXECUTABLE () names no executable browser" "an arm64 image without its browser"
t_assert_contains "$(_cc_tr 'ENV chrome-executable /x' amd64 chrome)" "NOFACT chrome" "a probe that never answered proves nothing"

t_case "CON50: riscv64 is exempt from the chrome row, and the arm rots the day a browser appears"
t_assert_contains "$(_cc_tr 'FACT chrome no' riscv64 chrome)" "EXEMPT chrome"
t_assert_contains "$(_cc_tr "${_CC_CHROME}" riscv64 chrome)" "STALE chrome FACT chrome says it IS present on riscv64"

t_case "CON50: the pinned emulator, system image and AVD helper hold the row on amd64"
t_assert_contains "$(_cc_tr "${_CC_EMU}" amd64 android-emulator)" \
  "OK android-emulator emulator 37.2.12 with android-35;google_apis;x86_64;r9"

t_case "CON50: every broken part of the emulator payload is BAD (mutation)"
_emu_bad() { _cc_tr "$(_cc_edit "${_CC_EMU}" "$1")" amd64 android-emulator; }
_t_edit_table _emu_bad <<'ROWS'
s/^FACT android-emulator yes/FACT android-emulator no/	BAD android-emulator ANDROID_HOME/emulator/emulator is missing
s/^FACT android-emulator-runs yes/FACT android-emulator-runs no/	BAD android-emulator the emulator does not run as the image user
s/^FACT android-emulator-version .*/FACT android-emulator-version 37.2.11/	BAD android-emulator emulator 37.2.11, the pin is 37.2.12
s/;r9$/;r8/	BAD android-emulator system image android-35;google_apis;x86_64;r8, the pin is android-35;google_apis;x86_64;r9
/^FACT android-system-image/d	BAD android-emulator system image none
s/^FACT android-avd yes/FACT android-avd no/	BAD android-emulator android-avd.sh is not on PATH
s/^FACT android-payload-off no/FACT android-payload-off yes/	SKIP android-emulator
/^FACT android-payload-off/d	NOFACT android-emulator no FACT android-payload-off line
ROWS

t_case "CON50: arm64 and riscv64 are exempt from the emulator row, each re-checked by the emulator's own fact"
for _a in arm64 riscv64; do
  t_assert_contains "$(_cc_tr 'FACT android-emulator no' "${_a}" android-emulator)" "EXEMPT android-emulator" "${_a}"
  t_assert_contains "$(_cc_tr "${_CC_EMU}" "${_a}" android-emulator)" "STALE android-emulator FACT android-emulator says it IS present on ${_a}"
done

_CC_QA='FACT cargo-qa-tools yes
FACT cargo-qa-tools-versions cargo-audit=0.22.2 cargo-deny=0.20.2 cargo-tarpaulin=0.37.2 cargo-mutants='
_CC_QA_AMD64='FACT cargo-qa-tools yes
FACT cargo-qa-tools-versions cargo-audit=0.22.2 cargo-deny=0.20.2 cargo-tarpaulin=0.37.2 cargo-mutants=27.1.0'

t_case "CON65/CON238: the cargo QA tools at their pins hold the row, cargo-mutants on amd64 only"
t_assert_contains "$(_cc_tr "${_CC_QA_AMD64}" amd64 cargo-qa-tools)" \
  "OK cargo-qa-tools cargo-audit=0.22.2 cargo-deny=0.20.2 cargo-tarpaulin=0.37.2 cargo-mutants=27.1.0"
t_assert_contains "$(_cc_tr "${_CC_QA}" arm64 cargo-qa-tools)" \
  "OK cargo-qa-tools cargo-audit=0.22.2 cargo-deny=0.20.2 cargo-tarpaulin=0.37.2 cargo-mutants="

t_case "CON238: an amd64 image without cargo-mutants, or an arm64 one with it, is BAD"
t_assert_contains "$(_cc_tr "${_CC_QA}" amd64 cargo-qa-tools)" "BAD cargo-qa-tools the image has"
t_assert_contains "$(_cc_tr "${_CC_QA_AMD64}" arm64 cargo-qa-tools)" "BAD cargo-qa-tools the image has"

t_case "CON65: a tool off its pin or missing is BAD, and no fact proves nothing (mutation)"
_qa_bad() { _cc_tr "$(_cc_edit "${_CC_QA}" "$1")" arm64 cargo-qa-tools; }
_t_edit_table _qa_bad <<'ROWS'
s/cargo-deny=0.20.2/cargo-deny=0.19.0/	BAD cargo-qa-tools the image has cargo-audit=0.22.2 cargo-deny=0.19.0
s/cargo-tarpaulin=0.37.2/cargo-tarpaulin=/	BAD cargo-qa-tools the image has cargo-audit=0.22.2 cargo-deny=0.20.2 cargo-tarpaulin=
/^FACT cargo-qa-tools /d	NOFACT cargo-qa-tools no FACT cargo-qa-tools line
ROWS

t_case "CON65: riscv64 is exempt from the cargo QA row, and the arm rots the day one appears"
t_assert_contains "$(_cc_tr 'FACT cargo-qa-tools no' riscv64 cargo-qa-tools)" "EXEMPT cargo-qa-tools"
t_assert_contains "$(_cc_tr "${_CC_QA}" riscv64 cargo-qa-tools)" "STALE cargo-qa-tools FACT cargo-qa-tools says it IS present on riscv64"

_FT_SRC='FACT free-threaded-python-build prefix=/opt/python-freethreaded Py_GIL_DISABLED=1'
t_case "CON66: the toolchain's free-threaded source build at PYTHON_VERSION holds the row on every arch"
for _a in amd64 arm64 riscv64; do
  t_assert_contains "$(_cc_tr "FACT free-threaded-python 3.14.7 gil=False
${_FT_SRC}" "${_a}" free-threaded-python)" \
    "OK free-threaded-python CPython 3.14.7 without the GIL, built from source in /opt/python-freethreaded" "${_a}"
done

t_case "CON66: a GIL build, another patch or no interpreter is BAD, and no fact proves nothing (mutation)"
_ft_bad() { _cc_tr "FACT free-threaded-python $1
${_FT_SRC}" amd64 free-threaded-python; }
t_assert_contains "$(_ft_bad '3.14.7 gil=True')" "BAD free-threaded-python python3.*t reports 3.14.7 gil=True"
t_assert_contains "$(_ft_bad '3.14.4 gil=False')" "BAD free-threaded-python python3.*t reports 3.14.4 gil=False"
t_assert_contains "$(_ft_bad 'none')" "BAD free-threaded-python python3.*t reports none"
t_assert_contains "$(_cc_tr 'FACT other yes' amd64 free-threaded-python)" "NOFACT free-threaded-python"

t_case "CON66: uv's python-build-standalone tree, a missing stdlib module or no build fact is BAD (mutation)"
_ft_src_bad() { _cc_tr "FACT free-threaded-python 3.14.7 gil=False${1:+
FACT free-threaded-python-build $1}" amd64 free-threaded-python; }
t_assert_contains "$(_ft_src_bad 'prefix=/opt/python-freethreaded/cpython-3.14.7+freethreaded-linux-x86_64-gnu Py_GIL_DISABLED=1')" \
  "BAD free-threaded-python python3.*t is not the source build in /opt/python-freethreaded with its stdlib: prefix=/opt/python-freethreaded/cpython-3.14.7"
t_assert_contains "$(_ft_src_bad "ModuleNotFoundError: No module named '_ctypes'")" \
  "with its stdlib: ModuleNotFoundError: No module named '_ctypes'"
t_assert_contains "$(_ft_src_bad '')" "with its stdlib: no FACT free-threaded-python-build line"

t_case "CON50: the probe emits every fact the two rows read, as a real run of it"
_TR_TMP="$(mktemp -d)"
mkdir -p "${_TR_TMP}/bin" "${_TR_TMP}/sdk/emulator" "${_TR_TMP}/sdk/system-images/android-35/google_apis/x86_64"
printf '#!/bin/sh\ncase "$*" in *--version*) echo "Google Chrome for Testing 154.0.8037.92 " ;; *--dump-dom*) echo "<body>kg-42</body>" ;; esac\n' \
  > "${_TR_TMP}/bin/chrome"
printf '#!/bin/sh\necho "ChromeDriver 154.0.8037.92 (x)"\n' > "${_TR_TMP}/bin/chromedriver"
# Real cargo runs `cargo-<sub> <sub> ...` from PATH; the probe must not depend on the host's cargo.
printf '#!/bin/sh\nexec "cargo-$1" "$@"\n' > "${_TR_TMP}/bin/cargo"
printf '#!/bin/sh\necho "cargo-audit 0.22.2"\n' > "${_TR_TMP}/bin/cargo-audit"
printf '#!/bin/sh\necho "cargo-deny 0.20.2"\n' > "${_TR_TMP}/bin/cargo-deny"
printf '#!/bin/sh\necho "tarpaulin 0.37.2"\n' > "${_TR_TMP}/bin/cargo-tarpaulin"
printf '#!/bin/sh\ncase "$2" in *sysconfig*) echo "prefix=/opt/python-freethreaded Py_GIL_DISABLED=1" ;; *) echo "3.14.7 gil=False" ;; esac\n' \
  > "${_TR_TMP}/bin/python3.14t"
printf '#!/bin/sh\necho "Android emulator version 37.2.12.0 (build_id 16428233)"\n' > "${_TR_TMP}/sdk/emulator/emulator"
: > "${_TR_TMP}/bin/android-avd.sh"
chmod +x "${_TR_TMP}"/bin/* "${_TR_TMP}/sdk/emulator/emulator"
printf 'Pkg.Revision=37.2.12\n' > "${_TR_TMP}/sdk/emulator/source.properties"
printf 'Pkg.Revision=9\nAndroidVersion.ApiLevel=35\nSystemImage.TagId=google_apis\nSystemImage.Abi=x86_64\n' \
  > "${_TR_TMP}/sdk/system-images/android-35/google_apis/x86_64/source.properties"
_TR_RAW="$(CHROME_EXECUTABLE="${_TR_TMP}/bin/chrome" ANDROID_HOME="${_TR_TMP}/sdk" \
  _cc_host_probe "${_TR_TMP}/bin" 2>&1)"
for _f in "FACT chrome yes" "FACT chrome-version 154.0.8037.92" "FACT chromedriver-version 154.0.8037.92" \
          "FACT chrome-headless yes" "FACT android-emulator yes" "FACT android-emulator-version 37.2.12" \
          "FACT android-emulator-runs yes" "FACT android-system-image android-35;google_apis;x86_64;r9" "FACT android-avd yes" \
          "FACT cargo-qa-tools yes" "FACT cargo-qa-tools-versions cargo-audit=0.22.2 cargo-deny=0.20.2 cargo-tarpaulin=0.37.2" \
          "FACT free-threaded-python 3.14.7 gil=False" "${_FT_SRC}"; do
  t_assert_contains "${_TR_RAW}" "${_f}" "the probe reads it from the image"
done
t_assert_contains "$(CHROME_EXECUTABLE='' ANDROID_HOME="${_TR_TMP}/none" \
  _cc_host_probe "" 2>&1)" \
  $'FACT chrome no' "an empty CHROME_EXECUTABLE is riscv64's shape"
rm -rf "${_TR_TMP}"

# GNU-shaped -v reports on stderr, so the probe's own text runs without the host's /usr/bin/time.
_GT_PROBE="$(_extract _consumer_gnu_time_probe)"
_GT_TMP="$(mktemp -d)"
for _peak in 1536 0; do
  printf '%s\n' '#!/bin/sh' '[ "$1" = -v ] || { echo "usage: time [-v] command" >&2; exit 2; }' 'shift; "$@"; rc=$?' \
    "printf '\\tCommand being timed: \"%s\"\\n\\tMaximum resident set size (kbytes): ${_peak}\\n\\tExit status: %s\\n' \"\$*\" \"\${rc}\" >&2" \
    'exit "${rc}"' > "${_GT_TMP}/time-${_peak}"
  chmod +x "${_GT_TMP}/time-${_peak}"
done
_gt_probe() { bash -c "${_GT_PROBE//\/usr\/bin\/time/$1}"$'\n''_consumer_gnu_time_probe | bash' 2>&1; }

t_case "the gnu-time probe reads the peak RSS line GNU time's -v report writes to stderr"
t_assert_contains "${_GT_PROBE}" '_gt="$(/usr/bin/time -v true 2>&1)"' "the probe times /usr/bin/time itself, the path a lane calls"
t_assert_eq $'FACT gnu-time yes\nFACT gnu-time-peak Maximum resident set size (kbytes): 1536' "$(_gt_probe "${_GT_TMP}/time-1536")"

t_case "a zero peak is no measurement, so the probe answers no (mutation)"
t_assert_eq $'FACT gnu-time no\nFACT gnu-time-peak Maximum resident set size (kbytes): 0' "$(_gt_probe "${_GT_TMP}/time-0")"

t_case "a missing /usr/bin/time is still a fact, carrying the shell's own error"
_GT_ABSENT="$(_gt_probe "${_GT_TMP}/absent")"
t_assert_contains "${_GT_ABSENT}" "FACT gnu-time no" "the probe reports the absence"
t_assert_contains "${_GT_ABSENT}" "FACT gnu-time-peak " "and the line it got instead"
t_assert_contains "${_GT_ABSENT}" "${_GT_TMP}/absent: No such file or directory" "which is the shell's error"
rm -rf "${_GT_TMP}"

t_case "a nonzero peak RSS holds the gnu-time row on every arch, with no exemption"
for _a in amd64 arm64 riscv64; do
  t_assert_contains "$(_cc_tr $'FACT gnu-time yes\nFACT gnu-time-peak Maximum resident set size (kbytes): 1536' "${_a}" gnu-time)" \
    "OK gnu-time /usr/bin/time -v reports Maximum resident set size (kbytes): 1536" "${_a}"
done
t_assert_contains " ${_CONSUMER_CONTRACT_ROWS} " " gnu-time " "the shipped-image smoke asserts the row"

t_case "today's :latest, a zero peak or no fact fails the gnu-time row (mutation)"
# The facts the probe printed in :latest abb3030d before the package stage installed time.
t_assert_contains "$(_cc_tr $'FACT gnu-time no\nFACT gnu-time-peak bash: line 138: /usr/bin/time: No such file or directory' arm64 gnu-time)" \
  "BAD gnu-time /usr/bin/time -v true gave no peak RSS above zero: bash: line 138: /usr/bin/time: No such file or directory"
t_assert_contains "$(_cc_tr $'FACT gnu-time no\nFACT gnu-time-peak Maximum resident set size (kbytes): 0' amd64 gnu-time)" \
  "BAD gnu-time /usr/bin/time -v true gave no peak RSS above zero: Maximum resident set size (kbytes): 0"
t_assert_contains "$(_cc_tr 'FACT other yes' riscv64 gnu-time)" "NOFACT gnu-time no FACT gnu-time line"
t_assert_contains "$(bash -c 'source "$1"; _consumer_contract_symptom gnu-time' _ "${SMOKE%/*}/runtime-consumer-contract.sh")" \
  "getrusage(RUSAGE_CHILDREN)" "a red row names the workaround a lane falls back to"

t_case "unknown and empty symptom rows retain the fallback diagnostic"
for _row in unknown ""; do
  t_assert_eq "no symptom recorded for this row" "$(bash -c 'source "$1"; _consumer_contract_symptom "$2"' _ "${SMOKE%/*}/runtime-consumer-contract.sh" "${_row}")"
done

# The pinned consumer tools (CON102, 105, 137, 145, 176, 190, 197, 214, 239, 287, 309, 312, 321, 335, 359).
_CC_TOOL_ROWS="auditwheel woff2 rust-codegen wasm-bindgen emscripten slangc vulkan-dev googletest playwright appimage-inspect libsecret mingw make-cc flet-build flet-client esp32"
_CC_TOOLS_OK='FACT android-payload-off no
FACT auditwheel auditwheel=6.8.2 patchelf=0.19.3.0 cli=yes
FACT woff2 brotli=1.2.1 woff2=yes
FACT rust-codegen cargo-expand=1.0.129 cxxbridge=1.0.205 expand=yes bridge=yes
FACT wasm-bindgen cli=0.2.131 test-runner=0.2.131 recorded=0.2.131
FACT emscripten 4.0.23 run=yes
FACT slangc-present yes
FACT slangc 2026.23.1 wgsl=yes
FACT vulkan-dev 1.4.363 pc=ours compile=yes
FACT googletest 1.18.0 configure=yes
FACT playwright-present yes
FACT playwright 1.65.3 chromium=pw-42 firefox=pw-42
FACT appimage-inspect list=yes refuse=yes extract=yes
FACT libsecret yes
FACT make-cc compile=yes TARGET_ARCH=empty
FACT mingw-present yes
FACT mingw pe=yes rust-std=yes
FACT flet-build-present yes
FACT flet-build 1.1.4 prereqs=ok
FACT flet-client-present yes
FACT flet-client flet=1.1.4 flutter=3.50.2 extensions=anthology_flet@aaaaaaaaaaaa ldd=yes web=yes
ENV esp32-env /opt/esp32/env.sh
FACT esp32-payload-off no
FACT esp32-present yes
FACT esp32 espup=0.19.0 espflash=4.6.0 rust=1.97.0.0 idf=5.5.6 esp-who=b6ac2be404f6 hello=yes'
_cc_tool() {
  PY_AUDITWHEEL_VERSION=6.8.2 PY_PATCHELF_VERSION=0.19.3.0 PY_BROTLI_VERSION=1.2.1 CARGO_EXPAND_VERSION=1.0.129 CXXBRIDGE_CMD_VERSION=1.0.205 WASM_BINDGEN_VERSION=0.2.131 ORT_EMSDK_VERSION=4.0.23 \
    SLANG_VERSION=2026.23.1 VULKAN_VERSION=1.4.363.1 GOOGLETEST_VERSION=1.18.0 PY_PLAYWRIGHT_VERSION=1.65.3 \
    FLET_BUILD_VERSION=1.1.4 FLUTTER_VERSION=3.50.2 FLUTTER_RISCV64_MAIN_COMMIT="${_FLUTTER_RV_COMMIT}" \
    ESPUP_VERSION=v0.19.0 ESPFLASH_VERSION=v4.6.0 ESP_RUST_TOOLCHAIN_VERSION=1.97.0.0 ESP_IDF_VERSION=v5.5.6 \
    ESP_WHO_COMMIT=b6ac2be404f65027ff3a2bc231a946d2d475ba91 ANTHOLOGY_COMMIT="$(printf 'a%.0s' $(seq 40))" _cc_tr "$@"
}

t_case "the host-run probe prints every fact the tool rows read"
for _f in auditwheel woff2 rust-codegen wasm-bindgen emscripten slangc-present slangc vulkan-dev googletest playwright-present playwright appimage-inspect libsecret \
          mingw-present mingw flet-build-present flet-build flet-client-present flet-client esp32-payload-off esp32-present esp32; do
  t_assert_contains "${_CC_RAW}" "FACT ${_f} " "the ${_f} fact is printed"
done
for _r in ${_CC_TOOL_ROWS}; do
  t_assert_contains " ${_CONSUMER_CONTRACT_ROWS} " " ${_r} " "the shipped-image smoke asserts ${_r}"
done

t_case "an image with every tool at its pin holds all sixteen rows on amd64"
_out="$(_cc_tool "${_CC_TOOLS_OK}" amd64 "${_CC_TOOL_ROWS}")"
for _r in ${_CC_TOOL_ROWS}; do
  t_assert_contains "${_out}" "OK ${_r} " "${_r}"
done
t_assert_contains "${_out}" "ASSERTED 16"

t_case "a tool off its pin, or one that does not run, is BAD (mutation)"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/slangc 2026.23.1/slangc 2026.17.0}" amd64 slangc)" \
  'BAD slangc the image reports "2026.17.0 wgsl=yes", the contract is "2026.23.1 wgsl=yes"' "the Vulkan SDK's slangc is not the pin"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/firefox=pw-42/firefox=error:TargetClosedError}" amd64 playwright)" "BAD playwright"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/brotli=1.2.1 woff2=yes/brotli= woff2=no}" amd64 woff2)" \
  'BAD woff2 the image reports "brotli= woff2=no", the contract is "brotli=1.2.1 woff2=yes"' "fontTools cannot write WOFF2 without brotli"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/test-runner=0.2.131/test-runner=}" riscv64 wasm-bindgen)" "BAD wasm-bindgen" "a lane that finds the CLI installs no test runner"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/recorded=0.2.131/recorded=}" amd64 wasm-bindgen)" "BAD wasm-bindgen" "cargo would refuse to replace it"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/emscripten 4.0.23 run=yes/emscripten 4.0.23 run=no}" riscv64 emscripten)" "BAD emscripten" "no arch is exempt"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/configure=yes/configure=no}" amd64 googletest)" "BAD googletest"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/refuse=yes/refuse=no}" amd64 appimage-inspect)" "BAD appimage-inspect"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/prereqs=ok/prereqs=x86_64:libpython}" amd64 flet-build)" "BAD flet-build"
for _t in ldd web; do t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/${_t}=yes/${_t}=no}" arm64 flet-client)" "BAD flet-client" "${_t}: a client library does not resolve, or no web client"; done
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/flutter=3.50.2/flutter=3.47.9}" amd64 flet-client)" "BAD flet-client" "built on Flet's Flutter, not ours"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/hello=yes/hello=no}" amd64 esp32)" "BAD esp32" "ESP-IDF's hello_world did not build"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/idf=5.5.6/idf=5.4.2}" amd64 esp32)" "BAD esp32" "ESP-IDF off its pin"
t_assert_contains "$(_cc_tool 'FACT other yes' arm64 libsecret)" "NOFACT libsecret no FACT libsecret line"

t_case "the make-cc probe compiles with make's built-in rule and names a TARGET_ARCH that breaks it (CON379)"
_MK_PROBE="$(_extract _consumer_image_tools_probe; _extract _consumer_app_tools_probe)"$'\n''_consumer_esp32_probe() { :; }; { _consumer_image_tools_probe; _consumer_app_tools_probe; } | grep -E "^(_yn\(\)|_it=|.*make-cc)" | bash'
_MK_TMP="$(mktemp -d)"
printf '%s\n' '#!/bin/sh' '[ "$1" = -c ]' > "${_MK_TMP}/cc"; chmod +x "${_MK_TMP}/cc"
_mk_probe() { env -u MAKEFLAGS -u CFLAGS -u CPPFLAGS "TARGET_ARCH=$1" "CC=${_MK_TMP}/cc" "TMPDIR=${_MK_TMP}" bash -c "${_MK_PROBE}" 2>&1; }
t_assert_eq "FACT make-cc compile=yes TARGET_ARCH=empty" "$(_mk_probe "")"
t_assert_eq "FACT make-cc compile=no TARGET_ARCH=amd64" "$(_mk_probe amd64)"
rm -rf "${_MK_TMP}"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/compile=yes TARGET_ARCH=empty/compile=no TARGET_ARCH=amd64}" amd64 make-cc)" \
  'BAD make-cc the image reports "compile=no TARGET_ARCH=amd64"' "the images of 2026-12-23"
t_case "the published image empties TARGET_ARCH after its last build step, and keeps TARGETARCH"
_TORCH="${SMOKE%/scripts/*}/Dockerfile.torch"
t_assert_eq 1 "$(grep -c '^ENV TARGET_ARCH=$' "${_TORCH}")"
t_assert_eq "" "$(sed -n '/^ENV TARGET_ARCH=$/,$p' "${_TORCH}" | grep '^RUN')" "a build step after it would take the wrong arch"
t_assert_eq 0 "$(grep -c '^ENV TARGETARCH=$' "${_TORCH}")"

t_case "flet-client must name the Flutter its arch ships: the pinned commit on riscv64, the release elsewhere"
_CC_FC_COMMIT="${_CC_TOOLS_OK/flutter=3.50.2/flutter=${_FLUTTER_RV_COMMIT}}"
t_assert_contains "$(_cc_tool "${_CC_FC_COMMIT}" riscv64 flet-client)" "OK flet-client flet=1.1.4 flutter=${_FLUTTER_RV_COMMIT} "
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK}" riscv64 flet-client)" "the contract is \"flet=1.1.4 flutter=${_FLUTTER_RV_COMMIT} " \
  "riscv64 ships no FLUTTER_VERSION release to build on"
for _a in amd64 arm64; do
  t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK}" "${_a}" flet-client)" "OK flet-client flet=1.1.4 flutter=3.50.2 " "${_a}"
  t_assert_contains "$(_cc_tool "${_CC_FC_COMMIT}" "${_a}" flet-client)" 'the contract is "flet=1.1.4 flutter=3.50.2 ' "${_a} ships the release"
done

t_case "a :latest without the ESP stack SKIPs esp32, as the Android rows do"
_CC_ESP_OFF='ENV esp32-env 
FACT esp32-payload-off yes
FACT esp32-present no
FACT esp32 none'
for _a in amd64 arm64; do t_assert_contains "$(_cc_tool "${_CC_ESP_OFF}" "${_a}" esp32)" "SKIP esp32 the ESP stack is not in this image: :latest-esp carries it" "${_a}"; done
t_assert_contains "$(_cc_tool "${_CC_ESP_OFF}" amd64 esp32)" "ASSERTED 0" "a SKIP is not an assertion"

t_case "an ESP payload-off image that still advertises ESP32_ENV is BAD, and a probe without the fact proves nothing"
t_assert_contains "$(_cc_tool "${_CC_ESP_OFF/ENV esp32-env /ENV esp32-env /opt/esp32/env.sh}" amd64 esp32)" \
  "BAD esp32 ESP32_ENV=/opt/esp32/env.sh while /opt/esp32 says the image ships no ESP toolchain"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/FACT esp32-payload-off no/}" amd64 esp32)" "NOFACT esp32 no FACT esp32-payload-off line"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK}" amd64 esp32)" "OK esp32 " "a payload that is there is judged in full"

t_case "the ESP probe reports payload-off from the marker or an absent tree, beside ESP32_ENV"
_esp_probe="$(_extract _consumer_esp32_probe)"
t_assert_contains "${_esp_probe}" "[ -f /opt/esp32/.esp32-off ] || [ ! -e /opt/esp32 ]" "the installer's off marker, or no tree"
t_assert_contains "${_esp_probe}" "printf 'ENV esp32-env %s\\n' \"\${ESP32_ENV:-}\"" "the env the add-on sets"
t_assert_contains "$(_extract _consumer_app_tools_probe)" "_consumer_esp32_probe" "the :latest probe still runs it"

t_case "riscv64 exempts playwright and esp32, arm64 and riscv64 exempt mingw and flet-build, each re-checked"
for _c in riscv64:playwright riscv64:esp32 arm64:mingw riscv64:mingw arm64:flet-build riscv64:flet-build; do
  _row="${_c#*:}"
  t_assert_contains "$(_cc_tool "FACT ${_row}-present no" "${_c%%:*}" "${_row}")" "EXEMPT ${_row}" "${_c}"
  t_assert_contains "$(_cc_tool "FACT ${_row}-present yes" "${_c%%:*}" "${_row}")" "STALE ${_row}" "${_c}: present again"
done
t_case "riscv64 has no flet-client exemption: a missing client is read, not waived"
t_assert_contains "$(_cc_tool "FACT flet-client none" riscv64 flet-client)" "BAD flet-client" "riscv64 reads its flet-client row"
for _a in amd64 arm64 riscv64; do
  t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/slangc-present yes/slangc-present no}" "${_a}" slangc)" "OK slangc" \
    "${_a} has no exemption: its row reads the slangc fact itself"
done

t_case "a Vulkan dev surface that is the distro's, does not link, or is absent is BAD on every arch (mutation)"
for _a in amd64 arm64 riscv64; do
  t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK}" "${_a}" vulkan-dev)" "OK vulkan-dev 1.4.363 pc=ours compile=yes" "${_a}"
done
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/1.4.363 pc=ours/1.4.341 pc=\/usr\/lib\/x86_64-linux-gnu\/pkgconfig}" amd64 vulkan-dev)" \
  'the contract is "1.4.363 pc=ours compile=yes"' "Ubuntu's libvulkan-dev must not win over the SDK"
t_assert_contains "$(_cc_tool "${_CC_TOOLS_OK/pc=ours compile=yes/pc=ours compile=no}" arm64 vulkan-dev)" "BAD vulkan-dev"
t_assert_contains "$(_cc_tool 'FACT vulkan-dev none pc=none compile=no' riscv64 vulkan-dev)" "BAD vulkan-dev"
t_assert_contains "$(bash -c 'source "$1"; _consumer_contract_symptom vulkan-dev' _ "${SMOKE%/*}/runtime-consumer-contract.sh")" \
  "vulkan/vulkan.h: No such file or directory"

t_case "riscv64 without the source-built slangc is BAD, not exempt (mutation)"
t_assert_contains "$(_cc_tool $'FACT slangc-present no\nFACT slangc none' riscv64 slangc)" \
  'BAD slangc the image reports "none", the contract is "2026.23.1 wgsl=yes"'

t_case "flet-build skips only where the Android payload is off"
t_assert_contains "$(_cc_tool $'FACT android-payload-off yes\nFACT flet-build none' amd64 flet-build)" "SKIP flet-build"
t_assert_contains "$(_cc_tool $'FACT android-payload-off no\nFACT flet-build none' amd64 flet-build)" "BAD flet-build"
