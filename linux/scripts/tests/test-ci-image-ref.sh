#!/usr/bin/env bash
# ci-image-ref.sh: an empty or wrong ref fails far from the cause at `docker run`, so pin stdout, fatality and agreement.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
SCRIPTS="${TESTS_DIR}/.."
REF="${SCRIPTS}/ci-image-ref.sh"
VERSIONS="${SCRIPTS}/01-core/versions.env"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

t_case "the Linux ref is composed from versions.env, on stdout, alone"
_prefix="$(sed -n 's/^IMAGE_REGISTRY_PREFIX=//p' "${VERSIONS}" | tail -n 1)"
_linux_tag="$(sed -n 's/^CI_IMAGE_LINUX_TAG=//p' "${VERSIONS}" | tail -n 1)"
_win_tag="$(sed -n 's/^CI_IMAGE_WINDOWS_TAG=//p' "${VERSIONS}" | tail -n 1)"
_arm_tag="$(sed -n 's/^CI_IMAGE_WINDOWS_ARM64_TAG=//p' "${VERSIONS}" | tail -n 1)"
t_assert_eq "${_prefix}:${_linux_tag}" "$(bash "${REF}")" \
  "the default must be the Linux image; every local repro depends on it"
t_assert_eq "${_prefix}:${_linux_tag}" "$(bash "${REF}" --linux)"
t_assert_eq "${_prefix}:${_win_tag}" "$(bash "${REF}" --windows)"
t_assert_eq "${_prefix}:${_arm_tag}" "$(bash "${REF}" --windows-arm64)" \
  "the arm64 cross lanes run in the bundle: its own key, never the plain Windows tag"

t_case "--repository is the ref without its tag, for a lane that adds another tag or a digest"
_ref="$(bash "${REF}" --linux)"
t_assert_eq "${_prefix}" "$(bash "${REF}" --repository)"
t_assert_eq "${_ref%:*}" "$(bash "${REF}" --repository)" "the text a lane cuts out of the ref by hand"
printf 'CI_IMAGE_LINUX_TAG=latest\n' > "${_work}/no-prefix.env"
t_assert_eq "1" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/no-prefix.env" t_rc bash "${REF}" --repository)" \
  "an empty repository composes \":latest-rocm\""
t_assert_eq "" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/no-prefix.env" bash "${REF}" --repository 2>/dev/null)"

t_case "an add-on resolves to its :latest-<addon> index, the tag build-addon-image.sh publishes"
_addons="$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "${SCRIPTS}/01-core/addon-images.txt" | grep -v '^$')"
t_assert_eq "${_addons}" "$(bash "${REF}" --list-addons)" "the list is addon-images.txt, nothing added or dropped"
t_assert_contains "${_addons}" "esp" "the firmware lane's add-on must be on the list"
_tagged="$(IMAGE_REGISTRY_PREFIX="${_prefix}" bash -c 'source "$1"; addon_image_tag esp' _ "${SCRIPTS}/01-core/tag-naming.sh")"
t_assert_eq "${_tagged}" "$(bash "${REF}" --addon esp)" \
  "the CI ref and the builder's tag must be one string, or a lane pulls a tag nothing publishes"

t_case "an unknown add-on is FATAL, prints nothing on stdout and names the list"
t_assert_eq "1" "$(t_rc bash "${REF}" --addon espp)" "a typo must not fall back to the family tag"
t_assert_eq "" "$(bash "${REF}" --addon espp 2>/dev/null)"
t_assert_contains "$(bash "${REF}" --addon espp 2>&1)" "expected one of: ${_addons//$'\n'/ }"
t_assert_eq "1" "$(t_rc bash "${REF}" --addon esp-amd64)" "a per-arch child is not an add-on"
t_assert_eq "2" "$(t_rc bash "${REF}" --addon)" "--addon without a name is a usage error"

t_case "the add-on list sits beside versions.env, and a missing one is FATAL"
printf 'IMAGE_REGISTRY_PREFIX=ghcr.io/x/y\n' > "${_work}/addons.env"
t_assert_eq "1" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/addons.env" t_rc bash "${REF}" --addon esp)"
printf '# none yet\n\n' > "${_work}/addon-images.txt"
t_assert_eq "1" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/addons.env" t_rc bash "${REF}" --list-addons)" "an empty list is a broken list"
printf '# fixture\nfoo  # trailing comment\n' > "${_work}/addon-images.txt"
t_assert_eq "ghcr.io/x/y:latest-foo" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/addons.env" bash "${REF}" --addon foo)"
rm -f "${_work}/addon-images.txt"

