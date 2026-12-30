#!/usr/bin/env bash
# Keep consumer failure symptoms together so diagnostics name the broken consumer workflow.

# Calls stay unconditional so strict lookup/printf failures retain their original shell behavior.
_consumer_collect_required_facts() {
  local _ccrf_probe="$1"
  local -n _ccrf_verdict="$2"
  local _ccrf_row="$3" _ccrf_message="$4" _ccrf_destination _ccrf_kind _ccrf_key _ccrf_value _ccrf_policy _ccrf_missing=0
  shift 4
  _ccrf_verdict="continue"
  while [ "$#" -gt 0 ]; do
    _ccrf_destination="$1"; _ccrf_kind="$2"; _ccrf_key="$3"; _ccrf_policy="$4"
    shift 4
    _ccrf_value="$(_consumer_contract_fact "${_ccrf_probe}" "${_ccrf_kind}" "${_ccrf_key}")"
    printf -v "${_ccrf_destination}" '%s' "${_ccrf_value}"
    if [ "${_ccrf_policy}" = required ] && [ -z "${_ccrf_value}" ]; then _ccrf_missing=1; fi
  done
  if [ "${_ccrf_missing}" = 1 ]; then
    printf 'NOFACT %s %s' "${_ccrf_row}" "${_ccrf_message}"
    _ccrf_verdict=$?
  fi
  return 0
}

_consumer_contract_symptom() {
  local -A symptoms=(
    [ccache-dir]='the cache lands in the consumer checkout and flatpak-builder aborts: "Can'"'"'t initialize ccache use: Failed to set permissions of .../ccache.conf: Operation not permitted"'
    [sccache-dir]='the cache lands in the consumer checkout and flatpak-builder aborts: "Can'"'"'t initialize ccache use: Failed to set permissions of .../ccache.conf: Operation not permitted"'
    [rustup-tmp]='rustup dies with "could not create temp file ...: Permission denied (os error 13)" and Corrosion / cargokit / flutter_rust_bridge_codegen cannot run; redirecting the var does not help, the toolchains live there'
    [cargo-home]='every consumer has to pass -e CARGO_HOME=... to work around it'
    [android-home]='"flutter build apk" stops with "[!] No Android SDK found"; under CodeQL database create that surfaces three steps later as "bundle source directory not found"'
    [jdk]='Gradle stops the Android lane with "ERROR: JAVA_HOME is not set and no '"'"'java'"'"' command could be found in your PATH", and flutter doctor reports "No Java Development Kit (JDK) found" -- the SDK COPY leaves the source stage'"'"'s JDK behind in /usr/lib/jvm'
    [appimagetool]='appimagetool is an AppImage: it reads /proc/self/exe for its own squashfs offset, so a mode that is executable but not READABLE gives "Cannot open /proc/self/exe: Permission denied" and no .AppImage is produced'
    [dart-tool]='"flutter pub get" fails with "Cannot open file ... package_config.json (OS Error: Permission denied, errno = 13)"'
    [flutter-owner]='a root-owned path in a read-only overlay layer a consumer can neither chown, empty nor rename -- the only workaround is mounting a tmpfs over it'
    [flatpak-runtimes]='flatpak list --runtime returns 0 refs, so every run re-downloads seven org.freedesktop refs (~1.9 GB) -- the single largest download in a consumer build'
    [appimage-runtime]='appimagetool refetches runtime-<arch> from the type2-runtime continuous release on every build, so packaging hangs on GitHub being reachable'
    [web-lane-tools]='flutter_rust_bridge_codegen build-web cargo-installs wasm-pack (258 crates) and itself (174) from source in every run'
    [ort-crate-env]='an ort-sys build (OxidANT'"'"'s onnxruntime feature) statically links pyke'"'"'s ORT 1.28.0 from pyke'"'"'s CDN instead of the chain ORT, and ort load-dynamic opens whichever libonnxruntime.so the loader finds first'
    [chrome]='flutter doctor reports "Cannot find Chrome executable at google-chrome" and "flutter test --platform chrome" has no browser, so the web lane tests nothing in one'
    [android-emulator]='an Android lane has no device to install on: adb reports "no devices/emulators found" and every on-device test is skipped'
    [cargo-qa-tools]='every OxidANT security and coverage step cargo-installs cargo-audit, cargo-deny and cargo-tarpaulin from crates.io first, minutes of compiles per run, and its weekly rust-mutants.yml runs nothing'
    [free-threaded-python]='every X.Yt leg has uv download a free-threaded CPython first, its patch version unpinned'
    [lint-tools]='OrchestrANT'"'"'s coding bench reports "[shellcheck SKIPPED: not on PATH]" and "[hadolint SKIPPED: not on PATH]" on every row, so no bash or Dockerfile answer is linted, an offline secret scan downloads gitleaks and fails, and the CMake format gate installs gersemi in every run'
    [uv-cache-seed]='the riscv64 Python lane'"'"'s uv sync of the test extra builds numpy, matplotlib, contourpy, pillow, psutil and pyyaml under QEMU: 108 min of a 6 h job'
    [gtk4-dev]='OxidANT'"'"'s GTK GUI stops in a gtk4-rs -sys build script ("The system library `graphene-gobject-1.0` required by crate `graphene-sys` was not found" on amd64, `gtk4` elsewhere), and uid 1001 cannot apt-get the dev package'
    [gnu-time]='a peak-RSS measurement stops at "/usr/bin/time: No such file or directory" and needs a Python getrusage(RUSAGE_CHILDREN) wrapper instead, as BeschleunigerBallett'"'"'s module-build measurement did'
    [auditwheel]='the packaging driver warns "no auditwheel on PATH" and ships a linux_x86_64 wheel unrepaired, its host libraries ungrafted'
    [woff2]='fontTools stops at "No module named brotli" when it writes WOFF2, so a Flutter web build ships the emoji font'"'"'s chunks whole, about 740 KB on a page with a few emoji'
    [rust-codegen]='flutter_rust_bridge_codegen generate cargo-installs cargo-expand from crates.io, and a cxx build compiles cxxbridge-cmd through Corrosion, or fails offline'
    [wasm-bindgen]='every browser lane compiles wasm-bindgen-cli from crates.io first, 83 s per run in AccelerANTgine, or fails offline'
    [emscripten]='a WebAssembly build of C++ code downloads emsdk first, 356 MB and unpinned, or stops at "emcc: not found" offline'
    [vulkan-dev]='a Vulkan consumer build stops at "fatal error: vulkan/vulkan.h: No such file or directory" or "Package vulkan was not found", and uid 1001 cannot apt-get libvulkan-dev'
    [slangc]='the Vulkan SDK'"'"'s slangc emits Texture2D t[64] as array<texture_2d<f32>, 64>, which WGSL forbids, and refuses NonUniformResourceIndex'
    [googletest]='a gtest configure fetches googletest-1.18.0.tar.gz from GitHub'"'"'s release assets, and three Windows jobs failed on it with HTTP 618'
    [playwright]='flutter_capture_console_errors.py stops at "No module named playwright", so the web lanes run no console capture and no Firefox suite'
    [appimage-inspect]='an AppImage is inspected by running it with --appimage-extract, which executes the candidate'
    [libsecret]='Flet'"'"'s stock Linux client stops at start with "libsecret-1.so.0: cannot open shared object file"'
    [make-cc]='a Makefile that uses make'"'"'s own compile rule stops with "amd64: linker input file not found": make puts the environment'"'"'s TARGET_ARCH into it'
    [mingw]='OxidANT'"'"'s clippy-windows.sh apt-installs mingw and adds the target as root, which the uid-1001 lane container cannot'
    [esp32]='OmniAccelerANT'"'"'s firmware build bootstraps espup'"'"'s Xtensa toolchain and espflash into a volume, and its ESP32-S3-EYE app builds in a separate espressif/idf image'
    [flet-build]='flet build apk pip-installs flet-cli into a read-only venv and fetches Flutter, a JDK and CPython for Android at build time'
    [flet-client]='flet_desktop downloads Flet'"'"'s stock client, built on Flet'"'"'s own Flutter with all its extensions, and flet-web serves the client in its wheel'
  )
  printf '%s' "${symptoms[${1:-_unknown}]:-no symptom recorded for this row}"
}

