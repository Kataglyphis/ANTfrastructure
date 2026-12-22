// SPDX-License-Identifier: MIT
// test-temp-files-native.sh's driver: names, contents and removal of temp_files.hpp, exit 0 when they hold.
#include "temp_files.hpp"

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <optional>
#include <string>
#include <string_view>

namespace fs = std::filesystem;
namespace temp = antfrastructure::temp_files;

namespace {

auto expect(bool holds, const char *what) -> int
{
    if (!holds) { std::fprintf(stderr, "FAIL: %s\n", what); }
    return holds ? 0 : 1;
}

auto text_of(const fs::path &path) -> std::string
{
    std::ifstream in(path, std::ios::binary);
    return { std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>() };
}

auto file() -> int
{
    constexpr std::string_view contents("a\r\nb\0c\n", 7);
    fs::path kept;
    int failures = 0;
    {
        const temp::TempFile first("ant-temp", ".bin", contents);
        const temp::TempFile second("ant-temp", ".bin", "");
        kept = first.path();
        failures +=
          expect(fs::equivalent(kept.parent_path(), fs::temp_directory_path()), "the file lies in the temp directory");
        failures += expect(kept.extension() == ".bin", "the extension comes last");
        failures += expect(kept.filename().string().rfind("ant-temp-", 0) == 0, "the stem comes first");
        failures += expect(text_of(kept) == contents, "the contents are exact");
        failures += expect(kept != second.path(), "two files of one stem have two names");
        failures += expect(fs::exists(second.path()), "an empty file is there too");
    }
    return failures + expect(!fs::exists(kept), "the file goes with its scope");
}

auto folder() -> int
{
    fs::path kept;
    int failures = 0;
    {
        const temp::TempFolder tree(fs::path(u8"ant-temp-\u00FCber"));
        kept = tree.path();
        failures += expect(fs::is_directory(kept) && fs::is_empty(kept), "the folder is there and empty");
        failures += expect(temp::write_file(kept / "deep" / "er" / "x.txt", "x"), "a file's folders are made");
        failures += expect(text_of(kept / "deep" / "er" / "x.txt") == "x", "the deep file reads back");
        failures += expect(temp::write_file(kept / "deep" / "er" / "x.txt", "yy"), "a file is written again");
        failures += expect(text_of(kept / "deep" / "er" / "x.txt") == "yy", "the second text replaces the first");
        failures += expect(!temp::write_file(kept / "deep", "x"), "a folder takes no text");
    }
    return failures + expect(!fs::exists(kept), "the folder goes with everything in it");
}

// A helper that can fail fills a folder and hands it on; its own object dies on the way.
auto filled_folder(std::string_view text) -> std::optional<temp::TempFolder>
{
    temp::TempFolder tree("ant-temp-moved");
    if (!temp::write_file(tree.path() / "x.txt", text)) { return std::nullopt; }
    return tree;
}

auto moved() -> int
{
    fs::path first;
    fs::path second;
    int failures = 0;
    {
        auto tree = filled_folder("first");
        if (!tree.has_value()) { return expect(false, "the helper wrote its folder"); }
        first = tree->path();
        failures += expect(text_of(first / "x.txt") == "first", "a folder handed on keeps its files");
        tree = filled_folder("second");
        if (!tree.has_value()) { return expect(false, "the helper wrote a second folder"); }
        second = tree->path();
        failures += expect(!fs::exists(first), "the replaced folder is gone");
        failures += expect(text_of(second / "x.txt") == "second", "the folder that replaces it is there");
    }
    return failures + expect(!fs::exists(second), "the last owner removes the folder");
}

auto refused() -> int
{
    // Longer than a file name may be, so the folder cannot be made.
    const temp::TempFolder none(std::string(300, 'x'));
    return expect(none.path().empty(), "a folder that could not be made has no path");
}

}// namespace

auto main() -> int
{
    const int failures = file() + folder() + moved() + refused();
    return failures == 0 ? 0 : 1;
}
