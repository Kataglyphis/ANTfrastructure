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

## How the files get there

`install-litert-web.sh` fetches each npm package at its pin in `versions.env` and compares it with the registry's sha512.
The step never fails the image build, so `smoke-media.sh` counts the modules, compiles them in Node and checks that every
user can read them. A missing or damaged module is a warning there; an unreadable file is a failure.

No check runs a language model in a browser.
