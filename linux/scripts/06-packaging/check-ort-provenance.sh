#!/usr/bin/env bash
# ORT census (G1, G6): every ORT binary under a root is chain bytes. See docs/cross-build-verification.md § E. ORT single source

# See docs/onnxruntime-single-source.md#the-guards for reference roots, manifest inputs and exemptions.

_ORT_CENSUS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Where the Linux chain builds ORT: ORT_SRC_DIR, the android clone, and the plugin QNN EP's fork source and ort_core under 36-build-qnn-plugin-ep.sh's QNNEP_WORK_DIR.
ort_census_chain_roots() {
  printf '%s\n' /opt/onnxruntime /opt/onnxruntime-android /tmp/onnxruntime-ep-qnn/seeds/onnxruntime-qnn /tmp/onnxruntime-ep-qnn/build/Release/_deps/ort_core-src
}

# The image components allowed to use ORT: name|file globs|G2 stamp. Anything else is UNREGISTERED.
ort_census_contract() {
  printf '%s\n' \
    'opencv|libopencv_dnn.so*,libopencv_gapi.so*,cv2*.so|/opt/opencv5/ort-provenance/opencv.json' \
    'gstreamer|libgstonnx.so*|/opt/gstreamer/ort-provenance/gstreamer.json' \
    'ffmpeg|libavfilter.so*|/opt/ffmpeg/ort-provenance/ffmpeg.json' \
    'genai|libonnxruntime-genai.so*,onnxruntime_genai*.so|/usr/local/lib/onnxruntime-genai/ort-provenance/genai.json' \
    'amdgpu-ep|libmigraphx-ep.so|/usr/local/lib/onnxruntime-ep-amdgpu/ort-provenance/amdgpu-ep.json' \
    'tensorrt-ep|libonnxruntime_ep_tensorrt.so|/usr/local/lib/onnxruntime-ep-tensorrt/ort-provenance/tensorrt-ep.json' \
    'openvino-ep|libonnxruntime_providers_openvino_plugin.so|/usr/local/lib/onnxruntime-ep-openvino/ort-provenance/openvino-ep.json' \
    'spacemit-ep|libonnxruntime_ep_spacemit.so|/usr/local/lib/onnxruntime-ep-spacemit/ort-provenance/spacemit-ep.json' \
    'playwright-firefox||foreign:/opt/ms-playwright/ort-foreign.sha256'
}

# A foreign: entry's manifest header must be what its pins say: docs/browser-private-ort.md
_ORT_CENSUS_PINS="${_ORT_CENSUS_PINS:-${_ORT_CENSUS_HERE}/../01-core/tool-pins.env}"
ort_census_foreign_want() {  # <name> <arch> : the manifest header its pins imply, empty where they imply none
  local key
  case "$1:$2" in
    playwright-firefox:amd64) key=X64 ;;
    playwright-firefox:arm64) key=ARM64 ;;
    *) return 0 ;;
  esac
  [ -f "${_ORT_CENSUS_PINS}" ] || return 0
  printf 'revision=%s zip=%s\n' "$(sed -n 's/^PLAYWRIGHT_FIREFOX_REVISION=//p' "${_ORT_CENSUS_PINS}")" \
    "$(sed -n "s/^PLAYWRIGHT_FIREFOX_LINUX_${key}_SHA256=//p" "${_ORT_CENSUS_PINS}")"
}

