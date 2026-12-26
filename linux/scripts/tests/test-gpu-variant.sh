#!/usr/bin/env bash
# Graph and command fixtures use dry runs; they do not build images or test GPU execution.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# test-deps: linux/scripts/01-core/*.sh
source "${TESTS_DIR}/test-harness.sh"
# Image defaults must not select an accelerator for synthetic CPU cases.
unset ENABLE_NVIDIA ENABLE_AMD ONNX_PACKAGE PYTORCH_EXTRA
t_private_tmpdir
CORE="${TESTS_DIR}/../01-core"
_VARIANT_WORK="$(mktemp -d)"
trap 'rm -rf "${_VARIANT_WORK}"' EXIT
export RUNTIME_CONTEXT_ROOT="${_VARIANT_WORK}/runtime-contexts"
mkdir -p "${_VARIANT_WORK}/bin"
export VARIANT_CONTAINER_CALLS="${_VARIANT_WORK}/container-calls"
: > "${VARIANT_CONTAINER_CALLS}"
cat > "${_VARIANT_WORK}/bin/nerdctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${VARIANT_CONTAINER_CALLS}"
exit 91
STUB
chmod +x "${_VARIANT_WORK}/bin/nerdctl"
export PATH="${_VARIANT_WORK}/bin:${PATH}"
# The dry-run disk gates still measure this host; test-disk-guard.sh owns them.
export CROSS_DISK_GUARD_GB=0 BUILDKIT_CACHE_DIR="${_VARIANT_WORK}/buildcache"
# Runtime tag assertions use an immutable parent, so dry runs never need the registry.
export RUNTIME_ANDROID_PIN_amd64=ghcr.io/kataglyphis/kataglyphis_beschleuniger-stages@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
# Graph dry-runs need an immutable app identity; test-app-ref.sh owns ref resolution.
export APP_REF=0123456789abcdef0123456789abcdef01234567

# Run <snippet> with the real modules sourced under the given environment.
_graph() {
  env -u CROSS_VARIANT -u ENABLE_NVIDIA -u ENABLE_AMD -u ENABLE_DEEPSTREAM -u ENABLE_TENSORRT -u CROSS_BUILD_PLATFORM "$@" bash -c '
    set -u
    source "'"${CORE}"'/platform.sh"; source "'"${CORE}"'/build-helpers.sh"
    source "'"${CORE}"'/tag-naming.sh"; source "'"${CORE}"'/stage-defs.sh" || exit 3
    IMAGE_REPO=example.io/repo; BUILDARCH=amd64
    eval "${SNIPPET}"' 2>&1
}

t_case "the default chain is per arch: amd64 and arm64 unchanged, riscv64 adds flutter"
t_assert_eq "base compiler sdk media android runtime" \
  "$(SNIPPET='out=""; for s in "${CROSS_STAGE_ORDER[@]}"; do if cross_stage_applies "$s" amd64; then out="${out:+$out }$s"; fi; done; echo "$out"' _graph)"
t_assert_eq "base compiler sdk media android runtime" \
  "$(SNIPPET='out=""; for s in "${CROSS_STAGE_ORDER[@]}"; do if cross_stage_applies "$s" arm64; then out="${out:+$out }$s"; fi; done; echo "$out"' _graph)"
t_assert_eq "base compiler sdk flutter media android runtime" \
  "$(SNIPPET='out=""; for s in "${CROSS_STAGE_ORDER[@]}"; do if cross_stage_applies "$s" riscv64; then out="${out:+$out }$s"; fi; done; echo "$out"' _graph)"
t_assert_eq "sdk sdk sdk" \
  "$(SNIPPET='echo "$(cross_stage_parent media amd64) $(cross_stage_parent media arm64) $(cross_stage_parent media riscv64)"' _graph)"
t_assert_eq "example.io/repo:cross-media-arm64 example.io/repo:cross-android-arm64 example.io/repo:latest" \
  "$(SNIPPET='echo "$(cross_stage_tag media arm64) $(cross_stage_tag android arm64) $(cross_final_image_tag)"' _graph)"
t_assert_eq "1" "$(SNIPPET='cross_stage_tag gpu amd64 >/dev/null; echo $?' _graph)" \
  "the default chain has no gpu stage to resolve"

t_case "an nvidia chain inserts gpu between sdk and media"
t_assert_eq "base compiler sdk gpu media android runtime" \
  "$(SNIPPET='echo "${CROSS_STAGE_ORDER[*]}"' _graph CROSS_VARIANT=nvidia)"
t_assert_eq "sdk gpu media android" \
  "$(SNIPPET='echo "${CROSS_PER_ARCH_STAGES[*]}"' _graph CROSS_VARIANT=nvidia)"
