// Text helpers with no knowledge of Winamp: the columns of a line, numbers, and the plain
// text file the layouts are kept in.
#pragma once

#include <charconv>
#include <cstddef>
#include <filesystem>
#include <iterator>
#include <optional>
#include <string>
#include <string_view>
#include <type_traits>
#include <vector>

namespace layouts {

// `text` without the spaces, tabs and line ends around it.
[[nodiscard]] std::wstring_view Trim(std::wstring_view text) noexcept;
// The columns of a line of the plugin's file, which have tabs between them. Empty ones are
// kept: a column is known by its place.
[[nodiscard]] std::vector<std::wstring_view> SplitColumns(std::wstring_view line);
// `text` made fit to be a column of such a line: cut to `maxLength`, with a space for
// each tab and line end in it.
[[nodiscard]] std::wstring SingleLine(std::wstring_view text, std::size_t maxLength);

// The number `text` begins with, as _wtoi reads one, but whatever the locale. Nothing if
// it doesn't begin with a number.
template <typename Number>
    requires std::is_arithmetic_v<Number>
[[nodiscard]] std::optional<Number> ParseNumber(std::wstring_view text) noexcept {
    text = Trim(text);
    char digits[64];
    std::size_t count = 0;
    for (const wchar_t c : text) {
        if (c > 0x7F || count == std::size(digits)) break;
        digits[count++] = static_cast<char>(c);
    }
    Number value{};
    if (std::from_chars(digits, digits + count, value).ec != std::errc{}) return std::nullopt;
    return value;
}

// `value` in hexadecimal, in capitals, padded with zeros to at least `minDigits`.
[[nodiscard]] std::wstring ToHex(unsigned long value, std::size_t minDigits);

// Reads a whole text file, with every line ending in '\n'. The file the plugin writes is
// UTF-16; UTF-8, with a byte-order mark or without, is read as well.
[[nodiscard]] std::optional<std::wstring> ReadTextFile(const std::filesystem::path& path);
// Writes `text`, whose lines end in '\n', as a UTF-16 text file. The file is replaced in
// one step, so a failed write leaves the old one, and what is written is on the disk before
// it takes the old one's place: a power cut leaves one or the other whole.
bool WriteTextFile(const std::filesystem::path& path, std::wstring_view text);

} // namespace layouts