# The chain ORT of a Linux image, onnxruntime-ep-qnn included (the chain's build of Qualcomm's ORT fork, a root, not a consumer): docs/onnxruntime-single-source.md#a-plugin-ep-built-from-an-ort-fork-is-a-chain-root
_ORT_CENSUS_REFS="/usr/local/lib/onnxruntime-cpu /usr/local/lib/onnxruntime-gpu /usr/local/lib/onnxruntime-web /opt/android/onnxruntime /usr/local/lib/onnxruntime-ep-qnn"
_ORT_CENSUS_MANIFESTS="/usr/local/lib/onnxruntime-cpu/ort-provenance.sha256 /usr/local/lib/onnxruntime-gpu/ort-provenance.sha256 /usr/local/lib/onnxruntime-cpu/ort-provenance-free-threaded.sha256 /usr/local/lib/onnxruntime-gpu/ort-provenance-free-threaded.sha256"
_ORT_CENSUS_CORES="/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1 /usr/local/lib/onnxruntime-gpu/lib/libonnxruntime.so.1"
# Reviewed image exceptions, '<arch>:<path>:<reason>' (check_ort_census); one that stops matching fails.
_ORT_CENSUS_IMAGE_EXEMPT=()

# The probe arguments for a whole image (G1), one per line.
ort_census_image_args() {
  local d r c
  printf '%s\n' --image --root /
  for d in ${_ORT_CENSUS_REFS}; do printf '%s\n' --ref "${d}" --allow "${d}"; done
  for d in ${_ORT_CENSUS_MANIFESTS}; do printf '%s\n' --ref-manifest "${d}"; done
  for d in ${_ORT_CENSUS_CORES}; do printf '%s\n' --core "${d}"; done
  while IFS= read -r r; do printf '%s\n' --chain-root "${r}"; done < <(ort_census_chain_roots)
  while IFS= read -r c; do printf '%s\n' --contract "${c}"; done < <(ort_census_contract)
}

# STAMP arms itself with G2: stamps exist only once ort_assert_chain_only writes them.
ort_census_stamps_armed() {
  local g2="${_ORT_CENSUS_HERE}/../03-media/ort-provenance.sh"
  if [ -f "${g2}" ] && grep -q -e '^ort_assert_chain_only()' "${g2}"; then echo 1; else echo 0; fi
}