_consumer_versioned_verdict() {
  local row="$1" probe="$2" arch="$3" line _sc _hl _cm
  case "${row}" in
        chrome)        line="$(_consumer_chrome_verdict "${row}" "${probe}" "$(_rt_versions_env_pin CHROME_FOR_TESTING_VERSION)")" ;;
        android-emulator)
                       line="$(_consumer_emulator_verdict "${row}" "${probe}" "$(_rt_versions_env_pin ANDROID_EMULATOR_VERSION)" \
                                 "android-$(_rt_versions_env_pin ANDROID_EMULATOR_API);google_apis;x86_64;r$(_rt_versions_env_pin ANDROID_EMULATOR_SYSIMG_REVISION)")" ;;
        cargo-qa-tools)
                       # cargo-mutants publishes an x86_64 binary only, so an arm64 image must report none.
                       _cm="$(_rt_versions_env_pin CARGO_MUTANTS_VERSION)"
                       [ "${arch}" = amd64 ] || _cm=''
                       line="$(_consumer_cargo_qa_verdict "${row}" "${probe}" \
                                 "cargo-audit=$(_rt_versions_env_pin CARGO_AUDIT_VERSION) cargo-deny=$(_rt_versions_env_pin CARGO_DENY_VERSION) cargo-tarpaulin=$(_rt_versions_env_pin CARGO_TARPAULIN_VERSION) cargo-mutants=${_cm}")" ;;
        free-threaded-python)
                       line="$(_consumer_free_threaded_verdict "${row}" "${probe}" "$(_rt_versions_env_pin PYTHON_VERSION)")" ;;
        lint-tools)    _sc="$(_rt_tool_pin SHELLCHECK_VERSION)"; _hl="$(_rt_tool_pin HADOLINT_VERSION)"; _gl="$(_rt_tool_pin GITLEAKS_VERSION)"
                       _gm="$(_rt_gersemi_pin)"
                       # hadolint, gitleaks and gersemi publish no riscv64 build, so a riscv64 image must report none of them.
                       [ "${arch}" != riscv64 ] || { _hl=''; _gl=''; _gm=''; }
                       line="$(_consumer_lint_tools_verdict "${row}" "${probe}" "shellcheck=${_sc#v} hadolint=${_hl#v} gitleaks=${_gl#v} gersemi=${_gm}")" ;;
        uv-cache-seed) line="$(_consumer_uv_seed_verdict "${row}" "${probe}" "${arch}")" ;;
        gtk4-dev)      line="$(_consumer_gtk4_verdict "${row}" "${probe}")" ;;
  esac
  printf '%s' "${line}"
}

_consumer_require_fact() {
  local probe="$1" row="$2" fact="$3" absent="$4"
  case "$(_consumer_contract_fact "${probe}" FACT "${fact}")" in
    yes) return 0 ;;
    no) printf 'BAD %s %s' "${row}" "${absent}" ;;
    *) printf 'NOFACT %s no FACT %s line' "${row}" "${fact}" ;;
  esac
  return 1
}

_consumer_version_matches() {
  local row="$1" have="$2" want="$3" subject="$4" empty_have="$5" empty_want="${6:-}"
  [ "${have}" != "${want}" ] || return 0
  printf 'BAD %s %s %s, the pin is %s' "${row}" "${subject}" "${have:-${empty_have}}" "${want:-${empty_want}}"
  return 1
}

_consumer_required_facts_continue() {
  case "$1" in continue) return 0 ;; *) return 1 ;; esac
}

# Outside /workspace, the consumer's bind-mounted checkout, and writable by the image user.
_consumer_dir_verdict() {
  local row="$1" val="$2" write="$3"
  case "${write}" in
    yes|no) ;;
    *) printf 'NOFACT %s no WRITE line\n' "${row}"; return 0 ;;
  esac
  case "${val}" in
    "")          printf 'BAD %s the variable is unset, so the consumer inherits no location at all\n' "${row}" ;;
    /workspace*) printf 'BAD %s points into the bind-mounted checkout: %s\n' "${row}" "${val}" ;;
    *)           if [ "${write}" = yes ]; then
                   printf 'OK %s %s\n' "${row}" "${val}"
                 else
                   printf 'BAD %s not writable by the image user: %s\n' "${row}" "${val}"
                 fi ;;
  esac
}

# An exemption re-proves itself from the row's own fact; a missing fact is NOFACT, never a grant.
_consumer_exempt_verdict() {
  case "$3" in
    yes|[1-9]*) printf 'STALE %s FACT %s says it IS present on %s -- delete the %s:%s arm from _consumer_contract_exempt' "$1" "$4" "$2" "$2" "$1" ;;
    no|0) printf 'EXEMPT %s' "$1" ;;
    *)   printf 'NOFACT %s no FACT %s, so the exemption cannot be re-checked' "$1" "$4" ;;
  esac
}

# Executable-but-unreadable runs for root only; the probe answers as the shipped image user.
_consumer_tool_verdict() {
  _consumer_tooling_verdict tool "$@"
}

_consumer_jdk_verdict() {
  _consumer_tooling_verdict jdk "$@"
}

