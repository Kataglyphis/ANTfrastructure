// SPDX-License-Identifier: MIT
// test-utf8-path.sh's driver: utf8_path.hpp's text, bytes and narrow names, exit 0 when every case holds.
#include "utf8_path.hpp"

#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace fs = std::filesystem;
namespace utf8 = antfrastructure::utf8_paths;

namespace {

auto expect(bool holds, const char *what) -> int
{
    if (!holds) { std::fprintf(stderr, "FAIL: %s\n", what); }
    return holds ? 0 : 1;
}

// `path` holds two letters that only UTF-8 has together, and `name` spells it.
auto narrow_names(const fs::path &path, const std::string &name) -> int
{
#if defined(_WIN32)
    const UINT code_page = ::GetACP();
    int failures = 0;
    failures += expect(utf8::narrow_path(path) == (code_page == CP_UTF8 ? std::optional(name) : std::nullopt),
      "a name the code page cannot hold has no narrow form");
    failures += expect(
      utf8::narrow_path(fs::path(L"\u0141.txt")) != std::string("L.txt"), "no stand-in letter names another file");
    if (code_page == 1252) {
        failures += expect(utf8::narrow_path(fs::path(L"\u00E4.txt")) == std::string("\xE4.txt"),
          "a name the code page holds is spelled in it");
    }
    return failures;
#else
    return expect(utf8::narrow_path(path) == name, "every name has a narrow form where that is UTF-8");
#endif
}

}// namespace

auto main() -> int
{
    // U+00E4 and U+6F22 as UTF-8, so neither a Latin-1 nor an ASCII code page could carry the name.
    const std::string name = "models/\xC3\xA4\xE6\xBC\xA2.onnx";
    const fs::path path = utf8::path_from_utf8(name);
    const std::vector<std::uint8_t> bytes = utf8::utf8_bytes(path);
    int failures = 0;
    failures += expect(path == fs::u8path(name), "UTF-8 text gives the path the standard library reads from it");
    failures += expect(utf8::path_from_utf8("").empty(), "no text, no path");
    failures += expect(utf8::path_from_utf8("a\xFFz.txt").extension() == ".txt", "a stray byte costs no other letter");
    failures += expect(utf8::utf8_text(path) == name, "the text is the UTF-8 spelling");
    failures += expect(bytes.size() == name.size(), "one byte per UTF-8 code unit");
    failures += expect(!bytes.empty() && bytes[7] == 0xC3 && bytes.back() == 'x', "the bytes keep their order");
    failures += expect(utf8::generic_utf8_text(fs::u8path("a/b")) == "a/b", "a generic path keeps forward slashes");
    failures +=
      expect(utf8::utf8_text(fs::path()).empty() && utf8::utf8_bytes(fs::path()).empty(), "empty stays empty");
    failures += expect(utf8::narrow_path(fs::path("plain/ascii.txt")) == std::string("plain/ascii.txt"),
      "an ASCII path narrows to itself");
    failures += narrow_names(path, name);
    return failures == 0 ? 0 : 1;
}
