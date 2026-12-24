#!/usr/bin/env bash
# What apt and a software centre show about a package; every setting is optional. docs/app-package-metadata.md § The settings
# shellcheck source=linux/scripts/lib/log-bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/log-bootstrap.sh" || return $?

# <date args...>: SOURCE_DATE_EPOCH's time when the caller wants a repeatable package, else now.
_app_packaging_date() { LC_ALL=C date -u -d "@${SOURCE_DATE_EPOCH:-$(date +%s)}" "$@"; }

# <text> NAME=value...: the text with every @NAME@ replaced.
_app_packaging_fill() {
  local text="$1" pair
  shift
  for pair in "$@"; do text="${text//"@${pair%%=*}@"/"${pair#*=}"}"; done
  printf '%s\n' "$text"
}

# <dest> <app id> <desktop id> <version>: APP_PACKAGING_METAINFO_FILE with this package's id and release, validated.
app_packaging_stage_metainfo() {
  local dest="${1:?metainfo path required}" app_id="${2:?app id required}" desktop_id="${3:?desktop id required}" version="${4:?version required}"
  local template="${APP_PACKAGING_METAINFO_FILE:-}" text
  [[ -n "$template" ]] || return 0
  [[ -f "$template" ]] || { echo "Error: AppStream file not found: $template" >&2; return 1; }
  text="$(<"$template")"
  # Without it every software centre would show the version somebody once typed.
  [[ "$text" == *'@VERSION@'* ]] || { echo "Error: $template has no release entry with @VERSION@" >&2; return 1; }
  command -v appstreamcli >/dev/null 2>&1 || { echo "Error: appstreamcli not found. Install 'appstream' to check $template." >&2; return 1; }
  mkdir -p "$(dirname "$dest")" || return $?
  _app_packaging_fill "$text" APP_ID="$app_id" DESKTOP_ID="$desktop_id" VERSION="$version" DATE="$(_app_packaging_date +%F)" > "$dest" || return $?
  appstreamcli validate --no-net "$dest" >&2 || { echo "Error: appstreamcli refuses the AppStream file made from $template" >&2; return 1; }
}

# <deb root> <package> <version> <maintainer>: /usr/share/doc/<package>, the copyright and a changelog that names the release.
_app_packaging_stage_deb_docs() {
  local doc="$1/usr/share/doc/$2" notes
  if [[ -n "${APP_PACKAGING_DEB_COPYRIGHT_FILE:-}" ]]; then
    app_packaging_validate_project_license "$APP_PACKAGING_DEB_COPYRIGHT_FILE" || return $?
    install -D -m 0644 "$APP_PACKAGING_DEB_COPYRIGHT_FILE" "$doc/copyright" || return $?
  fi
  [[ -n "${APP_PACKAGING_DEB_CHANGELOG:-}" ]] || return 0
  notes="$(_app_packaging_fill "$APP_PACKAGING_DEB_CHANGELOG" PACKAGE="$2" VERSION="$3")"
  mkdir -p "$doc" || return $?
  printf '%s (%s) stable; urgency=medium\n\n  * %s\n\n -- %s  %s\n' "$2" "$3" "$notes" "$4" "$(_app_packaging_date -R)" \
    | gzip -9n > "$doc/changelog.gz"
}

# <deb root> <package> <version> <app id> <maintainer>: every optional .deb setting, after DEBIAN/control is written.
app_packaging_stage_deb_metadata() {
  local root="${1:?deb root required}" package="${2:?package required}" version="${3:?version required}"
  local app_id="${4:?app id required}" maintainer="${5:?maintainer required}"
  app_packaging_stage_metainfo "$root/usr/share/metainfo/${app_id}.metainfo.xml" "$app_id" "${package}.desktop" "$version" || return $?
  _app_packaging_stage_deb_docs "$root" "$package" "$version" "$maintainer" || return $?
  {
    if [[ -n "${APP_PACKAGING_HOMEPAGE:-}" ]]; then printf 'Homepage: %s\n' "$APP_PACKAGING_HOMEPAGE"; fi
    if [[ -n "${APP_PACKAGING_DEB_RECOMMENDS:-}" ]]; then printf 'Recommends: %s\n' "$APP_PACKAGING_DEB_RECOMMENDS"; fi
    if [[ -n "${APP_PACKAGING_DEB_INSTALLED_SIZE:-}" ]]; then printf 'Installed-Size: %s\n' "$(du -sk --exclude=DEBIAN "$root" | cut -f1)"; fi
  } >> "$root/DEBIAN/control"
}

# <package> <arch>: sets the caller's options array, one appimagetool argument each.
_app_packaging_appimage_options() {
  local runtime_file
  runtime_file="$(app_packaging_appimage_runtime_file)"
  options=()
  if [[ -n "$runtime_file" ]]; then options+=(--runtime-file "$runtime_file"); fi
  # appimagetool looks only for the old .appdata.xml name and would call a validated .metainfo.xml missing.
  if [[ -n "${APP_PACKAGING_METAINFO_FILE:-}" ]]; then options+=(--no-appstream); fi
  if [[ -n "${APP_PACKAGING_APPIMAGE_UPDATE_INFO:-}" ]]; then
    options+=(--updateinformation "$(_app_packaging_fill "$APP_PACKAGING_APPIMAGE_UPDATE_INFO" PACKAGE="$1" ARCH="$2")")
  fi
}

# <appdir> <file> <package> <arch>: the AppImage, with APP_PACKAGING_APPIMAGE_UPDATE_INFO inside and its .zsync beside it.
app_packaging_build_appimage() {
  local appdir="${1:?AppDir required}" file="${2:?AppImage path required}" package="${3:?package required}" arch="${4:?arch required}"
  local tool zsync_dir rc=0
  local -a options
  tool="$(app_packaging_resolve_appimagetool)" || return 1
  _app_packaging_appimage_options "$package" "$arch"
  appdir="$(cd "$appdir" && pwd)" || return $?
  file="$(cd "$(dirname "$file")" && pwd)/$(basename "$file")" || return $?
  # zsyncmake writes into the current directory, whatever the AppImage's path is.
  zsync_dir="$(mktemp -d)" || return $?
  (cd "$zsync_dir" && APPIMAGE_EXTRACT_AND_RUN=1 ARCH="$arch" "$tool" ${options[@]+"${options[@]}"} "$appdir" "$file") || rc=$?
  if [[ "$rc" -eq 0 && -n "${APP_PACKAGING_APPIMAGE_UPDATE_INFO:-}" ]]; then cp "$zsync_dir/$(basename "$file").zsync" "$file.zsync" || rc=$?; fi
  rm -rf "$zsync_dir"
  [[ "$rc" -eq 0 ]] || { echo "Error: appimagetool failed for $file" >&2; return 1; }
}
