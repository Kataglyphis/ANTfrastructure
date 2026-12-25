#!/usr/bin/env bash
# gpu-runtime-provenance.py over a fake artifact and image, and check-gpu-runtime.sh's probe and verdict over the record it writes.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/Dockerfile.amd linux/Dockerfile.nvidia
source "${TESTS_DIR}/../06-packaging/check-gpu-runtime.sh"
GEN="${TESTS_DIR}/../06-packaging/gpu-runtime-provenance.py"
DEBS="${TESTS_DIR}/../06-packaging/gpu_vendor_debs.py"
SHA_A="$(printf a | sha256sum | cut -d' ' -f1)"
SHA_B="$(printf b | sha256sum | cut -d' ' -f1)"
WORK="$(t_mktemp -d)"
CUDNN=usr/lib/x86_64-linux-gnu/libcudnn.so.9.29.0
CUDART=usr/local/cuda-13.5/lib64/libcudart.so.13.5.0
NVVM=usr/local/cuda-13.5/nvvm/lib64/libnvvm.so.4.0.0

# <artifact> [nolib|nonotice|nodebs]: a dpkg root with two NVIDIA packages and one Ubuntu one; /opt/cuda is an absolute link, as alternatives make them.
_fake_artifact() {
  local r="$1" leave="${2:-}"
  mkdir -p "${r}/usr/lib/x86_64-linux-gnu" "${r}/usr/share/doc/libcudnn9" "${r}/usr/local/cuda-13.5/lib64" "${r}/usr/local/cuda-13.5/nvvm/lib64" "${r}/var/lib/dpkg/info" "${r}/bin" "${r}/opt"
  mkdir -p "${r}/usr/share/doc/kataglyphis-gpu-debs"
  [ "${leave}" = nodebs ] || printf 'package\tversion\tarchitecture\tsha256\tevidence\ncuda-cudart-13-5\t13.5.0-1\tamd64\t%s\tapt-index\nlibcudnn9\t9.29.0.40-1\tamd64\t%s\tapt-index\n' \
    "${SHA_A}" "${SHA_B}" > "${r}/usr/share/doc/kataglyphis-gpu-debs/nvidia.tsv"
  [ "${leave}" = nolib ] || { printf 'cudnn\n' > "${r}/${CUDNN}"; printf 'cudart\n' > "${r}/${CUDART}"; printf 'nvvm\n' > "${r}/${NVVM}"; }
  [ "${leave}" = nonotice ] || { printf 'cudnn license\n' > "${r}/usr/share/doc/libcudnn9/copyright"; printf 'cuda eula\n' > "${r}/usr/local/cuda-13.5/EULA.txt"; }
  ln -s libcudnn.so.9.29.0 "${r}/usr/lib/x86_64-linux-gnu/libcudnn.so.9"
  ln -s /usr/local/cuda-13.5 "${r}/opt/cuda"
  printf 'zlib\n' > "${r}/usr/lib/x86_64-linux-gnu/libz.so.1"
  printf '%s  %s\n' "$(printf 'cudnn\n' | md5sum | cut -d' ' -f1)" "${CUDNN}" > "${r}/var/lib/dpkg/info/libcudnn9:amd64.md5sums"
  printf '%s  %s\n' "$(printf 'other\n' | md5sum | cut -d' ' -f1)" "${NVVM}" > "${r}/var/lib/dpkg/info/cuda-cudart-13-5:amd64.md5sums"
  cat > "${r}/bin/dpkg-query" <<EOF
#!/usr/bin/env bash
[ "\$1" = "--admindir=${r}/var/lib/dpkg" ] || { echo "admindir \$1" >&2; exit 2; }
case "\$2" in
  -W) printf 'installed\tlibcudnn9\t9.29.0.40-1\tamd64\t\t\tcudatools <cudatools@nvidia.com>\n'
      printf 'installed\tcuda-cudart-13-5\t13.5.0-1\tamd64\tcuda-cudart\t13.5.0-1\tcudatools <cudatools@nvidia.com>\n'
      printf 'installed\tzlib1g\t1:1.3\tamd64\tzlib\t1:1.3\tUbuntu Developers <ubuntu-devel-discuss@lists.ubuntu.com>\n'
      printf 'config-files\tcuda-old\t1\tamd64\t\t\tx@nvidia.com\n' ;;
  -L) case "\$3" in
        libcudnn9) printf '/.\n/${CUDNN}\n/usr/lib/x86_64-linux-gnu/libcudnn.so.9\n/usr/share/doc/libcudnn9/copyright\n' ;;
        cuda-cudart-13-5) printf '/opt/cuda/lib64/libcudart.so.13.5.0\n/${NVVM}\n/usr/local/cuda-13.5/EULA.txt\n' ;;
      esac ;;