_consumer_tooling_verdict() {
  local kind="$1" row="$2" probe="$3" missing required_verdict
  local path readable home onpath javac
  local -a facts=()
  case "${kind}" in
    tool)
      missing='no FACT appimagetool-readable line'
      facts=(path ENV appimagetool optional readable FACT appimagetool-readable required) ;;
    jdk)
      missing='no FACT java-on-path / FACT javac line'
      facts=(home ENV java-home optional onpath FACT java-on-path required javac FACT javac required) ;;
  esac
  _consumer_collect_required_facts "${probe}" required_verdict "${row}" "${missing}" "${facts[@]}"
  _consumer_required_facts_continue "${required_verdict}" || return "${required_verdict}"
  case "${kind}" in
    tool)
      if [ -z "${path}" ]; then
        printf 'BAD %s appimagetool is not on PATH at all' "${row}"
      elif [ "${readable}" != yes ]; then
        printf 'BAD %s %s is not readable by the image user' "${row}" "${path}"
      else
        printf 'OK %s %s readable' "${row}" "${path}"
      fi ;;
    jdk)
      if [ "${onpath}" != yes ]; then
        printf 'BAD %s no java on PATH' "${row}"
      elif [ -z "${home}" ]; then
        printf 'BAD %s java runs but JAVA_HOME is unset, which is what Gradle reads' "${row}"
      elif [ "${javac}" != yes ]; then
        printf 'BAD %s JAVA_HOME=%s has no bin/javac -- a JRE cannot compile' "${row}" "${home}"
      else
        printf 'OK %s java + JAVA_HOME=%s with javac' "${row}" "${home}"
      fi ;;
  esac
}

_consumer_android_verdict() {
  local row="$1" val root dir onpath off required_verdict
  # CON342: an image with no /opt/android ships no Android payload, and the probe reports that as payload-off too.
  _consumer_collect_required_facts "$2" required_verdict "${row}" 'no FACT android-payload-off line' \
    off FACT android-payload-off required
  _consumer_required_facts_continue "${required_verdict}" || return 0
  _consumer_collect_required_facts "$2" required_verdict "${row}" '' \
    val ENV android-home optional root ENV android-sdk-root optional
  if [ "${off}" = yes ]; then
    # An empty /opt/android-sdk behind ANDROID_HOME is the same "No Android SDK found", one probe later.
    if [ -n "${val}" ] || [ -n "${root}" ]; then
      printf 'BAD %s ANDROID_HOME=%s / ANDROID_SDK_ROOT=%s while /opt/android/.android-payload-off says the image ships no SDK' \
        "${row}" "${val:-<unset>}" "${root:-<unset>}"
    else
      printf 'SKIP %s the Android stack is not in this image: :latest-android carries it (CON342)' "${row}"
    fi
    return 0
  fi
  _consumer_collect_required_facts "$2" required_verdict "${row}" 'no DIR android-platform-tools / FACT android-path line' \
    dir DIR android-platform-tools required onpath FACT android-path required
  _consumer_required_facts_continue "${required_verdict}" || return "${required_verdict}"
  if [ -z "${val}" ] || [ -z "${root}" ]; then
    printf 'BAD %s ANDROID_HOME=%s / ANDROID_SDK_ROOT=%s while the SDK ships in the image' "${row}" "${val:-<unset>}" "${root:-<unset>}"
  elif [ "${dir}" != yes ]; then
    printf 'BAD %s %s/platform-tools does not exist' "${row}" "${val}"
  elif [ "${onpath}" != yes ]; then
    printf 'BAD %s neither %s/platform-tools nor cmdline-tools/latest/bin is on PATH' "${row}" "${val}"
  else
    printf 'OK %s %s' "${row}" "${val}"
  fi
}

# A missing count is NOFACT, not zero: the defect is root writing into the tree after the COPY.
_consumer_owner_verdict() {
  local row="$1" n
  n="$(_consumer_contract_fact "$2" FACT flutter-foreign)"
  if [ -z "${n}" ]; then
    printf 'NOFACT %s no FACT flutter-foreign line' "${row}"
  elif [ "${n}" != 0 ]; then
    printf 'BAD %s %s path(s) under /opt/flutter are not owned by the runtime uid: %s' "${row}" "${n}" \
      "$(_consumer_contract_fact "$2" FACT flutter-foreign-examples)"
  else
    printf 'OK %s every path under /opt/flutter belongs to the runtime uid' "${row}"
  fi
}

# EMPTY when ort-sys and load-dynamic both resolve the chain ORT. docs/consumer-image-contract.md#the-ort-crate-links-the-chain-onnx-runtime
_consumer_ort_env_problem() {
  local p="$1" lreal dreal v
  lreal="$(_consumer_contract_fact "${p}" FACT ort-lib-real)"
  dreal="$(_consumer_contract_fact "${p}" FACT ort-dylib-real)"
  case "${lreal}" in
    /usr/local/lib/onnxruntime-cpu/lib|/usr/local/lib/onnxruntime-gpu/lib) ;;
    *) printf 'ORT_LIB_LOCATION (%s) resolves to %s, not the chain ORT lib dir' \
         "$(_consumer_contract_fact "${p}" ENV ort-lib-location)" "${lreal:-nothing}"; return 0 ;;
  esac
  if [ "$(_consumer_contract_fact "${p}" FACT ort-link-lib)" != yes ]; then
    printf '%s has no libonnxruntime.so for ort-sys to link' "${lreal}"
    return 0
  fi
  case "${dreal}" in
    "${lreal}"/libonnxruntime.so*) ;;
    *) printf 'ORT_DYLIB_PATH (%s) resolves to %s, not a chain libonnxruntime.so' \
         "$(_consumer_contract_fact "${p}" ENV ort-dylib-path)" "${dreal:-nothing}"; return 0 ;;
  esac
  v="$(_consumer_contract_fact "${p}" FACT ort-loaded-from)"
  case "${v}" in
    /usr/local/lib/onnxruntime-cpu/lib|/usr/local/lib/onnxruntime-gpu/lib) ;;
    *) printf 'the loader takes libonnxruntime.so.1 from %s, and ONNX Runtime looks for its provider libraries there' "${v:-nowhere}"; return 0 ;;
  esac
  for v in ort-prefer-dynamic ort-skip-download; do
    case "$(_consumer_contract_fact "${p}" ENV "${v}" | tr '[:upper:]' '[:lower:]')" in
      1|true) ;;
      *) printf 'ENV %s is "%s", not 1' "${v}" "$(_consumer_contract_fact "${p}" ENV "${v}")"; return 0 ;;
    esac
  done
  v="$(_consumer_contract_fact "${p}" ENV ort-lib-path)"
  if [ "${v}" != '<unset>' ]; then
    printf 'ORT_LIB_PATH is set (%s), and ort-sys reads it before ORT_LIB_LOCATION, even empty' "${v}"
    return 0
  fi
  case "$(_consumer_contract_fact "${p}" ENV cargo-net-offline | tr '[:upper:]' '[:lower:]')" in
    '<unset>'|1|true) ;;
    *) printf 'CARGO_NET_OFFLINE is falsy (set, and not 1/true), and ort-sys reads it before ORT_SKIP_DOWNLOAD' ;;
  esac
}

