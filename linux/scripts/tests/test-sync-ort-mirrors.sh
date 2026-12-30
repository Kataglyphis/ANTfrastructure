#!/usr/bin/env bash
# sync_ort_mirrors.py on local Git repositories; not covered: GitHub's own answer to a push.
set -u
# test-deps: docs/scripts/sync_ort_mirrors.py docs/scripts/source_pins.py docs/scripts/pin_rewrite.py
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SYNC="${TESTS_DIR}/../../../docs/scripts/sync_ort_mirrors.py"

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
ROOT="$(t_mktemp -d)" || exit 1

# <repo> <line>: one more commit, printed.
_commit() {
  printf '%s\n' "$2" >> "$1/file"
  git -C "$1" add file
  git -C "$1" commit -q -m "$2"
  git -C "$1" rev-parse HEAD
}

# <dir>: upstream with an annotated v2 and a later main, and mirrors that stopped at v1; sets U, M, OLD, V2 and NEW.
_world() {
  U="$1/microsoft"; M="$1/ours"
  mkdir -p "${U}" "${M}"
  local name
  for name in onnxruntime onnxruntime-extensions; do
    git init -q -b main "${U}/${name}.git"
    OLD="$(_commit "${U}/${name}.git" one)"
    git clone -q --bare "file://${U}/${name}.git" "${M}/${name}.git"
    V2="$(_commit "${U}/${name}.git" two)"
    git -C "${U}/${name}.git" tag -a -m v2 v2
    NEW="$(_commit "${U}/${name}.git" three)"
    git -C "${M}/${name}.git" config uploadpack.allowAnySHA1InWant true
    git -C "${M}/${name}.git" config uploadpack.allowFilter true
  done
}

# <name> <tag> <commit> [<fork>...]: that row alone.
_pins() {
  local name="$1" tag="$2" commit="$3"
  shift 3
  printf '%s|%s|%s|file://%s/%s.git%s\n' "${name}" "${tag}" "${commit}" "${M}" "${name}" "${*:+ $*}" > "${ROOT}/pins"
}

_sync() { python3 "${SYNC}" --pins "${ROOT}/pins" --upstream "file://${U}/{name}.git" "$@" 2>&1; }
_ref() { git -C "$1" rev-parse -q --verify "$2" 2>/dev/null || echo none; }

t_case "the check names a missing tag and pushes nothing"
_world "${ROOT}/check"
_pins onnxruntime v2 "$(git -C "${U}/onnxruntime.git" rev-parse 'v2^{commit}')"
_out="$(_sync --check)"
t_assert_eq 1 "$?" "a gap fails the check"
t_assert_contains "${_out}" "has no tag v2" "what is missing"
t_assert_contains "${_out}" "sync_ort_mirrors.py --write" "and what adds it"
t_assert_eq none "$(_ref "${M}/onnxruntime.git" v2)" "the check pushes nothing"

t_case "--write adds the annotated tag, and the check then passes"
_out="$(_sync --write)"
t_assert_eq 0 "$?" "write status: ${_out}"
t_assert_eq "$(_ref "${U}/onnxruntime.git" v2)" "$(_ref "${M}/onnxruntime.git" v2)" "the tag itself, not only its commit"
_out="$(_sync --check)"
t_assert_eq 0 "$?" "check after write: ${_out}"

t_case "a source without a tag moves main forward"
_pins onnxruntime-extensions - "${V2}"
_out="$(_sync --check)"
t_assert_contains "${_out}" "has no commit ${V2}" "the commit is asked for by its hash"
_out="$(_sync --write)"
t_assert_eq 0 "$?" "write status: ${_out}"
t_assert_eq "${NEW}" "$(_ref "${M}/onnxruntime-extensions.git" main)" "main is upstream's"

t_case "a mirror whose main went its own way is not overwritten"
_world "${ROOT}/diverged"
git clone -q "file://${M}/onnxruntime-extensions.git" "${ROOT}/own"
_own="$(_commit "${ROOT}/own" own)"
git -C "${ROOT}/own" push -q origin main
_pins onnxruntime-extensions - "${V2}"
_out="$(_sync --write)"
t_assert_eq 1 "$?" "write status"
t_assert_contains "${_out}" "the push was refused" "why"
t_assert_eq "${_own}" "$(_ref "${M}/onnxruntime-extensions.git" main)" "the mirror keeps its own commit"

t_case "a tag that names another commit is not moved"
git -C "${M}/onnxruntime.git" tag v2 "${OLD}" 2>/dev/null || git -C "${M}/onnxruntime.git" tag v2 main
_kept="$(_ref "${M}/onnxruntime.git" v2)"
_pins onnxruntime v2 "$(git -C "${U}/onnxruntime.git" rev-parse 'v2^{commit}')"
_out="$(_sync --write)"
t_assert_eq 1 "$?" "write status"
t_assert_contains "${_out}" "a tag is never moved here" "why"
t_assert_eq "${_kept}" "$(_ref "${M}/onnxruntime.git" v2)" "the tag stays"

t_case "while upstream is gone, a fork gives the tag only at the pinned commit"
_world "${ROOT}/gone"
_pin="$(git -C "${U}/onnxruntime.git" rev-parse 'v2^{commit}')"
git clone -q --bare "file://${U}/onnxruntime.git" "${ROOT}/good.git"
git clone -q --bare "file://${U}/onnxruntime.git" "${ROOT}/bad.git"
git -C "${ROOT}/bad.git" tag -f v2 main >/dev/null
mv "${U}/onnxruntime.git" "${U}/away.git"
_pins onnxruntime v2 "${_pin}" "file://${ROOT}/bad.git"
_out="$(_sync --write)"
t_assert_eq 1 "$?" "a fork with another commit does not count"
t_assert_contains "${_out}" "does not hold ${_pin}" "why"
t_assert_eq none "$(_ref "${M}/onnxruntime.git" v2)" "nothing was pushed"
_pins onnxruntime v2 "${_pin}" "file://${ROOT}/bad.git" "file://${ROOT}/good.git"
_out="$(_sync --write)"
t_assert_eq 0 "$?" "the next fork has it: ${_out}"
t_assert_eq "${_pin}" "$(_ref "${M}/onnxruntime.git" 'v2^{commit}')" "the pinned commit"

t_case "the real pins name three mirrors of ours"
_out="$(cd "${TESTS_DIR}/../../../docs/scripts" && python3 -c '
import sync_ort_mirrors as s
print([(p.name, p.mirror) for p in s.read_pins((s.REPO_ROOT / s.SOURCE_PINS).read_text(encoding="utf-8"))])')"
for _name in onnxruntime onnxruntime-genai onnxruntime-extensions; do
  t_assert_contains "${_out}" "('${_name}', 'https://github.com/Kataglyphis/${_name}.git')" "${_name}"
done
t_assert_eq 0 "$(grep -c llguidance <<< "${_out}")" "llguidance has no mirror"

t_summary