esac
EOF
  chmod +x "${r}/bin/dpkg-query"
}
# <artifact> <image>: the payload copy, with libnvvm replaced as a cross staging replaces it and libz left behind.
_fake_image() {
  mkdir -p "$2/usr/lib/x86_64-linux-gnu" "$2/usr/local"
  cp -a "$1/usr/local/cuda-13.5" "$2/usr/local/"
  cp -a "$1/${CUDNN}" "$1/usr/lib/x86_64-linux-gnu/libcudnn.so.9" "$2/usr/lib/x86_64-linux-gnu/"
  printf 'staged nvvm\n' > "$2/${NVVM}"
}
# <artifact> <image> <vendor>: the generator as the package stage runs it.
_gen() { python3 -I "${GEN}" "$3" --root "$1" --dest "$2" --dpkg-query "$1/bin/dpkg-query"; }
# <image>: the probe with every image path moved under the fake image.
_probe() {
  sed "s#d=\"/usr/share/doc/kataglyphis-gpu-runtime/#d=\"$1/usr/share/doc/kataglyphis-gpu-runtime/#; s#\[ \"\${shipped}\" = yes \] || continue#&; p=\"$1\${p}\"#" \
    <<< "$(gpu_provenance_probe_script)" | bash 2>/dev/null
}
# <image>: the provenance verdict of an nvidia image.
_judge() { gpu_provenance_verdict "GPUR ENABLE true false false"$'\n'"$(_probe "$1")"; }
_bad() { printf '%s\n' "$1" | grep -c '^BAD' || true; }

t_case "the generator records the vendor's installed packages, the libraries the image ships and every notice text"
A="${WORK}/artifact"; I="${WORK}/image"; _fake_artifact "${A}"; _fake_image "${A}" "${I}"
out="$(_gen "${A}" "${I}" nvidia 2>&1)"; rc=$?
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "${out}" "GPU-PROVENANCE nvidia: 2 packages, 3 shipped shared objects (1 replaced), 2 notice texts, 2 .deb hashes"
D="${I}/usr/share/doc/kataglyphis-gpu-runtime/nvidia"
t_assert_contains "$(cat "${D}/packages.tsv")" $'cuda-cudart-13-5\t13.5.0-1\tamd64\tcuda-cudart\t13.5.0-1\tcudatools <cudatools@nvidia.com>'
t_assert_contains "$(cat "${D}/packages.tsv")" $'libcudnn9\t9.29.0.40-1\tamd64\tlibcudnn9\t9.29.0.40-1\t' "no source field means the package is its own source"
t_assert_eq 0 "$(grep -c -e zlib1g -e cuda-old "${D}/packages.tsv")" "neither an Ubuntu package nor a removed one"
t_assert_contains "$(cat "${D}/libraries.tsv")" $'\tyes\tyes\tlibcudnn9\t/'"${CUDNN}" "md5sums vouch for the bytes"
t_assert_contains "$(cat "${D}/libraries.tsv")" $'\t-\tyes\tcuda-cudart-13-5\t/'"${CUDART}" "an absolute link is read under the artifact, and no md5sums line reads as '-'"
t_assert_contains "$(cat "${D}/libraries.tsv")" $'\tno\treplaced\tcuda-cudart-13-5\t/'"${NVVM}" "a changed file and a replaced copy are both said"
t_assert_eq 0 "$(grep -c -e 'libcudnn.so.9$' -e libz "${D}/libraries.tsv")" "neither a link nor a library the image leaves out"
t_assert_eq "cuda eula" "$(cat "${D}/notices/cuda-cudart-13-5/usr__local__cuda-13.5__EULA.txt")"
t_assert_eq "cudnn license" "$(cat "${D}/notices/libcudnn9/usr__share__doc__libcudnn9__copyright")"
t_assert_contains "$(cat "${D}/debs.tsv")" $'libcudnn9\t9.29.0.40-1\tamd64\t'"${SHA_B}" "each package names the .deb the GPU stage installed"

