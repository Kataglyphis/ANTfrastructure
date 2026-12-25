// SPDX-License-Identifier: MIT
// test-install-paths.sh's driver: one scenario per argument against install_paths.hpp, exit 0 when it holds.
#include "install_paths.hpp"

#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <optional>
#include <string>
#include <system_error>
#include <vector>

#if defined(_WIN32)
#include <windows.h>
#else
#include <dlfcn.h>
#endif

namespace fs = std::filesystem;
namespace paths = antfrastructure::install_paths;

namespace {

fs::path scratch;

void make(const fs::path &relative)
{
    std::error_code error;
    fs::create_directories((scratch / relative).parent_path(), error);
    std::ofstream(scratch / relative) << "x";
}

auto root_of(const fs::path &executable_dir, const fs::path &marker = "Resources") -> std::optional<fs::path>
{
    const auto roots = paths::install_roots_from_executable(scratch / executable_dir, marker);
    return roots.empty() ? std::nullopt : std::optional<fs::path>(roots.front());
}

auto expect(bool holds, const char *what) -> int
{
    if (!holds) { std::fprintf(stderr, "FAIL: %s\n", what); }
    return holds ? 0 : 1;
}

auto installed(const std::string &layout) -> int
{
    if (layout == "flat") {
        make("app/Resources/a.bin");
        return expect(root_of("app") == scratch / "app", "a flat copy is its own root");
    }
    make("Resources/a.bin");
    if (layout == "bin") { return expect(root_of("bin") == scratch, "bin/.. is the install root"); }
    if (layout == "bundle") { return expect(root_of("lib/someapp") == scratch, "lib/<name>/../.. is the root"); }
    make("bin/Resources/x");
    return expect(root_of("bin") == scratch, "bin/.. comes before bin/");
}

auto marker() -> int
{
    make("share/models/m.onnx");
    return expect(root_of("bin", "share") == scratch, "the marker folder names the root")
           + expect(!root_of("bin").has_value(), "a root without the marker does not count")
           + expect(paths::install_roots_from_executable(std::nullopt, "share").empty(), "no executable, no root");
}

auto order() -> int
{
    make("installed/Resources/Models/m.obj");
    make("source/Resources/Models/m.obj");
    const auto roots = paths::ordered_search_roots(
      paths::install_roots_from_executable(scratch / "installed/bin", "Resources"), { scratch / "source" });
    const auto found = paths::resolve_under_roots(roots, "Resources/Models/m.obj");
    const auto fallback =
      paths::resolve_under_roots(paths::ordered_search_roots({}, { scratch / "source" }), "Resources/Models/m.obj");
    return expect(found == scratch / "installed/Resources/Models/m.obj", "the executable's tree wins over the cwd")
           + expect(fallback == scratch / "source/Resources/Models/m.obj", "the cwd finds a source tree")
           + expect(
             !paths::resolve_under_roots(roots, "../installed/Resources/Models/m.obj").has_value(), ".. is refused");
}

auto user_dirs() -> int
{
    using Kind = paths::UserDirectoryKind;
    // Below the scratch tree: a path that starts with a slash is not absolute on Windows.
    paths::UserDirectoryEnvironment environment;
    environment.local_app_data = scratch / "appdata";
    environment.home = scratch / "home";
    environment.xdg_cache_home = fs::path("relative");
    environment.xdg_state_home = scratch / "state";
    const paths::UserDirectoryEnvironment home_only{ {}, {}, {}, scratch / "home" };
    return expect(paths::per_user_directory(Kind::Cache, environment, true, "App") == scratch / "appdata/App/cache",
             "Windows cache")
           + expect(paths::per_user_directory(Kind::Logs, environment, true, "App") == scratch / "appdata/App/logs",
             "Windows logs")
           + expect(paths::per_user_directory(Kind::Cache, environment, false, "App") == scratch / "home/.cache/App",
             "a relative XDG_CACHE_HOME means ~/.cache")
           + expect(paths::per_user_directory(Kind::Logs, environment, false, "App") == scratch / "state/App",
             "XDG_STATE_HOME")
           + expect(paths::per_user_directory(Kind::Logs, home_only, false, "App") == scratch / "home/.local/state/App",
             "~/.local/state")
           + expect(
             !paths::per_user_directory(Kind::Cache, paths::UserDirectoryEnvironment{}, false, "App").has_value(),
             "no HOME, no directory")
           + expect(
             !paths::per_user_directory(Kind::Cache, environment, false, "").has_value(), "no app name, no directory");
}

// The loader answers with an address in the library; the linker may answer &std::getenv with a stub in the program.
auto library_address() -> const void *
{
#if defined(_WIN32)
    return ::GetModuleHandleW(L"kernel32.dll");
#else
    return ::dlsym(RTLD_DEFAULT, "getenv");
#endif
}

auto modules() -> int
{
    std::error_code error;
    const auto program = paths::module_path(&scratch);
    const auto library = paths::module_path(library_address());
    const auto folder = paths::module_directory(library_address());
    return expect(program.has_value() && fs::equivalent(*program, paths::executable_path().value_or(""), error),
             "an address of the program names the program")
           + expect(library.has_value() && library->is_absolute() && fs::is_regular_file(*library, error),
             "an address of a library names its file")
           + expect(folder.has_value() && *folder == library.value_or("").parent_path()
                      && folder != paths::executable_directory(),
             "the folder is the library's, not the program's")
           + expect(!paths::module_path(nullptr).has_value(), "no address, no module")
           + expect(!paths::directory_of(fs::path("program")).has_value(), "a bare name has no folder")
           + expect(!paths::directory_of(std::nullopt).has_value(), "no file has no folder");
}

// Set here, because a Windows shell may drop a variable whose value is empty.
void set_empty_variable()
{
#if defined(_WIN32)
    ::SetEnvironmentVariableW(L"ANT_INSTALL_PATHS_EMPTY_VARIABLE", L"");
#else
    ::setenv("ANT_INSTALL_PATHS_EMPTY_VARIABLE", "", 1);
#endif
}

auto self() -> int
{
    set_empty_variable();
    const auto executable = paths::executable_path();
    const auto directory = paths::executable_directory();
    return expect(executable.has_value() && executable->stem() == "install-paths-driver", "the program's own file")
           + expect(directory.has_value() && executable.has_value() && *directory == executable->parent_path(),
             "its folder is the file's parent")
           + expect(paths::environment_path("ANT_INSTALL_PATHS_UNSET_VARIABLE") == std::nullopt, "unset is nothing")
           + expect(paths::environment_path("ANT_INSTALL_PATHS_EMPTY_VARIABLE") == fs::path(), "set but empty");
}

}// namespace

auto main(int argc, char **argv) -> int
{
    if (argc != 3) { return 2; }
    scratch = fs::path(argv[2]);
    const std::string scenario = argv[1];
    if (scenario == "order") { return order(); }
    if (scenario == "user-dirs") { return user_dirs(); }
    if (scenario == "marker") { return marker(); }
    if (scenario == "self") { return self(); }
    if (scenario == "modules") { return modules(); }
    return installed(scenario);
}