_ort_under() {  # <path> <prefix>... : 0 when path is a prefix or sits below one
  local p="$1" q
  shift
  for q in "$@"; do
    q="${q%/}"
    [ -n "${q}" ] || continue
    case "${p}" in "${q}" | "${q}"/* | "${q}"\\*) return 0 ;; esac
  done
  return 1
}

_ort_census_load() {  # <probe>: the tables every verdict consults
  declare -gA _ORTC_REF=() _ORTC_CORE=() _ORTC_ENTRY=() _ORTC_FPIN=() _ORTC_FNAME=() _ORTC_FMETA=() _ORTC_FSEEN=()
  _ORTC_CHAIN=()
  _ORTC_ALLOW=()
  _ORTC_DONE=0
  _ORTC_NBIN=0
  _ORTC_NOMANIFEST=""
  local kind a b c d e
  while IFS=$'\t' read -r kind a b c d e; do
    case "${kind}" in
      CHAIN) _ORTC_CHAIN+=("${a}") ;;
      ALLOW) _ORTC_ALLOW+=("${a}") ;;
      # 'm' = known only from a wheel manifest row, whose roots nobody has read yet (_ort_bin_verdict grades them).
      REF) if [ "${c}" = '?' ]; then _ORTC_REF["${a}"]="${_ORTC_REF[${a}]:-m}"; else _ORTC_REF["${a}"]=1; fi ;;
      CORE) _ORTC_CORE["${a}"]=1 ;;
      BIN) _ORTC_NBIN=$((_ORTC_NBIN + 1)) ;;
      USE) if [ -z "${_ORTC_REF[${e}]:-}" ]; then _ORTC_ENTRY["${b}"]=1; fi ;;
      NOMANIFEST) _ORTC_NOMANIFEST="${_ORTC_NOMANIFEST} ${a}" ;;
      FPIN) _ORTC_FPIN["${c}"]="${b}"; _ORTC_FNAME["${c}"]="${a}" ;;
      FMETA) _ORTC_FMETA["${a}"]="${b}" ;;
      PROBE_DONE) _ORTC_DONE=1 ;;
    esac
  done <<< "$1"
  return 0
}

_ort_bytes_verdict() {  # <path> <roots|-> [name|fp|def] : a non-chain ORT instance, by its build roots
  local path="$1" r foreign="" chain=0 relative=0 hint=""
  local -a roots=()
  [ "$2" = "-" ] || IFS='|' read -r -a roots <<< "$2"
  for r in ${roots[@]+"${roots[@]}"}; do
    if [ -z "${r}" ] || [ "${r}" = . ]; then relative=1
    elif _ort_under "${r}" "${_ORTC_CHAIN[@]}"; then chain=1
    else foreign="${foreign:+${foreign}, }${r}"; fi
  done
  case "${path}" in */site-packages/onnxruntime/capi/*) [ -z "${_ORTC_NOMANIFEST}" ] || hint=" (no chain wheel manifest at${_ORTC_NOMANIFEST})" ;; esac
  if [ -n "${foreign}" ]; then printf 'FOREIGN\t%s\tbuilt under %s, not the chain (%s)\n' "${path}" "${foreign}" "${_ORTC_CHAIN[*]}"
  elif [ "${chain}" = 1 ]; then printf 'STALE\t%s\ta chain-rooted build whose bytes match no file of this chain ORT%s\n' "${path}" "${hint}"
  elif [ "${relative}" = 1 ]; then printf 'FOREIGN\t%s\tbuilt with relative (remapped) source paths, which the chain never does\n' "${path}"
  elif [ "${3:-}" = def ]; then printf 'UNPROVEN\t%s\tan ORT under another name (it defines OrtGetApiBase) with no source fingerprint that matches no chain file\n' "${path}"
  else printf 'UNPROVEN\t%s\tan ORT-named binary with no source fingerprint that matches no chain file%s\n' "${path}" "${hint}"; fi
}

_ort_roots_chain() {  # <roots|-> : 0 when there is no fingerprint or one root sits under a chain root
  local rest="$1|" one
  [ "$1" != "-" ] || return 0
  while [ -n "${rest}" ]; do
    one="${rest%%|*}"
    rest="${rest#*|}"
    if [ -n "${one}" ] && _ort_under "${one}" "${_ORTC_CHAIN[@]}"; then return 0; fi
  done
  return 1
}

# A registered browser-private ORT, or its user, holds only at the bytes its manifest pins.
_ort_foreign_verdict() {  # <path> <sha>
  _ORTC_FSEEN["$1"]=1
  [ "$2" = "${_ORTC_FPIN[$1]}" ] && return 0
  printf "FOREIGN\t%s\t%s's browser-private ORT changed: sha %s, its manifest pins %s from the verified download\n" \
    "$1" "${_ORTC_FNAME[$1]}" "$2" "${_ORTC_FPIN[$1]}"
}

_ort_foreign_rows() {  # <arch> : a pinned path the scan never met, and a manifest the pins did not write
  local p n want
  local -A names=()
  for p in "${!_ORTC_FPIN[@]}"; do
    names["${_ORTC_FNAME[${p}]}"]=1
    [ -n "${_ORTC_FSEEN[${p}]:-}" ] || printf "FOREIGN-STALE\t%s\tpinned as %s's browser-private ORT, but the scan found no ORT binary or user there\n" "${p}" "${_ORTC_FNAME[${p}]}"
  done
  for n in "${!names[@]}"; do
    want="$(ort_census_foreign_want "${n}" "$1")"
    [ -z "${want}" ] || [ "${_ORTC_FMETA[${n}]:-}" = "${want}" ] || \
      printf "FOREIGN\t%s\tits manifest was written for '%s', but the pins say '%s'\n" "${n}" "${_ORTC_FMETA[${n}]:-}" "${want}"
  done
  return 0
}

_ort_bin_verdict() {  # <sha> <path> <roots> [name|fp|def]
  if [ -n "${_ORTC_FPIN[$2]:-}" ]; then
    _ort_foreign_verdict "$2" "$1"
    return 0
  fi
  if [ -z "${_ORTC_REF[$1]:-}" ]; then
    _ort_bytes_verdict "$2" "$3" "${4:-}"
    return 0
  fi
  # Check (a) for a manifest-only sha: the reference's own bytes, read here, must name a chain root.
  if [ "${_ORTC_REF[$1]}" = m ] && ! _ort_roots_chain "$3"; then
    printf 'FOREIGN\t%s\tits sha is a chain wheel manifest row, but it was built under %s\n' "$2" "${3//|/, }"
    return 0
  fi
  [ "${#_ORTC_ALLOW[@]}" -gt 0 ] || return 0
  case "$2" in
    */site-packages/onnxruntime/capi/* | */dist-packages/onnxruntime/capi/*) return 0 ;;
    # stage_chain_ort_wheels byte-checks every wheel in this store; a non-wheel ORT here still fails.
    /opt/onnxruntime-wheels/*.whl!*) return 0 ;;
    # repair-wheels.sh --free-threaded proves every twin in this store against the free-threaded manifest.
    /opt/wheels-free-threaded/onnxruntime*.whl!*) return 0 ;;
  esac
  _ort_under "${2%%!*}" "${_ORTC_ALLOW[@]}" || printf 'ELSEWHERE\t%s\ta chain ORT copy outside the chain prefixes and */site-packages/onnxruntime/capi\n' "$2"
  return 0
}

