#!/usr/bin/env bash
# Real ELF matching and original-byte staging; no whole-bundle transaction, trusted-build attestation or GPU inference is proved.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${_T_SCRIPTS}/lib/pe-icon-tools.sh"
SCRIPT="${_T_SCRIPTS}/06-packaging/stage-ort-wheel-licenses.py"
source "${_T_SCRIPTS}/06-packaging/ort-wheel-licenses.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
t_skip_unless 'C compiler' command -v cc
t_skip_unless 'strip' command -v strip
foreign_clang="$(pe_icon_find_clang || true)"
foreign_linker="$(pe_icon_find_tool ld.lld || true)"
t_skip_unless 'clang' test -x "$foreign_clang"
t_skip_unless 'lld' test -x "$foreign_linker"
mkdir -p "$work/build" "$work/native" "$work/bundles"
printf '#ifndef VALUE\n#define VALUE 17\n#endif\nint ort_fixture(void) { return VALUE; }\n' > "$work/build/fixture.c"
cc -shared -fPIC -g "$work/build/fixture.c" -o "$work/build/libonnxruntime.so.1.2.3" || exit 1
cc -shared -fPIC -g -DPROVIDER "$work/build/fixture.c" -o "$work/build/libonnxruntime_providers_shared.so" || exit 1
cc -shared -fPIC -g -DVALUE=99 "$work/build/fixture.c" -o "$work/build/wrong-provider.so" || exit 1
case "$(uname -m)" in x86_64|amd64) foreign_target=aarch64-linux-gnu ;; *) foreign_target=x86_64-linux-gnu ;; esac
"$foreign_clang" --target="$foreign_target" -fuse-ld="$foreign_linker" -nostdlib -shared -g "$work/build/fixture.c" -o "$work/build/foreign.so" || exit 1
cp "$work/build/libonnxruntime.so.1.2.3" "$work/build/libonnxruntime_providers_shared.so" "$work/native/"
strip --strip-all "$work/native/"*.so* || exit 1
printf 'original license\nwith second line\n' > "$work/LICENSE"
printf 'third party notices\n' > "$work/ThirdPartyNotices.txt"

python3 - "$work" <<'PY'
import pathlib
import sys
import zipfile

root = pathlib.Path(sys.argv[1])
names = ["libonnxruntime.so.1.2.3", "libonnxruntime_providers_shared.so"]


def make_wheel(case, *, blank=False, missing=False, duplicate="", wrong=False):
    directory = root / case
    directory.mkdir(exist_ok=True)
    with zipfile.ZipFile(directory / "onnxruntime-1-cp315-linux.whl", "w") as wheel:
        for name in names:
            data = (root / "build" / name).read_bytes()
            if wrong and "providers" in name:
                data = (root / "build" / "wrong-provider.so").read_bytes()
            wheel.writestr("onnxruntime/capi/" + name, data)
        for name in ("LICENSE", "ThirdPartyNotices.txt"):
            if missing and name == "LICENSE":
                continue
            data = (root / name).read_bytes()
            if blank and name == "LICENSE":
                data = b" \n"
            wheel.writestr("onnxruntime/" + name, data)
        if duplicate:
            wheel.writestr("onnxruntime/" + duplicate, b"duplicate")


make_wheel("valid")
make_wheel("wrong", wrong=True)
make_wheel("blank", blank=True)
make_wheel("missing", missing=True)
make_wheel("duplicate-text", duplicate="LICENSE")
make_wheel("duplicate-elf", duplicate="capi/libonnxruntime.so.1.2.3")
(root / "twowheels").mkdir()
(root / "twowheels" / "onnxruntime-1.whl").write_bytes((root / "valid" / "onnxruntime-1-cp315-linux.whl").read_bytes())
(root / "twowheels" / "onnxruntime_dnnl-1.whl").write_bytes((root / "valid" / "onnxruntime-1-cp315-linux.whl").read_bytes())
for case in ("mixed", "corrupt"):
    directory = root / case
    directory.mkdir()
    (directory / "onnxruntime-1-good.whl").write_bytes((root / "valid" / "onnxruntime-1-cp315-linux.whl").read_bytes())
    with zipfile.ZipFile(directory / "onnxruntime-0-other.whl", "w") as wheel:
        data = (root / "build" / "foreign.so").read_bytes() if case == "mixed" else b"bad ELF"
        wheel.writestr("onnxruntime/capi/" + names[0], data)
