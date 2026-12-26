#!/usr/bin/env bash
# The slim image's closure tool and smoke gate, on stubbed ldd, dpkg-query, python3 and uv; see docs/slim-image.md#the-contract
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/01-core/registry-digest.py linux/scripts/01-core/registry_client.py linux/scripts/01-core/*.sh
CLOSURE="${TESTS_DIR}/../06-packaging/slim-closure.py"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-slim-image.sh"
BUILD="${TESTS_DIR}/../build-slim-image.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_bin="${_work}/bin"
mkdir -p "${_bin}" "${_work}/tree/lib" "${_work}/own"
t_fake_elf "${_work}/tree/lib/_ssl.so" 62
t_fake_elf "${_work}/own/libown.so.1" 62

# ldd answers FAKE_LDD's lines for every file.
printf '#!/usr/bin/env bash\nprintf "%%b" "${FAKE_LDD:-}"\n' > "${_bin}/ldd"
# dpkg-query owns only the /usr/lib/ libssl path, and the loader as a diverted path.
printf '#!/usr/bin/env bash\ncase "$2" in /usr/lib/*libssl*) printf "libssl3t64:amd64: %%s\\n" "$2" ;; /lib64/ld-linux*) printf "diversion by libc6 from: %%s\\ndiversion by libc6 to: %%s.usr-is-merged\\nlibc6:amd64: %%s\\n" "$2" "$2" "$2" ;; *) exit 1 ;; esac\n' > "${_bin}/dpkg-query"
chmod +x "${_bin}/ldd" "${_bin}/dpkg-query"

_closure() {
  rm -f "${_work}/packages.txt"
  FAKE_LDD="$1" python3 "${CLOSURE}" --tree "${_work}/tree" --libdir "${_work}/tree/lib" \
    --packages "${_work}/packages.txt" --ldd "${_bin}/ldd" --dpkg-query "${_bin}/dpkg-query" --own-prefix "${_work}/own/"
}
_ssl='\tlibssl.so.3 => /usr/lib/x86_64-linux-gnu/libssl.so.3 (0x00007f0000001000)\n'
_own="\tlibown.so.1 => ${_work}/own/libown.so.1 (0x00007f0000002000)\n"

t_case "a packaged library lands in the list and our own library is copied beside the tree"
t_assert_ok _closure "${_ssl}${_own}"
t_assert_grep "${_work}/packages.txt" '^libssl3t64$'
t_assert_ok test -f "${_work}/tree/lib/libown.so.1"

t_case "a diverted path is owned by the package after dpkg-query's diversion lines"
t_assert_ok _closure "${_ssl}\t/lib64/ld-linux-x86-64.so.2 (0x00007f0000004000)\n"
t_assert_grep "${_work}/packages.txt" '^libc6$'
t_assert_no_grep "${_work}/packages.txt" '^diversion'

t_case "a library ldd cannot find fails the closure"
t_assert_fails _closure "${_ssl}\tlibgone.so.2 => not found\n"
t_assert_contains "$(_closure "${_ssl}\tlibgone.so.2 => not found\n" 2>&1)" "libgone.so.2 not found"

t_case "a system library no package owns fails, it would be missing from the slim image"
t_assert_fails _closure "${_ssl}\tlibstray.so.1 => /usr/lib/libstray.so.1 (0x00007f0000003000)\n"

t_case "a tree that loads nothing from the distro is no closure"
t_assert_fails _closure ""

# The smoke runs on a PATH of stubs and the few tools it needs, so the host's compilers stay out.
_sbin="${_work}/sbin"
mkdir -p "${_sbin}" "${_work}/py/bin" "${_work}/ws"
for _tool in bash env id find head tail grep awk mktemp rm mkdir chmod cat; do ln -s "$(command -v "${_tool}")" "${_sbin}/${_tool}"; done
ln -s "${_bin}/ldd" "${_sbin}/ldd"
t_fake_elf "${_work}/py/bin/python3.15" 62
printf '#!/usr/bin/env bash\necho "git version 2"\n' > "${_sbin}/git"
cat > "${_sbin}/python3" <<'STUB'
#!/usr/bin/env bash
case "${*}" in
  *python_version*) echo "${FAKE_PY_VERSION}" ;;
  *base_prefix*) echo "${FAKE_PY_PREFIX}" ;;
esac
STUB
cat > "${_sbin}/uv" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  --version) echo "uv ${FAKE_UV_VERSION}" ;;
  venv) dir="${*: -1}"; mkdir -p "${dir}/bin" && printf '#!/usr/bin/env bash\n' > "${dir}/bin/python" && chmod +x "${dir}/bin/python" ;;
esac
STUB
chmod +x "${_sbin}/git" "${_sbin}/python3" "${_sbin}/uv"

_smoke() {
  env -i PATH="${_sbin}" PYTHON_VERSION=3.15.2 UV_VERSION=0.13.13 RUNTIME_UID="$(id -u)" \
    FAKE_PY_VERSION="${FAKE_PY_VERSION:-3.15.2}" FAKE_PY_PREFIX="${_work}/py" FAKE_UV_VERSION="${FAKE_UV_VERSION:-0.13.13}" \
    FAKE_LDD="${FAKE_LDD:-}" bash "${SMOKE}" "${_work}/py" "${_work}/ws" 2>&1
}

t_case "every row passes on a good image, and the summary counts them"
t_assert_contains "$(_smoke)" "slim-smoke: 10 ok, 0 failed"

t_case "a library ldd cannot find fails ldd-closure"
t_assert_contains "$(FAKE_LDD='\tlibgone.so.2 => not found\n' _smoke)" "FAIL ldd-closure"

t_case "a Python or uv off the versions.env pin fails its row"
t_assert_contains "$(FAKE_PY_VERSION=3.14.0 _smoke)" "FAIL python-pin"
t_assert_contains "$(FAKE_UV_VERSION=0.1.0 _smoke)" "FAIL uv-pin"

t_case "a compiler on PATH breaks the subset promise"
printf '#!/usr/bin/env bash\n' > "${_sbin}/gcc"; chmod +x "${_sbin}/gcc"
t_assert_contains "$(_smoke)" "FAIL no-toolchain"
rm -f "${_sbin}/gcc"

t_case "the smoke's exit status follows its rows"
t_assert_eq 1 "$(FAKE_PY_VERSION=3.14.0 _smoke >/dev/null; echo $?)"
t_assert_eq 0 "$(_smoke >/dev/null; echo $?)"

t_case "the build script refuses a variant chain and prints a dry-run plan"
t_assert_contains "$(CROSS_VARIANT=nvidia bash "${BUILD}" --dry-run 2>&1)" "derives from :latest only"
_fix="${TESTS_DIR}/fixtures/registry-digest"
t_assert_contains "$(NERDCTL_BIN="${_fix}/nerdctl" STUB_VERBOSE="${_fix}/verbose-manifest.json" STUB_INDEX="${_fix}/index.json" \
  bash "${BUILD}" --dry-run --arches arm64 2>&1)" "latest-slim for arm64"

t_summary