_ort_ref_verdict() {  # <label> <roots|-|?> : the reference itself must carry a chain root ('?' is graded per BIN)
  if [ "$2" != '?' ] && ! _ort_roots_chain "$2"; then
    printf 'FOREIGN\t%s\tthe chain reference itself was built under %s\n' "$1" "${2//|/, }"
  fi
  return 0
}

_ort_res_verdict() {  # <importer> <soname> <hit|-> <sha|->
  if [ -n "${_ORTC_FPIN[$3]:-}" ]; then
    printf "LINKED\t%s\t%s resolves to %s's browser-private ORT %s, which nothing may link against\n" "$1" "$2" "${_ORTC_FNAME[$3]}" "$3"
  elif [ "$3" = "-" ]; then
    printf 'UNRESOLVED\t%s\tno %s on its ld.so search path\n' "$1" "$2"
  elif [ -z "${_ORTC_REF[$4]:-}" ]; then
    printf 'UNRESOLVED\t%s\t%s resolves to %s, which is not the chain ORT\n' "$1" "$2" "$3"
  fi
  return 0
}

_ort_dist_verdict() {  # <site> <owners,|->
  local -a owners=()
  [ "$2" = "-" ] || IFS=',' read -r -a owners <<< "$2"
  if [ "${#owners[@]}" -gt 1 ]; then printf 'DIST\t%s\tthe onnxruntime import package is owned by %s\n' "$1" "${2//,/, }"; fi
  return 0
}

_ort_stamp_verdict() {  # <entry> <path> <consumer|MISSING> <shas,|->
  local s
  local -a shas=()
  [ -n "${_ORTC_ENTRY[$1]:-}" ] || return 0
  [ "$4" = "-" ] || IFS=',' read -r -a shas <<< "$4"
  if [ "$3" = "$1" ]; then
    for s in ${shas[@]+"${shas[@]}"}; do [ -z "${_ORTC_CORE[${s}]:-}" ] || return 0; done
  fi
  printf "STAMP\t%s\tmissing, or not naming this image's chain core lib\n" "$2"
}

_ort_use_verdict() {  # <user> <entry|-> <abi> <needed> <sha>
  if [ -n "${_ORTC_FPIN[$1]:-}" ]; then
    _ort_foreign_verdict "$1" "$5"
  elif [ "$2" = "-" ] && [ -z "${_ORTC_REF[$5]:-}" ]; then
    printf 'UNREGISTERED\t%s\tuses the ORT ABI (%s) but no ort_census_contract entry covers it\n' "$1" "$3,$4"
  fi
  return 0
}