_consumer_ort_env_verdict() {
  local row="$1" problem
  if [ "$(_consumer_contract_fact "$2" FACT ort-probe)" != yes ]; then
    printf 'NOFACT %s no FACT ort-probe line' "${row}"
    return 0
  fi
  problem="$(_consumer_ort_env_problem "$2")"
  if [ -n "${problem}" ]; then
    printf 'BAD %s %s' "${row}" "${problem}"
  else
    printf 'OK %s ORT_LIB_LOCATION -> %s, dynamic link, download disarmed' "${row}" \
      "$(_consumer_contract_fact "$2" FACT ort-lib-real)"
  fi
}

# CON65's three tools and CON238's cargo-mutants at their pins: docs/consumer-image-contract.md#the-cargo-qa-tools
_consumer_cargo_qa_verdict() {
  local row="$1" p="$2" pins="$3" have
  case "$(_consumer_contract_fact "${p}" FACT cargo-qa-tools)" in
    yes|no) ;;
    *) printf 'NOFACT %s no FACT cargo-qa-tools line' "${row}"; return 0 ;;
  esac
  have="$(_consumer_contract_fact "${p}" FACT cargo-qa-tools-versions)"
  if [ "${have}" = "${pins}" ]; then
    printf 'OK %s %s' "${row}" "${have}"
  else
    printf 'BAD %s the image has %s, the pins are %s' "${row}" "${have:-nothing}" "${pins}"
  fi
}

# CON66's interpreter: PYTHON_VERSION, the GIL really off, and the toolchain's source build. docs/consumer-image-contract.md#the-free-threaded-python
_consumer_free_threaded_verdict() {
  _consumer_versioned_contract_verdict free "$@"
}

# Env wins over versions.env; EMPTY on a miss means "not asserted" (docs/gen1-riscv64-genai.md).
_rt_env_pin() {
  local _key="$2" _val="${!2:-}" _venv
  if [ -z "${_val}" ]; then
    _venv="$(cd "$(dirname "${BASH_SOURCE[0]}")/../01-core" 2>/dev/null && pwd)/$1"
    [ -f "${_venv}" ] && _val="$(grep -E "^${_key}=" "${_venv}" | head -1 | cut -d= -f2 || true)"
  fi
  printf '%s' "${_val}"
}

_rt_versions_env_pin() {
  _rt_env_pin versions.env "$1"
}

_consumer_contract_fact() {
  printf '%s\n' "$1" | sed -n "s/^$2 $3 //p" | head -1
}

# A tool-pins.env pin, for the rows whose tools the torch stage installs from it (CON83).
_rt_tool_pin() {
  _rt_env_pin tool-pins.env "$1"
}

# The gersemi release quality/gersemi locks; a pin nobody can read must not match an image without gersemi.
_rt_gersemi_pin() {
  local _pin
  _pin="$(grep -o 'gersemi==[0-9.]*' "$(dirname "${BASH_SOURCE[0]}")/../../../quality/gersemi/pyproject.toml" 2>/dev/null || true)"
  _pin="${_pin##*=}"
  printf '%s' "${_pin:-unpinned}"
}

# CON83's lint tools on PATH at their pins: docs/consumer-image-contract.md#shellcheck-and-hadolint
_consumer_lint_tools_verdict() {
  _consumer_versioned_contract_verdict lint "$@"
}

_consumer_versioned_contract_verdict() {
  local kind row probe want have key missing build release verdict
  kind="$1"
  row="$2"
  probe="$3"
  want="$4"
  if [ "${kind}" = free ]; then
    key=free-threaded-python
    release="${want}"
    want="${release} gil=False"
    missing='no FACT free-threaded-python line'
  else
    key=lint-tools
    missing='no FACT lint-tools line'
  fi
  have="$(_consumer_contract_fact "${probe}" FACT "${key}")"
  if [ "${kind}" = free ]; then
    build="$(_consumer_contract_fact "${probe}" FACT free-threaded-python-build)"
  fi
  if [ -z "${have}" ]; then
    verdict="NOFACT ${row} ${missing}"
  elif [ "${have}" != "${want}" ]; then
    if [ "${kind}" = free ]; then
      verdict="BAD ${row} python3.*t reports ${have}, expected ${want}"
    else
      verdict="BAD ${row} the image has ${have}, the pins are ${want}"
    fi
  elif [ "${kind}" = free ]; then
    # A python-build-standalone tree reports its own prefix; a missing stdlib module leaves its ImportError here.
    if [ "${build}" != 'prefix=/opt/python-freethreaded Py_GIL_DISABLED=1' ]; then
      verdict="BAD ${row} python3.*t is not the source build in /opt/python-freethreaded with its stdlib: ${build:-no FACT free-threaded-python-build line}"
    else
      verdict="OK ${row} CPython ${release} without the GIL, built from source in /opt/python-freethreaded"
    fi
  else
    verdict="OK ${row} ${have}"
  fi
  printf '%s' "${verdict}"
}

# CON83's seed, read through its own verify: docs/consumer-image-contract.md#the-riscv64-uv-cache-seed
_consumer_uv_seed_verdict() {
  local row="$1" arch="$3" env have
  env="$(_consumer_contract_fact "$2" ENV uv-cache-seed)"
  have="$(_consumer_contract_fact "$2" FACT uv-cache-seed)"
  if [ -z "${have}" ]; then
    printf 'NOFACT %s no FACT uv-cache-seed line' "${row}"
  elif [ "${env}" != /opt/uv-cache-seed ]; then
    printf 'BAD %s PYTHON_UV_CACHE_SEED is "%s", not /opt/uv-cache-seed' "${row}" "${env}"
  elif [ "${arch}" = riscv64 ]; then
    case "${have}" in
      "[uv-cache-seed] seeded for riscv64: "*", proved") printf 'OK %s %s' "${row}" "${have#*seeded for riscv64: }" ;;
      *) printf 'BAD %s the riscv64 seed does not verify: %s' "${row}" "${have}" ;;
    esac
  else
    case "${have}" in
      "[uv-cache-seed] not seeded: "*) printf 'OK %s not seeded on %s, by its record' "${row}" "${arch}" ;;
      *) printf 'BAD %s the %s record is not a "not seeded" one: %s' "${row}" "${arch}" "${have}" ;;
    esac
  fi
}

# CON129's GTK 4, read through the package stage's own gate: docs/consumer-image-contract.md#gtk-4-for-gtk4-rs
_consumer_gtk4_verdict() {
  local row="$1" have
  have="$(_consumer_contract_fact "$2" FACT gtk4-dev)"
  case "${have}" in
    '')           printf 'NOFACT %s no FACT gtk4-dev line' "${row}" ;;
    "OK: gtk4 "*) printf 'OK %s %s' "${row}" "${have#OK: }" ;;
    *)            printf 'BAD %s %s' "${row}" "${have}" ;;
  esac
}

