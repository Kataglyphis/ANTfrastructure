// SPDX-License-Identifier: MIT
// test-file-read.sh's driver: one scenario per argument against file_read.hpp, exit 0 when it holds.
#include "file_read.hpp"

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

namespace fs = std::filesystem;
namespace reader = antfrastructure::file_read;

namespace {

fs::path scratch;

auto expect(bool holds, const std::string &what) -> int
{
    if (!holds) { std::fprintf(stderr, "FAIL: %s\n", what.c_str()); }
    return holds ? 0 : 1;
}

auto write(const fs::path &relative, const std::string &bytes) -> fs::path
{
    const auto path = scratch / relative;
    std::ofstream(path, std::ios::binary) << bytes;
    return path;
}

auto devices() -> int
{
    int failures = 0;
    for (const char *device : { "con",
           "CON",
           "Con.TXT",
           "shaders/con",
           "shaders\\con.spv",
           "con . ",
           "nul",
           "prn",
           "aux",
           "com0",
           "COM9",
           "lpt3" }) {
        failures += expect(reader::is_windows_reserved_device_name(device), std::string(device) + " is a device");
    }
    for (const char *ordinary : { "console", "connect.spv", "acon", "my.con", "com", "com10", "lpt", "", "a/b.spv" }) {
        failures += expect(!reader::is_windows_reserved_device_name(ordinary), std::string(ordinary) + " is a file");
    }
    return failures;
}

auto missing() -> int
{
    const auto path = scratch / "absent.txt";
    return expect(!reader::read_text(path).has_value(), "no text from a missing file")
           + expect(!reader::read_bytes(path).has_value(), "no bytes from a missing file")
           + expect(!reader::file_exists(path), "a missing file does not exist");
}

auto directory() -> int
{
    return expect(!reader::read_text(scratch).has_value(), "a directory gives no text")
           + expect(!reader::read_bytes(scratch).has_value(), "a directory gives no bytes")
           + expect(reader::file_exists(scratch) && !reader::is_readable_regular_file(scratch), "it exists, unread");
}

auto device() -> int
{
    return expect(!reader::read_text("/dev/zero").has_value(), "a character device is refused, not read forever")
           + expect(!reader::read_bytes("/dev/zero").has_value(), "the byte reader refuses it too");
}

auto exact() -> int
{
    const std::string bytes("a\0b\r\nc", 6);
    const auto path = write("exact.bin", bytes);
    const auto text = reader::read_text(path);
    const auto raw = reader::read_bytes(path);
    const auto empty = reader::read_bytes(write("empty.bin", ""));
    return expect(text.has_value() && *text == bytes, "the text keeps NUL and CRLF")
           + expect(raw.has_value() && std::string(raw->begin(), raw->end()) == bytes, "the bytes round-trip")
           + expect(empty.has_value() && empty->empty(), "an empty file is an empty vector, not nothing")
           + expect(reader::file_exists(path) && reader::is_readable_regular_file(path), "a file is a regular file");
}

}// namespace

auto main(int argc, char **argv) -> int
{
    if (argc != 3) { return 2; }
    scratch = fs::path(argv[2]);
    const std::string scenario = argv[1];
    if (scenario == "devices") { return devices(); }
    if (scenario == "missing") { return missing(); }
    if (scenario == "directory") { return directory(); }
    if (scenario == "device") { return device(); }
    if (scenario == "exact") { return exact(); }
    return 2;
}