t_case "stderr is not stdout: nothing but the ref can reach a command substitution"
t_assert_eq "1" "$(bash "${REF}" 2>/dev/null | wc -l)" \
  "a second stdout line would be concatenated into the image argument"

# Two parsers of one file must agree; the action defaults are graded against the gate's answer.
t_case "the composed ref equals verify_ci_image_refs.py's"
_py="${PREFLIGHT_PYTHON:-python3}"
# Probed once for the gate half below too; python3 may be the Microsoft Store stub.
_have_py=0
command -v "${_py}" >/dev/null 2>&1 && "${_py}" -c pass >/dev/null 2>&1 && _have_py=1
if [ "${_have_py}" -eq 1 ]; then
  _gate_out="$("${_py}" "${SCRIPTS}/verify_ci_image_refs.py" "${SCRIPTS}/../.." 2>&1)"
  t_assert_contains "${_gate_out}" "$(printf '%-13s %s' linux "$(bash "${REF}")")"
  t_assert_contains "${_gate_out}" "$(printf '%-13s %s' windows "$(bash "${REF}" --windows)")"
  t_assert_contains "${_gate_out}" "$(printf '%-13s %s' windows-arm64 "$(bash "${REF}" --windows-arm64)")"
  for _a in ${_addons}; do
    t_assert_contains "${_gate_out}" "$(printf '%-13s %s' "addon ${_a}" "$(bash "${REF}" --addon "${_a}")")"
  done
else
  t_assert_eq "no-python" "no-python" "PREFLIGHT_PYTHON unset and python3 is a stub"
fi

t_case "a missing key is FATAL and prints nothing on stdout"
printf 'IMAGE_REGISTRY_PREFIX=ghcr.io/x/y\n' > "${_work}/partial.env"
t_assert_eq "1" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/partial.env" t_rc bash "${REF}")" \
  "an empty ref is the failure this refuses to produce"
t_assert_eq "" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/partial.env" bash "${REF}" 2>/dev/null)"
# The key reader's stdout is its value, so a diagnostic without >&2 would be swallowed silently.
_err="$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/partial.env" bash "${REF}" 2>&1 >/dev/null)"
t_assert_contains "${_err}" "CI_IMAGE_LINUX_TAG is not set" \
  "the missing key must be named on stderr, not swallowed by the substitution"
t_assert_contains "${_err}" "partial.env" "and so must the file it looked in"

t_case "a missing versions.env is FATAL and names the submodule fix"
_out="$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/absent.env" t_out bash "${REF}")"
t_assert_eq "1" "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/absent.env" t_rc bash "${REF}")"
t_assert_contains "${_out}" "git submodule update --init"

t_case "an unknown argument is a usage error (2), not a silent Linux default"
t_assert_eq "2" "$(t_rc bash "${REF}" --darwin)" \
  "defaulting a typo to Linux would run the wrong lane and report success"

t_case "quoted values in versions.env are unwrapped, not carried into the ref"
printf 'IMAGE_REGISTRY_PREFIX="ghcr.io/x/y"\nCI_IMAGE_LINUX_TAG='"'"'tag1'"'"'\n' > "${_work}/quoted.env"
t_assert_eq "ghcr.io/x/y:tag1" \
  "$(CI_IMAGE_REF_VERSIONS_ENV="${_work}/quoted.env" bash "${REF}")" \
  "a quote reaching docker as data is the class that broke CUDA_ARCHITECTURES"

# --- verify_ci_image_refs.py's own findings: each case plants exactly one wrong value ---

# _gh_tree <action image default | ""> <workflow text> [<relpath>=<body> ...] -> a git-indexed .github/, as check D reads the index.
_gh_tree() {
  local d
  d="$(mktemp -d "${_work}/gh.XXXXXX")"
  _gh_action "${d}" run-in-linux-container "image=$1"
  _gh_finish "${d}" "${@:2}"
}

# _gh_action <tree> <action> <input>=<default | ""> ... -> one fixture action.yml; an empty default writes none.
_gh_action() {
  local tree="$1" action="$2" spec
  shift 2
  mkdir -p "${tree}/.github/actions/${action}"
  {
    printf 'name: %s\ndescription: fixture\ninputs:\n' "${action}"
    for spec in "$@"; do
      printf '  %s:\n    description: image to run\n    required: false\n' "${spec%%=*}"
      [ -n "${spec#*=}" ] && printf '    default: %s\n' "${spec#*=}"
    done
    printf 'runs:\n  using: composite\n  steps:\n    - run: "true"\n      shell: bash\n'
  } > "${tree}/.github/actions/${action}/action.yml"
}