t_assert_eq "sdk gpu linux/Dockerfile.nvidia GPU_PIN" \
  "$(SNIPPET='echo "$(cross_stage_parent gpu) $(cross_stage_parent media) $(cross_stage_dockerfile gpu) $(cross_stage_pin_varname gpu)"' _graph CROSS_VARIANT=nvidia)"

t_case "every tag from the gpu stage on carries the variant; the shared stages do not"
t_assert_eq "example.io/repo:cross-sdk-amd64 example.io/repo-stages:cross-toolchain-nvidia-amd64 example.io/repo-stages:cross-media-nvidia-amd64 example.io/repo-stages:cross-android-nvidia-amd64 example.io/repo:latest-nvidia" \
  "$(SNIPPET='echo "$(cross_stage_tag sdk amd64) $(cross_stage_tag gpu amd64) $(cross_stage_tag media amd64) $(cross_stage_tag android amd64) $(cross_final_image_tag)"' _graph CROSS_VARIANT=nvidia)"
t_assert_eq "example.io/repo:cross-toolchain-rocm-amd64 example.io/repo:latest-rocm linux/Dockerfile.amd" \
  "$(SNIPPET='echo "$(cross_stage_tag gpu amd64) $(cross_final_image_tag) $(cross_stage_dockerfile gpu)"' _graph CROSS_VARIANT=rocm)"
t_assert_eq "example.io/repo:latest-nvidia-hostarm64" \
  "$(SNIPPET='BUILDARCH=arm64; cross_final_image_tag' _graph CROSS_VARIANT=nvidia)" \
  "variant infix first, then the build-host infix"

t_case "nvidia's stages go to the private <repo>-stages package; its final, the shared stages and rocm stay (owner 2026-10-21)"
# GHCR visibility is per package, and these stages carry TensorRT's headers and dev links.
t_assert_eq "example.io/repo-stages example.io/repo-stages:cross-android-nvidia-hostarm64 example.io/repo-stages:cross-android-nvidia-hostarm64-arm64" \
  "$(SNIPPET='BUILDARCH=arm64; echo "$(cross_stage_repo) $(cross_android_tag_prefix) $(cross_stage_tag android arm64)"' _graph CROSS_VARIANT=nvidia)" \
  "the android artifact the runtime lane copies from is private too"
t_assert_eq "example.io/repo example.io/repo:cross-media-rocm-amd64 example.io/repo:cross-android-rocm-amd64" \
  "$(SNIPPET='echo "$(cross_stage_repo) $(cross_stage_tag media amd64) $(cross_stage_tag android amd64)"' _graph CROSS_VARIANT=rocm)" \
  "rocm carries no NVIDIA file, so its stages stay in the public package"
t_assert_eq "example.io/repo example.io/repo:cross-media-amd64" \
  "$(SNIPPET='echo "$(cross_stage_repo) $(cross_stage_tag media amd64)"' _graph)" "the default chain has no private package"
t_assert_eq "example.io/repo-stages:cross-android-nvidia" \
  "$(SNIPPET='source "'"${CORE}"'/runtime-flow-common.sh"; init_mirror_defaults() { :; }; init_runtime_flow_defaults; echo "${ARTIFACT_IMAGE_PREFIX}"' _graph CROSS_VARIANT=nvidia)" \
  "the runtime lane's default artifact prefix follows"

t_case "ENABLE_NVIDIA / ENABLE_AMD alone imply the variant (they used to build GPU bytes under the default tags)"
t_assert_eq "example.io/repo-stages:cross-media-nvidia-arm64" \
  "$(SNIPPET='cross_stage_tag media arm64' _graph ENABLE_NVIDIA=true)"
t_assert_eq "example.io/repo:latest-rocm" "$(SNIPPET='cross_final_image_tag' _graph ENABLE_AMD=true)"
t_assert_contains "$(SNIPPET='echo reached' _graph ENABLE_NVIDIA=true ENABLE_AMD=true)" "both true"
t_assert_contains "$(SNIPPET='echo reached' _graph CROSS_VARIANT=cuda)" "unknown CROSS_VARIANT cuda"