# GNU time reports on stderr; a zero peak or a missing binary is "no" with what it printed, never a missing fact.
_consumer_gnu_time_probe() {
  cat <<'PROBE'
_gt="$(/usr/bin/time -v true 2>&1)"
_gt_peak="$(printf '%s\n' "${_gt}" | grep -o 'Maximum resident set size (kbytes): [0-9]*' | head -1)"
case "${_gt_peak}" in
  *': '[1-9]*) printf 'FACT gnu-time yes\n' ;;
  *) printf 'FACT gnu-time no\n' ;;
esac
printf 'FACT gnu-time-peak %s\n' "${_gt_peak:-$(printf '%s\n' "${_gt}" | head -1)}"
PROBE
}

# The probe judged the peak in the image; the row reads its answer: docs/consumer-image-contract.md#gnu-time-measures-peak-rss
_consumer_gnu_time_verdict() {
  local peak
  peak="$(_consumer_contract_fact "$2" FACT gnu-time-peak)"
  _consumer_require_fact "$2" "$1" gnu-time "/usr/bin/time -v true gave no peak RSS above zero: ${peak}" || return 0
  printf 'OK %s /usr/bin/time -v reports %s' "$1" "${peak}"
}

# Key <arch>:<row>; an arm that stops applying fails. docs/consumer-image-contract.md#per-arch-exemptions
_consumer_contract_exempt() {
  case "$1:$2" in
    # No riscv64 AppImage build; packaging-deps.sh refuses the arch.
    riscv64:appimagetool) return 0 ;;
    # Flathub runtimes are x86_64/aarch64 only; the AppImage runtime comes from appimagetool.
    riscv64:flatpak-runtimes) return 0 ;;
    riscv64:appimage-runtime) return 0 ;;
    # Chrome for Testing ships linux64 and linux-arm64 builds only.
    riscv64:chrome) return 0 ;;
    # Google ships the Linux emulator for x86_64 hosts only, and it needs KVM.
    arm64:android-emulator|riscv64:android-emulator) return 0 ;;
    # None of the three publishes a riscv64 binary, and the riscv64 lanes cross-build on amd64.
    riscv64:cargo-qa-tools) return 0 ;;
    # Playwright publishes no riscv64 wheel or browser build.
    riscv64:playwright) return 0 ;;
    # OxidANT's Windows type check runs on amd64 only (owner, CON239).
    arm64:mingw|riscv64:mingw) return 0 ;;
    # The Android SDK, and with it Flet's Android build, ship on amd64 only.
    arm64:flet-build|riscv64:flet-build) return 0 ;;
    # esp-rs publishes Xtensa toolchains for x86_64 and aarch64 Linux only.
    riscv64:esp32) return 0 ;;
    *) return 1 ;;
  esac
}

# Each exemption is re-checked by its own row's fact; another row's fact never goes stale.
_consumer_exempt_fact() {
  case "$1" in
    appimagetool) printf '%s' 'appimagetool-readable' ;;
    chrome|android-emulator|cargo-qa-tools|flatpak-runtimes|appimage-runtime) printf '%s' "$1" ;;
    playwright|mingw|flet-build|esp32) printf '%s' "$1-present" ;;
  esac
}