PY

run_check() {
  python3 "$SCRIPT" --wheel-dir "$work/$1" --destination "$work/bundles/$2" --strip "${3:-strip}" \
    --library "$work/native/libonnxruntime.so.1.2.3" --library "$work/native/libonnxruntime_providers_shared.so"
}
reject_case() {
  mkdir -p "$work/bundles/$1"
  t_assert_fails run_check "$1" "$1" "${2:-strip}"
  t_assert_fails test -e "$work/bundles/$1/licenses/onnxruntime"
}

t_case 'a real debug ELF matches both delivered stripped libraries and preserves original text'
mkdir -p "$work/bundles/good"
t_assert_fails cmp -s "$work/build/libonnxruntime.so.1.2.3" "$work/native/libonnxruntime.so.1.2.3"
t_assert_ok run_check valid good
t_assert_ok cmp "$work/LICENSE" "$work/bundles/good/licenses/onnxruntime/LICENSE"
t_assert_ok cmp "$work/ThirdPartyNotices.txt" "$work/bundles/good/licenses/onnxruntime/ThirdPartyNotices.txt"
t_assert_ok run_check valid good
printf stale > "$work/bundles/good/licenses/onnxruntime/LICENSE"
t_assert_fails run_check valid good
cp "$work/LICENSE" "$work/bundles/good/licenses/onnxruntime/LICENSE"
t_case 'already byte-identical unstripped ELF files are also accepted'
mkdir -p "$work/bundles/raw"
t_assert_ok python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/raw" --strip strip \
  --library "$work/build/libonnxruntime.so.1.2.3"
t_assert_ok cmp "$work/LICENSE" "$work/bundles/raw/licenses/onnxruntime/LICENSE"
t_case '--require-unstripped accepts exact wheel bytes without a strip tool and rejects stripped copies'
mkdir -p "$work/bundles/exact" "$work/bundles/stripped-refused"
t_assert_ok python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/exact" \
  --strip missing-strip-tool-for-ort-test --require-unstripped --library "$work/build/libonnxruntime.so.1.2.3"
t_assert_fails python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/stripped-refused" \
  --strip missing-strip-tool-for-ort-test --require-unstripped --library "$work/native/libonnxruntime.so.1.2.3"
t_assert_fails test -e "$work/bundles/stripped-refused/licenses/onnxruntime"
ln -s libonnxruntime.so.1.2.3 "$work/build/libonnxruntime.so.1"
mkdir -p "$work/bundles/exact-soname"
t_assert_ok python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/exact-soname" \
  --strip missing-strip-tool-for-ort-test --require-unstripped --library "$work/build/libonnxruntime.so.1"
ln -s libonnxruntime_providers_shared.so "$work/native/libonnxruntime_providers_migraphx.so"
mkdir -p "$work/bundles/provider-alias"
t_assert_fails python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/provider-alias" \
  --strip strip --library "$work/native/libonnxruntime_providers_migraphx.so"
t_assert_fails test -e "$work/bundles/provider-alias/licenses/onnxruntime"
t_case 'exact matching avoids scratch writes and large library matching uses bounded reads'
t_assert_ok python3 "$TESTS_DIR/ort_wheel_library_reads_fixture.py" "$SCRIPT" "$work"
t_case 'a copied soname still matches the uniquely named versioned wheel entry'
cp "$work/native/libonnxruntime.so.1.2.3" "$work/native/libonnxruntime.so.1"
mkdir -p "$work/bundles/soname"
t_assert_ok python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/soname" --strip strip \
  --library "$work/native/libonnxruntime.so.1"
t_case 'a different ELF architecture is skipped without invoking the wrong strip tool'
mkdir -p "$work/bundles/mixed"
t_assert_ok run_check mixed mixed
t_assert_ok cmp "$work/LICENSE" "$work/bundles/mixed/licenses/onnxruntime/LICENSE"

t_case 'unmatched providers, missing or blank texts, duplicates and ambiguous wheels are fatal'
for case_name in wrong blank missing duplicate-text duplicate-elf twowheels corrupt; do reject_case "$case_name"; done
t_case 'missing strip tool is fatal even when a candidate is present'
reject_case valid missing-strip-tool-for-ort-test
t_case 'destination symlinks cannot redirect the extracted texts'
mkdir -p "$work/bundles/link" "$work/outside"
ln -s "$work/outside" "$work/bundles/link/licenses"
t_assert_fails run_check valid link
t_assert_fails test -e "$work/outside/onnxruntime"

