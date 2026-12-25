// SPDX-License-Identifier: MIT
// test-usable-cpus-native.sh's driver: the contract's cases from stdin, or one cgroup scenario, exit 0 when it holds.
#include "usable_cpus.hpp"

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace fs = std::filesystem;
namespace usable = antfrastructure::usable_cpus;

namespace {

using Levels = std::vector<std::optional<std::string>>;

fs::path scratch;

auto expect(bool holds, const std::string &what) -> int
{
    if (!holds) { std::fprintf(stderr, "FAIL: %s\n", what.c_str()); }
    return holds ? 0 : 1;
}

auto split(const std::string &line) -> std::vector<std::string>
{
    std::vector<std::string> fields;
    std::size_t start = 0;
    for (auto tab = line.find('\t'); tab != std::string::npos; tab = line.find('\t', start)) {
        fields.push_back(line.substr(start, tab - start));
        start = tab + 1;
    }
    fields.push_back(line.substr(start));
    return fields;
}

// One case a line: name, affinity, expected count, then each cpu.max text with `-` for a missing file.
auto contract() -> int
{
    int failures = 0;
    int cases = 0;
    std::string line;
    while (std::getline(std::cin, line)) {
        const auto fields = split(line);
        if (fields.size() < 3) { return 2; }
        Levels levels;
        for (std::size_t i = 3; i < fields.size(); ++i) {
            levels.push_back(fields[i] == "-" ? std::nullopt : std::optional<std::string>(fields[i]));
        }
        const int got = usable::usable_of(std::stoi(fields[1]), levels);
        failures += expect(got == std::stoi(fields[2]), fields[0] + ": got " + std::to_string(got));
        ++cases;
    }
    return cases == 0 ? 2 : failures;
}

// A cgroup root holding each relative directory's cpu.max, and a /proc/self/cgroup naming `membership`.
void tree(const std::string &membership, const std::vector<std::pair<std::string, std::string>> &limits)
{
    for (const auto &limit : limits) {
        fs::create_directories(scratch / "cgroup" / limit.first);
        std::ofstream(scratch / "cgroup" / limit.first / "cpu.max") << limit.second << '\n';
    }
    fs::create_directories(scratch / "cgroup");
    std::ofstream(scratch / "proc-self-cgroup") << membership;
}

auto walked() -> Levels { return usable::cgroup_cpu_max(scratch / "cgroup", scratch / "proc-self-cgroup"); }

auto scenario(const std::string &name) -> int
{
    if (name == "walk") {
        tree("12:cpu:/v1\n0::/user.slice/app\n", { { "user.slice/app", "max 100000" }, { ".", "400000 100000" } });
        return expect(walked() == Levels{ "max 100000", std::nullopt, "400000 100000" }, "own cgroup first, root last");
    }
    if (name == "outside") {
        tree("0::/../../other\n", { { ".", "200000 100000" } });
        return expect(walked() == Levels{ "200000 100000" }, "a cgroup outside the namespace reads its root only");
    }
    if (name == "v1") {
        tree("4:cpu,cpuacct:/docker/1\n", { { ".", "100000 100000" } });
        return expect(walked().empty(), "no cgroup v2 line reads nothing")
               + expect(usable::cgroup_cpu_max(scratch / "cgroup", scratch / "missing").empty(), "no proc file");
    }
    if (name == "malformed") {
        return expect(usable::usable_of(4, Levels{ "100000 0", "fifty 100000", "200000" }) == 4, "no limit from junk")
               + expect(usable::usable_of(4, Levels{ "200000 100000\n" }) == 2, "a trailing newline still reads")
               + expect(usable::usable_of(0, Levels{}) == 1, "at least one");
    }
    if (name == "self") {
        const int affinity = usable::affinity_count();
        const int process = usable::process_usable();
        int failures = expect(affinity >= 1, "the mask holds a CPU")
                       + expect(process >= 1 && process <= affinity, "the quota only lowers the mask");
#if defined(_WIN32)
        DWORD_PTR mask = 0;
        DWORD_PTR system = 0;
        ::GetProcessAffinityMask(::GetCurrentProcess(), &mask, &system);
        ::SetProcessAffinityMask(::GetCurrentProcess(), mask & (~mask + 1));
        failures += expect(usable::affinity_count() == 1, "a process held to one CPU counts one, not the hardware's");
#endif
        return failures;
    }
    return 2;
}

}// namespace

auto main(int argc, char **argv) -> int
{
    if (argc == 2 && std::string(argv[1]) == "contract") { return contract(); }
    if (argc != 3) { return 2; }
    scratch = fs::path(argv[2]);
    return scenario(argv[1]);
}
