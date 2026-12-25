// SPDX-License-Identifier: MIT
#ifndef ANT_INFRASTRUCTURE_FILE_READ_HPP
#define ANT_INFRASTRUCTURE_FILE_READ_HPP

#include <array>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <optional>
#include <string>
#include <string_view>
#include <system_error>
#include <type_traits>
#include <vector>

// Readers that neither throw nor hang: exceptions are off in every consumer, and a device opens but never ends.
namespace antfrastructure::file_read {

namespace detail {

    /// A character as device names compare: lower case, a superscript 1 to 3 as its digit, '?' for the rest of Unicode.
    inline auto device_character(std::uint32_t code) -> char
    {
        if (code == 0xB9U) { return '1'; }
        if (code == 0xB2U) { return '2'; }
        if (code == 0xB3U) { return '3'; }
        if (code > 0x7FU) { return '?'; }
        const auto ascii = static_cast<char>(code);
        return ascii >= 'A' && ascii <= 'Z' ? static_cast<char>(ascii - 'A' + 'a') : ascii;
    }

    /// The part of a path's last component that names a device: up to the first dot, without trailing spaces.
    template<typename Char> auto device_stem(const std::basic_string<Char> &native) -> std::string
    {
        using Unit = std::make_unsigned_t<Char>;
        std::size_t start = 0;
        for (std::size_t i = 0; i < native.size(); ++i) {
            if (native[i] == '/' || native[i] == '\\') { start = i + 1; }
        }
        std::string stem;
        for (std::size_t i = start; i < native.size() && native[i] != '.'; ++i) {
            const auto code = static_cast<std::uint32_t>(static_cast<Unit>(native[i]));
            // UTF-8 spells a superscript digit as 0xC2 and the byte a wide path holds alone.
            if constexpr (sizeof(Char) == 1) {
                if (code == 0xC2U) { continue; }
            }
            stem.push_back(device_character(code));
        }
        while (!stem.empty() && stem.back() == ' ') { stem.pop_back(); }
        return stem;
    }

}// namespace detail

/// True for a last component Windows opens as a device: con, prn, aux, nul, conin$, conout$, com0-9, lpt0-9, by stem.
inline auto is_windows_reserved_device_name(const std::filesystem::path &path) -> bool
{
    const std::string stem = detail::device_stem(path.native());
    static constexpr std::array<std::string_view, 6> kDevices{ "con", "prn", "aux", "nul", "conin$", "conout$" };
    for (const auto device : kDevices) {
        if (stem == device) { return true; }
    }
    return stem.size() == 4 && (stem.compare(0, 3, "com") == 0 || stem.compare(0, 3, "lpt") == 0) && stem[3] >= '0'
           && stem[3] <= '9';
}

/// True only for a regular file: a directory opens on POSIX, and a device opens and then blocks the read.
inline auto is_readable_regular_file(const std::filesystem::path &path) -> bool
{
#if defined(_WIN32)
    if (is_windows_reserved_device_name(path)) { return false; }
#endif
    std::error_code error;
    return std::filesystem::is_regular_file(path, error) && !error;
}

/// Whether anything is there; a path the OS refuses to query counts as absent, where exists() would throw.
inline auto file_exists(const std::filesystem::path &path) -> bool
{
#if defined(_WIN32)
    if (is_windows_reserved_device_name(path)) { return false; }
#endif
    std::error_code error;
    return std::filesystem::exists(path, error) && !error;
}

/// The file's exact bytes as text, CRLF kept; nothing for a missing file, a directory or a device.
inline auto read_text(const std::filesystem::path &path) -> std::optional<std::string>
{
    if (!is_readable_regular_file(path)) { return std::nullopt; }
    std::ifstream file(path, std::ios::binary);
    if (!file.is_open()) { return std::nullopt; }
    std::string text((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
    if (file.bad()) { return std::nullopt; }
    return text;
}

/// The file's bytes; nothing for a missing file, a directory or a device, and an empty vector for an empty file.
inline auto read_bytes(const std::filesystem::path &path) -> std::optional<std::vector<char>>
{
    if (!is_readable_regular_file(path)) { return std::nullopt; }
    std::ifstream file(path, std::ios::binary | std::ios::ate);
    if (!file.is_open()) { return std::nullopt; }
    const std::streampos end = file.tellg();
    if (end < 0) { return std::nullopt; }
    std::vector<char> bytes(static_cast<std::size_t>(end));
    file.seekg(0);
    file.read(bytes.data(), static_cast<std::streamsize>(bytes.size()));
    if (file.gcount() != static_cast<std::streamsize>(bytes.size())) { return std::nullopt; }
    return bytes;
}

}// namespace antfrastructure::file_read

#endif
