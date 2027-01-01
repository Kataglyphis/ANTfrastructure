#!/usr/bin/env bash
# The generated ignore files, on a fixture tree; the real tree is the preflight gate's. docs/build-cache-tiers.md#141-the-generated-ignore-files
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
PY="${PREFLIGHT_PYTHON:-python3}"
S=linux/scripts

_put() { mkdir -p "$(dirname "${FIX}/$1")"; printf '%s\n' "${@:2}" > "${FIX}/$1"; }
_gate() { "${PY}" "${FIX}/${S}/context_closure.py" "$@"; }
_ignore() { cat "${FIX}/linux/Dockerfile.$1.dockerignore"; }
# _regenerate: track the fixture as it stands, then write its ignore files.
_regenerate() { git -C "${FIX}" add -A 2>/dev/null || return; _gate --write >/dev/null; }
_holds() { t_assert_contains "$(printf '\n%s\n' "$(_ignore "$1")")" $'\n'"!$2"$'\n' "$3"; }
_lacks() { t_assert_eq 0 "$(_ignore "$1" | grep -c -F -x -e "!$2")" "$3"; }

FIX="$(t_gate_tree context_closure.py)"
cp "${TESTS_DIR}/../verify_dockerfile_env_order.py" "${FIX}/${S}/"
git -C "${FIX}" init -q
_put "${S}/01-core/entry.sh" 'source "${here}/lib.sh"' '# prose names spare.sh' 'python3 "${here}/tool.py"' 'cmake -S "${here}/probe" # CMakeLists.txt'
_put "${S}/01-core/lib.sh" 'true'
_put "${S}/01-core/tool.py" 'import helper'
_put "${S}/01-core/helper.py" 'pass'
_put "${S}/01-core/spare.sh" 'true'
_put "${S}/01-core/baked.sh" 'source "${here}/baked-lib.sh"'
_put "${S}/01-core/baked-lib.sh" 'true'
_put "${S}/01-core/probe.sh" 'cat CMakeLists.txt'
_put "${S}/01-core/probe/CMakeLists.txt" 'project(p)'
_put "${S}/01-core/probe/kernel.cu" 'int main;'
_put "${S}/03-media/build/one/android/a.sh" 'true'
_put linux/vendor/readme.md 'drop the zip here'
_put linux/Dockerfile.toolchain 'FROM ubuntu' "COPY ${S}/01-core/ /opt/scripts/core/" 'RUN bash /opt/scripts/core/entry.sh'
_put linux/Dockerfile.sdk 'FROM toolchain' 'RUN bash /opt/scripts/core/baked.sh'
for name in nvidia amd flutter; do _put "linux/Dockerfile.${name}" 'FROM sdk' 'RUN true'; done
_put linux/Dockerfile.media 'FROM sdk AS one' \
  "RUN --mount=type=bind,source=${S}/01-core,target=/opt/scripts/core,ro \\" \
  '    --mount=type=bind,source=linux/vendor,target=/vendor,ro \' \
  '    bash /opt/scripts/core/entry.sh'
_put linux/Dockerfile.android 'FROM sdk' "COPY ${S}/03-media/build/\${LIB}/android /opt/a" "COPY ${S}/01-core/spare.sh /tmp/spare.sh" 'RUN true'
_regenerate

t_case "a freshly written tree passes"
t_assert_contains "$(t_out _gate)" "6 ignore files match their Dockerfiles"
t_assert_eq 0 "$(t_rc _gate)"

t_case "nothing enters the context but what the Dockerfile names"
t_assert_eq '*' "$(_ignore media | sed -n 2p)" "the first rule drops everything"
_holds media "${S}/01-core/entry.sh" "the RUN names it"
_holds media "${S}/01-core/lib.sh" "a script the RUN runs sources it"
_holds media "${S}/01-core/helper.py" "a Python import carries no suffix"
_lacks media "${S}/01-core/spare.sh" "only a comment names it, so an edit to it must not re-key the RUN"
_lacks media "${S}/01-core/baked.sh" "another Dockerfile's script"

t_case "CMake is handed a directory, so its whole project comes along"
_put "${S}/01-core/entry.sh" 'source "${here}/lib.sh"' 'python3 "${here}/tool.py"' 'test -f "${here}/probe/CMakeLists.txt"'
_regenerate
_holds media "${S}/01-core/probe/kernel.cu" "nothing names the kernel, and the probe fails without it"

t_case "a vendor drop folder and an ARG path stay whole"
_holds media "linux/vendor" "the staged zip is untracked, so no list could name it"
_holds android "${S}/03-media/build/*/android" "the ARG's value is not known here"
_holds android "${S}/01-core/spare.sh" "a file with its own COPY is always in"

