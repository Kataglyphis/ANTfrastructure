// SPDX-License-Identifier: MIT
#ifndef ANT_INFRASTRUCTURE_ORT_PLUGIN_EPS_HPP
#define ANT_INFRASTRUCTURE_ORT_PLUGIN_EPS_HPP

#include "install_paths.hpp"
#include "utf8_path.hpp"

#include <algorithm>
#include <array>
#include <charconv>
#include <filesystem>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <string_view>
#include <system_error>
#include <utility>
#include <vector>

struct OrtEnv;
struct OrtEpDevice;
struct OrtSessionOptions;
struct OrtStatus;

namespace antfrastructure::ort_plugins {

struct PluginLibrary
{
    std::string_view name;
    // Empty for a plugin that lies only beside ONNX Runtime.
    std::string_view root_variable;
    std::string_view linux_filename;
    std::string_view windows_filename;
};

inline constexpr PluginLibrary migraphx{ "MIGraphX", "ORT_AMDGPU_EP_ROOT", "libmigraphx-ep.so", "migraphx-ep.dll" };
inline constexpr PluginLibrary cuda{ "CUDAExecutionProvider",
    {},
    "libonnxruntime_providers_cuda.so",
    "onnxruntime_providers_cuda.dll" };
// What ONNX Runtime writes when another library took the name; other errors hold the last two words too.
inline constexpr std::string_view already_registered_error{ "EP library is already registered" };
// What ONNX Runtime writes when the card has no CUDA kernel; the plugin leaves out the error's name.
inline constexpr std::array<std::string_view, 2> cuda_no_kernel_errors{ "no kernel image is available",
    "cudaErrorNoKernelImageForDevice" };

inline auto lacks_cuda_kernel(std::string_view run_error) -> bool
{
    return std::any_of(cuda_no_kernel_errors.begin(), cuda_no_kernel_errors.end(), [&](std::string_view text) {
        return run_error.find(text) != std::string_view::npos;
    });
}

namespace detail {