# _gh_finish <tree> <workflow text> [<relpath>=<body> ...] -> the tree, indexed.
_gh_finish() {
  local d="$1" spec rel
  mkdir -p "${d}/.github/workflows"
  printf '%s\n' "$2" > "${d}/.github/workflows/ci.yml"
  shift 2
  for spec in "$@"; do
    rel="${spec%%=*}"
    mkdir -p "${d}/$(dirname "${rel}")"
    printf '%s\n' "${spec#*=}" > "${d}/${rel}"
  done
  git -C "${d}" init -q
  git -C "${d}" add -A
  printf '%s' "${d}"
}

_WF_CLEAN='name: ci
on: push
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: echo hello'

_gate() { "${_py}" "${SCRIPTS}/verify_ci_image_refs.py" "$1"; }

# _win_call <with: lines>: the same for run-in-windows-container, both defaults canonical.
_win_call() {
  _gh_win_tree "${_win_ref}" "${_arm_ref}" "${_WF_CLEAN}
      - uses: ./.github/actions/run-in-windows-container
        with:
$1"
}

# _linux_call <with: lines>: a tree whose workflow hands those inputs to run-in-linux-container.
_linux_call() {
  _gh_tree "${_linux_ref}" "${_WF_CLEAN}
      - uses: ./.github/actions/run-in-linux-container
        with:
$1"
}

# _gh_win_tree <image default> <image-arm64 default | ""> <workflow text> -> the Windows twin, both image inputs.
_gh_win_tree() {
  local d
  d="$(mktemp -d "${_work}/ghw.XXXXXX")"
  _gh_action "${d}" run-in-windows-container "image=$1" "image-arm64=$2"
  _gh_finish "${d}" "$3"
}

