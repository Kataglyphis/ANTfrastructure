// SPDX-License-Identifier: MIT
#ifndef ANT_INFRASTRUCTURE_USABLE_CPUS_HPP
#define ANT_INFRASTRUCTURE_USABLE_CPUS_HPP

#include <algorithm>
#include <charconv>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <optional>
#include <string>
#include <string_view>
#include <system_error>
#include <thread>
#include <vector>

#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#elif defined(__linux__)
#include <sched.h>
#endif

// The binding of shared/contracts/usable-cpus.json (CON304); test-usable-cpus-native.sh replays every case.
namespace antfrastructure::usable_cpus {

/// The whole number `text` spells and nothing else, or nothing.
inline auto parse_count(std::string_view text) -> std::optional<std::int64_t>
{
    std::int64_t value = 0;
    const auto read = std::from_chars(text.data(), text.data() + text.size(), value);
    if (read.ec != std::errc{} || read.ptr != text.data() + text.size()) { return std::nullopt; }
    return value;
}

/// Whole CPUs of a `<quota> <period>` cpu.max text, rounded down; `max`, a malformed text and a zero period set none.
inline auto quota_cpus(std::string_view cpu_max) -> std::optional<std::int64_t>
{
    while (!cpu_max.empty() && (cpu_max.back() == '\n' || cpu_max.back() == ' ')) { cpu_max.remove_suffix(1); }
    const auto space = cpu_max.find(' ');
    if (space == std::string_view::npos) { return std::nullopt; }
    const auto quota = parse_count(cpu_max.substr(0, space));
    const auto period = parse_count(cpu_max.substr(space + 1));
    if (!quota || !period || *quota < 0 || *period <= 0) { return std::nullopt; }
    return *quota / *period;
}

/// max(1, min(affinity, each quota in whole CPUs)): the floor of the smallest share is the smallest floor.
inline auto usable_of(int affinity, const std::vector<std::optional<std::string>> &cpu_max) -> int
{
    std::int64_t usable = affinity;
    for (const auto &text : cpu_max) {
        if (!text) { continue; }
        if (const auto cpus = quota_cpus(*text)) { usable = (std::min)(usable, *cpus); }
    }
    return static_cast<int>((std::max)(usable, std::int64_t{ 1 }));
}

/// Each cpu.max from the process's cgroup v2 up to the root, own first, nothing where a level has none.
inline auto cgroup_cpu_max(const std::filesystem::path &root = "/sys/fs/cgroup",
  const std::filesystem::path &proc_cgroup = "/proc/self/cgroup") -> std::vector<std::optional<std::string>>
{
    std::ifstream membership(proc_cgroup);
    std::string line;
    std::optional<std::string> path;
    while (std::getline(membership, line)) {
        if (line.compare(0, 3, "0::") == 0) {
            path = line.substr(3);
            break;
        }
    }
    if (!path) { return {}; }
    std::vector<std::string> parts;
    for (std::size_t start = 0; start <= path->size();) {
        const auto end = (std::min)(path->find('/', start), path->size());
        if (end > start) { parts.push_back(path->substr(start, end - start)); }
        start = end + 1;
    }
    // A cgroup outside this namespace shows as ../..; only the namespace's root is visible then.
    if (std::find(parts.begin(), parts.end(), "..") != parts.end()) { parts.clear(); }
    std::vector<std::optional<std::string>> found;
    for (auto depth = parts.size() + 1; depth-- > 0;) {
        auto dir = root;
        for (std::size_t level = 0; level < depth; ++level) { dir /= parts[level]; }
        std::ifstream file(dir / "cpu.max");
        std::string text;
        if (file && std::getline(file, text)) {
            found.emplace_back(text);
        } else {
            found.emplace_back(std::nullopt);
        }
    }
    return found;
}

/// The CPUs in the process's affinity mask, the hardware count where the platform has none, at least 1.
inline auto affinity_count() -> int
{
    auto count = static_cast<int>(std::thread::hardware_concurrency());
#if defined(_WIN32)
    DWORD_PTR process_mask = 0;
    DWORD_PTR system_mask = 0;
    if (::GetProcessAffinityMask(::GetCurrentProcess(), &process_mask, &system_mask) != 0) {
        count = 0;
        for (; process_mask != 0; process_mask &= process_mask - 1) { ++count; }
    }
#elif defined(__linux__)
    cpu_set_t allowed;
    CPU_ZERO(&allowed);
    if (::sched_getaffinity(0, sizeof(allowed), &allowed) == 0) { count = CPU_COUNT(&allowed); }
#endif
    return (std::max)(count, 1);
}

/// The contract's count for this process: the affinity mask, capped on Linux by every cgroup v2 quota above it.
inline auto process_usable() -> int
{
#if defined(__linux__)
    return usable_of(affinity_count(), cgroup_cpu_max());
#else
    return affinity_count();
#endif
}

}// namespace antfrastructure::usable_cpus

#endif