t_case "the refusals, run through the REAL entry points (read-only modes)"
CHAIN="${TESTS_DIR}/../build-cross-chain.sh"; STAGE_SH="${TESTS_DIR}/../build-cross-stage.sh"
# BUILDARCH=amd64: the dry runs model the amd64 build host; an arm64 host would tag -hostarm64 (tag-naming.sh).
_ENV_CLEAN=(env -u TARGET_ARCH -u TARGET_ARCHES -u ARCHITECTURES -u CROSS_VARIANT -u CROSS_NVIDIA_SBSA -u ENABLE_NVIDIA -u ENABLE_AMD -u ENABLE_DEEPSTREAM -u ENABLE_TENSORRT -u CROSS_NO_PUSH -u CROSS_BUILD_PLATFORM -u IMAGE_REPO BUILDARCH=amd64)
# Leading VAR=value words are the environment; the rest runs time-boxed.
_chain() {
  local -a _e=(); while [[ "${1:-}" == *=* ]]; do _e+=("$1"); shift; done
  "${_ENV_CLEAN[@]}" "${_e[@]}" timeout 60 "$@" 2>&1 \
    | grep -E '^\[(ERROR|INFO)\] (Cross chain|the |an? )' | head -1
}
t_assert_contains "$(_chain CROSS_VARIANT=nvidia bash "${CHAIN}" --describe-chain --target-arches amd64)" \
  "stages=gpu..runtime" "a variant chain starts at its gpu stage"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia bash "${CHAIN}" --describe-chain --target-arches amd64)" \
  "final=ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest-nvidia"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia bash "${CHAIN}" --describe-chain --from-stage sdk --target-arches amd64)" \
  "cannot build sdk" "and refuses to re-push the shared stages"
t_assert_contains "$(_chain CROSS_VARIANT=rocm bash "${CHAIN}" --describe-chain --target-arches amd64,arm64)" \
  "the rocm variant is amd64-only"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=0 bash "${CHAIN}" --describe-chain --target-arches amd64,arm64)" \
  "cannot cross-build arm64" "opted out of the SBSA cross route, a foreign-arch CUDA build would ship build-platform GPU libraries"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia bash "${CHAIN}" --describe-chain)" \
  "arches=amd64,arm64 " "an nvidia chain on amd64 builds arm64 through the SBSA cross route by default"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=0 bash "${CHAIN}" --describe-chain)" \
  "arches=amd64 " "opting out leaves an nvidia chain the build platform's arch"
t_assert_contains "$(_chain CROSS_VARIANT=rocm bash "${CHAIN}" --describe-chain)" "arches=amd64 " "a rocm chain defaults to amd64"
t_assert_contains "$(_chain bash "${CHAIN}" --describe-chain)" "arches=amd64,arm64,riscv64 " "the default chain keeps every arch"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_BUILD_PLATFORM=linux/arm64 bash "${CHAIN}" --describe-chain --target-arches arm64)" \
  "can only PUSH from an amd64 build platform" "off amd64 the shared sdk is the amd64 lane's"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 bash "${CHAIN}" --describe-chain --target-arches arm64 --only gpu)" \
  "stages=gpu..gpu" "CROSS_NVIDIA_SBSA=1: the arm64 gpu stage cross-builds on amd64 from NVIDIA's cross-linux-sbsa set"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 bash "${CHAIN}" --describe-chain --target-arches arm64)" \
  "stages=gpu..runtime" "phase E (2026-10-29): the package stage assembles the target's toolkit, so the chain runs through the runtime lane"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 bash "${CHAIN}" --describe-chain --target-arches arm64 --to-stage android)" \
  "stages=gpu..android" "gpu, media and android cross-build (phases C and D)"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 bash "${CHAIN}" --describe-chain --target-arches amd64,arm64 --only gpu)" \
  "stages=gpu..gpu" "beside the native amd64 gpu stage"
t_assert_contains "$(_chain CROSS_VARIANT=rocm CROSS_NVIDIA_SBSA=1 bash "${CHAIN}" --describe-chain --target-arches arm64 --only gpu)" \
  "the rocm variant is amd64-only" "the knob is nvidia's alone"
t_assert_eq "" "$(_chain CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 bash "${STAGE_SH}" --stage gpu --arch arm64 --dry-run)" \
  "build-cross-stage.sh accepts the arm64 gpu stage under the knob: no refusal line"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia CROSS_NO_PUSH=1 CROSS_BUILD_PLATFORM=linux/arm64 bash "${CHAIN}" --describe-chain --only media --target-arches arm64)" \
  "stages=media..media" "the local Jetson lane (native, --no-push) stays allowed"
t_assert_contains "$(_chain bash "${CHAIN}" --describe-chain --target-arches amd64)" "stages=base..runtime" \
  "the default chain is untouched"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia bash "${STAGE_SH}" --stage sdk --arch amd64 --dry-run)" \
  "cannot build sdk" "build-cross-stage.sh obeys the same refusals"