_ort_census_findings() {  # <probe> <stamps armed 0|1> <arch>
  local kind a b c d e
  _ort_census_load "$1"
  [ "${_ORTC_DONE}" = 1 ] || printf 'NONE\t-\tthe probe did not complete (no PROBE_DONE)\n'
  [ "${#_ORTC_REF[@]}" -gt 0 ] || printf 'NONE\t-\tno chain ORT reference was found, so nothing can be proven\n'
  [ "${_ORTC_NBIN}" -gt 0 ] || printf 'NONE\t-\tthe scan found no ORT binary at all: a vacuous pass, not a clean tree\n'
  while IFS=$'\t' read -r kind a b c d e; do
    case "${kind}" in
      REF) _ort_ref_verdict "${b}" "${c}" ;;
      BIN) _ort_bin_verdict "${a}" "${b}" "${c}" "${d}" ;;
      UNREAD) printf 'UNPROVEN\t%s\tunreadable: %s\n' "${a}" "${b}" ;;
      USE) _ort_use_verdict "${a}" "${b}" "${c}" "${d}" "${e}" ;;
      RES) _ort_res_verdict "${a}" "${b}" "${c}" "${d}" ;;
      DIST) _ort_dist_verdict "${a}" "${b}" ;;
      STAMP) if [ "$2" = 1 ]; then _ort_stamp_verdict "${a}" "${b}" "${c}" "${d}"; fi ;;
    esac
  done <<< "$1"
  _ort_foreign_rows "$3"
}

# '<arch>:<path>:<reason>' waives every finding on that path; an entry that waives nothing fails.
_ort_census_exempt() {  # <findings> <arch> <exemption>...
  local lines="$1" arch="$2" e e_arch rest e_path verb path detail
  local -A waived=() seen=()
  shift 2
  while IFS=$'\t' read -r verb path detail; do
    if [ -n "${verb}" ]; then seen["${path}"]=1; fi
  done <<< "${lines}"
  for e in "$@"; do
    case "${e}" in *:*:*) ;; *) printf 'EXEMPT-STALE\t%s\tmalformed; expected <arch>:<path>:<reason>\n' "${e}"; continue ;; esac
    e_arch="${e%%:*}"
    rest="${e#*:}"
    e_path="${rest%:*}"
    [ "${e_arch}" = '*' ] || [ "${e_arch}" = "${arch}" ] || continue
    if [ -n "${seen[${e_path}]:-}" ]; then waived["${e_path}"]="${rest##*:}"
    else printf "EXEMPT-STALE\t%s\tthe exemption '%s' matches no finding any more: delete it\n" "${e_path}" "${rest##*:}"; fi
  done
  while IFS=$'\t' read -r verb path detail; do
    [ -n "${verb}" ] || continue
    if [ -n "${waived[${path}]:-}" ]; then printf 'EXEMPT\t%s\t%s [exempt: %s]\n' "${path}" "${detail}" "${waived[${path}]}"
    else printf '%s\t%s\t%s\n' "${verb}" "${path}" "${detail}"; fi
  done <<< "${lines}"
  return 0
}

# Pure: probe, stamps-armed flag, arch, exemptions in; one TAB line per finding out, all fatal but EXEMPT.
ort_census_verdicts() {
  local probe="${1//$'\r'/}" armed="${2:-0}" arch="${3:-}"
  if [ "$#" -ge 3 ]; then shift 3; else shift "$#"; fi
  _ort_census_exempt "$(_ort_census_findings "${probe}" "${armed}" "${arch}")" "${arch}" "$@"
}

# Host form of a directory for the python probe (Git Bash hands it a Windows path).
_ort_host_dir() {
  (cd "$1" && { pwd -W 2>/dev/null || pwd; })
}

_ort_host_arch() {
  case "$(uname -m)" in x86_64) echo amd64 ;; aarch64) echo arm64 ;; *) uname -m ;; esac
}