t_case "a record that cannot say what ships fails loudly"
t_assert_contains "$(_gen "${A}" "${I}" nvidia 2>&1)" "exists: the record is written once"
t_assert_contains "$(_gen "${A}" "${I}" amd 2>&1)" "GPU-PROVENANCE FAIL: no installed amd package"
_fake_artifact "${WORK}/nonotice" nonotice; _fake_image "${WORK}/nonotice" "${WORK}/nonotice-image"
t_assert_contains "$(_gen "${WORK}/nonotice" "${WORK}/nonotice-image" nvidia 2>&1)" "own no license or notice text"
_fake_artifact "${WORK}/bare"; mkdir -p "${WORK}/bare-image"
t_assert_contains "$(_gen "${WORK}/bare" "${WORK}/bare-image" nvidia 2>&1)" "ships none of the nvidia packages' shared objects as packaged"
_fake_artifact "${WORK}/nodebs" nodebs; _fake_image "${WORK}/nodebs" "${WORK}/nodebs-image"
t_assert_contains "$(_gen "${WORK}/nodebs" "${WORK}/nodebs-image" nvidia 2>&1)" "the GPU stage recorded no nvidia .deb hashes"
_fake_artifact "${WORK}/onedeb"; _fake_image "${WORK}/onedeb" "${WORK}/onedeb-image"
sed -i '/^libcudnn9/d' "${WORK}/onedeb/usr/share/doc/kataglyphis-gpu-debs/nvidia.tsv"
t_assert_contains "$(_gen "${WORK}/onedeb" "${WORK}/onedeb-image" nvidia 2>&1)" "the GPU stage recorded no .deb hash for libcudnn9 9.29.0.40-1 (amd64)"

t_case "the GPU stage names each vendor .deb by its index hash, or by the staged file dpkg installed"
S="${WORK}/stubs"; mkdir -p "${S}"
printf '%s\n' '#!/usr/bin/env bash' \
  "printf 'installed\\tlibcudnn9\\t9.29.0.40-1\\tamd64\\t\\t\\tcudatools <cudatools@nvidia.com>\\n'" \
  "printf 'installed\\tnv-tensorrt-local-repo\\t1.0-1\\tamd64\\t\\t\\tcudatools <cudatools@nvidia.com>\\n'" \
  "printf 'installed\\tzlib1g\\t1:1.3\\tamd64\\tzlib\\t1:1.3\\tUbuntu Developers <x@lists.ubuntu.com>\\n'" > "${S}/dpkg-query"
printf '%s\n' '#!/usr/bin/env bash' "echo call >> '${WORK}/apt-cache-calls'" 'case " $* " in *" libcudnn9:amd64=9.29.0.40-1 "*) ;; *) exit 0 ;; esac' \
  'p() { printf "Package: libcudnn9\nVersion: %s\nArchitecture: %s\nSHA256: %s\n\n" "$@"; }' \
  'p 9.29.0.40-1 amd64 "${FIRST}"; p 9.29.0.40-1 amd64 "${SECOND:-${FIRST}}"; p 9.0.0-1 amd64 "$(printf %064d 0)"; p 9.29.0.40-1 arm64 "$(printf %064d 1)"' > "${S}/apt-cache"