# Each tool is run on a small real input as the image user; a row's facts are one line, compared whole.
_consumer_image_tools_probe() {
  cat <<'PROBE'
_it="$(mktemp -d)"
_yn() { local r=no; "$@" &>/dev/null && r=yes; printf '%s\n' "${r}"; }
_pyv() { python3 -c 'import sys; from importlib.metadata import version; print(version(sys.argv[1]))' "$1" 2>/dev/null; }
printf 'FACT auditwheel auditwheel=%s patchelf=%s cli=%s\n' "$(_pyv auditwheel)" "$(_pyv patchelf)" \
  "$(_yn sh -c 'auditwheel --version && patchelf --version')"
_w2=no
python3 - "${_it}/probe.woff2" >/dev/null 2>&1 <<'WOFF2' && _w2=yes
import sys
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
fb = FontBuilder(1000, isTTF=True)
fb.setupGlyphOrder([".notdef"])
fb.setupCharacterMap({})
fb.setupGlyf({".notdef": TTGlyphPen(None).glyph()})
fb.setupHorizontalMetrics({".notdef": (500, 0)})
fb.setupHorizontalHeader()
fb.setupNameTable({"familyName": "Probe", "styleName": "Regular"})
fb.setupOS2()
fb.setupPost()
fb.font.flavor = "woff2"
fb.save(sys.argv[1])
assert TTFont(sys.argv[1]).flavor == "woff2"
WOFF2
printf 'FACT woff2 brotli=%s woff2=%s\n' "$(_pyv brotli)" "${_w2}"
_ex=no; _br=no
if type -P cargo >/dev/null; then
  mkdir -p "${_it}/c/src"
  printf '[package]\nname = "probe"\nversion = "0.1.0"\nedition = "2021"\n' > "${_it}/c/Cargo.toml"
  printf 'fn main() { println!("probe"); }\n' > "${_it}/c/src/main.rs"
  (cd "${_it}/c" && CARGO_TARGET_DIR="${_it}/t" timeout 300 cargo expand 2>/dev/null) | grep -q '_print' && _ex=yes
  printf '#[cxx::bridge]\nmod ffi {\n    extern "Rust" {\n        fn probe() -> i32;\n    }\n}\n' > "${_it}/b.rs"
  timeout 60 cxxbridge "${_it}/b.rs" --header 2>/dev/null | grep -q 'probe()' && _br=yes
fi
printf 'FACT rust-codegen cargo-expand=%s cxxbridge=%s expand=%s bridge=%s\n' \
  "$(cargo expand --version 2>/dev/null | sed -n 's/^cargo-expand //p')" "$(cxxbridge --version 2>/dev/null | sed -n 's/^cxxbridge //p')" "${_ex}" "${_br}"
printf 'FACT wasm-bindgen cli=%s test-runner=%s recorded=%s\n' "$(wasm-bindgen --version 2>/dev/null | sed -n 's/^wasm-bindgen //p')" \
  "$(wasm-bindgen-test-runner --version 2>/dev/null | sed -n 's/^wasm-bindgen-test-runner //p')" \
  "$(cargo install --list 2>/dev/null | sed -n 's/^wasm-bindgen-cli v\(.*\):$/\1/p')"
if [ -n "${SLANGC:-}" ] && [ -x "${SLANGC}" ]; then
  printf '%s\n' 'RWStructuredBuffer<float> o;' \
    '[shader("compute")] [numthreads(1,1,1)] void main(uint3 i : SV_DispatchThreadID) { o[i.x] = 42.0; }' > "${_it}/p.slang"
  printf 'FACT slangc-present yes\nFACT slangc %s wgsl=%s\n' "$("${SLANGC}" -version 2>&1 | head -1)" \
    "$(_yn sh -c '"$1" -target wgsl -entry main -stage compute -o "$2/p.wgsl" "$2/p.slang" && grep -q @compute "$2/p.wgsl"' _ "${SLANGC}" "${_it}")"
else
  printf 'FACT slangc-present no\nFACT slangc none\n'
fi
_vc=no; _vpc="$(pkg-config --variable=pcfiledir vulkan 2>/dev/null)"
if [ -n "${_vpc}" ] && command -v cc >/dev/null 2>&1; then
  printf '%s\n' '#include <vulkan/vulkan.h>' 'int main(void) { uint32_t v = 0; return vkEnumerateInstanceVersion(&v) == VK_SUCCESS ? 0 : 1; }' > "${_it}/vk.c"
  _vc="$(_yn sh -c 'cc "$1/vk.c" -o "$1/vk" $(pkg-config --cflags --libs vulkan)' _ "${_it}")"
fi
case "${_vpc}" in /opt/vulkan/*) _vpc=ours ;; '') _vpc=none ;; esac
printf 'FACT vulkan-dev %s pc=%s compile=%s\n' "$(pkg-config --modversion vulkan 2>/dev/null || echo none)" "${_vpc}" "${_vc}"
_gc=no
if [ -f "${GOOGLETEST_SOURCE_DIR:-/nonexistent}/CMakeLists.txt" ] && command -v cmake >/dev/null 2>&1; then
  mkdir -p "${_it}/gt"
  printf '%s\n' 'cmake_minimum_required(VERSION 3.24)' 'project(gtest_probe CXX)' 'include(FetchContent)' \
    'FetchContent_Declare(googletest URL https://invalid.invalid/googletest.tar.gz)' 'FetchContent_MakeAvailable(googletest)' \
    'if(NOT TARGET GTest::gtest_main)' '  message(FATAL_ERROR "no GTest::gtest_main")' 'endif()' > "${_it}/gt/CMakeLists.txt"
  _gc="$(_yn timeout 300 cmake -S "${_it}/gt" -B "${_it}/gt/b" -DFETCHCONTENT_SOURCE_DIR_GOOGLETEST="${GOOGLETEST_SOURCE_DIR}")"
fi
printf 'FACT googletest %s configure=%s\n' "$(cat "${GOOGLETEST_SOURCE_DIR:-/nonexistent}/../VERSION" 2>/dev/null || echo none)" "${_gc}"
if command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then
  printf 'int main(void) { return 0; }\n' > "${_it}/m.c"
  printf 'pub fn probe() {}\n' > "${_it}/m.rs"
  printf 'FACT mingw-present yes\nFACT mingw pe=%s rust-std=%s\n' \
    "$(_yn sh -c 'x86_64-w64-mingw32-gcc -o "$1/m.exe" "$1/m.c" && [ "$(head -c 2 "$1/m.exe")" = MZ ]' _ "${_it}")" \
    "$(_yn rustc --target x86_64-pc-windows-gnu --crate-type rlib --emit metadata -o "${_it}/libm.rmeta" "${_it}/m.rs")"
else
  printf 'FACT mingw-present no\nFACT mingw none\n'
fi
PROBE
}

# The app-side tools, after _consumer_image_tools_probe, whose scratch dir and helpers it reuses and removes.
_consumer_app_tools_probe() {
  cat <<'PROBE'
if python3 -c 'import playwright' >/dev/null 2>&1; then
  printf 'FACT playwright-present yes\nFACT playwright %s %s\n' "$(_pyv playwright)" "$(timeout 600 python3 - 2>/dev/null <<'PW'
import os
from playwright.sync_api import sync_playwright
out = []
with sync_playwright() as p:
    for name in ("chromium", "firefox"):
        try:
            kw = {"executable_path": os.environ["CHROME_EXECUTABLE"]} if name == "chromium" else {}
            browser = getattr(p, name).launch(**kw)
            page = browser.new_page()
            page.set_content("<body><script>document.write('pw-' + 6 * 7)</script></body>")
            out.append(f"{name}={page.inner_text('body')}")
            browser.close()
        except Exception as e:
            out.append(f"{name}=error:{type(e).__name__}")
print(" ".join(out))
PW
)"
else
  printf 'FACT playwright-present no\nFACT playwright none\n'
fi
if command -v appimage-inspect >/dev/null 2>&1 && command -v mksquashfs >/dev/null 2>&1; then
  mkdir -p "${_it}/ai/usr/bin"
  printf 'payload\n' > "${_it}/ai/usr/bin/app"
  mksquashfs "${_it}/ai" "${_it}/ok.sqfs" -quiet -noappend -all-root -no-progress >/dev/null 2>&1
  ln -s /etc/passwd "${_it}/ai/abs"
  mksquashfs "${_it}/ai" "${_it}/bad.sqfs" -quiet -noappend -all-root -no-progress >/dev/null 2>&1
  cat "$(type -P true)" "${_it}/ok.sqfs" > "${_it}/ok.AppImage"
  cat "$(type -P true)" "${_it}/bad.sqfs" > "${_it}/bad.AppImage"
  printf 'FACT appimage-inspect list=%s refuse=%s extract=%s\n' \
    "$(_yn sh -c 'appimage-inspect list "$1" | grep -q squashfs-root/usr/bin/app' _ "${_it}/ok.AppImage")" \
    "$(if appimage-inspect extract "${_it}/bad.AppImage" "${_it}/bad-out" >/dev/null 2>&1; then echo no; else echo yes; fi)" \
    "$(_yn sh -c 'appimage-inspect extract "$1" "$2" && grep -qx payload "$2/usr/bin/app"' _ "${_it}/ok.AppImage" "${_it}/ok-out")"
else
  printf 'FACT appimage-inspect none\n'
fi
printf 'int probe(void) { return 0; }\n' > "${_it}/make-cc.c"
printf 'FACT make-cc compile=%s TARGET_ARCH=%s\n' "$(_yn make -C "${_it}" make-cc.o)" "${TARGET_ARCH:-empty}"
printf '%s\n' '#include <cstdio>' '#include <stdexcept>' '#include <wasm_simd128.h>' 'int main() { try { throw std::runtime_error("x"); }' \
  'catch (const std::exception&) { std::printf("em-%d\n", wasm_i32x4_extract_lane(wasm_i32x4_splat(42), 2)); } }' > "${_it}/em.cpp"
printf 'FACT emscripten %s run=%s\n' "$(emcc --version 2>/dev/null | sed -n '1s/.*) \([0-9][0-9.]*\)[- ].*/\1/p')" \
  "$(_yn sh -c 'cd "$1" && timeout 1200 em++ -O2 -msimd128 -fwasm-exceptions em.cpp -o em.js && [ "$(node em.js)" = em-42 ]' _ "${_it}")"
printf 'FACT libsecret %s\n' "$(_yn python3 -c 'import ctypes; ctypes.CDLL("libsecret-1.so.0")')"
# CON342: flet-build and its Android prerequisites live in :latest-android; smoke-android-image.sh checks them there.
if command -v flet-build >/dev/null 2>&1; then
  printf 'FACT flet-build-present yes\nFACT flet-build %s prereqs=add-on\n' \
    "$(flet-build --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
else
  printf 'FACT flet-build-present no\nFACT flet-build none\n'
fi
_fv=no
[ -x "${FLET_VIEW_PATH:-/nonexistent}/flet" ] && _fv=yes
printf 'FACT flet-client-present %s\n' "${_fv}"
case "${_fv}" in
  yes) printf 'FACT flet-client %s ldd=%s web=%s\n' "$(cat "${FLET_VIEW_PATH}/../BUILD" 2>/dev/null)" \
         "$(_yn sh -c 'l="$(ldd "$1" 2>&1)" && ! printf "%s" "${l}" | grep -q "not found"' _ "${FLET_VIEW_PATH}/flet")" \
         "$(_yn sh -c '[ -s "$1/main.dart.wasm" ] && [ -s "$1/index.html" ]' _ "${FLET_WEB_PATH:-/nonexistent}")" ;;
  *) printf 'FACT flet-client none\n' ;;
