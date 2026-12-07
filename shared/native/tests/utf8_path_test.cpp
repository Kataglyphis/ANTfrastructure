// SPDX-License-Identifier: MIT
// test-utf8-path.sh's driver: utf8_path.hpp's text, bytes and narrow names, exit 0 when every case holds.
#include "utf8_path.hpp"

#include <cstdint>
#include <cstdio>
#include <filesystem>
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

}// namespace

auto main() -> int
{
    // U+00E4 and U+6F22 as UTF-8, so neither a Latin-1 nor an ASCII code page could carry the name.
    const std::string name = "models/\xC3\xA4\xE6\xBC\xA2.onnx";
    const fs::path path = fs::u8path(name);
    const std::vector<std::uint8_t> bytes = utf8::utf8_bytes(path);
    int failures = 0;
    failures += expect(utf8::utf8_text(path) == name, "the text is the UTF-8 spelling");
    failures += expect(bytes.size() == name.size(), "one byte per UTF-8 code unit");
    failures += expect(!bytes.empty() && bytes[7] == 0xC3 && bytes.back() == 'x', "the bytes keep their order");
    failures += expect(utf8::generic_utf8_text(fs::u8path("a/b")) == "a/b", "a generic path keeps forward slashes");
    failures +=
      expect(utf8::utf8_text(fs::path()).empty() && utf8::utf8_bytes(fs::path()).empty(), "empty stays empty");
    failures += expect(utf8::narrow_path(fs::path("plain/ascii.txt")) == std::string("plain/ascii.txt"),
      "an ASCII path narrows to itself");
    return failures == 0 ? 0 : 1;
}
