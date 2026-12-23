#include "text_util.h"

#include <windows.h>

#include <algorithm>
#include <cstring>
#include <memory>

namespace layouts {

namespace {

constexpr std::wstring_view kWhitespace = L" \t\r\n";
constexpr std::string_view kUtf16Bom = "\xFF\xFE";
constexpr std::string_view kUtf8Bom = "\xEF\xBB\xBF";

// More than the plugin's file should ever hold; a file past it is left alone.
constexpr std::size_t kMaxTextFileBytes = 64 * 1024 * 1024;
constexpr wchar_t kByteOrderMark = 0xFEFF;

// A file handle that is closed on scope exit. CreateFile's failure value is not null.
struct FileCloser {
    void operator()(HANDLE handle) const noexcept { ::CloseHandle(handle); }
};
class FileHandle {
public:
    explicit FileHandle(HANDLE handle) noexcept : handle_(handle == INVALID_HANDLE_VALUE ? nullptr : handle) {}
    [[nodiscard]] HANDLE get() const noexcept { return handle_.get(); }
    explicit operator bool() const noexcept { return handle_ != nullptr; }

private:
    std::unique_ptr<void, FileCloser> handle_;
};

[[nodiscard]] std::wstring FromUtf8(std::string_view text) {
    std::wstring wide;
    if (text.empty()) return wide;
    const int length = static_cast<int>(text.size());
    const int size = ::MultiByteToWideChar(CP_UTF8, 0, text.data(), length, nullptr, 0);
    if (size <= 0) return wide;
    wide.resize_and_overwrite(static_cast<std::size_t>(size), [&](wchar_t* buffer, std::size_t capacity) {
        const int written = ::MultiByteToWideChar(CP_UTF8, 0, text.data(), length, buffer, static_cast<int>(capacity));
        return static_cast<std::size_t>(std::max(written, 0));
    });
    return wide;
}

} // namespace

std::wstring_view Trim(std::wstring_view text) noexcept {
    const auto first = text.find_first_not_of(kWhitespace);
    if (first == std::wstring_view::npos) return {};
    return text.substr(first, text.find_last_not_of(kWhitespace) - first + 1);
}

std::vector<std::wstring_view> SplitColumns(std::wstring_view line) {
    std::vector<std::wstring_view> columns;
    for (std::size_t begin = 0;;) {
        const std::size_t end = line.find(L'\t', begin);
        columns.push_back(line.substr(begin, end == std::wstring_view::npos ? end : end - begin));
        if (end == std::wstring_view::npos) return columns;
        begin = end + 1;
    }
}

std::wstring SingleLine(std::wstring_view text, std::size_t maxLength) {
    std::wstring line(text.substr(0, maxLength));
    std::ranges::replace_if(line, [](wchar_t c) { return c == L'\t' || c == L'\r' || c == L'\n'; }, L' ');
    return line;
}

std::wstring ToHex(unsigned long value, std::size_t minDigits) {
    char digits[2 * sizeof(value)];
    const char* const end = std::to_chars(digits, digits + std::size(digits), value, 16).ptr;
    const auto count = static_cast<std::size_t>(end - digits);

    std::wstring hex(minDigits > count ? minDigits - count : 0, L'0');
    for (const char* digit = digits; digit != end; ++digit) {
        hex += static_cast<wchar_t>(*digit >= 'a' ? *digit - 'a' + 'A' : *digit);
    }
    return hex;
}

std::optional<std::wstring> ReadTextFile(const std::filesystem::path& path) {
    const FileHandle file(::CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                                        FILE_ATTRIBUTE_NORMAL, nullptr));
    LARGE_INTEGER size{};
    if (!file || !::GetFileSizeEx(file.get(), &size)) return std::nullopt;
    const auto byteCount = static_cast<unsigned long long>(size.QuadPart);
    if (byteCount > kMaxTextFileBytes) return std::nullopt;

    std::string bytes(static_cast<std::size_t>(byteCount), '\0');
    DWORD read = 0;
    if (!::ReadFile(file.get(), bytes.data(), static_cast<DWORD>(bytes.size()), &read, nullptr)) return std::nullopt;
    bytes.resize(read);

    std::string_view data = bytes;
    std::wstring text;
    if (data.starts_with(kUtf16Bom)) {
        data.remove_prefix(kUtf16Bom.size());
        text.resize(data.size() / sizeof(wchar_t));
        std::memcpy(text.data(), data.data(), text.size() * sizeof(wchar_t));
    } else {
        if (data.starts_with(kUtf8Bom)) data.remove_prefix(kUtf8Bom.size());
        text = FromUtf8(data);
    }
    std::erase(text, L'\r');
    return text;
}

bool WriteTextFile(const std::filesystem::path& path, std::wstring_view text) {
    std::wstring out(1, kByteOrderMark);
    out.reserve(1 + text.size() + text.size() / 16 + 1);
    for (const wchar_t c : text) {
        if (c == L'\n') out += L'\r';
        out += c;
    }
    const std::size_t byteCount = out.size() * sizeof(wchar_t);
    if (byteCount > kMaxTextFileBytes) return false;

    // Written beside the file and moved over it, so the file is always whole.
    std::filesystem::path temp = path;
    temp += L".tmp";
    {
        const FileHandle file(
            ::CreateFileW(temp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr));
        DWORD written = 0;
        if (!file || !::WriteFile(file.get(), out.data(), static_cast<DWORD>(byteCount), &written, nullptr) ||
            written != byteCount) {
            return false;
        }
        // On the disk before it is given the file's name. A rename is kept by the file
        // system's journal and what a file holds is not, so without this a power cut just
        // after could leave the name on a file whose contents never got there.
        ::FlushFileBuffers(file.get());
    }
    if (!::MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        ::DeleteFileW(temp.c_str());
        return false;
    }
    return true;
}

} // namespace layouts