esac
PROBE
  _consumer_esp32_probe
  printf '%s\n' 'rm -rf "${_it}"'
}

# ESP-IDF's own hello_world for esp32s3, built offline (CON309); self-contained, since smoke-esp-image.sh runs it in :latest-esp.
_consumer_esp32_probe() {
  cat <<'PROBE'
_et="$(mktemp -d)"
printf 'ENV esp32-env %s\n' "${ESP32_ENV:-}"
printf 'FACT esp32-payload-off %s\n' "$(if [ -f /opt/esp32/.esp32-off ] || [ ! -e /opt/esp32 ]; then echo yes; else echo no; fi)"
if [ -f /opt/esp32/env.sh ]; then
  _eh=no
  ( . /opt/esp32/env.sh && cp -R "${IDF_PATH}/examples/get-started/hello_world" "${_et}/esp" && cd "${_et}/esp" \
      && timeout 1200 idf.py set-target esp32s3 && timeout 1200 idf.py build && [ -s build/hello_world.bin ] \
      && rustc +esp --print target-list | grep -qx xtensa-esp32s3-none-elf ) >/dev/null 2>&1 && _eh=yes
  printf 'FACT esp32-present yes\nFACT esp32 %s hello=%s\n' "$(cat /opt/esp32/VERSION 2>/dev/null)" "${_eh}"
else
  printf 'FACT esp32-present no\nFACT esp32 none\n'
fi
rm -rf "${_et}"
PROBE
}

# <arch>: riscv64 builds its own Flutter from a commit, the others take the release.
_rt_flutter_pin() {
  if [ "$1" = riscv64 ]; then _rt_versions_env_pin FLUTTER_RISCV64_MAIN_COMMIT; else _rt_versions_env_pin FLUTTER_VERSION; fi
}

# <row> <arch>: the FACT line the shipped image must print for it, built from its pins.
_consumer_image_tool_want() {
  local _v
  local -A _unpinned=([appimage-inspect]='list=yes refuse=yes extract=yes' [libsecret]=yes [mingw]='pe=yes rust-std=yes' [make-cc]='compile=yes TARGET_ARCH=empty')
  case "$1" in
    auditwheel)   printf 'auditwheel=%s patchelf=%s cli=yes' "$(_rt_versions_env_pin PY_AUDITWHEEL_VERSION)" "$(_rt_versions_env_pin PY_PATCHELF_VERSION)" ;;
    woff2)        printf 'brotli=%s woff2=yes' "$(_rt_versions_env_pin PY_BROTLI_VERSION)" ;;
    rust-codegen) printf 'cargo-expand=%s cxxbridge=%s expand=yes bridge=yes' "$(_rt_tool_pin CARGO_EXPAND_VERSION)" "$(_rt_versions_env_pin CXXBRIDGE_CMD_VERSION)" ;;
    wasm-bindgen) _v="$(_rt_tool_pin WASM_BINDGEN_VERSION)"; _v="${_v:-unpinned}"
                  printf 'cli=%s test-runner=%s recorded=%s' "${_v}" "${_v}" "${_v}" ;;
    slangc)       printf '%s wgsl=yes' "$(_rt_versions_env_pin SLANG_VERSION)" ;;
    emscripten)   printf '%s run=yes' "$(_rt_versions_env_pin ORT_EMSDK_VERSION)" ;;
    vulkan-dev)   _v="$(_rt_versions_env_pin VULKAN_VERSION)"; printf '%s pc=ours compile=yes' "${_v%.*}" ;;
    googletest)   printf '%s configure=yes' "$(_rt_tool_pin GOOGLETEST_VERSION)" ;;
    playwright)   printf '%s chromium=pw-42 firefox=pw-42' "$(_rt_tool_pin PY_PLAYWRIGHT_VERSION)" ;;
    flet-build)   printf '%s prereqs=ok' "$(_rt_versions_env_pin FLET_BUILD_VERSION)" ;;
    flet-client)  printf 'flet=%s flutter=%s extensions=anthology_flet@%s ldd=yes web=yes' "$(_rt_versions_env_pin FLET_BUILD_VERSION)" \
                    "$(_rt_flutter_pin "$2")" "$(_rt_versions_env_pin ANTHOLOGY_COMMIT | cut -c1-12)" ;;
    esp32)        printf 'espup=%s espflash=%s rust=%s idf=%s esp-who=%s hello=yes' "$(_rt_tool_pin ESPUP_VERSION | sed 's/^v//')" \
                    "$(_rt_tool_pin ESPFLASH_VERSION | sed 's/^v//')" "$(_rt_tool_pin ESP_RUST_TOOLCHAIN_VERSION)" \
                    "$(_rt_tool_pin ESP_IDF_VERSION | sed 's/^v//')" "$(_rt_tool_pin ESP_WHO_COMMIT | cut -c1-12)" ;;
    *)            printf '%s' "${_unpinned[$1]:-}" ;;
  esac
}

# Android's payload-off handling for the ESP row: :latest-esp carries the stack; 0 when the row is judged on.
_consumer_esp32_payload_verdict() {
  local row="$1" env
  env="$(_consumer_contract_fact "$2" ENV esp32-env)"
  case "$(_consumer_contract_fact "$2" FACT esp32-payload-off)" in
    no) return 0 ;;
    yes) if [ -n "${env}" ]; then printf 'BAD %s ESP32_ENV=%s while /opt/esp32 says the image ships no ESP toolchain' "${row}" "${env}"
         else printf 'SKIP %s the ESP stack is not in this image: :latest-esp carries it' "${row}"; fi ;;
    *) printf 'NOFACT %s no FACT esp32-payload-off line' "${row}" ;;
  esac
  return 1
}