t_case "CROSS_RUNTIME_SKIP_MANIFEST=1: the runtime lane pushes the children and leaves the published index alone"
_CSB="${TESTS_DIR}/../01-core/cross-stage-build.sh"
_helper_args() {
  env -i PATH="${PATH}" "$@" bash -c "$(t_fn_src "${_CSB}" cross_stage_assemble_runtime_helper_args; t_fn_src "${_CSB}" _cross_stage_export_runtime_pins)"'
cross_android_tag_prefix() { printf repo:cross-android-nvidia; }
arch_list_to_words() { printf "%s" "$1"; }
_bool_truthy() { [ "$1" = true ]; }
FINAL_IMAGE=repo:latest-nvidia TARGET_ARCHES=arm64
out=(); cross_stage_assemble_runtime_helper_args out; printf "%s\n" "${out[@]}"'
}
t_assert_contains "$(_helper_args)" "--push" "a pushing run"
t_assert_eq "0" "$(_helper_args | grep -c -- --skip-manifest)" "builds the index by default"
t_assert_eq "1" "$(_helper_args CROSS_RUNTIME_SKIP_MANIFEST=1 | grep -c -- --skip-manifest)" "the knob adds --skip-manifest beside --push (the completeness gate would refuse an arm64-only index against the published amd64 one)"
t_assert_eq "1" "$(_helper_args CROSS_NO_PUSH=1 | grep -c -- --skip-manifest)" "--no-push skips it as before"
t_assert_eq "0 1" "$(_helper_args CROSS_RUNTIME_DEFER_PUBLISH=1 | grep -cx -- --push) $(_helper_args CROSS_RUNTIME_DEFER_PUBLISH=1 | grep -c -- --skip-manifest)" "a deferred publish (family-run.sh) gates the wrappers and pushes neither them nor the index"

t_case "the chain hands this run's android and flutter digests to the runtime lane, under the names that lane reads"
# <pin maps>: the pin variables a child of the chain gets, then what the lane's own functions make of them beside a registry that names an older image.
_handed_over() {
  env -i PATH="${PATH}" PINS="$1" bash -c '
set -euo pipefail
source "$1/artifact-common.sh"
eval "${PINS}"
TARGET_ARCHES=amd64,arm64,riscv64 FINAL_IMAGE=repo:latest out=()
cross_stage_assemble_runtime_helper_args out
env | { grep "^RUNTIME_.*_PIN_" || true; } | sort
bash -c '\''source "$1/artifact-common.sh"; registry_pin_ref() { printf older; }
  for a in amd64 riscv64; do echo "${a} reads [$(runtime_android_pin "${a}")] [$(runtime_flutter_pin "${a}")]"; done'\'' _ "$1"' _ "${CORE}" 2>&1
}
_out="$(_handed_over 'declare -A ANDROID_PIN=([amd64]=repo@sha256:a1 [arm64]="" [riscv64]=repo@sha256:a3) FLUTTER_PIN=([riscv64]=repo@sha256:f3)')"
t_assert_eq "RUNTIME_ANDROID_PIN_amd64=repo@sha256:a1
RUNTIME_ANDROID_PIN_riscv64=repo@sha256:a3
RUNTIME_FLUTTER_PIN_riscv64=repo@sha256:f3" "$(grep '^RUNTIME_' <<<"${_out}")" "an arch without a pin exports nothing"
t_assert_contains "${_out}" "amd64 reads [repo@sha256:a1] []"
t_assert_contains "${_out}" "riscv64 reads [repo@sha256:a3] [repo@sha256:f3]"

t_case "a run without a flutter build, and a variant without that stage, hand over no flutter pin and still their android one"
for _flutter in "declare -A FLUTTER_PIN" ":"; do
  _out="$(_handed_over "declare -A ANDROID_PIN=([riscv64]=repo@sha256:a3); ${_flutter}")"
  t_assert_eq "RUNTIME_ANDROID_PIN_riscv64=repo@sha256:a3" "$(grep '^RUNTIME_' <<<"${_out}")" "${_flutter}"
  t_assert_contains "${_out}" "riscv64 reads [repo@sha256:a3] [older]" "the lane resolves the tag itself"
done
t_assert_eq "amd64 reads [older] []
riscv64 reads [older] [older]" "$(_handed_over :)" "a chain that starts at the runtime lane has no pin at all"

t_case "an nvidia stage push names only the private package: tag, push, registry cache, parent pin (real entry points, dry runs)"
# <stage>: that stage's pushing build command, one argument per line.
_stage_cmd() {
  "${_ENV_CLEAN[@]}" CROSS_VARIANT=nvidia RESOURCE_MONITOR=0 timeout 60 bash "${STAGE_SH}" --stage "$1" --arch amd64 --push --dry-run 2>&1 \
    | grep '^\[DRY RUN\] nerdctl build' | tr ' ' '\n'
}
_PUB=ghcr.io/kataglyphis/kataglyphis_beschleuniger
_media_cmd="$(_stage_cmd media)"
t_assert_contains "${_media_cmd}" "type=image\\,name=${_PUB}-stages:cross-media-nvidia-amd64\\,push=true" "the push"
t_assert_contains "${_media_cmd}" "type=registry\\,ref=${_PUB}-stages:cross-media-nvidia-amd64" "the inline cache it imports"
t_assert_contains "${_media_cmd}" "BASE_IMAGE=${_PUB}-stages:cross-toolchain-nvidia-amd64@sha256:" "the gpu pin it builds FROM"
t_assert_eq "" "$(printf '%s\n' "${_media_cmd}" | grep -F "${_PUB}:" || true)" "nothing in the command names the public package"
t_assert_contains "$(_stage_cmd gpu)" "BASE_IMAGE=${_PUB}:cross-sdk-amd64@sha256:" "gpu still builds FROM the public shared sdk"
_W="$(mktemp -d)"
_rt="$("${_ENV_CLEAN[@]}" CROSS_VARIANT=nvidia RESOURCE_MONITOR=0 CROSS_CHAIN_STATUS_FILE="${_W}/status.json" CROSS_CHAIN_PIDFILE="${_W}/pid" \
  timeout 60 bash "${CHAIN}" --only runtime --push --target-arches amd64 --log-dir "${_W}/logs" --dry-run 2>&1)"