t_case "the toolchain image bakes what a descendant reads from it, and only that"
_holds toolchain "${S}/01-core/baked.sh" "the sdk stage runs the baked copy"
_holds toolchain "${S}/01-core/baked-lib.sh" "and what that copy sources"
_lacks toolchain "${S}/01-core/spare.sh" "no descendant runs it"
_put "${S}/01-core/media-only.sh" 'true'
_put linux/Dockerfile.media 'FROM sdk AS one' "RUN --mount=type=bind,source=${S}/01-core,target=/opt/scripts/core,ro bash /opt/scripts/core/media-only.sh"
_regenerate
_holds media "${S}/01-core/media-only.sh" "media mounts it"
_lacks toolchain "${S}/01-core/media-only.sh" "media's own mount hides the baked copy, so the toolchain need not carry it"

t_case "a stage's COPY reaches the RUN that mounts the stage"
_put linux/Dockerfile.media 'FROM scratch AS parts' "COPY ${S}/01-core/ /parts/" 'FROM sdk AS one' \
  'RUN --mount=type=bind,from=parts,source=/parts,target=/opt/scripts/core,ro bash /opt/scripts/core/media-only.sh'
_regenerate
_holds media "${S}/01-core/media-only.sh" "the RUN reads it through the stage"
_lacks toolchain "${S}/01-core/media-only.sh" "the stage mount hides the baked copy too"

t_case "a mount hides the whole folder below it, also a file it does not bring itself"
_put "${S}/01-core/hidden.sh" 'true'
_put linux/Dockerfile.media 'FROM scratch AS parts' "COPY ${S}/01-core/media-only.sh /parts/" 'FROM sdk AS one' \
  'RUN --mount=type=bind,from=parts,source=/parts,target=/opt/scripts/core,ro bash /opt/scripts/core/media-only.sh || bash /opt/scripts/core/hidden.sh'
_regenerate
_lacks toolchain "${S}/01-core/hidden.sh" "the RUN cannot open the baked copy, so the toolchain need not carry it"

t_case "a newly named file is missing until the lists are rewritten"
_put linux/Dockerfile.media 'FROM sdk AS one' "RUN --mount=type=bind,source=${S}/01-core,target=/opt/scripts/core,ro bash /opt/scripts/core/media-only.sh spare.sh"
t_assert_eq 1 "$(t_rc _gate)" "the build would not find spare.sh"
t_assert_contains "$(t_out _gate)" "missing !${S}/01-core/spare.sh  (Dockerfile.media)"
_regenerate
t_assert_eq 0 "$(t_rc _gate)"

t_case "a file nobody names any more is unused"
_put linux/Dockerfile.media 'FROM sdk AS one' "RUN --mount=type=bind,source=${S}/01-core,target=/opt/scripts/core,ro bash /opt/scripts/core/media-only.sh"
t_assert_eq 1 "$(t_rc _gate)" "a stale entry re-keys the RUN for nothing"
t_assert_contains "$(t_out _gate)" "unused !${S}/01-core/spare.sh  (Dockerfile.media)"

t_case "a mounted folder none of whose files is named is refused"
_put linux/Dockerfile.media 'FROM sdk AS one' "RUN --mount=type=bind,source=${S}/01-core,target=/opt/scripts/core,ro bash /x"
t_assert_eq 1 "$(t_rc _gate)"
t_assert_contains "$(t_out _gate)" "mounts ${S}/01-core, and none of its RUNs names a file in it"

t_case "a baked script finds what it loads from the folder mounted over the baked one"
_put "${S}/02-toolchain/vk.sh" 'source /opt/scripts/core/vk-env.sh'
_put "${S}/01-core/vk-env.sh" 'true'
_put linux/Dockerfile.toolchain 'FROM ubuntu' "COPY ${S}/01-core/ /opt/scripts/core/" "COPY ${S}/02-toolchain/ /opt/scripts/toolchain/" 'RUN bash /opt/scripts/core/entry.sh'
_put linux/Dockerfile.media 'FROM sdk AS one' "RUN --mount=type=bind,source=${S}/01-core,target=/opt/scripts/core,ro bash /opt/scripts/toolchain/vk.sh"
_regenerate
_holds media "${S}/01-core/vk-env.sh" "media's mount hides the baked copy, so its own must hold the file"
_holds toolchain "${S}/02-toolchain/vk.sh" "media runs the baked script"
_lacks media "${S}/02-toolchain/vk.sh" "media mounts no 02-toolchain"

t_case "a COPY with an ARG brings a folder per value, and the files of each one count"
for lib in one two; do
  _put "${S}/03-media/build/${lib}/android/build.sh" "apply ${lib}/fix-${lib}.patch"
  _put "${S}/patches/${lib}/fix-${lib}.patch" 'a patch'
done
_put linux/Dockerfile.android 'FROM sdk' "COPY ${S}/03-media/build/\${LIB}/android /opt/a" \
  "RUN --mount=type=bind,source=${S}/patches,target=/opt/scripts/patches,ro bash /opt/a/build.sh"
_regenerate
_holds android "${S}/patches/one/fix-one.patch" "the first value's script names it"
_holds android "${S}/patches/two/fix-two.patch" "the last value's script names it"

t_summary
