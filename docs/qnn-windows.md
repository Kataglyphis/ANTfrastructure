# The NPU of a Snapdragon PC

Windows arm64 programs reach the NPU through Qualcomm's plugin for ONNX Runtime, which `:winarm64` ships. How the image
builds it is in [windows-cross-builds.md](windows-cross-builds.md#the-qnn-plugin-ep), the Linux side in
[qnn-linux.md](qnn-linux.md).

## In a package

`Copy-ChainQnnBeside -Destination <dir>` copies the plugin from `ORT_QNN_EP_ROOT` beside the package's ONNX Runtime. With it come
the QAIRT files for the NPU in Snapdragon X and X2 and all licence texts. An archive grows by about 45 MB for the X alone. The
X2's files are untested.

## Speed and options

Measured on 2026-12-27 on a Snapdragon X (X1-26-100, Windows, 2.7.0 of the plugin), with ModelANT's `deim_dfine_n_coco` as it is, in
float32. Every operator ran on the NPU, and the two cats of the test picture came out with the same scores to 0.06.

| Device | One picture |
|---|---|
| CPU, program started on the desktop | 34 ms |
| CPU, program started over SSH | 152 ms |
| Graphics unit, DirectML | 54 ms |
| NPU, no options | 68 ms |
| NPU, `htp_performance_mode=burst` | 21 ms, and half a CPU core |
| NPU, `htp_performance_mode=sustained_high_performance` | 22 ms, and 1 % of a core |

- The plugin lists the NPU and the graphics unit under one name: choose by the device's type, not by its place.
- The NPU compiles the model at every load, about 9 s here. With `ep.context_enable` ONNX Runtime writes the result,
  11 MB, and that loads in 0.25 s.