t_case 'the shared staging wrapper gathers real bundled libraries'
mkdir -p "$work/bundles/wrapped/lib" "$work/bundles/empty/lib"
cp "$work/native/libonnxruntime.so.1.2.3" "$work/bundles/wrapped/lib/"
ORT_CHAIN_WHEEL_DIR="$work/valid" STRIP=strip t_assert_ok stage_ort_wheel_licenses "$work/bundles/wrapped"
t_assert_ok cmp "$work/LICENSE" "$work/bundles/wrapped/licenses/onnxruntime/LICENSE"
ORT_CHAIN_WHEEL_DIR="$work/valid" STRIP=strip t_assert_fails stage_ort_wheel_licenses "$work/bundles/empty"
t_case 'GenAI and extensions beside ORT are not matched to an ORT wheel'
printf 'genai\n' > "$work/bundles/wrapped/lib/libonnxruntime-genai.so"
printf 'extensions\n' > "$work/bundles/wrapped/lib/libonnxruntime_extensions.so"
ORT_CHAIN_WHEEL_DIR="$work/valid" STRIP=strip t_assert_ok stage_ort_wheel_licenses "$work/bundles/wrapped"
cp "$work/bundles/wrapped/lib/libonnxruntime-genai.so" "$work/bundles/empty/lib/"
ORT_CHAIN_WHEEL_DIR="$work/valid" STRIP=strip t_assert_fails stage_ort_wheel_licenses "$work/bundles/empty"

restore_fixture() {
  local bundle="$work/bundles/$1"
  mkdir -p "$bundle/lib"
  cp "$work/native/libonnxruntime.so.1.2.3" "$work/native/libonnxruntime.so.1" \
    "$work/native/libonnxruntime_providers_shared.so" "$bundle/lib/"
}
restore_check() {
  local case_name="$1"
  shift
  python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/$case_name" \
    --strip strip --restore-unstripped "$@"
}

t_case 'native originals are restored only after all libraries and original notices match'
restore_fixture restored
printf 'separate image plugin' > "$work/bundles/restored/lib/libmigraphx-ep.so"
ORT_CHAIN_WHEEL_DIR="$work/valid" STRIP=strip t_assert_ok stage_ort_wheel_originals "$work/bundles/restored"
for name in libonnxruntime.so.1.2.3 libonnxruntime.so.1 libonnxruntime_providers_shared.so; do
  original="$name"; [ "$name" != libonnxruntime.so.1 ] || original=libonnxruntime.so.1.2.3
  t_assert_ok cmp "$work/build/$original" "$work/bundles/restored/lib/$name"
done
t_assert_eq 'separate image plugin' "$(cat "$work/bundles/restored/lib/libmigraphx-ep.so")"
t_assert_ok cmp "$work/LICENSE" "$work/bundles/restored/licenses/onnxruntime/LICENSE"
t_assert_ok python3 "$SCRIPT" --wheel-dir "$work/valid" --destination "$work/bundles/restored" \
  --strip missing-strip-for-exact --require-unstripped --library "$work/bundles/restored/lib/libonnxruntime.so.1"
ORT_CHAIN_WHEEL_DIR="$work/valid" STRIP=strip t_assert_ok stage_ort_wheel_originals "$work/bundles/restored"
t_case 'a later mismatched provider or invalid license cannot partially restore native files'
for rejected in wrong blank; do
  restore_fixture "restore-$rejected"
  ORT_CHAIN_WHEEL_DIR="$work/$rejected" STRIP=strip t_assert_fails stage_ort_wheel_originals "$work/bundles/restore-$rejected"
  t_assert_ok cmp "$work/native/libonnxruntime.so.1.2.3" "$work/bundles/restore-$rejected/lib/libonnxruntime.so.1.2.3"
  t_assert_fails test -e "$work/bundles/restore-$rejected/licenses/onnxruntime"
done