_ort_census_usage() {
  printf '%s\n' \
    'Usage: check-ort-provenance.sh [--reference DIR]... [--manifest FILE]... [--exempt ARCH:PATH:WHY]... [--library-path DIR[:DIR...]] BUNDLE' \
    '       check-ort-provenance.sh --image [--exempt ARCH:PATH:WHY]...' \
    'Defaults: the reference is the chain ORT of the image this runs in; --library-path names bundle-relative directories.'
}

# A bundle launcher's library path in the probe's terms: paths below --root, never host paths. See docs/cross-build-verification.md#e-ort-single-source
_ort_census_library_path() {  # <bundle> <DIR[:DIR...]> : /DIR[:/DIR...], or 2 with the reason
  local base rest="$2:" entry inside out=""
  base="$(CDPATH='' cd -- "$1" && pwd -P)" || { echo "check-ort-provenance: cannot enter the bundle $1" >&2; return 2; }
  case ":${rest}" in
    *::* | *$'\n'*) echo "check-ort-provenance: --library-path needs DIR[:DIR...] with no empty entry, not '$2'" >&2; return 2 ;;
  esac
  while [ -n "${rest}" ]; do
    entry="${rest%%:*}"
    rest="${rest#*:}"
    case "/${entry}/" in
      //*) echo "check-ort-provenance: --library-path entry '${entry}' is absolute; name it relative to the bundle root" >&2; return 2 ;;
      */../*) echo "check-ort-provenance: --library-path entry '${entry}' leaves the bundle" >&2; return 2 ;;
    esac
    inside="$(CDPATH='' cd -- "$1/${entry}" 2>/dev/null && pwd -P)" || inside=""
    # The physical directory: a link out of the bundle is a path the package does not carry.
    case "${inside}/" in
      "${base}"/*) inside="${inside#"${base}"}" ;;
      *) echo "check-ort-provenance: --library-path entry '${entry}' is no directory inside $1" >&2; return 2 ;;
    esac
    out+=":${inside:-/}"
  done
  printf '%s\n' "${out#:}"
}

# <array name> <bundle> [DIR[:DIR...]]: the closure walker and bundle-loader.sh read a launcher path as the census does.
ort_bundle_library_dirs() {
  local -n _ort_dirs="$1"
  local _ort_path
  _ort_dirs=()
  [ -n "${3:-}" ] || return 0
  _ort_path="$(_ort_census_library_path "$2" "$3")" || return 2
  IFS=':' read -r -a _ort_dirs <<< "${_ort_path}"
}

# The probe arguments for one bundle (G6): its root, and by default the chain ORT of the image this runs in.
_ort_census_tree_args() {  # <root> <refs, one per line> <manifests, one per line> [library path, as _ort_census_library_path prints it]
  local d refs="$2" manifests="$3"
  if [ -z "${refs}" ]; then
    # ORT Web keeps its builds at its root, not in lib/; a bundle that stages them, as a served web app does, matches them there.
    for d in ${_ORT_CENSUS_REFS}; do
      if [ -d "${d}/lib" ]; then refs+="${d}/lib"$'\n'; elif [ -d "${d}" ]; then refs+="${d}"$'\n'; fi
    done
    for d in ${_ORT_CENSUS_MANIFESTS}; do [ ! -f "${d}" ] || manifests+="${d}"$'\n'; done
  fi
  printf '%s\n' --root "$(_ort_host_dir "$1")" --ref-root /
  while IFS= read -r d; do [ -z "${d}" ] || printf '%s\n' --ref "$(_ort_host_dir "${d}")"; done <<< "${refs}"
  while IFS= read -r d; do
    [ -z "${d}" ] || printf '%s\n' --ref-manifest "$(_ort_host_dir "$(dirname "${d}")")/$(basename "${d}")"
  done <<< "${manifests}"
  while IFS= read -r d; do printf '%s\n' --chain-root "${d}"; done < <(ort_census_chain_roots)
  if [ -n "${4:-}" ]; then printf '%s\n' --ld-library-path "$4"; fi
}

_ort_census_run() {  # <label> <stamps armed> <probe args, one per line> <loader args, one per line> <exemption>...
  local label="$1" armed="$2" probe py verb path detail bad=0
  local -a args=()
  mapfile -t args <<< "$3${4:+$'\n'}$4"
  shift 4
  py="$(command -v python3 || command -v python)"
  probe="$(MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "${py}" "$(_ort_host_dir "${_ORT_CENSUS_HERE}")/ort_census_probe.py" \
    "${args[@]}")" || true
  while IFS=$'\t' read -r verb path detail; do
    [ -n "${verb}" ] || continue
    printf '  %-12s %s -- %s\n' "${verb}" "${path}" "${detail}"
    [ "${verb}" = EXEMPT ] || bad=$((bad + 1))
  done < <(ort_census_verdicts "${probe}" "${armed}" "$(_ort_host_arch)" "$@")
  if [ "${bad}" -gt 0 ]; then echo "ORT census FAILED: ${bad} finding(s) in ${label}" >&2; return 1; fi
  echo "ORT census PASS: every ONNX Runtime binary in ${label} is the chain build"
}

# G6 over one bundle; a stated launcher library path is taken on trust, the launcher itself is not read.
_ort_census_bundle() {  # <root> <refs> <manifests> <library path stated 0|1> <library path> <exemption>...
  local root="$1" refs="$2" manifests="$3" libset="$4" libpath="$5" loader_args="$6" label="$1" probe_path=""
  shift 6
  if [ "${libset}" = 1 ]; then
    probe_path="$(_ort_census_library_path "${root}" "${libpath}")" || return 2
    label+=" (library path ${libpath})"
  fi
  _ort_census_run "${label}" 0 "$(_ort_census_tree_args "${root}" "${refs}" "${manifests}" "${probe_path}")" "${loader_args}" "$@"
}

# G6 over one bundle; --image runs G1 over the system this runs in (what check_ort_census does in-image).
ort_census_main() {
  local root="" image=0 refs="" manifests="" libpath="" libset=0 loader_args=""
  local -a exempt=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --image) image=1; shift ;;
      --ld-library-path) loader_args=$'--ld-library-path\n'"${2?--ld-library-path needs a bundle-relative loader path}"; shift 2 ;;
      --reference) refs+="${2:?--reference needs a directory}"$'\n'; shift 2 ;;
      --manifest) manifests+="${2:?--manifest needs a file}"$'\n'; shift 2 ;;
      --library-path) libpath="${2-}"; libset=1; shift "$(($# > 1 ? 2 : 1))" ;;
      --exempt) exempt+=("${2:?--exempt needs ARCH:PATH:WHY}"); shift 2 ;;
      -h | --help) _ort_census_usage; return 0 ;;
      -*) echo "check-ort-provenance: unknown option $1" >&2; return 2 ;;
      *) root="$1"; shift ;;
    esac
  done
  if [ "${image}" = 1 ]; then
    if [ "${libset}" = 1 ]; then
      echo "check-ort-provenance: --library-path describes a bundle's launcher; --image reads the system's own LD_LIBRARY_PATH" >&2
      return 2
    fi
    _ort_census_run / "$(ort_census_stamps_armed)" "$(ort_census_image_args)" "${loader_args}" \
      ${_ORT_CENSUS_IMAGE_EXEMPT[@]+"${_ORT_CENSUS_IMAGE_EXEMPT[@]}"} ${exempt[@]+"${exempt[@]}"}
  elif [ -n "${root}" ] && [ -d "${root}" ]; then
    _ort_census_bundle "${root}" "${refs}" "${manifests}" "${libset}" "${libpath}" "${loader_args}" ${exempt[@]+"${exempt[@]}"}
  else
    _ort_census_usage >&2
    return 2
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  ort_census_main "$@"
fi