if [ "${_have_py}" -eq 1 ]; then
  _linux_ref="${_prefix}:${_linux_tag}"
  _win_ref="${_prefix}:${_win_tag}"
  _arm_ref="${_prefix}:${_arm_tag}"

  t_case "the fixture itself is sound: a correct .github/ passes"
  # Otherwise the refusals below could each pass on some other line.
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" \
    "the canonical default plus a literal-free workflow must be green"

  t_case "an action default that is not ITS platform's ref FAILS"
  # A canonical Windows tag on the Linux action: only the per-action comparison can see it.
  _d="$(_gh_tree "${_win_ref}" "${_WF_CLEAN}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "a tag bump lands in versions.env only; a copy that stopped matching it is the drift this gate exists for"
  _out_a="$(t_out _gate "${_d}")"
  t_assert_contains "${_out_a}" "run-in-linux-container/action.yml"
  t_assert_contains "${_out_a}" "versions.env composes ${_linux_ref}"

  t_case "an image input with NO default FAILS"
  _d="$(_gh_tree "" "${_WF_CLEAN}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "without a default every caller re-types the tag, which is where the copies drift apart"
  t_assert_contains "$(t_out _gate "${_d}")" "no \`default:\`"

  t_case "a non-canonical image literal anywhere under .github/ FAILS"
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}
      - run: docker run --rm ${_prefix}:latest-cross true")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "':latest-cross' is the RETIRED old name of ':latest' (deleted 2026-09-22); a lane still on it must fail here, not at docker pull"
  t_assert_contains "$(t_out _gate "${_d}")" "non-canonical image tag ':latest-cross'"

  t_case "a CANONICAL tag for the wrong platform at a call site FAILS"
  _d="$(_linux_call "          image: ${_win_ref}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "both tags are canonical, so the literal check cannot see this: a Linux action handed the Windows image"
  t_assert_contains "$(t_out _gate "${_d}")" "it must run ${_linux_ref}"

  # --- the arm64 cross bundle: a SECOND image input on the Windows actions ----
  t_case "a Windows action with both canonical defaults passes"
  _d="$(_gh_win_tree "${_win_ref}" "${_arm_ref}" "${_WF_CLEAN}")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")"     "without this the arm64 refusals below could be passing for the wrong reason"

  t_case "an image-arm64 default that is not the arm64 ref FAILS"
  # The plain Windows ref: canonical, so only the per-input comparison sees it.
  _d="$(_gh_win_tree "${_win_ref}" "${_win_ref}" "${_WF_CLEAN}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")"     "target-arch: arm64 would pull the amd64 image and cross-build against an x64 payload"
  t_assert_contains "$(t_out _gate "${_d}")" "\`image-arm64\` default is ${_win_ref}, versions.env composes ${_arm_ref}"

  t_case "an image-arm64 input with NO default FAILS"
  _d="$(_gh_win_tree "${_win_ref}" "" "${_WF_CLEAN}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")"     "every arm64 lane would then re-type the bundle's tag"
  t_assert_contains "$(t_out _gate "${_d}")" "the \`image-arm64\` input has no \`default:\`"

  t_case "each image input takes ITS ref at a call site"
  _d="$(_win_call "          image: ${_arm_ref}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")"     "the bundle handed to \`image:\` runs an x64 lane against an aarch64 payload"
  t_assert_contains "$(t_out _gate "${_d}")" "it must run ${_win_ref}"
  _d="$(_win_call "          image-arm64: ${_win_ref}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" "and the plain Windows image handed to image-arm64 is the mirror image"
  t_assert_contains "$(t_out _gate "${_d}")" "it must run ${_arm_ref}"
  _d="$(_win_call "          target-arch: arm64")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" "target-arch: arm64 and no image at all is how a cross lane asks"
  _d="$(_win_call "          image-arm64: ${_arm_ref}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" "even the RIGHT bundle spelled out is a copy (check D), frozen at today's tag"
  t_assert_contains "$(t_out _gate "${_d}")" "omit the input"

  # --- add-ons: :latest-<addon> for every line of addon-images.txt, nothing else ---
  _esp_ref="${_prefix}:latest-esp"

  t_case "an add-on ref in a run: step passes: the gate accepts every listed add-on"
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}
      - run: docker run --rm ${_esp_ref} idf.py build")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" "an add-on is a published family index, not drift"

  t_case "a typo'd add-on, an arch-suffixed add-on and an arbitrary tag each FAIL"
  for _bad in latest-espp latest-esp-amd64 latest-esp32 nightly; do
    _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}
      - run: docker run --rm ${_prefix}:${_bad} true")"
    t_assert_eq "1" "$(t_rc _gate "${_d}")" "':${_bad}' is on no list; it must fail here, not at docker pull"
    t_assert_contains "$(t_out _gate "${_d}")" "non-canonical image tag ':${_bad}'"
  done

  t_case "addon: <listed> at a Linux action call site passes"
  _d="$(_linux_call "          addon: esp
          script: idf.py build")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" "the input is how a lane asks for an add-on"

  t_case "addon: <unlisted> at a Linux action call site FAILS"
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}
      - uses: Kataglyphis/ANTfrastructure/.github/actions/prepare-linux-ci-host@develop
        with:
          addon: 'espp'")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" "a typo'd add-on must fail the lint, not the pull"
  t_assert_contains "$(t_out _gate "${_d}")" "\`addon: espp\` names no add-on"

  t_case "addon: from an expression is left to the action, which refuses it at run time"
  _d="$(_linux_call "          addon: \${{ inputs.addon }}")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")"

  t_case "an add-on ref handed to image: is a copy, and the finding names the addon: input"
  _d="$(_linux_call "          image: ${_esp_ref}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" "image: with a spelled-out add-on ref is frozen at today's prefix"
  _out_ad="$(t_out _gate "${_d}")"
  t_assert_contains "${_out_ad}" "Pass \`addon: esp\`"
  t_assert_eq "0" "$(grep -c 'it must run' <<< "${_out_ad}")" "one finding, not the platform check's too"

  t_case "an add-on ref handed to a Windows action FAILS"
  _d="$(_win_call "          image: \${{ inputs.x || '${_esp_ref}' }}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" "an add-on is a Linux index; a Windows lane cannot run it"
  t_assert_contains "$(t_out _gate "${_d}")" "it must run ${_win_ref}"

  t_case "no workflow or action YAML at all is a refusal, not a green"
  _d="$(mktemp -d "${_work}/empty.XXXXXX")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "a gate that graded nothing must say so; the usual cause is the wrong root"
  t_assert_contains "$(t_out _gate "${_d}")" "wrong root?" \
    "and it must say it BEFORE the git-index scan, whose message names the wrong problem"

  # --- check D: a copy of a currently-canonical ref, which A/B/C cannot see ---

  t_case "a canonical ref spelled out in a tracked *.sh FAILS"
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}" \
    "scripts/run.sh=#!/usr/bin/env bash
