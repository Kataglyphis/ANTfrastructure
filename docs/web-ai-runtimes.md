<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# AI runtimes for the browser in the Linux image

`:latest` ships the browser runtimes as plain files, the same on every arch. Copy a folder into your site; do not load it
from a CDN.

| Folder under `/usr/local/lib` | Package | Runs |
|---|---|---|
| `onnxruntime-web` | ONNX Runtime Web, built by the chain | ONNX models ([loader](docs-sites.md#loading-ort-web-in-an-app)) |
| `litert-web` | `@litertjs/core` with `tfjs-interop` and `wasm-utils` | LiteRT (`.tflite`) models |
| `litert-lm-web/core` | `@litert-lm/core`, LiteRT-LM's own web package | Language models (`.litertlm`) |
| `litert-lm-web` | `@mediapipe/tasks-genai`, the older LLM runtime | Language models (`.task`, `.litertlm`) |

The two LLM runtimes sit side by side because apps still use the older one. Start a new app on `@litert-lm/core`. Upstream
calls it an early preview.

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

## How the files get there

`install-litert-web.sh` fetches each npm package at its pin in `versions.env` and compares it with the registry's sha512.
The step never fails the image build, so `smoke-media.sh` counts the modules, compiles them in Node and checks that every
user can read them. A missing or damaged module is a warning there; an unreadable file is a failure.

No check runs a language model in a browser.