# The pinned consumer tools: docs/consumer-image-contract.md#the-pinned-consumer-tools
_consumer_image_tool_verdict() {
  # The ESP add-on's smoke judges its one row without an arch.
  local row="$1" probe="$2" arch="${3:-}" want have
  if [ "${row}" = flet-build ] && [ "$(_consumer_contract_fact "${probe}" FACT android-payload-off)" = yes ]; then
    printf 'SKIP %s the Android stack is not in this image: :latest-android carries it (CON342)' "${row}"
    return 0
  fi
  [ "${row}" != esp32 ] || _consumer_esp32_payload_verdict "${row}" "${probe}" || return 0
  want="$(_consumer_image_tool_want "${row}" "${arch}")"
  have="$(_consumer_contract_fact "${probe}" FACT "${row}")"
  if [ -z "${have}" ]; then
    printf 'NOFACT %s no FACT %s line' "${row}" "${row}"
  elif [ "${have}" = "${want}" ]; then
    printf 'OK %s %s' "${row}" "${have}"
  else
    printf 'BAD %s the image reports "%s", the contract is "%s"' "${row}" "${have}" "${want}"
  fi
}

# Pure verdicts from probe text, so every failure path is testable. docs/consumer-image-contract.md#how-the-gate-proves-it


_consumer_contract_row_verdict() {
  local row="$1" probe="$2" arch="$3" line
      case "${row}" in
        android-home)  line="$(_consumer_android_verdict "${row}" "${probe}")" ;;
        jdk)           line="$(_consumer_jdk_verdict "${row}" "${probe}")" ;;
        appimagetool)  line="$(_consumer_tool_verdict "${row}" "${probe}")" ;;
        flutter-owner) line="$(_consumer_owner_verdict "${row}" "${probe}")" ;;
        ort-crate-env) line="$(_consumer_ort_env_verdict "${row}" "${probe}")" ;;
        gnu-time)      line="$(_consumer_gnu_time_verdict "${row}" "${probe}")" ;;
        auditwheel|woff2|rust-codegen|wasm-bindgen|emscripten|slangc|vulkan-dev|googletest|playwright|appimage-inspect|libsecret|mingw|make-cc|flet-build|flet-client|esp32)
                       line="$(_consumer_image_tool_verdict "${row}" "${probe}" "${arch}")" ;;
        chrome|android-emulator|cargo-qa-tools|free-threaded-python|lint-tools|uv-cache-seed|gtk4-dev)
          line="$(_consumer_versioned_verdict "${row}" "${probe}" "${arch}")" ;;
        flatpak-runtimes|appimage-runtime|web-lane-tools)
                       line="$(_consumer_present_verdict "${row}" \
                                 "$(_consumer_contract_fact "${probe}" FACT "${row}")")" ;;
        *)             line="$(_consumer_dir_verdict "${row}" \
                                 "$(_consumer_contract_fact "${probe}" ENV "${row}")" \
                                 "$(_consumer_contract_fact "${probe}" WRITE "${row}")")" ;;
      esac
  printf '%s' "${line}"
}

_consumer_contract_verdicts() {
  local arch="$1" probe="$2" row fact line asserted=0
  for row in ${_CONSUMER_CONTRACT_ROWS}; do
    if _consumer_contract_exempt "${arch}" "${row}"; then
      fact="$(_consumer_exempt_fact "${row}")"
      line="$(_consumer_exempt_verdict "${row}" "${arch}" \
                "$(_consumer_contract_fact "${probe}" FACT "${fact}")" "${fact}")"
    else
      line="$(_consumer_contract_row_verdict "${row}" "${probe}" "${arch}")"
    fi
    printf '%s\n' "${line}"
    case "${line}" in OK\ *) asserted=$((asserted + 1)) ;; esac
  done
  printf 'ASSERTED %d\n' "${asserted}"
}

# Usable only if the probe completed as the image user (root sees every dir writable); EMPTY when usable.
_consumer_probe_verdict() {
  local probe="$1" want="$2" who
  if ! printf '%s\n' "${probe}" | grep -qxF -- 'CCPROBE_DONE'; then
    printf 'the probe did not complete, so the gate asserted NOTHING: %s' \
      "$(printf '%s' "${probe}" | tr '\n' ';' | head -c 300)"
  elif [ -z "${want}" ]; then
    printf '%s' "the image declares no USER, so nothing pins who a consumer runs as -- every writability answer would be root's"
  else
    who="$(printf '%s\n' "${probe}" | sed -n 's/^WHO //p' | head -1)"
    case " ${who} " in
      *" ${want} "*) ;;
      *) printf "the probe ran as '%s', not the image's own USER '%s' -- as root every directory answers writable and the gate proves nothing" "${who}" "${want}" ;;
    esac
  fi
}

# Probe as the image's own user: a root probe answers yes to every writability question.
check_consumer_contract() {
  local target_arch="$2"
  local probe want stop verb row rest asserted=""
  echo "--- CONSUMER CONTRACT (${target_arch}) ---"
  want="$(_rt_image_config_value User)"
  probe="$(_rt_run_shell_probe RT_CONTRACT_SH CCPROBE_EMPTY "$(_consumer_contract_probe)" 2>/dev/null)" || true
  stop="$(_consumer_probe_verdict "${probe}" "${want}")"
  if [ -n "${stop}" ]; then
    fail "CONSUMER CONTRACT (${target_arch}): ${stop}"
    echo ""
    return 0
  fi
  while read -r verb row rest; do
    [ -n "${verb}" ] || continue
    case "${verb}" in
      OK)       echo "  OK   ${row} ${rest}" ;;
      EXEMPT)   echo "  ~~   ${row} (documented ${target_arch} exception)" ;;
      SKIP)     echo "  --   ${row} ${rest}" ;;
      BAD)      fail "CONSUMER CONTRACT ${row} (${target_arch}): ${rest} -- $(_consumer_contract_symptom "${row}")" ;;
      STALE)    fail "CONSUMER CONTRACT ${row} (${target_arch}): ${rest}" ;;
      NOFACT)   fail "CONSUMER CONTRACT ${row} (${target_arch}): ${rest} -- the probe reported no fact, so the gate could not judge the row" ;;
      ASSERTED) asserted="${row}" ;;
      *)        fail "CONSUMER CONTRACT: unknown verdict '${verb} ${row} ${rest}' -- an unhandled verb is a silently dropped row" ;;
    esac
  done < <(_consumer_contract_verdicts "${target_arch}" "${probe}")
  if [ "${asserted:-0}" = 0 ]; then
    fail "CONSUMER CONTRACT asserted NOTHING on ${target_arch} (${asserted:-no ASSERTED line}) -- an empty row table is a vacuous pass, not a compliant image"
  else
    pass "CONSUMER CONTRACT: ${asserted} row(s) hold as ${want} on ${target_arch}"
  fi
  echo ""
}
