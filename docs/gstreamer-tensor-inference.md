# GStreamer tensor inference on Linux

This page assesses the GStreamer tensor-inference elements in the Linux images: what they carry, what the repository proves about them, and what is still open. It installs nothing and changes no image. Paths are relative to this repository.

## What the images carry

- The Linux GStreamer build pins release 1.29.2 in `GSTREAMER_VERSION` (`linux/scripts/01-core/versions.env`). It enables the `onnx` and `tflite` options of gst-plugins-bad, which provide the `onnxinference` and `tfliteinference` elements (`linux/scripts/03-media/build/gstreamer/common/build-gstreamer-monorepo.sh`).
- `smoke-media.sh` lists `onnx` and `tflite` among the mandatory GStreamer plugins. The check is that each plugin loads.
- The `onnxinference` element may link only the chain's ONNX Runtime. `gst-onnx-ort.sh` proves this from meson's `build.ninja`. The build gate fails when the element reaches an ONNX Runtime outside `/usr/local/lib/onnxruntime-cpu` or `/usr/local/lib/onnxruntime-gpu`.
- The images do not carry NNStreamer's `tensor_filter`, `tensor_transform` or `tensor_decoder`, and GStreamer has no `onnxruntime` element. The [consumer image contract](consumer-image-contract.md) states both facts.
- The cached x64 images observed on 2026-10-31 had none of `tensor_transform`, `tensor_filter`, `tensor_decoder` or `onnxruntime`. `vp8enc` was present. The hub backlog records the image digests.

## What the CPU leg proves

- `linux/scripts/06-packaging/smoke-onnxinference.sh` pushes three frames of 64 by 48 RGB video through `onnxinference`. The model is a Cast followed by a ReduceMean, with its `.modelinfo` sidecar beside it.
- The smoke checks the frame count and the frame size. It does not check tensor values.
- The script's header lists what it leaves out: GPU vendors, a consumer's model or pipeline, and the build chain.
- The recorded pass ran on the local amd64 `:latest` image. The backlog records no arm64 run of this smoke.

## The GPU route

- NNStreamer's ONNX Runtime `tensor_filter` backend is CPU-only. Its upstream source says GPU support is not yet implemented, and it adds no GPU execution provider to the session ([upstream file](https://github.com/nnstreamer/nnstreamer/blob/main/ext/nnstreamer/tensor_filter/tensor_filter_onnxruntime.cc)). Installing it would add a CPU backend with its own provenance and no GPU path.
- GStreamer's main branch gives `onnxinference` an `execution-provider` property with the values `hip`, `migraphx` and `dml`. The hub's Windows notes record that these are absent at tag 1.29.2 ([windows-rocm.md](windows-rocm.md)). The pinned Linux release therefore offers no GPU provider through this element.
- The repository's smokes set no GPU provider. A GStreamer pin beyond 1.29.2 would need its own build and proof.
- The upstream `onnxinference` source could not be fetched for this page. The provider statement rests on the hub's recorded evidence at 1.29.2.

## What is missing

- A GPU run of an `onnxinference` pipeline on any vendor.
- A Linux run of a `tfliteinference` pipeline. The Linux gates check that the `tflite` plugin loads, and no Linux smoke runs its elements.
- The tensor decoder on Linux. The Windows gate requires `tensordecodebin` (`windows/scripts/build/Test-Container.ps1`). The Linux gates do not name it.
- The consumer's move. The consumer AccelerANTgine keeps six exported builders for `tensor_transform ! onnxruntime` pipelines. Moving them to `onnxinference` is a change in that consumer, not in this hub.
- The build-gate wiring for the CPU smoke. The backlog ties that wiring to a chain run.

## Licences

- LiteRT (TensorFlow Lite) is listed at `LITERT_VERSION` under Apache 2.0 in [third-party-licenses.md](third-party-licenses.md).
- The GStreamer original source texts are retained under the GStreamer prefix ([third-party-licenses.md](third-party-licenses.md#gstreamer-original-source-texts)).

## Options

None is chosen here. Choosing one needs the consumer and the owner.

1. CPU through `onnxinference`. Frame flow is proven on amd64. Each model needs a `.modelinfo` sidecar.
2. CPU through `tfliteinference`. The plugin is present. No Linux pipeline has run.
3. CPU through NNStreamer's `tensor_filter`. This adds a package set, and upstream it is CPU-only.
4. GPU through `onnxinference`. This needs a GStreamer release beyond the 1.29.2 pin.
5. GPU outside GStreamer. The consumer runs its own ONNX Runtime session in application code, on the chain's ONNX Runtime ([onnxruntime-single-source.md](onnxruntime-single-source.md)).