t_assert_eq "" "$(printf '%s\n' "${_rt}" | grep -F 'would pull' || true)" "the runtime lane pulls no android image into the local store"
t_assert_contains "${_rt}" "--artifact-image-prefix ${_PUB}-stages:cross-android-nvidia " "and copies the payload from there"
t_assert_contains "${_rt}" "--image ${_PUB}:latest-nvidia " "while :latest-nvidia stays public"
rm -rf "${_W}"

t_case "the variant's build args reach every entry point, not just the chain"
_args() { SNIPPET='args=(); cross_stage_build_args args '"$1"' amd64; printf "%s " "${args[@]}"' _graph "${@:2}"; }
t_assert_contains "$(_args media CROSS_VARIANT=nvidia)" "ENABLE_NVIDIA=true" \
  "a variant media stage built through ANY entry point is a CUDA media stage"
t_assert_contains "$(_args media CROSS_VARIANT=rocm)" "ENABLE_AMD=true"
t_assert_eq "" "$(_args media | grep -o 'ENABLE_[A-Z]*=')" "the default media stage forwards no accelerator toggle"

t_case "TensorRT 11 is on in every amd64 nvidia build unless a run opts out (owner 2026-10-20)"
# <stage> <env...>: the ENABLE_TENSORRT value that stage's build gets, or empty.
_trt_arg() { _args "$@" | grep -o 'ENABLE_TENSORRT=[a-z]*' | head -1; }
for _st in gpu media; do
  t_assert_eq "ENABLE_TENSORRT=true" "$(_trt_arg "${_st}" CROSS_VARIANT=nvidia)" "the ${_st} stage gets it"
  t_assert_eq "ENABLE_TENSORRT=false" "$(_trt_arg "${_st}" CROSS_VARIANT=nvidia ENABLE_TENSORRT=false)" "an explicit false reaches ${_st}"
done
t_assert_eq "ENABLE_TENSORRT=false" "$(_trt_arg gpu CROSS_VARIANT=nvidia CROSS_BUILD_PLATFORM=linux/arm64)" \
  "an arm64 (Jetson) nvidia build has no TensorRT route"
t_assert_eq "" "$(_trt_arg gpu CROSS_VARIANT=rocm)" "rocm never asks for it"
t_assert_contains "$(SNIPPET='a=(); append_runtime_accelerator_build_args a; echo "${a[*]}"' _graph CROSS_VARIANT=nvidia)" \
  "ENABLE_TENSORRT=true" "the package stage copies its runtime"

t_case "DeepStream is on in every amd64 nvidia build unless a run opts out (owner 2026-10-07)"
t_assert_contains "$(_args media CROSS_VARIANT=nvidia)" "ENABLE_DEEPSTREAM=true" "no ask needed"
t_assert_contains "$(SNIPPET='a=(); append_runtime_accelerator_build_args a; printf "%s " "${a[@]}"' _graph CROSS_VARIANT=nvidia)" \
  "ENABLE_DEEPSTREAM=true" "the package stage gets the default too"
t_assert_contains "$(SNIPPET='a=(); append_runtime_accelerator_build_args a amd64; printf "%s " "${a[@]}"' _graph CROSS_VARIANT=nvidia)" \
  "ENABLE_DEEPSTREAM=true" "named amd64, still"
t_assert_contains "$(SNIPPET='a=(); append_runtime_accelerator_build_args a arm64; printf "%s " "${a[@]}"' _graph CROSS_VARIANT=nvidia DEEPSTREAM_SBSA_DIR=/nonexistent)" \
  "ENABLE_DEEPSTREAM=false" "the arm64 package of a cross chain without the staged SBSA libraries gets false, as its media stage did (phase E, 2026-10-29)"