docker run ${_linux_ref} true")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "shell has ci-image-ref.sh to ask; a ref typed here is frozen at today's tag"
  _out_d="$(t_out _gate "${_d}")"
  t_assert_contains "${_out_d}" "scripts/run.sh:2"
  t_assert_contains "${_out_d}" "ci-image-ref.sh" "the finding must name the owner to ask"

  t_case "an add-on ref spelled out in a tracked script FAILS and names ci-image-ref.sh --addon"
  printf 'docker run %s true\n' "${_esp_ref}" > "${_d}/scripts/fw.sh"
  git -C "${_d}" add scripts/fw.sh
  t_assert_contains "$(t_out _gate "${_d}")" "scripts/fw.sh:1: a spelled-out copy" "an add-on ref is a copy too"
  t_assert_contains "$(t_out _gate "${_d}")" "ci-image-ref.sh --addon esp"

  t_case "a canonical ref in a tracked *.ps1 FAILS, and names the PowerShell owner"
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}" \
    "scripts/Build.ps1=param([string]\$Image = '${_win_ref}')")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "a param default is exactly where the Windows copy hid"
  t_assert_contains "$(t_out _gate "${_d}")" "Get-CiImageReference" \
    "pointing a PowerShell caller at a bash script would be useless advice"

  t_case "a COMMENT copy fails too: that is where two of the three were"
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}" \
    "scripts/doc.sh=#!/usr/bin/env bash
# Runs in ${_linux_ref}.
true")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "a ref in a comment rots on a tag bump exactly like one in code"

  t_case "a per-arch CHILD of the family tag in a script is NOT a copy"
  # The chain really runs these; D must not become "no ghcr reference anywhere".
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}" \
    "scripts/smoke.sh=#!/usr/bin/env bash
docker run ${_linux_ref}-arm64 true")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" \
    "a tag that merely STARTS with the canonical one is a different image"

  t_case "an UNTRACKED file is not graded: the index is the scope, not the disk"
  # A disk walk would grade .venv/, build and pub-cache shell as this repo's drift.
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}")"
  mkdir -p "${_d}/.venv/bin"
  printf 'docker run %s true\n' "${_linux_ref}" > "${_d}/.venv/bin/activate.sh"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" \
    "grading untracked build output makes the gate unrunnable on a dev box"

  t_case "a script under third_party/ belongs to that repo's own run"
  _d="$(_gh_tree "${_linux_ref}" "${_WF_CLEAN}" \
    "third_party/ANTfrastructure/linux/scripts/x.sh=docker run ${_linux_ref} true")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" \
    "a submodule is a separate root; double-reporting it makes both verdicts noise"

  t_case "the family ref hoisted into a workflow env: FAILS"
  _WF_ENV='name: ci
on: push
env:
  CONTAINER_IMAGE: REF_HERE
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - run: echo hello'
  _d="$(_gh_tree "${_linux_ref}" "${_WF_ENV//REF_HERE/${_linux_ref}}")"
  t_assert_eq "1" "$(t_rc _gate "${_d}")" \
    "this is the exact shape three lanes carried while the gate reported green"
  _out_d="$(t_out _gate "${_d}")"
  t_assert_contains "${_out_d}" "workflows/ci.yml:4"
  t_assert_contains "${_out_d}" "omit the input" "the finding must name the way out"

  t_case "the two YAML forms with nowhere else to get the value stay green"
  # D's one carve-out is an input's owner; if this goes red, D has become a ban on the string.
  _WF_OWNER='name: ci
on:
  workflow_call:
    inputs:
      container-image:
        type: string
        default: REF_HERE
jobs:
  build:
    runs-on: ubuntu-latest
    env:
      CONTAINER_IMAGE: ${{ inputs.container-image || '"'"'REF_HERE'"'"' }}
    steps:
      - run: echo hello'
  _d="$(_gh_tree "${_linux_ref}" "${_WF_OWNER//REF_HERE/${_linux_ref}}")"
  t_assert_eq "0" "$(t_rc _gate "${_d}")" \
    "an input default IS the owner of that value; an expression leaves the caller a choice"
else
  t_assert_eq "no-python" "no-python" "PREFLIGHT_PYTHON unset and python3 is a stub"
fi

t_summary
