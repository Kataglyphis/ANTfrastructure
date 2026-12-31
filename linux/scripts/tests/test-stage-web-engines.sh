#!/usr/bin/env bash
# stage-web-engines.py over fixture runtimes: names, hashes, LiteRT.js's two adjustments and refusals. See docs/web-ai-runtimes.md#choosing-an-engine-in-an-app
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
STAGE="${TESTS_DIR}/../lib/stage-web-engines.py"
PY="${PREFLIGHT_PYTHON:-python3}"
t_private_tmpdir
w="$(t_mktemp -d)"
THREADED=litert-web/core/wasm/litert_wasm_threaded_internal.js

# fixture <name>: the image's opencv-web, litert-web, iree-web, executorch-web and tvm-web under ${w}/<name>/lib.
fixture() {
  t="${w}/$1"
  local lib="${t}/lib" build name
  mkdir -p "${lib}"/opencv-web/{simd,threads} "${lib}"/litert-web/{core/{dist,wasm},wasm-utils/dist} "${lib}"/iree-web/{simd,threads,licenses} \
    "${lib}"/executorch-web/{{simd,threads}{,-relaxed},webgpu,licenses} "${lib}"/tvm-web/{licenses,web/dist/wasm}
  mkdir "${lib}/opencv-web/licenses"
  printf 'Apache-2.0' > "${lib}/opencv-web/LICENSE"
  printf 'zlib' > "${lib}/opencv-web/licenses/zlib-LICENSE"
  printf '5.1.0\n' > "${lib}/opencv-web/VERSION"
  for build in simd threads; do
    printf 'cv %s' "${build}" > "${lib}/opencv-web/${build}/opencv.js"
    printf '\0asm\1\0\0\0%s' "${build}" > "${lib}/opencv-web/${build}/opencv_js.wasm"
    printf 'glue %s' "${build}" > "${lib}/iree-web/${build}/iree-web.js"
    printf '\0asm\1\0\0\0iree%s' "${build}" > "${lib}/iree-web/${build}/iree-web.wasm"
  done
  for name in iree-web.mjs webgpu_imports.mjs kernel-tls.o LICENSE licenses/flatcc-LICENSE; do printf 'iree %s' "${name}" > "${lib}/iree-web/${name}"; done
  printf '3.15.0\n' > "${lib}/iree-web/VERSION"
  for build in {simd,threads}{,-relaxed} webgpu; do
    printf 'et %s' "${build}" > "${lib}/executorch-web/${build}/executorch-web.js"
    printf '\0asm\1\0\0\0et%s' "${build}" > "${lib}/executorch-web/${build}/executorch-web.wasm"
  done
  for name in executorch-web/LICENSE executorch-web/licenses/XNNPACK-LICENSE tvm-web/LICENSE tvm-web/licenses/tvm-NOTICE tvm-web/tvmjs.js tvm-web/web/dist/wasm/wasm_runtime.bc; do
    printf '%s' "${name}" > "${lib}/${name}"
  done
  printf '1.7.0\n' > "${lib}/executorch-web/VERSION"
  printf '0.27.0\n' > "${lib}/tvm-web/VERSION"
  printf '{"version": "2.6.0"}' > "${lib}/litert-web/core/package.json"
  printf 'import { x } from "@litertjs/wasm-utils";\n' > "${lib}/litert-web/core/dist/index.js"
  printf 'export const x = 1;\n' > "${lib}/litert-web/wasm-utils/dist/index.js"
  for name in internal compat_internal jspi_internal threaded_internal; do
    printf '_scriptName = self.location.href;' > "${lib}/litert-web/core/wasm/litert_wasm_${name}.js"
    printf '\0asm\1\0\0\0%s' "${name}" > "${lib}/litert-web/core/wasm/litert_wasm_${name}.wasm"
  done
}
stage() { "${PY}" -I "${STAGE}" --source "${t}/lib" --out "${t}/out" "$@" > "${t}/log" 2>&1; }
mf() { t_json "${t}/out/$1/manifest.json" "$2"; }
# refuses <engine> <text>: staging it fails, names why and leaves nothing behind.
refuses() {
  stage --engine "$1"
  t_assert_eq 1 "$?" "$(cat "${t}/log")"
  t_assert_contains "$(cat "${t}/log")" "$2"
  t_assert_eq "" "$(ls -A "${t}/out" 2>/dev/null)" "nothing half staged"
}

t_case "the five engines land under a path named by their bytes, each file with its hash and size"
fixture whole
stage
t_assert_eq 0 "$?" "$(cat "${t}/log")"
t_assert_eq "1 opencv 5.1.0 simd threads" "$(mf opencv "m['schema_version'], m['engine'], m['version'], *(b['build'] for b in m['builds'])")"
t_assert_eq "1 litert 2.6.0 core" "$(mf litert "m['schema_version'], m['engine'], m['version'], *(b['build'] for b in m['builds'])")"
t_assert_eq "1 iree 3.15.0 simd threads" "$(mf iree "m['schema_version'], m['engine'], m['version'], *(b['build'] for b in m['builds'])")"
t_assert_eq "1 executorch 1.7.0 simd threads simd-relaxed threads-relaxed webgpu" "$(mf executorch "m['schema_version'], m['engine'], m['version'], *(b['build'] for b in m['builds'])")"
t_assert_eq "1 tvm 0.27.0 runtime" "$(mf tvm "m['schema_version'], m['engine'], m['version'], *(b['build'] for b in m['builds'])")"
for i in 0 1 2 3 4; do
  t_assert_eq "LICENSE:license XNNPACK-LICENSE:license executorch-web.js:runtime executorch-web.wasm:runtime" \
    "$(mf executorch "' '.join(f['file'] + ':' + f['role'] for f in m['builds'][${i}]['files'])")" "each build carries every licence text"
