// SPDX-License-Identifier: MIT
// test-environment-native.sh's driver: reads, writes and the scoped value of environment.hpp, exit 0 when they hold.
#include "environment.hpp"

#include <cstdio>
#include <cstdlib>
#include <optional>
#include <string>

namespace environment = antfrastructure::environment;

namespace {

const std::string name = "ANT_ENVIRONMENT_TEST";

auto expect(bool holds, const char *what) -> int
{
    if (!holds) { std::fprintf(stderr, "FAIL: %s\n", what); }
    return holds ? 0 : 1;
}

auto reads() -> int
{
    // Long enough for the buffer of the second Windows call, with a space and a separator in it.
    const std::string value = "C:/some dir;and=more " + std::string(300, 'x');
    int failures = expect(!environment::variable(name).has_value(), "unset is nothing");
    failures += expect(!environment::flag(name), "unset is no flag");
    failures += expect(environment::set_variable(name, value), "a value is set");
    failures += expect(environment::variable(name) == value, "a value reads back whole");
    failures += expect(environment::flag(name), "a value is a flag");
    failures += expect(environment::set_variable(name, "1"), "a second value is set");
    failures += expect(environment::variable(name) == "1", "the second value replaces the first");
    failures += expect(environment::set_variable(name, ""), "an empty value is taken");
    failures += expect(!environment::variable(name).has_value(), "an empty value removes the variable");
    return failures;
}

auto scoped() -> int
{
    int failures = 0;
    {
        const environment::ScopedVariable first(name, "outer");
        {
            const environment::ScopedVariable second(name, "inner");
            failures += expect(environment::variable(name) == "inner", "the inner value holds in its scope");
        }
        failures += expect(environment::variable(name) == "outer", "the outer value comes back");
        const environment::ScopedVariable removed(name, "");
        failures += expect(!environment::variable(name).has_value(), "a scope can remove a variable");
    }
    failures += expect(!environment::variable(name).has_value(), "an unset variable is unset again");
    return failures;
}

#if !defined(_WIN32)
auto empty() -> int
{
    // Only here: Windows holds no empty variable.
    ::setenv(name.c_str(), "", 1);
    return expect(environment::variable(name) == "", "set but empty reads as empty")
           + expect(!environment::flag(name), "set but empty is no flag") + ::unsetenv(name.c_str());
}
#endif

}// namespace

auto main() -> int
{
    int failures = reads() + scoped();
#if !defined(_WIN32)
    failures += empty();
#endif
    return failures == 0 ? 0 : 1;
}