printf '%s\n' '#!/usr/bin/env bash' 'case "$3" in Package) echo nv-tensorrt-local-repo ;; Version) echo 1.0-1 ;; Architecture) echo amd64 ;; esac' > "${S}/dpkg-deb"
chmod +x "${S}/dpkg-query" "${S}/apt-cache" "${S}/dpkg-deb"
printf b > "${WORK}/local-repo.deb"
_debs() { PATH="${S}:${PATH}" FIRST="${SHA_A}" python3 -I "${DEBS}" "${V:-nvidia}" --dest "${WORK}/gpu" "$@" 2>&1; }
T="${WORK}/gpu/usr/share/doc/kataglyphis-gpu-debs/nvidia.tsv"
t_assert_contains "$(_debs --deb "${WORK}/local-repo.deb")" "GPU-DEBS nvidia: 2 .deb hashes"
t_assert_contains "$(cat "${T}")" $'libcudnn9\t9.29.0.40-1\tamd64\t'"${SHA_A}"$'\tapt-index'
t_assert_contains "$(cat "${T}")" $'nv-tensorrt-local-repo\t1.0-1\tamd64\t'"${SHA_B}"$'\tstaged-file'
t_assert_eq 0 "$(grep -c zlib1g "${T}")" "an Ubuntu package is not the vendor's"
t_assert_eq 1 "$(wc -l < "${WORK}/apt-cache-calls" | tr -d ' ')" "one apt start for all packages: AMD's 264 took 7 minutes one by one"
t_assert_contains "$(_debs --deb "${WORK}/absent.deb")" "GPU-DEBS FAIL: no .deb hash for 1 nvidia package(s): nv-tensorrt-local-repo 1.0-1"
t_assert_contains "$(SECOND="${SHA_B}" _debs --deb "${WORK}/local-repo.deb")" "the apt indexes list 2 different .deb hashes"
t_assert_contains "$(V=amd _debs)" "GPU-DEBS FAIL: no installed amd package"

t_case "both GPU Dockerfiles record their .deb hashes with the one shared script, bound alone"
for f in nvidia amd; do
  t_assert_contains "$(tr -d '\r' < "${TESTS_DIR}/../../Dockerfile.${f}")" "--mount=type=bind,source=linux/scripts/06-packaging/gpu_vendor_debs.py,target=/tmp/gpu_vendor_debs.py,ro"
  t_assert_contains "$(tr -d '\r' < "${TESTS_DIR}/../../Dockerfile.${f}")" "python3 -I /tmp/gpu_vendor_debs.py ${f}"
done
t_assert_contains "$(tr -d '\r' < "${TESTS_DIR}/../../Dockerfile.amd")" "setup-rocm-repo.sh python3 -I /tmp/gpu_vendor_debs.py amd" \
  "a record after the script finds no AMD index: the script removes the sources"

t_case "the probe re-hashes the shipped record, and the verdict passes it"
p="$(_probe "${I}")"
t_assert_contains "${p}" "GPUR PROV_nvidia 2 2 2"
t_assert_contains "${p}" "GPUR PROVLIBS_nvidia 2" "the replaced libnvvm is not counted"
v="$(_judge "${I}")"
t_assert_eq 0 "$(_bad "${v}")" "${v}"
t_assert_contains "${v}" "OK 2 shipped nvidia shared objects match their record"
t_assert_contains "${v}" "OK each nvidia package names its .deb SHA-256"
t_assert_contains "$(gpu_runtime_probe_script)" 'd="/usr/share/doc/kataglyphis-gpu-runtime/${v}"' "the smoke probe carries it"