t_case 'restoration refuses external files, linked inputs, linked roots and escaped parents before writing'
mkdir -p "$work/bundles/restore-external"
t_assert_fails restore_check restore-external --library "$work/native/libonnxruntime.so.1.2.3"
t_assert_fails test -e "$work/bundles/restore-external/licenses/onnxruntime"
restore_fixture restore-linked-input
ln -s libonnxruntime.so.1.2.3 "$work/bundles/restore-linked-input/lib/libonnxruntime.so"
t_assert_fails restore_check restore-linked-input --library "$work/bundles/restore-linked-input/lib/libonnxruntime.so"
t_assert_fails test -e "$work/bundles/restore-linked-input/licenses/onnxruntime"
restore_fixture restore-root-target
ln -s restore-root-target "$work/bundles/restore-linked-root"
t_assert_fails restore_check restore-linked-root --library "$work/bundles/restore-linked-root/lib/libonnxruntime.so.1"
t_assert_fails test -e "$work/bundles/restore-root-target/licenses/onnxruntime"
mkdir -p "$work/bundles/restore-parent"
ln -s "$work/native" "$work/bundles/restore-parent/lib"
t_assert_fails restore_check restore-parent --library "$work/bundles/restore-parent/lib/libonnxruntime.so.1"
t_assert_fails test -e "$work/bundles/restore-parent/licenses/onnxruntime"
t_assert_fails cmp -s "$work/build/libonnxruntime.so.1.2.3" "$work/native/libonnxruntime.so.1.2.3"

t_case 'duplicate destinations and contradictory modes fail before original-byte publication'
restore_fixture restore-duplicate
t_assert_fails restore_check restore-duplicate --library "$work/bundles/restore-duplicate/lib/libonnxruntime.so.1" \
  --library "$work/bundles/restore-duplicate/lib/libonnxruntime.so.1"
t_assert_ok cmp "$work/native/libonnxruntime.so.1" "$work/bundles/restore-duplicate/lib/libonnxruntime.so.1"
t_assert_fails test -e "$work/bundles/restore-duplicate/licenses/onnxruntime"
t_assert_fails restore_check restore-duplicate --require-unstripped --library "$work/bundles/restore-duplicate/lib/libonnxruntime.so.1"

t_case 'the archive wrapper checks both actual packaged texts'
mkdir -p "$work/package/app/licenses"
cp -a "$work/bundles/wrapped/licenses/onnxruntime" "$work/package/app/licenses/"
tar -C "$work/package" -czf "$work/good.tar.gz" app
t_assert_ok verify_ort_wheel_package_licenses "$work/good.tar.gz" "$work/bundles/wrapped" app
printf wrong > "$work/package/app/licenses/onnxruntime/ThirdPartyNotices.txt"
tar -C "$work/package" -czf "$work/bad.tar.gz" app
t_assert_fails verify_ort_wheel_package_licenses "$work/bad.tar.gz" "$work/bundles/wrapped" app

t_case 'the AppImage wrapper checks both declared paths and the requested architecture'
cat > "$work/appimage" <<'APPIMAGE'
#!/usr/bin/env bash
set -euo pipefail
[ "$1" = --appimage-extract ]
case "$2" in usr/lib/app/licenses/onnxruntime/LICENSE|usr/lib/app/licenses/onnxruntime/ThirdPartyNotices.txt|licenses/onnxruntime/LICENSE|licenses/onnxruntime/ThirdPartyNotices.txt) ;; *) exit 2 ;; esac
mkdir -p "squashfs-root/$(dirname "$2")"
if [ "${BAD_NOTICE:-0}" = 1 ] && [[ "$2" == *ThirdPartyNotices.txt ]]; then
  printf wrong > "squashfs-root/$2"
else
  cp "$FIXTURE_LICENSES/$(basename "$2")" "squashfs-root/$2"
fi
APPIMAGE
chmod +x "$work/appimage"
export FIXTURE_LICENSES="$work/bundles/wrapped/licenses/onnxruntime"
t_assert_ok verify_ort_wheel_appimage_licenses "$work/appimage" "$work/bundles/wrapped" "$(uname -m)" usr/lib/app
BAD_NOTICE=1 t_assert_fails verify_ort_wheel_appimage_licenses "$work/appimage" "$work/bundles/wrapped" "$(uname -m)" usr/lib/app
t_assert_ok verify_ort_wheel_appimage_licenses "$work/appimage" "$work/bundles/wrapped" "$(uname -m)" .
BAD_NOTICE=1 t_assert_fails verify_ort_wheel_appimage_licenses "$work/appimage" "$work/bundles/wrapped" "$(uname -m)" .
t_summary
