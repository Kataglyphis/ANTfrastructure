#!/usr/bin/env bash
# Runs in the image: a C++ program computes on ONNX Runtime's DNNL provider and must end cleanly. See docs/ort-run-paths.md#the-openmp-runtime-stays-loaded
set -uo pipefail

say_fail() {
  printf 'ORT-DNNL FAIL: %s\n' "$1"
  exit 1
}

lib="${ORT_LIB_LOCATION:-}"
if [ ! -e "${lib}/libonnxruntime_providers_dnnl.so" ]; then
  [ "${ENABLE_NVIDIA:-false}" = true ] || say_fail "no DNNL provider in '${lib}'"
  echo "ORT-DNNL SKIP: the CUDA build has no DNNL provider"
  exit 0
fi
work="$(mktemp -d)" && cd "${work}" || say_fail "no scratch directory"

cat > probe.cpp <<'CPP'
#include <onnxruntime_cxx_api.h>

#include <chrono>
#include <cstdio>
#include <memory>
#include <thread>
#include <vector>

namespace {
// Large enough for oneDNN to start its threads.
constexpr int64_t side = 256;
const std::vector<int64_t> shape{ side, side };

Ort::Model product_of_two_matrices()
{
    const Ort::TensorTypeAndShapeInfo floats(ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, shape);
    const auto type = Ort::TypeInfo::CreateTensorInfo(floats.GetConst());
    std::vector<Ort::ValueInfo> inputs;
    inputs.emplace_back("a", type.GetConst());
    inputs.emplace_back("b", type.GetConst());
    std::vector<Ort::ValueInfo> outputs;
    outputs.emplace_back("y", type.GetConst());
    Ort::Graph graph;
    graph.SetInputs(inputs);
    graph.SetOutputs(outputs);
    Ort::Node node("MatMul", "", "product", { "a", "b" }, { "y" });
    graph.AddNode(node);
    Ort::Model model({ { "", 17 } });
    model.AddGraph(graph);
    return model;
}

float first_output()
{
    const Ort::Env env;
    Ort::SessionOptions options;
    OrtDnnlProviderOptions *dnnl = nullptr;
    Ort::ThrowOnError(Ort::GetApi().CreateDnnlProviderOptions(&dnnl));
    const Ort::Status added{ Ort::GetApi().SessionOptionsAppendExecutionProvider_Dnnl(options, dnnl) };
    Ort::GetApi().ReleaseDnnlProviderOptions(dnnl);
    if (!added.IsOK()) { throw Ort::Exception(added.GetErrorMessage(), added.GetErrorCode()); }
    Ort::Session session(env, product_of_two_matrices(), options);
    std::vector<float> ones(side * side, 1.0F);
    const auto memory = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    std::vector<Ort::Value> values;
    for (int i = 0; i < 2; ++i) {
        values.push_back(Ort::Value::CreateTensor<float>(memory, ones.data(), ones.size(), shape.data(), shape.size()));
    }
    const char *in[] = { "a", "b" };
    const char *out[] = { "y" };
    return session.Run(Ort::RunOptions{ nullptr }, in, values.data(), 2, out, 1).front().GetTensorData<float>()[0];
}
}// namespace

int main()
{
    try {
        // make_shared's unique symbol in the program is what lets the loader drop libdnnl, as in any real program.
        const auto value = std::make_shared<float>(first_output());
        // The provider is unloaded by now, and OpenMP's threads still run.
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
        std::printf("value %g\n", static_cast<double>(*value));
    } catch (const std::exception &error) {
        std::printf("%s\n", error.what());
        return 3;
    }
    return 0;
}
CPP
g++ -std=c++20 -rdynamic probe.cpp -o probe -I"${lib%/lib}/include" -L"${lib}" -lonnxruntime > build.log 2>&1 \
  || { tail -n 5 build.log; say_fail "the C++ program does not build"; }

# Threads that spin instead of sleeping turn a likely crash into a certain one.
out="$(ulimit -c 0; OMP_NUM_THREADS=4 OMP_WAIT_POLICY=active ./probe 2>&1)"
rc=$?
[ "${rc}" -eq 0 ] || say_fail "the C++ program ended with ${rc}: ${out:0:300}"
[ "${out}" = "value 256" ] || say_fail "the C++ program printed '${out:0:300}'"
printf 'ORT-DNNL OK: a C++ program computed on DNNL and ended cleanly\n'