t_case "a changed library, an edited notice or a missing record is a finding"
printf 'patched\n' > "${I}/${CUDART}"
printf 'edited\n' >> "${D}/notices/libcudnn9/usr__share__doc__libcudnn9__copyright"
v="$(_judge "${I}")"
t_assert_contains "${v}" "BAD ${I}/${CUDART} differs from the nvidia package bytes it was recorded with" "the fake image prefixes the path"
t_assert_contains "${v}" "BAD the nvidia notice copy notices/libcudnn9/usr__share__doc__libcudnn9__copyright differs from its recorded hash"
mv "${I}/${CUDNN}" "${WORK}/"
t_assert_contains "$(_judge "${I}")" "BAD ${I}/${CUDNN} differs" "a recorded library a later step removed"
t_assert_contains "$(_judge "${I}")" "BAD no shipped shared object matches the nvidia record"
t_assert_contains "$(gpu_provenance_verdict "GPUR ENABLE false true false")" "BAD no amd provenance record under /usr/share/doc/kataglyphis-gpu-runtime"
t_assert_contains "$(gpu_provenance_verdict "GPUR ENABLE true false false"$'\n'"GPUR PROV_nvidia 3 2 2"$'\n'"GPUR PROVLIBS_nvidia 4")" \
  "BAD 2 of 3 nvidia packages name their .deb SHA-256"
t_assert_contains "$(gpu_provenance_verdict "GPUR ENABLE true false false"$'\n'"GPUR PROV_nvidia 3 2"$'\n'"GPUR PROVLIBS_nvidia 4")" \
  "BAD 0 of 3 nvidia packages name their .deb SHA-256" "a record from before the .deb hashes"
t_assert_contains "$(gpu_provenance_verdict "GPUR ENABLE true false false"$'\n'"GPUR PROV_nvidia 3 0"$'\n'"GPUR PROVLIBS_nvidia 4")" \
  "BAD the nvidia record ships no notice text"
t_assert_contains "$(gpu_provenance_verdict "GPUR ENABLE false false false"$'\n'"GPUR PROV_nvidia 3 2")" \
  "BAD an image without the nvidia stack carries its provenance record"
t_assert_eq 0 "$(_bad "$(gpu_provenance_verdict "GPUR ENABLE false false false")")" "a CPU image needs no record"
t_assert_contains "$(t_fn_src "${TESTS_DIR}/../06-packaging/check-gpu-runtime.sh" gpu_runtime_verdict)" 'gpu_provenance_verdict "$1"' "every image is judged"

t_case "the package stage writes the record from the artifact, after every payload copy"
COPY="${TESTS_DIR}/../06-packaging/copy-media-payloads.sh"
t_assert_contains "$(t_fn_src "${COPY}" main)" $'publish_llvm_target_ld_path\n  record_gpu_provenance\n}' "after every copy"
for v in nvidia amd; do
  t_assert_contains "$(t_fn_src "${COPY}" record_gpu_provenance)" "python3 -I \"\${gen}\" ${v} --root \"\${SRCPREFIX:-/}\" --dest \"\$(_dest /)\" || return 1"
done
_record() { eval "$(t_fn_src "${COPY}" record_gpu_provenance)"; python3() { echo "python3 $*"; }; _dest() { printf '/image%s' "$1"; }; SRCPREFIX=/art record_gpu_provenance | sed "s#^python3 -I [^ ]*/##"; }
t_assert_eq "gpu-runtime-provenance.py amd --root /art --dest /image/" "$(ENABLE_AMD=true ENABLE_NVIDIA=false _record)" "a rocm image records AMD's stack alone"
t_assert_eq "gpu-runtime-provenance.py nvidia --root /art --dest /image/" "$(ENABLE_NVIDIA=true _record)" "an nvidia image records NVIDIA's stack alone"
t_assert_eq "" "$(_record)" "a CPU image records nothing"
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.package")" "linux/scripts/06-packaging/gpu-runtime-provenance.py linux/scripts/06-packaging/gpu_vendor_debs.py linux/scripts/lib/log-bootstrap.sh /tmp/"

t_summary
