#!/usr/bin/env bash
# publish-github-release.sh: release v<version> at HEAD with a directory's files, a SHA256SUMS and its CHANGELOG section; docs/branch-and-release-strategy.md#the-release
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION_UTIL="${SCRIPT_DIR}/../02-toolchain/rust/version_util.sh"

usage() {
  printf 'usage: publish-github-release.sh --version-file FILE --changelog FILE --name NAME [--notes-template FILE] (--check | [--notes-only] (--assets DIR | --source-only))\n' >&2
  exit 2
}

# The section headed "## <version>" or "## [<version>]", then a "+build", " - date" or "]", up to the next "## ".
changelog_section() {
  awk -v v="$1" '
    /^## / {
      if (found) exit
      h = substr($0, 4)
      if (substr(h, 1, 1) == "[") h = substr(h, 2)
      rest = substr(h, length(v) + 1, 1)
      found = (index(h, v) == 1 && (rest == "" || rest == "+" || rest == " " || rest == "]"))
      next
    }
    found { print }
  ' "$2"
}

# check_links <tag> <text> <dir>: every download link into this release names a file it carries.
check_links() {
  local file
  while IFS= read -r file; do
    if [ -z "$file" ] || [ "$file" = SHA256SUMS ]; then continue; fi
    [ -n "$3" ] && [ -f "$3/$file" ] || {
      printf 'the notes template links %s, which the release would lack\n' "$file" >&2
      exit 1
    }
  done <<< "$(grep -oE "/releases/download/$1/[^][:space:])\"'>]+" <<< "$2" | sed 's|.*/||' | sort -u)"
}

# Every merge into main is a release, so a version is released once; any other gh error is not "not released".
refuse_released() {
  local view
  if view="$(gh release view "$1" --json tagName 2>&1)"; then
    printf '%s is already released: raise the version in %s and give it a CHANGELOG section\n' "$1" "$2" >&2
    exit 1
  elif [[ "$view" != *"not found"* ]]; then
    printf 'could not ask GitHub about %s: %s\n' "$1" "$view" >&2
    exit 1
  fi
}

# refuse_waiting <changelog>: an entry still in changelog.d/ would be missing from the release's notes.
refuse_waiting() {
  local folder waiting=0
  folder="$(dirname "$1")/changelog.d"
  if [ -d "$folder" ]; then waiting="$(find "$folder" -name '*.md' | wc -l)"; fi
  if [ "$waiting" -gt 0 ]; then
    printf '%d change(s) still wait in changelog.d: join them first (the hub'"'"'s docs/changelog-entries.md)\n' "$waiting" >&2
    exit 1
  fi
}

# The cameras' and installers' updaters check a download against SHA256SUMS before they use it.
publish() {
  local tag="$1" title="$2" notes="$3" dir="$4" notes_file packages=()
  if [ -n "$dir" ]; then
    rm -f "${dir}/SHA256SUMS"
    shopt -s nullglob
    packages=("${dir}"/*)
    if [ "${#packages[@]}" -eq 0 ]; then
      printf 'no files in %s\n' "$dir" >&2
      exit 1
    fi
    (cd "$dir" && sha256sum -- * > SHA256SUMS)
    packages+=("${dir}/SHA256SUMS")
  fi
  notes_file="$(mktemp)"
  printf '%s\n' "$notes" > "$notes_file"
  gh release create "$tag" --target "$(git rev-parse HEAD)" --title "$title" \
    --notes-file "$notes_file" "${packages[@]}"
  rm -f "$notes_file"
}

version_file="" changelog="" name="" template="" assets="" source_only=0 check=0 notes_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --version-file) version_file="${2:-}"; shift 2 ;;
    --changelog) changelog="${2:-}"; shift 2 ;;
    --name) name="${2:-}"; shift 2 ;;
    --notes-template) template="${2:-}"; shift 2 ;;
    --notes-only) notes_only=1; shift ;;
    --assets) assets="${2:-}"; shift 2 ;;
    --source-only) source_only=1; shift ;;
    --check) check=1; shift ;;
    *) usage ;;
  esac
done
[ -n "$version_file" ] && [ -n "$changelog" ] && [ -n "$name" ] || usage
# Files or none is said, never guessed: a release that lost its packages must not pass as a source-only one.
[ "$check" = 1 ] || { [ -n "$assets" ] && [ "$source_only" = 0 ]; } || { [ -z "$assets" ] && [ "$source_only" = 1 ]; } || usage
[ "$check$notes_only" != 11 ] || usage

version="$(bash "$VERSION_UTIL" --file-version "$version_file" 2>/dev/null)" || {
  printf '%s states no version\n' "$version_file" >&2
  exit 1
}
tag="v${version}"
section="$(changelog_section "$version" "$changelog")"
if [ -z "$(printf '%s' "$section" | tr -d '[:space:]')" ]; then
  printf '%s has no section for %s\n' "$changelog" "$version" >&2
  # A dry run may come before the version's section; its notes then show the gap.
  [ "$notes_only" = 1 ] || exit 1
  section="(${changelog} has no section for ${version} yet)"
fi
# By convention, so a repository gets its template without an option; a path that is given must exist.
if [ -z "$template" ] && [ -f .github/release-notes.md ]; then template=.github/release-notes.md; fi
if [ -n "$template" ] && [ ! -f "$template" ]; then
  printf 'no release notes template %s\n' "$template" >&2
  exit 1
fi
opening=""
if [ -n "$template" ]; then
  opening="$(cat -- "$template")"
  opening="${opening//'{version}'/$version}"
fi
notes="${opening:+${opening}$'\n\n'}${section}"
# GitHub refuses a release body over 125000 characters, and only at the very end of a release run.
if [ "${#notes}" -gt 125000 ]; then
  printf "the notes from %s for %s have %d characters, over GitHub's 125000: shorten them\n" "$changelog" "$version" "${#notes}" >&2
  exit 1
fi
[ "$check" = 1 ] || check_links "$tag" "$opening" "$assets"
if [ "$notes_only" = 1 ]; then
  printf '%s\n' "$notes"
  exit 0
fi
refuse_waiting "$changelog"
refuse_released "$tag" "$version_file"
if [ "$check" = 1 ]; then
  printf '%s is not released yet and has its CHANGELOG section\n' "$tag"
  exit 0
fi
publish "$tag" "${name} ${version}" "$notes" "$assets"
