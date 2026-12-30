<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# AI runtimes for the browser in the Linux image

`:latest` ships the browser runtimes as plain files, the same on every arch. Copy a folder into your site; do not load it
from a CDN. To compile your own C++ for the browser, use the [Emscripten](#emscripten) beside them.

| Folder under `/usr/local/lib` | Package | Runs |
|---|---|---|
| `onnxruntime-web` | ONNX Runtime Web, built by the chain | ONNX models ([loader](docs-sites.md#loading-ort-web-in-an-app)) |
| `litert-web` | `@litertjs/core` with `tfjs-interop` and `wasm-utils` | LiteRT (`.tflite`) models |
| `litert-lm-web/core` | `@litert-lm/core`, LiteRT-LM's own web package | Language models (`.litertlm`) |
| `litert-lm-web` | `@mediapipe/tasks-genai`, the older LLM runtime | Language models (`.task`, `.litertlm`) |
| `opencv-web/simd`, `opencv-web/threads` | OpenCV.js, built by the chain | Image processing and ONNX models through `cv.dnn` |
| `iree-web/simd`, `iree-web/threads` | IREE's runtime, built by the chain | Models [compiled beforehand](#iree) (`.vmfb`) |

The two LLM runtimes sit side by side because apps still use the older one. Start a new app on `@litert-lm/core`. Upstream
calls it an early preview.

## Choosing an engine in an app

[`web-engines.mjs`](../shared/web/javascript/web-engines.mjs) puts ONNX Runtime Web, OpenCV.js, LiteRT.js and IREE
behind one interface, so a visitor can pick what runs a model. Use it in a module worker:

```js
import { openEngine, probeEngines } from './web-engines.mjs';
const choices = await probeEngines({ base });
const model = await openEngine({ engine: 'opencv', device: 'cpu', base, model: bytes, dims: [1, 3, 640, 640] });
const { dims, data } = await model.run(pixels);
model.release();
```

| `engine` | `device` | Model file |
|---|---|---|
| `ort` | `auto`, `gpu`, `cpu`, `npu` | ONNX |
| `opencv` | `cpu` | ONNX |
| `litert` | `gpu`, `cpu`, `npu` | `.tflite` |
| `iree` | `gpu`, `cpu` | `.vmfb`, one per target |

- `probeEngines` returns every row above with `ready`, and a `note` when it is not: `not-staged`, `no-webgpu` or WebNN's
  [own note](#webnn-and-the-npu). It fetches the manifests only.
- `planEngine` takes the same `engine`, `device` and `base` and answers the provenance `openEngine` would have, before any
  download.
- `auto` takes the GPU when a real one answers, else the CPU build. Every other device runs or is refused; nothing falls
  back in silence.
- `model.provenance` names the build and version that ran.
- A model has one float input. `run` answers its first output, or the one named by `output`. A `.vmfb` keeps no names, so
  give IREE the output's position.
- For IREE, ask `planEngine` first: its `target` names the `.vmfb` this browser needs.
- LiteRT.js loads once per worker. Start a new worker to change its device.

Stage the engines beside the app. Each file goes under a path named by its bytes, and the module compares its sha256 with
the manifest before it runs:

```bash
python3 -I linux/scripts/lib/stage-ort-web.py --out <site>
python3 -I linux/scripts/lib/stage-web-engines.py --out <site>
```

The second script adjusts two lines of LiteRT.js, which else runs in no module worker: a package import by name, and the
script its threads start from. It refuses a release that moved either line.

`node linux/scripts/web-engines-check.js --site <site>` runs every engine that is ready in headless Chrome, each on a small
model with a known answer. `--browser webnn` or `webgpu` picks the browser, `--plain` leaves out the isolation headers, and
`--require ort/cpu,opencv/cpu` fails when one of them cannot run. IREE's rows need `--iree-models`, a folder with
`lib/iree-web-probe.mlir` [compiled](#iree) for each target.

To run your own worker with a visitor's choice, give
[`ort-web-loader-check.js --worker`](docs-sites.md#loading-ort-web-in-an-app) `--backend opencv`: each request then carries
`"backend"`.

### The image gate

`smoke-web-engines.sh <image> <arch>` stages the engines out of a built image and runs each one in that image's Chrome: on
an isolated page with threads, on a plain page, through WebNN, and IREE through WebGPU. The image's own `iree-compile` makes
IREE's model first, so the gate covers the compiler too. `build-runtime-manifest.sh` runs it on every wrapper
after the runtime smoke, and a red run publishes nothing. It covers amd64 only, as no other image has Chrome for Testing,
and its GPU is Chrome's software adapter, never a real one.

## Using `@litert-lm/core`

Copy `litert-lm-web/core` and `litert-lm-web/utils`. The package imports `@litertjs/utils` by name, so a page without a
bundler needs an import map:

```html
<script type="importmap">
{"imports": {"@litert-lm/core": "/lm/core/dist/index.js", "@litertjs/utils": "/lm/utils/dist/index.js"}}
</script>
<script type="module">
  import { Engine, loadLiteRtLm } from '@litert-lm/core';
  await loadLiteRtLm('/lm/core/wasm');
  const engine = await Engine.create({ model: '/models/chat.litertlm' });
</script>
```

Call `loadLiteRtLm` with your own path before `Engine.create`. Without that call the package fetches its WebAssembly from
`cdn.jsdelivr.net`. The folder form picks one of four builds by what the browser supports.

## WebNN and the NPU

WebNN is the browser's way to an NPU. ONNX Runtime Web's `jspi` and `asyncify` builds and LiteRT.js have it built in.
Chrome and Edge keep it behind the flag `--enable-features=WebMachineLearningNeuralNetwork`, so treat it as an experiment.

Ask [the loader](docs-sites.md#loading-ort-web-in-an-app) for it by device: `npu`, `gpu` or `cpu`.

```js
const loaded = await loadOrtWeb({ base, webnn: 'npu' });
const session = await createSession(loaded, model, { options: { graphOptimizationLevel: 'disabled' } });
```

- The loader never picks WebNN unasked. Without it, the loader takes its usual build, and `provenance.webnn.note` says
  why: `no-webnn`, `webnn-error` or `webnn-timeout`.
- The device is a wish. `provenance.webnn.accelerated` is all the browser tells about the chip, and `null` when it tells
  nothing. Chrome on Linux runs every WebNN device on the CPU.
- `provenance.session` counts the nodes WebNN ran. The CPU runs the rest.
- `unknown-device` refuses any other device. `webnn-build` refuses `build: 'cpu'`, which has no WebNN.
- Try a large model with graph optimization off first. With it on, ORT 1.31.1 aborts while it creates the DEIM session, and
  the page must load ORT again.

`ort-web-loader-check.js --case webnn` turns the flag on; `--case no-webnn` asks for the NPU without it.

## OpenCV.js

`opencv-web` is OpenCV at the image's own version, built for the browser with the `dnn` module in it. Pick a build by page:

| Folder | Needs | Use it when |
|---|---|---|
| `simd` | WebAssembly SIMD | the page is not cross-origin isolated, or you are not sure |
| `threads` | SIMD and a [cross-origin isolated](https://developer.mozilla.org/docs/Web/API/Window/crossOriginIsolated) page | the page sends the COOP and COEP headers |

With threads the DEIM detector took 79 ms instead of 226 ms on four cores in Chrome 158, and blur and resize ran about 3.5
times as fast. `medianBlur` gains nothing.

Copy one folder and keep `opencv.js` beside `opencv_js.wasm`. The script sets `cv` once it is loaded:

```js
const cv = await window.cv;
cv.FS_createDataFile('/', 'model.onnx', bytes, true, false, false);
const net = cv.readNetFromONNX('/model.onnx');
net.setInput(cv.blobFromImage(image, 1 / 255, new cv.Size(640, 640), new cv.Scalar(0, 0, 0), true, false));
const output = net.forward();
```

- `dnn` runs on the CPU only. For the GPU or an NPU use ONNX Runtime Web or LiteRT.js.
- OpenCV's own `--webnn` switch stays off: the pinned Emscripten ships no WebNN.
- Call `delete()` on every `Mat` and net you made. JavaScript does not free WebAssembly memory.

`build-opencv-web.sh` builds both with the Emscripten that ONNX Runtime Web is pinned to. It then runs each build in Node: a
colour conversion and a small ONNX model with a known answer. A wrong answer fails the image build.

`opencv-web/licenses` holds the texts of the libraries linked in, by OpenCV's own list, and `opencv-web/VERSION` the version.
The staging script puts every text beside each build.

## IREE

IREE compiles a model before the page loads it. `iree-web` is the runtime for such a module at the image's own IREE version:
0.5 MB of WebAssembly, on the CPU or through WebGPU. It has no way to an NPU.

A module fits one target, so compile one for each kind of page you serve:

```bash
python3 linux/scripts/lib/compile-iree-web.py detector.onnx --out <site>/models
```

| Module | Runs on |
|---|---|
| `simd.vmfb` | the CPU, on any page |
| `threads.vmfb` | the CPU with up to eight threads, on a [cross-origin isolated](https://developer.mozilla.org/docs/Web/API/Window/crossOriginIsolated) page |
| `webgpu.vmfb` | the GPU, on any page with WebGPU |

- An ONNX model needs fixed dimensions, and a Python with `onnx` on top of the image's own packages, such as ModelANT's build
  environment. An `.mlir` file needs neither.
- `--target` compiles one module only. `webgpu` needs the amd64 image: its `iree-compile` is the only one built with that
  target.
- Without `web-engines.mjs`, import `openIree` from `iree-web/iree-web.mjs`. Pass `gpuDevice` to share a WebGPU device.
- A GPU has no 64-bit integers, so WebGPU modules compute them in 32 bits.

The DEIM detector gives the same boxes as ONNX Runtime on both. In Chrome it took about 500 ms on one thread and 150 ms on
four. WebGPU has run on Chrome's software adapter only, so there is no speed to quote for a real GPU.

`build-iree-web.sh` builds both runtimes with the Emscripten of ONNX Runtime Web. IREE's browser support is new and upstream
has no CMake build of it, so ours adds a small C interface, and `patches/iree` carries
[five fixes](upstream-patches-ml-evidence.md#172-to-177-iree-in-the-browser). The compile tool sets the flags a browser needs; do not
call `iree-compile` without them.

## Emscripten

`:latest` ships Emscripten on every arch, so your own C and C++ builds for the browser need no download. It is the release
ONNX Runtime Web is built with. `emcc`, `em++`, `emcmake` and the rest are on `PATH`:

```bash
em++ -O3 -msimd128 -pthread app.cpp -o app.mjs
emcmake cmake -S . -B build && cmake --build build
```

`EMSCRIPTEN_ROOT` names the folder with the scripts and the CMake toolchain file. Node is the image's own.

Emscripten builds some library variants on first use and keeps them in its cache. The cache belongs to the image user, so a
container under another uid needs `EM_CACHE` set to a folder it can write.

| Arch | Clang and Binaryen | Scripts and libraries |
|---|---|---|
| amd64, arm64 | upstream's archive | the same archive |
| riscv64 | built from source, at the release's own commits | upstream's x64 archive |

Upstream publishes no riscv64 archive, so `emscripten-source.sh` cross-builds the two in the android stage. The image's
own LLVM cannot stand in: Emscripten 4.0.23 does not compile its C library with LLVM 23. Binaryen takes one upstream fix,
without which GCC 16 cannot link it. `install-emscripten.sh` then puts
the tree together and refuses a program built for another machine. On arm64 and riscv64 `--closure 1` runs the Java
Closure Compiler, since its native build is x64 only.

The image check compiles a small program as the image user, with SIMD and exceptions, and runs it in Node.

## How the files get there

`install-litert-web.sh` fetches each npm package at its pin in `versions.env` and compares it with the registry's sha512.
The step never fails the image build, so `smoke-media.sh` counts the modules, compiles them in Node and checks that every
user can read them. A missing or damaged module is a warning there; an unreadable file is a failure.

No check runs a language model in a browser.
