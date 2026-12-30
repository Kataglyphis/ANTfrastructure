# Language models in a Python app's package

An app that runs language models sets `chain_genai` in `packaging/app.json` ([the bundles](python-app-bundles.md)):

```json
  "chain_genai": ["linux", "windows-x64"],
```

The value is `true`, `false`, or a list of `linux` and `windows-x64`, as for [`flet_client`](python-app-flet.md).
`true` fails on Windows arm64, whose build installs no such wheel.

`python-app-bundle.sh` and `New-PythonAppBundle.ps1` then install the image's `onnxruntime_genai` wheel into the
bundle's runtime. They take it without its dependencies, because PyPI's ONNX Runtime would come with them. The image must
hold exactly one GenAI wheel; none or two stop the build.

On Linux the wheel's library looks for ONNX Runtime in the image. The builder points it at the chain's ONNX Runtime in the
bundle, the package beside it. The provenance check at the end refuses a library that finds none.

In an NVIDIA package the wheel's CUDA library needs `libcurand` and `libcufft` beyond what ONNX Runtime needs. The
reader's CUDA brings them, and `REQUIRES-GPU-RUNTIME.txt` names them.

The wheel brings GenAI's licence and its notices. OxidANT's Rust engine loads the library from the wheel, after every
other place it looks in. The package carries no model: the app downloads one, or the reader installs
[a model package](language-ai.md#models-and-model-packages).
