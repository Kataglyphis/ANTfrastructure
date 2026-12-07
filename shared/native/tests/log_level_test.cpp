// SPDX-License-Identifier: MIT
// test-log-level.sh's driver: the threshold names, the environment override and the build default, exit 0 when they hold.
#include "log_level.hpp"

#include <cstdio>
#include <string>

namespace level = antfrastructure::log_level;

namespace {

auto expect(bool holds, const std::string &what) -> int
{
    if (!holds) { std::fprintf(stderr, "FAIL: %s\n", what.c_str()); }
    return holds ? 0 : 1;
}

}// namespace

auto main() -> int
{
    int failures = 0;
    failures += expect(level::name(level::Level::Trace) == "trace", "trace is spelled trace");
    failures += expect(level::name(level::Level::Warning) == "warning", "warning is spelled warning");
    failures += expect(level::name(level::Level::Off) == "off", "off is spelled off");
    failures += expect(level::parse("INFO") == level::Level::Info, "parse ignores case");
    failures += expect(level::parse("Warning") == level::Level::Warning, "parse takes a mixed case name");
    failures += expect(!level::parse("warn").has_value(), "warn is not a name here");
    failures += expect(!level::parse("debugx").has_value(), "a longer text is no name");
    failures += expect(!level::parse("").has_value(), "empty is no name");
    failures += expect(level::parse("TRACE") == level::Level::Trace, "parse takes trace in any case");
    failures += expect(level::build_default(true) == level::Level::Warning, "release defaults to warning");
    failures += expect(level::build_default(false) == level::Level::Trace, "debug keeps every message");
    failures += expect(level::from_environment(std::nullopt, false) == level::Level::Trace, "unset is the default");
    failures += expect(level::from_environment("trace", true) == level::Level::Trace, "trace overrides release");
    failures += expect(level::from_environment("debug", false) == level::Level::Debug, "debug overrides debug");
    failures += expect(level::from_environment("nonsense", true) == level::Level::Warning, "junk is the default");
    failures += expect(level::from_environment("error", true) == level::Level::Error, "a valid value overrides");
    failures += expect(level::from_environment("DEBUG", true) == level::Level::Debug, "an override ignores case");
    return failures == 0 ? 0 : 1;
}