_SBSA_FAKE="$(mktemp -d)"; for f in libnvbufsurface.so.1.0.0 libnvbufsurftransform.so.1.0.0 libnvdsbufferpool.so libgstnvdsseimeta.so.1.0.0; do : > "${_SBSA_FAKE}/${f}"; done
t_assert_contains "$(SNIPPET='a=(); append_runtime_accelerator_build_args a arm64; printf "%s " "${a[@]}"' _graph CROSS_VARIANT=nvidia DEEPSTREAM_SBSA_DIR="${_SBSA_FAKE}")" \
  "ENABLE_DEEPSTREAM=true" "with the four staged, the arm64 package takes the chain's flag (CON42 phase 7)"
rm -rf "${_SBSA_FAKE}"
t_assert_contains "$(SNIPPET='a=(); append_runtime_accelerator_build_args a arm64; printf "%s " "${a[@]}"' _graph CROSS_VARIANT=nvidia)" \
  "ENABLE_TENSORRT=true" "TensorRT still ships: the cross debs install the target's runtime"
t_assert_contains "$(_args media CROSS_VARIANT=nvidia ENABLE_DEEPSTREAM=false)" "ENABLE_DEEPSTREAM=false" "an explicit false wins"
t_assert_eq "" "$(_args media CROSS_VARIANT=nvidia CROSS_BUILD_PLATFORM=linux/arm64 | grep -o 'ENABLE_DEEPSTREAM=[a-z]*')" \
  "an arm64 (Jetson) nvidia build has no DeepStream route, so it gets no default"
t_assert_eq "" "$(_args media CROSS_VARIANT=rocm | grep -o 'ENABLE_DEEPSTREAM=[a-z]*')" "rocm never does"

t_case "DeepStream: only an nvidia chain may ask for it, and the ask reaches media and the runtime lane"
t_assert_contains "$(SNIPPET='echo reached' _graph ENABLE_DEEPSTREAM=true)" "ENABLE_DEEPSTREAM=true needs the nvidia variant" \
  ":latest must never carry DeepStream"
t_assert_contains "$(SNIPPET='echo reached' _graph CROSS_VARIANT=rocm ENABLE_DEEPSTREAM=true)" "this chain is \"rocm\""
t_assert_eq "reached" "$(SNIPPET='echo reached' _graph CROSS_VARIANT=nvidia ENABLE_DEEPSTREAM=true)"
t_assert_contains "$(_args media CROSS_VARIANT=nvidia ENABLE_DEEPSTREAM=true)" "ENABLE_DEEPSTREAM=true"
t_assert_contains "$(SNIPPET='a=(); append_runtime_accelerator_build_args a; printf "%s " "${a[@]}"' _graph CROSS_VARIANT=nvidia ENABLE_DEEPSTREAM=true)" \
  "ENABLE_DEEPSTREAM=true" "the package stage gets it too, or it would assert the tree absent"

t_assert_contains "$(_chain CROSS_VARIANT=nvidia ENABLE_DEEPSTREAM=true bash "${CHAIN}" --describe-chain --target-arches amd64)" \
  "stages=gpu..runtime" "the owner allowed publishing DeepStream (2026-10-01), so a pushing chain is accepted"
t_assert_contains "$(_chain CROSS_VARIANT=nvidia ENABLE_DEEPSTREAM=true CROSS_NO_PUSH=1 bash "${CHAIN}" --describe-chain --target-arches amd64)" \
  "stages=gpu..runtime" "a --no-push DeepStream chain stays allowed"

t_case "the runtime lane refuses to write default tags under a variant"
RFNS="${CORE}/runtime-build-fns.sh"
_cuda_index="$(sed -n 's/^PYTORCH_CUDA_INDEX=//p' "${CORE}/versions.env")"
t_assert_eq "onnxruntime-gpu pytorch-${_cuda_index}" "$(ENABLE_NVIDIA=true PYTORCH_CUDA_INDEX="${_cuda_index}" bash -c "$(t_fn_src "${RFNS}" runtime_gpu_backend_pair)"$'\nruntime_gpu_backend_pair')" \
  "the nvidia wrapper's torch extra is pytorch-<PYTORCH_CUDA_INDEX>"
_out="$(env -u PYTORCH_CUDA_INDEX ENABLE_NVIDIA=true bash -c "$(t_fn_src "${RFNS}" runtime_gpu_backend_pair)"$'\nruntime_gpu_backend_pair; echo "rc=$?"' 2>&1)"
t_assert_contains "${_out}" "PYTORCH_CUDA_INDEX is unset" "an unset pin fails loudly instead of naming a stale line"
t_assert_contains "${_out}" "rc=1" "with a failing exit status"
t_assert_eq "onnxruntime pytorch-rocm10" "$(ENABLE_AMD=true bash -c "$(t_fn_src "${RFNS}" runtime_gpu_backend_pair)"$'\nruntime_gpu_backend_pair')" "a rocm wrapper runs the CPU ORT beside the plugin MIGraphX EP"
t_assert_eq "" "$(bash -c "$(t_fn_src "${RFNS}" runtime_gpu_backend_pair)"$'\nruntime_gpu_backend_pair')" "a CPU image keeps the Dockerfile defaults"
# --dry-run is a flag here (DRY_RUN is not read); the timeout keeps a regression from starting a real build.
_RT="${TESTS_DIR}/../build-runtime-artifacts.sh"
t_assert_contains "$(env -u CROSS_VARIANT ENABLE_NVIDIA=true timeout 60 bash "${_RT}" --image-prefix example.io/r:latest --target-arches amd64 --dry-run 2>&1)" \
  "carries no -nvidia" "a GPU wrapper can never land on the default :latest-<arch>"