    inline auto canonical_module(const std::filesystem::path &candidate, bool advertised, std::string &error)
      -> std::optional<std::filesystem::path>
    {
        std::error_code status;
        const auto resolved = std::filesystem::canonical(candidate, status);
        if (status) {
            std::error_code link_status;
            const auto entry = std::filesystem::symlink_status(candidate, link_status);
            if (!advertised && status == std::errc::no_such_file_or_directory
                && entry.type() != std::filesystem::file_type::symlink) {
                return std::nullopt;
            }
            error = "Cannot resolve plugin module " + utf8_paths::utf8_text(candidate) + ": " + status.message();
            return std::nullopt;
        }
        if (!std::filesystem::is_regular_file(resolved, status) || status) {
            error = "Plugin module is not a regular file: " + utf8_paths::utf8_text(resolved);
            return std::nullopt;
        }
        return resolved;
    }

}// namespace detail

inline auto plugin_library_path(const PluginLibrary &plugin,
  const std::filesystem::path &bundled_directory,
  std::string &error) -> std::optional<std::filesystem::path>
{
    error.clear();
    const auto root = install_paths::environment_path(plugin.root_variable).value_or(std::filesystem::path{});
    const bool advertised = !root.empty();
#ifdef _WIN32
    const auto filename = utf8_paths::path_from_utf8(plugin.windows_filename);
#else
    const auto filename = utf8_paths::path_from_utf8(plugin.linux_filename);
#endif
    if (!advertised) {
        if (bundled_directory.empty()) { return std::nullopt; }
        if (!bundled_directory.is_absolute()) {
            error = "Bundled ORT directory must be absolute: " + utf8_paths::utf8_text(bundled_directory);
            return std::nullopt;
        }
        return detail::canonical_module(bundled_directory / filename, false, error);
    }
    if (!root.is_absolute()) {
        error = std::string(plugin.root_variable) + " must be an absolute directory: " + utf8_paths::utf8_text(root);
        return std::nullopt;
    }
    std::error_code status;
    if (!std::filesystem::is_directory(root, status) || status) {
        error = std::string(plugin.root_variable) + " is not a directory: " + utf8_paths::utf8_text(root);
        return std::nullopt;
    }
#ifdef _WIN32
    const auto candidate = root / filename;
#else
    const auto candidate = root / "lib" / filename;
#endif
    return detail::canonical_module(candidate, true, error);
}

// An address in the supplied API locates its owning core without loading another runtime.
inline auto owning_library_directory(const void *address, std::string &error) -> std::optional<std::filesystem::path>
{
    error.clear();
    if (address == nullptr) {
        error = "The owning ONNX Runtime API address is missing";
        return std::nullopt;
    }
    const auto library = install_paths::module_path(address);
    if (!library) {
        error = "Cannot locate the owning ONNX Runtime module";
        return std::nullopt;
    }
    std::error_code status;
    const auto resolved = std::filesystem::canonical(*library, status);
    if (status) {
        error = "Cannot resolve the owning ONNX Runtime module: " + status.message();
        return std::nullopt;
    }
    return resolved.parent_path();
}

template<typename Api>
inline auto plugin_library_path(const Api &api, const PluginLibrary &plugin, std::string &error)
  -> std::optional<std::filesystem::path>
{
    const auto advertised = plugin_library_path(plugin, {}, error);
    if (advertised || !error.empty()) { return advertised; }
    const auto directory = owning_library_directory(reinterpret_cast<const void *>(api.GetErrorMessage), error);
    if (!directory) { return std::nullopt; }
    return plugin_library_path(plugin, *directory, error);
}

// A registry must be shared by callers of one live environment; it never unregisters external factories.
template<typename Api> class PluginRegistry
{
  public:
    using ProviderOptions = std::vector<std::pair<std::string, std::string>>;

    PluginRegistry(const Api &api, OrtEnv *environment) : api_(api), environment_(environment) {}
    PluginRegistry(const PluginRegistry &) = delete;
    auto operator=(const PluginRegistry &) -> PluginRegistry & = delete;

    auto register_library(const PluginLibrary &plugin,
      const std::filesystem::path &bundled_directory,
      std::string &error) -> bool
    {
        std::lock_guard<std::mutex> lock(mutex_);
        return ensure_registered(plugin, bundled_directory, error);
    }

    auto append_provider(OrtSessionOptions *options,
      const PluginLibrary &plugin,
      int device_index,
      const std::filesystem::path &bundled_directory,
      const ProviderOptions &provider_options,
      std::string &error,
      bool reuse_existing = false) -> bool
    {
        error.clear();
        if (device_index < 0) {
            error = "GPU device index must be non-negative";
            return false;
        }
        if (options == nullptr || api_.GetEpDevices == nullptr || api_.EpDevice_EpName == nullptr
            || api_.EpDevice_EpMetadata == nullptr || api_.GetKeyValue == nullptr
            || api_.SessionOptionsAppendExecutionProvider_V2 == nullptr) {
            error = "The owning ONNX Runtime cannot attach plugin devices";
            return false;
        }
        std::lock_guard<std::mutex> lock(mutex_);
        if (!ensure_registered(plugin, bundled_directory, error, reuse_existing)) { return false; }
        const auto *device = select_device(plugin.name, device_index, error);
        if (device == nullptr) { return false; }
        std::vector<const char *> keys;
        std::vector<const char *> values;
        for (const auto &option : provider_options) {
            keys.push_back(option.first.c_str());
            values.push_back(option.second.c_str());
        }
        return accept_status(api_.SessionOptionsAppendExecutionProvider_V2(
                               options, environment_, &device, 1, keys.data(), values.data(), keys.size()),
          error);
    }

    auto registered_libraries() const -> std::vector<std::string>
    {
        std::lock_guard<std::mutex> lock(mutex_);
        std::vector<std::string> names;
        for (const auto &entry : registered_) { names.push_back(entry.first); }
        return names;
    }

  private:
    auto accept_status(OrtStatus *status, std::string &error) const -> bool
    {
        if (status == nullptr) { return true; }
        auto release = [this](OrtStatus *value) { api_.ReleaseStatus(value); };
        const std::unique_ptr<OrtStatus, decltype(release)> owned(status, release);
        const auto *message = api_.GetErrorMessage(status);
        error = message == nullptr ? "ONNX Runtime returned an error without a message" : message;
        return false;
    }

    auto ensure_registered(const PluginLibrary &plugin,
      const std::filesystem::path &bundled_directory,
      std::string &error,
      bool reuse_existing = false) -> bool
    {
        error.clear();
        if (environment_ == nullptr || api_.RegisterExecutionProviderLibrary == nullptr
            || api_.GetErrorMessage == nullptr || api_.ReleaseStatus == nullptr) {
            error = "The owning ONNX Runtime cannot register plugin libraries";
            return false;
        }
        const auto path = bundled_directory.empty() ? plugin_library_path(api_, plugin, error)
                                                    : plugin_library_path(plugin, bundled_directory, error);
        if (!path) {
            if (error.empty()) { error = std::string(plugin.name) + " plugin is unavailable"; }
            return false;
        }
        const std::string name(plugin.name);
        const auto previous = registered_.find(name);
        if (previous != registered_.end()) {
            if (previous->second == *path) { return true; }
            error = name + " is already registered from " + utf8_paths::utf8_text(previous->second) + ", refusing "
                    + utf8_paths::utf8_text(*path);
            return false;
        }
        if (reuse_existing) {
            const auto *existing = select_device(plugin.name, 0, error, false);
            if (!error.empty()) { return false; }
            if (existing != nullptr) { return true; }
        }
        if (!accept_status(api_.RegisterExecutionProviderLibrary(environment_, name.c_str(), path->c_str()), error)) {
            // Registered by another library that lists no device: the caller's selection then says so.
            return reuse_existing && error.find(already_registered_error) != std::string::npos;
        }
        registered_.emplace(name, *path);
        return true;
    }

    // CUDA's plugin lists the cards in the system's order; an index means the number CUDA itself gives the card.
    auto device_number(const OrtEpDevice *device, int place) const -> int
    {
        const auto *metadata = api_.EpDevice_EpMetadata(device);
        const auto *number = metadata == nullptr ? nullptr : api_.GetKeyValue(metadata, "cuda_device_id");
        if (number != nullptr) {
            static_cast<void>(std::from_chars(number, number + std::string_view(number).size(), place));
        }
        return place;
    }

    // Without require_match any device of the name will do, and none is no error.
    auto select_device(std::string_view name, int index, std::string &error, bool require_match = true) const
      -> const OrtEpDevice *
    {
        const OrtEpDevice *const *devices = nullptr;
        std::size_t count = 0;
        if (!accept_status(api_.GetEpDevices(environment_, &devices, &count), error)) { return nullptr; }
        if (count != 0 && devices == nullptr) {
            error = "ONNX Runtime returned a null plugin device list";
            return nullptr;
        }
        int matching = 0;
        const OrtEpDevice *selected = nullptr;
        for (std::size_t position = 0; position < count; ++position) {
            const auto *device = devices[position];
            const auto *ep_name = device == nullptr ? nullptr : api_.EpDevice_EpName(device);
            if (ep_name == nullptr) {
                error = "ONNX Runtime returned an invalid plugin device";
                return nullptr;
            }
            if (name != ep_name) { continue; }
            const bool requested = device_number(device, matching++) == index;
            if (requested || !require_match) { selected = device; }
        }
        if (selected == nullptr && require_match) {
            error = std::string(name) + " device index " + std::to_string(index) + " is unavailable; found "
                    + std::to_string(matching);
        }
        return selected;
    }

    const Api &api_;
    OrtEnv *environment_;
    mutable std::mutex mutex_;
    std::map<std::string, std::filesystem::path> registered_;
};

}// namespace antfrastructure::ort_plugins
#endif
