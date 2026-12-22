#!/usr/bin/env bash
# Functions for the riscv64 Flutter engine build; sourced by the builder, the smoke check and the tests, so it sets no shell options.

RE_UPSTREAM="https://github.com/flutter/flutter.git"
RE_DEPOT_TOOLS="https://chromium.googlesource.com/chromium/tools/depot_tools.git"
RE_STORAGE="https://storage.googleapis.com"

re_log() { echo "[riscv64-engine] $*" >&2; }

re_die() { re_log "ERROR: $*"; exit 1; }

# A full commit is the only reproducible ref; a branch or a short hash can move.
re_valid_commit() { printf '%s' "$1" | grep -q -e '^[0-9a-f]\{40\}$'; }

# <checkout>: a killed run leaves Git's locks in the cache mount, and every later run would stop at them.
re_drop_locks() { rm -f -- "$1"/.git/*.lock; }

# <.git>: whether HEAD names a commit that is there; a clone or fetch that broke off leaves none.
re_has_commit() { git --git-dir="$1" rev-parse -q --verify 'HEAD^{commit}' >/dev/null 2>&1; }

# <dir>...: gclient takes a checkout without a commit for a finished one and stops at it on every retry.
re_drop_unborn_checkouts() {
  local git_dir
  while IFS= read -r git_dir; do
    if ! re_has_commit "${git_dir}"; then
      re_log "${git_dir} has no commit; it is fetched again"
      rm -rf -- "${git_dir:?}"
    fi
  done < <(find "$@" -name .git -prune -print 2>/dev/null)
}

# <commit> <root>: the flutter checkout at exactly that commit, fetched shallow.
re_checkout() {
  local commit="$1" root="$2"
  re_valid_commit "${commit}" || re_die "commit must be 40 lowercase hex, got '${commit}'"
  mkdir -p "${root}"
  re_drop_locks "${root}"
  git -C "${root}" init -q
  if git -C "${root}" remote get-url origin >/dev/null 2>&1; then
    git -C "${root}" remote set-url origin "${RE_UPSTREAM}"
  else
    git -C "${root}" remote add origin "${RE_UPSTREAM}"
  fi
  git -C "${root}" fetch -q --depth 1 origin "${commit}"
  # A cached checkout's hooksPath runs vpython3 on checkout, before depot_tools is on PATH.
  git -C "${root}" -c core.hooksPath=/dev/null checkout -q -f --detach FETCH_HEAD
  if [ "$(git -C "${root}" rev-parse HEAD)" != "${commit}" ]; then
    re_die "checkout is not ${commit}"
  fi
}

# <lock> <commit|version>: the lock's one value for that key.
re_lock_value() {
  local value=""
  value="$(awk -v key="$2" '$1 == key { print $2 }' "$1")" || value=""
  if ! [[ "${value}" =~ ^[0-9A-Za-z.-]+$ ]]; then
    re_log "$1 names no single $2"
    return 1
  fi
  printf '%s\n' "${value}"
}

# <checkout>: the engine's content hash, the name the flutter tool asks for its archives by.
re_engine_hash() {
  local hash=""
  hash="$(bash "$1/bin/internal/content_aware_hash.sh")" || hash=""
  if ! re_valid_commit "${hash}"; then
    re_log "no engine content hash in $1"
    return 1
  fi
  printf '%s\n' "${hash}"
}

# <checkout>: the Dart revision its DEPS pins.
re_dart_revision() {
  local revision=""
  revision="$(sed -n "s/^ *'dart_revision': '\([^']*\)',\$/\1/p" "$1/DEPS")" || revision=""
  if ! re_valid_commit "${revision}"; then
    re_log "$1/DEPS pins no single Dart revision"
    return 1
  fi
  printf '%s\n' "${revision}"
}

# <checkout>: "<path on Google's host> <path in the store>" of each file the tool fetches and the engine build does not make in full.
re_hosted_files() {
  local root="$1" engine="" dart="" name path
  engine="$(re_engine_hash "${root}")" || return 1
  dart="$(re_dart_revision "${root}")" || return 1
  # Upstream turns wasm-opt off in an SDK the engine builds, and `flutter build web --wasm` runs it.
  printf '%s %s\n' "dart-archive/channels/dev/raw/hash/${dart}/sdk/dartsdk-linux-riscv64-release.zip" \
    "flutter_infra_release/flutter/${engine}/dart-sdk-linux-riscv64.zip"
  # Only an emsdk build puts CanvasKit in the web SDK.
  for name in engine_stamp.json sky_engine.zip flutter_gpu.zip flutter-web-sdk.zip; do
    path="flutter_infra_release/flutter/${engine}/${name}"
    printf '%s %s\n' "${path}" "${path}"
  done
  # Upstream keeps the whole path of these two in a version file.
  for name in material_fonts gradle_wrapper; do
    path=""
    read -r path < "${root}/bin/internal/${name}.version" || [ -n "${path}" ] || return 1
    path="${path%$'\r'}"
    printf '%s %s\n' "${path}" "${path}"
  done
}

# <lock> <path>: the sha256 the lock holds for that path; nothing when it has none.
re_locked_sha() { awk -v path="$2" '$2 == path { print $1 }' "$1"; }

# <checkout> <lock> <storage>: those files from Google's host, each checked against the lock.
re_publish_hosted() {
  local root="$1" lock="$2" storage="$3" files="" from to sha
  files="$(re_hosted_files "${root}")" || re_die "cannot name the hosted files of ${root}"
  while read -r from to; do
    sha="$(re_locked_sha "${lock}" "${from}")"
    if ! [[ "${sha}" =~ ^[0-9a-f]{64}$ ]]; then
      re_die "${lock} has no sha256 for ${from}; print a new lock with relock-riscv64-engine.sh"
    fi
    mkdir -p "$(dirname "${storage}/${to}")"
    download_verified_file "${RE_STORAGE}/${from}" "${sha}" "${storage}/${to}" || re_die "could not fetch ${from}"
  done <<< "${files}"
}

# <DEPS file>: the depot_tools commit DEPS pins; exactly one, or the pin is not trusted.
re_depot_tools_pin() {
  local deps="$1" hits=""
  if [ ! -r "${deps}" ]; then
    re_log "no DEPS file at ${deps}"
    return 1
  fi
  hits="$(grep -A1 -e "'engine/src/flutter/third_party/depot_tools':" "${deps}" \
    | grep -o -e "'@' + '[0-9a-f]\{40\}'" | grep -o -e '[0-9a-f]\{40\}')" || hits=""
  if [ "${#hits}" -ne 40 ] || ! re_valid_commit "${hits}"; then
    re_log "DEPS does not pin exactly one depot_tools commit"
    return 1
  fi
  printf '%s\n' "${hits}"
}

# <root> <work>: depot_tools at the DEPS pin; its self-update would move that pin, so it is off.
re_depot_tools() {
  local root="$1" work="$2" pin
  pin="$(re_depot_tools_pin "${root}/DEPS")" || re_die "no depot_tools pin in ${root}/DEPS"
  re_drop_locks "${work}/depot_tools"
  if ! re_has_commit "${work}/depot_tools/.git"; then
    rm -rf -- "${work:?}/depot_tools"
    git clone -q "${RE_DEPOT_TOOLS}" "${work}/depot_tools"
  fi
  git -C "${work}/depot_tools" checkout -q -f --detach "${pin}"
  if [ "$(git -C "${work}/depot_tools" rev-parse HEAD)" != "${pin}" ]; then
    re_die "depot_tools is not ${pin}"
  fi
  export DEPOT_TOOLS_UPDATE=0
  # About 1 GB of vpython environments, kept out of the layer.
  export VPYTHON_VIRTUALENV_ROOT="${work}/vpython-root"
  export PATH="${work}/depot_tools:${PATH}"
}

# <root>: the gclient spec with the upstream CI's variables, RBE and the Android and JDK downloads off.
re_gclient_spec() {
  cat > "$1/.gclient" <<'EOF'
solutions = [
  {
    "name": ".",
    "url": "https://github.com/flutter/flutter.git",
    "deps_file": "DEPS",
    "managed": False,
    "custom_deps": {},
    "custom_vars": {
      "download_android_deps": False,
      "download_jdk": False,
      "use_rbe": False,
    },
  },
]
EOF
}

# <dir> <log> <what> <cmd...>: runs cmd in dir with its output in log; on failure, the log's tail, then "<what> failed".
re_run_logged() {
  local dir="$1" log="$2" what="$3"
  shift 3
  if ! (cd "${dir}" && "$@") > "${log}" 2>&1; then
    tail -n 40 "${log}" >&2
    re_die "${what} failed"
  fi
}

# <flag:VAR>... -- <argv>: sets each VAR from its flag's value; an unknown flag dies.
re_parse_options() {
  local -a _rpo_specs=()
  while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
    _rpo_specs+=("$1")
    shift
  done
  if [ "$#" -gt 0 ]; then shift; fi
  local _rpo_spec _rpo_var
  while [ "$#" -gt 0 ]; do
    _rpo_var=""
    for _rpo_spec in "${_rpo_specs[@]}"; do
      if [ "$1" = "${_rpo_spec%%:*}" ]; then _rpo_var="${_rpo_spec#*:}"; fi
    done
    if [ -z "${_rpo_var}" ]; then re_die "unknown option $1"; fi
    printf -v "${_rpo_var}" '%s' "${2:-}"
    shift 2
  done
}

# <root> <jobs>: the gclient sync that fetches the toolchain, sysroot and ninja the pinned DEPS name.
re_gclient_sync() {
  local root="$1" jobs="$2"
  re_gclient_spec "${root}"
  re_drop_unborn_checkouts "${root}/engine" "${root}/third_party"
  re_run_logged "${root}" "${root}/gclient-sync.log" "gclient sync" gclient sync --no-history --break_repo_locks --jobs "${jobs}"
  if [ ! -x "${root}/third_party/ninja/ninja" ]; then
    re_die "gclient sync left no ninja binary"
  fi
}

# <config> <runtime-mode> <lto-flag>: upstream's gn arguments for one build, minus --rbe (a local build has no RBE).
re_gn_args() {
  case "$3" in
    --no-lto|--thin-lto) ;;
    *) return 1 ;;
  esac
  printf '%s\n' --target-dir "ci/$1" --runtime-mode "$2" --target-os=linux --linux-cpu=riscv64 \
    --enable-fontconfig --no-prebuilt-dart-sdk "$3"
}

# <config>: the ninja targets upstream builds for that config; each one feeds an archive re_publish copies.
re_ninja_targets() {
  case "$1" in
    linux_debug_riscv64)
      printf '%s\n' flutter/build/archives:artifacts flutter/tools/font_subset \
        flutter/shell/platform/linux:flutter_gtk flutter/impeller/toolkit/interop:sdk \
        flutter/build/archives:embedder flutter/build/archives:flutter_patched_sdk ;;
    linux_profile_riscv64) printf '%s\n' flutter/shell/platform/linux:flutter_gtk ;;
    linux_release_riscv64)
      printf '%s\n' flutter/shell/platform/linux:flutter_gtk flutter/build/archives:flutter_patched_sdk ;;
    *) re_log "unknown engine config '$1'"; return 1 ;;
  esac
}

# <BUILD.gn> <launcher>: upstream hard-codes "ccache " as the compile prefix; the launcher path replaces it, exactly once.
re_point_compile_prefix() {
  local gn="$1" launcher="$2" hits=0
  if ! [[ "${launcher}" =~ ^/[A-Za-z0-9._/-]+$ ]]; then
    re_log "compile cache launcher '${launcher}' is not a plain absolute path"
    return 1
  fi
  if [ ! -r "${gn}" ]; then
    re_log "no ${gn}"
    return 1
  fi
  hits="$(grep -c -F 'compiler_prefix = "ccache "' "${gn}")" || hits=0
  if [ "${hits}" -ne 1 ]; then
    re_log "expected one compiler_prefix = \"ccache \" in ${gn}, found ${hits}"
    return 1
  fi
  sed -i "s|compiler_prefix = \"ccache \"|compiler_prefix = \"${launcher} \"|" "${gn}"
  hits="$(grep -c -F "compiler_prefix = \"${launcher} \"" "${gn}")" || hits=0
  if [ "${hits}" -ne 1 ]; then
    re_log "the compile prefix did not land in ${gn}"
    return 1
  fi
}

# <root>: the compile cache the resolver picks for this build; returns 1 when the build stays uncached.
re_compile_cache() {
  local root="$1" launcher=""
  if ! declare -F compiler_cache_launcher >/dev/null; then
    re_die "compiler_cache_launcher is not loaded; the engine would build uncached"
  fi
  compiler_cache_launcher_env || return $?
  launcher="$(compiler_cache_launcher)" || re_die "sccache is unusable; the engine does not build uncached"
  case "${launcher}" in
    '') re_log "USE_SCCACHE is off; the engine builds uncached"; return 1 ;;
    /*)
      re_point_compile_prefix "${root}/engine/src/build/toolchain/linux/BUILD.gn" "${launcher}" || re_die "compile prefix was not pointed at ${launcher}"
      return 0 ;;
    *) re_die "unexpected compile cache launcher '${launcher}'" ;;
  esac
}

# <root> <config> <runtime-mode> <lto-flag> <jobs> [cached]: gn, then ninja on that config's targets; cached 1 adds gn's --ccache.
re_build() {
  local root="$1" config="$2" mode="$3" lto="$4" jobs="$5" cached="${6:-0}"
  local -a gn_args targets
  mapfile -t gn_args < <(re_gn_args "${config}" "${mode}" "${lto}")
  mapfile -t targets < <(re_ninja_targets "${config}")
  if [ "${#gn_args[@]}" -eq 0 ] || [ "${#targets[@]}" -eq 0 ]; then
    re_die "no gn arguments or targets for ${config}; ninja with none would build everything"
  fi
  if [ "${cached}" = 1 ]; then
    gn_args+=(--ccache)
  fi
  re_run_logged "${root}/engine/src" "${root}/gn-${config}.log" "gn for ${config}" python3 flutter/tools/gn "${gn_args[@]}"
  re_run_logged "${root}" "${root}/ninja-${config}.log" "ninja for ${config}" \
    "${root}/third_party/ninja/ninja" -C "${root}/engine/src/out/ci/${config}" -j "${jobs}" "${targets[@]}"
}

# <dir> <name>: the one file of that name under dir; none or several is a failed build.
re_find_one() {
  local hits=""
  hits="$(find "$1" -type f -name "$2")"
  if [ -z "${hits}" ]; then
    re_die "engine archive $2 not under $1"
  fi
  if [ "$(printf '%s\n' "${hits}" | grep -c -e '.')" -ne 1 ]; then
    re_die "engine archive $2 is ambiguous under $1"
  fi
  printf '%s\n' "${hits}"
}

# <from> <to>: one archive the flutter tool asks for; a missing one fails the build.
re_copy() {
  if [ ! -f "$1" ]; then
    re_die "engine archive missing: $1"
  fi
  mkdir -p "$(dirname "$2")"
  cp "$1" "$2"
}

# <root> <store>: copies each archive to the path the flutter tool requests it from under <store>.
re_publish() {
  local root="$1" store="$2" out patched product
  out="${root}/engine/src/out/ci"
  patched="$(re_find_one "${out}/linux_debug_riscv64/zip_archives" flutter_patched_sdk.zip)"
  product="$(re_find_one "${out}/linux_release_riscv64/zip_archives" flutter_patched_sdk_product.zip)"
  re_copy "${out}/linux_debug_riscv64/zip_archives/linux-riscv64/artifacts.zip" "${store}/linux-riscv64/artifacts.zip"
  re_copy "${out}/linux_debug_riscv64/zip_archives/linux-riscv64/font-subset.zip" "${store}/linux-riscv64/font-subset.zip"
  re_copy "${out}/linux_debug_riscv64/zip_archives/linux-riscv64/impeller_sdk.zip" "${store}/linux-riscv64/impeller_sdk.zip"
  re_copy "${out}/linux_debug_riscv64/zip_archives/linux-riscv64/linux-riscv64-embedder.zip" \
    "${store}/linux-riscv64/linux-riscv64-embedder.zip"
  re_copy "${out}/linux_debug_riscv64/zip_archives/linux-riscv64-debug/linux-riscv64-flutter-gtk.zip" \
    "${store}/linux-riscv64-debug/linux-riscv64-flutter-gtk.zip"
  re_copy "${out}/linux_profile_riscv64/zip_archives/linux-riscv64-profile/linux-riscv64-flutter-gtk.zip" \
    "${store}/linux-riscv64-profile/linux-riscv64-flutter-gtk.zip"
  re_copy "${out}/linux_release_riscv64/zip_archives/linux-riscv64-release/linux-riscv64-flutter-gtk.zip" \
    "${store}/linux-riscv64-release/linux-riscv64-flutter-gtk.zip"
  re_copy "${patched}" "${store}/flutter_patched_sdk.zip"
  re_copy "${product}" "${store}/flutter_patched_sdk_product.zip"
}

# <root> <sdk> <version>: the checkout's tracked files and its .git, tagged, since the tool reads its version from a tag alone.
re_install() {
  local root="$1" sdk="$2" version="$3" rc=0
  if [ -z "${sdk}" ] || [ "${sdk}" = "/" ]; then
    re_die "refusing to replace SDK dir '${sdk}'"
  fi
  rm -rf -- "${sdk}"
  mkdir -p "${sdk}"
  # Tracked files only: gclient leaves x86-64 tools in the same tree.
  git -C "${root}" ls-files -z -- . ':(exclude)engine' \
    | tar -C "${root}" -cf - .git --null --files-from=- | tar -C "${sdk}" -xf -
  if [ ! -x "${sdk}/bin/flutter" ]; then
    re_die "SDK at ${sdk} has no bin/flutter"
  fi
  # The engine's githooks need vpython3, which the image does not have; 5 means the key is not set.
  git -C "${sdk}" config --unset-all core.hooksPath || rc=$?
  if [ "${rc}" -ne 0 ] && [ "${rc}" -ne 5 ]; then
    re_die "could not clear core.hooksPath in ${sdk}"
  fi
  git -C "${sdk}" tag -f "${version}" HEAD > /dev/null
}

# <dir>: every ELF file under dir, .git left out.
re_elf_files() {
  python3 -I -c '
import os, sys
for top, dirs, files in os.walk(sys.argv[1]):
    dirs[:] = [d for d in dirs if d != ".git"]
    for name in files:
        path = os.path.join(top, name)
        if os.path.islink(path):
            continue
        with open(path, "rb") as f:
            if f.read(4) == b"\x7fELF":
                print(path)
' "$1"
}