t_assert_contains "$(env -u CROSS_VARIANT ENABLE_NVIDIA=true BUILDARCH=amd64 timeout 60 bash "${_RT}" --target-arches amd64 --dry-run 2>&1)" \
  "latest-nvidia-base-amd64" "and the helper's default prefix is the variant's own"

t_case "one chain at a time: the pidfile is claimed atomically at the check"
_LK="$(mktemp -d)"
_lock_fns="$(t_fn_src "${CHAIN}" _chain_is_live_other_pid)"$'\n'"$(t_fn_src "${CHAIN}" _chain_live_sibling_pid)"$'\n'"$(t_fn_src "${CHAIN}" _chain_refuse_live_sibling)"
_lock() { CROSS_CHAIN_PIDFILE="${_LK}/pid" bash -c 'is_dry_run() { return 1; }; err() { echo "ERR $*"; exit 1; }
cross_chain_pidfile_path() { printf "%s" "${CROSS_CHAIN_PIDFILE}"; }
'"${_lock_fns}"'
_chain_refuse_live_sibling; echo "claimed=${_CHAIN_PIDFILE:+yes} own=$([ "$(cat "${CROSS_CHAIN_PIDFILE}")" = "$$" ] && echo yes)"' 2>&1; }
t_assert_contains "$(_lock)" "claimed=yes own=yes" "no pidfile: the check writes OUR pid"
sleep 30 & _live=$!; printf '%s\n' "${_live}" > "${_LK}/pid"
t_assert_contains "$(_lock)" "ERR another cross chain is running (pid ${_live}" "a live chain refuses the second one"
kill "${_live}" 2>/dev/null; wait "${_live}" 2>/dev/null
t_assert_contains "$(_lock)" "claimed=yes own=yes" "a stale pidfile is taken over"
rm -rf "${_LK}"

t_case "the rocm payload reaches the runtime in TheRock's layout, every absolute link re-made relative"
t_needs "real symlinks (ln -s copies under Git Bash)" t_posix_symlinks
PAY="${TESTS_DIR}/../06-packaging/copy-media-payloads.sh"
_FNS=""
for _fn in _dest copy_path _src_resolve copy_rocm_payload; do _FNS+="$(t_fn_src "${PAY}" "${_fn}")"$'\n'; done
_rocm() { SRCPREFIX="$1" COPY_TARGET_DIR="$2" ENABLE_AMD="${3:-true}" \
  bash -c "set -euo pipefail; warn() { :; }"$'\n'"${_FNS}"$'\ncopy_rocm_payload' 2>&1; }
# TheRock layout: core is an absolute update-alternatives link that points outside the tree.
_SRC="$(mktemp -d)"; _DST="$(mktemp -d)"
mkdir -p "${_SRC}/opt/rocm/core-10.0/lib" "${_SRC}/etc/alternatives"
: > "${_SRC}/opt/rocm/core-10.0/lib/libamdhip64.so.7"
ln -s /opt/rocm/core-10.0 "${_SRC}/etc/alternatives/amdrocm-core"
ln -s /etc/alternatives/amdrocm-core "${_SRC}/opt/rocm/core"
ln -s core/lib "${_SRC}/opt/rocm/lib"
t_assert_eq "" "$(_rocm "${_SRC}" "${_DST}")" "a usable TheRock tree copies without a word"
t_assert_eq "core-10.0" "$(readlink "${_DST}/opt/rocm/core")" \
  "the update-alternatives link is re-made relative to its real target (it dangled in the image)"
t_assert_eq "yes" "$([ -f "${_DST}/opt/rocm/lib/libamdhip64.so.7" ] && echo yes)" \
  "so /opt/rocm/lib resolves, and publish_rocm_ld_path finds a directory"
# The older layout: /opt/rocm itself is the alternatives link.
_SRC2="$(mktemp -d)"; _DST2="$(mktemp -d)"
mkdir -p "${_SRC2}/opt/rocm-7.2/lib" "${_SRC2}/etc/alternatives"
: > "${_SRC2}/opt/rocm-7.2/lib/libamdhip64.so"
ln -s /opt/rocm-7.2 "${_SRC2}/etc/alternatives/rocm"
ln -s /etc/alternatives/rocm "${_SRC2}/opt/rocm"
_rocm "${_SRC2}" "${_DST2}" >/dev/null
t_assert_eq "rocm-7.2" "$(readlink "${_DST2}/opt/rocm")" "the top-level link resolves through /etc/alternatives too"
t_assert_eq "yes" "$([ -f "${_DST2}/opt/rocm/lib/libamdhip64.so" ] && echo yes)"
# Unusable trees are fatal, never a green build with a ROCm-less image.
_EMPTY="$(mktemp -d)"; _DST3="$(mktemp -d)"
t_assert_contains "$(_rocm "${_EMPTY}" "${_DST3}")" "ENABLE_AMD=true but the artifact has no /opt/rocm"
_SRC4="$(mktemp -d)"; mkdir -p "${_SRC4}/opt/rocm/core-10.0/lib"; ln -s /etc/alternatives/missing "${_SRC4}/opt/rocm/core"; ln -s core/lib "${_SRC4}/opt/rocm/lib"
t_assert_contains "$(_rocm "${_SRC4}" "$(mktemp -d)")" "no libamdhip64" "a dangling core link fails loudly"
t_assert_eq "" "$(_rocm "${_EMPTY}" "${_DST3}" false)" "a non-rocm image copies nothing and says nothing"
rm -rf "${_SRC}" "${_DST}" "${_SRC2}" "${_DST2}" "${_EMPTY}" "${_DST3}" "${_SRC4}"

t_case "the ASAN tree is optional, off, and cannot reach the default rocm image"
# The ASAN tree is huge and covers only a few GPU targets, so a default image must not carry it.
_asan_copy() {  # $1 = ENABLE_ROCM_ASAN -> prints "<asan-present> <normal-present>"
  local src dst; src="$(mktemp -d)"; dst="$(mktemp -d)"
  mkdir -p "${src}/opt/rocm/core-10.0/lib" "${src}/opt/rocm/core-asan-10.0/lib"
  : > "${src}/opt/rocm/core-10.0/lib/libamdhip64.so"
  ln -s core-10.0/lib "${src}/opt/rocm/lib"
  SRCPREFIX="${src}" COPY_TARGET_DIR="${dst}" ENABLE_AMD=true ENABLE_ROCM_ASAN="$1" \
    bash -c "set -euo pipefail; warn() { :; }"$'\n'"${_FNS}"$'\ncopy_rocm_payload' >/dev/null
  printf '%s %s' "$([ -d "${dst}/opt/rocm/core-asan-10.0" ] && echo asan || echo none)" \
                 "$([ -f "${dst}/opt/rocm/core-10.0/lib/libamdhip64.so" ] && echo normal || echo MISSING)"
  rm -rf "${src}" "${dst}"
}
t_assert_eq "none normal" "$(_asan_copy false)" \
  "the default image drops the ASAN tree even when the builder installed it"
t_assert_eq "asan normal" "$(_asan_copy true)" "ENABLE_ROCM_ASAN=true is the only way it ships"
_ROCM_SETUP="$(cat "${CORE}/setup-rocm-repo.sh")"
t_assert_contains "${_ROCM_SETUP}" 'if [ "${ENABLE_ROCM_ASAN:-false}" = "true" ]; then' \
  "the repo stanza and the install are both behind the knob"
t_assert_contains "${_ROCM_SETUP}" 'core-asan-*) update-alternatives --set' \
  "the ASAN debs hijack the same alternatives, so every one is re-pointed"
t_assert_contains "${_ROCM_SETUP}" 'resolves into the ASAN tree' \
  "and the build FAILS if /opt/rocm or hipcc still resolves there"
t_assert_contains "$(_args gpu CROSS_VARIANT=rocm ENABLE_ROCM_ASAN=true)" "ENABLE_ROCM_ASAN=true" \
  "the gpu stage forwards the knob when it is set"
t_assert_eq "" "$(_args gpu CROSS_VARIANT=rocm | grep -o 'ENABLE_ROCM_ASAN')" \
  "and forwards nothing by default, so the Dockerfile default (false) stands"

t_case "the package stage hands ENABLE_AMD to the payload copy (it never reached it)"
_pkg="$(sed -n '/^FROM \${BASE_IMAGE} AS package-image/,/^FROM /p' "${TESTS_DIR}/../../Dockerfile.package")"
t_assert_contains "${_pkg}" $'ARG ENABLE_AMD\n' "declared in the package-image stage, where the copy runs"
t_assert_contains "${_pkg}" 'ENABLE_AMD="${ENABLE_AMD:-false}"' "and passed to copy-media-payloads.sh"

t_case "dry runs use the fixture context and never invoke the container CLI"
t_assert_ok test -d "${_VARIANT_WORK}/runtime-contexts"
t_assert_eq '' "$(cat "${VARIANT_CONTAINER_CALLS}")"
t_summary