done
t_assert_eq "LICENSE:license tvm-NOTICE:license tvmjs.js:runtime" \
  "$(mf tvm "' '.join(f['file'] + ':' + f['role'] for f in m['builds'][0]['files'])")" "the .bc parts are the compiler's"
for i in 0 1; do
  t_assert_eq "LICENSE:license flatcc-LICENSE:license iree-web.js:runtime iree-web.mjs:runtime iree-web.wasm:runtime webgpu_imports.mjs:runtime" \
    "$(mf iree "' '.join(f['file'] + ':' + f['role'] for f in m['builds'][${i}]['files'])")" "a build's folder is all a page loads, and the kernel object is the compiler's"
  t_assert_eq "LICENSE:license opencv.js:runtime opencv_js.wasm:runtime zlib-LICENSE:license" \
    "$(mf opencv "' '.join(f['file'] + ':' + f['role'] for f in m['builds'][${i}]['files'])")" "each build carries every licence text"
done
t_assert_eq "10 core.js wasm-utils.js" "$(mf litert "len(m['builds'][0]['files']), *(f['file'] for f in m['builds'][0]['files'] if 'wasm_' not in f['file'])")"
t_assert_eq "ok ok ok ok ok ok ok ok ok ok ok" "$("${PY}" -I - "${t}/out" <<'PY'
import hashlib
import json
import pathlib
import re
import sys

out = pathlib.Path(sys.argv[1])
for engine in ("opencv", "iree", "executorch", "tvm", "litert"):
    for build in json.loads((out / engine / "manifest.json").read_text())["builds"]:
        files = {f["file"]: (f["sha256"], f["size"]) for f in build["files"]}
        real = {p.name: (hashlib.sha256(p.read_bytes()).hexdigest(), p.stat().st_size) for p in (out / build["path"]).iterdir()}
        print("ok" if files == real and re.fullmatch(engine + "/[0-9a-f]{16}/", build["path"]) else f"{files} {real}", end=" " if build["build"] != "core" else "")
PY
)" "the manifest names the bytes on disk"

t_case "a changed file moves the path, so a browser never mixes two versions"
before="$(mf opencv "m['builds'][0]['path']"), $(mf opencv "m['builds'][1]['path']")"
fixture changed
printf 'cv simd 2' > "${t}/lib/opencv-web/simd/opencv.js"
stage --engine opencv
after="$(mf opencv "m['builds'][0]['path']"), $(mf opencv "m['builds'][1]['path']")"
t_assert_eq "${before#*, }" "${after#*, }" "the untouched build keeps its path"
t_assert_eq 1 "$([ "${before%, *}" != "${after%, *}" ] && echo 1)" "${before} ${after}"
t_assert_eq "" "$(ls -d "${t}/out/litert" 2>/dev/null)" "--engine stages that engine alone"

t_case "two builds with the same bytes get a path each"
fixture same
cp "${t}"/lib/opencv-web/simd/* "${t}/lib/opencv-web/threads/"
stage --engine opencv
t_assert_eq "0 2" "$? $(mf opencv "len({b['path'] for b in m['builds']})")" "$(cat "${t}/log")"

t_case "LiteRT.js gets a relative import and starts its threads from its own file"
t="${w}/whole"
at="${t}/out/$(mf litert "m['builds'][0]['path']")"
t_assert_eq 'import { x } from "./wasm-utils.js";' "$(cat "${at}core.js")"
t_assert_eq '_scriptName = self.Module?.mainScriptUrlOrBlob ?? self.location.href;' "$(cat "${at}litert_wasm_threaded_internal.js")"
t_assert_eq '_scriptName = self.location.href;' "$(cat "${at}litert_wasm_internal.js")" "the other builds start no thread"

t_case "a release that moved either text is refused here, not at a visitor"
fixture import
printf 'import { x } from "@litertjs/other";\n' > "${t}/lib/litert-web/core/dist/index.js"
refuses litert 'no longer has one from "@litertjs/wasm-utils"'
fixture threads
printf '_scriptName = import.meta.url;' > "${t}/lib/${THREADED}"
refuses litert "no longer has one _scriptName = self.location.href"
fixture twice
printf '_scriptName = self.location.href;_scriptName = self.location.href;' > "${t}/lib/${THREADED}"
refuses litert "no longer has one _scriptName"

t_case "a missing file, a module that is no WebAssembly and a second staging are refused"
fixture gone
mv "${t}/lib/opencv-web/threads/opencv_js.wasm" "${t}/elsewhere"
refuses opencv "opencv_js.wasm is not a regular file"
fixture unlicensed
mv "${t}/lib/opencv-web/licenses/zlib-LICENSE" "${t}/elsewhere"
refuses opencv "opencv-web/licenses holds no text"
mv "${t}/lib/iree-web/licenses/flatcc-LICENSE" "${t}/elsewhere"
refuses iree "iree-web/licenses holds no text"
mv "${t}/lib/executorch-web/licenses/XNNPACK-LICENSE" "${t}/elsewhere"
refuses executorch "executorch-web/licenses holds no text"
mv "${t}/lib/tvm-web/licenses/tvm-NOTICE" "${t}/elsewhere"
refuses tvm "tvm-web/licenses holds no text"
fixture page
printf '<!doctype html>' > "${t}/lib/opencv-web/simd/opencv_js.wasm"
refuses opencv "is not a WebAssembly v1 module"
t="${w}/whole"
stage --engine opencv
t_assert_eq 1 "$?"
t_assert_contains "$(cat "${t}/log")" "exists; remove it before staging"

t_summary
