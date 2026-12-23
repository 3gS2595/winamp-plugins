#include "../../tests/test_framework.h"

#include "text_util.h"

#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>

using namespace layouts;

namespace {

std::filesystem::path TempFile(std::wstring_view name) {
    return std::filesystem::temp_directory_path() / (L"screen_layouts_tests_" + std::wstring(name));
}

std::string ReadBytes(const std::filesystem::path& path) {
    std::ifstream file(path, std::ios::binary);
    return {std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};
}

} // namespace

TEST_CASE(TrimsText) {
    EXPECT_EQ(Trim(L"  a b \r\n"), std::wstring_view(L"a b"));
    EXPECT(Trim(L" \t\r\n").empty());
    EXPECT_EQ(Trim(L"x"), std::wstring_view(L"x"));
}

TEST_CASE(SplitsALineIntoItsColumns) {
    const auto columns = SplitColumns(L"a\t\tc d\t");
    EXPECT_EQ(columns.size(), std::size_t{4});
    EXPECT_EQ(columns[0], std::wstring_view(L"a"));
    EXPECT(columns[1].empty());
    EXPECT_EQ(columns[2], std::wstring_view(L"c d"));
    EXPECT(columns[3].empty());
    // A line with nothing on it has one column, with nothing in it.
    EXPECT_EQ(SplitColumns(L"").size(), std::size_t{1});
    EXPECT_EQ(SplitColumns(L"alone").size(), std::size_t{1});

    EXPECT_EQ(SingleLine(L"one\ttwo\r\nthree", 100), L"one two  three");
    EXPECT_EQ(SingleLine(L"abcdef", 3), L"abc");
    EXPECT_EQ(SingleLine(L"", 3), L"");
}

TEST_CASE(ParsesLeadingNumbers) {
    EXPECT_EQ(ParseNumber<int>(L"42").value_or(-1), 42);
    EXPECT_EQ(ParseNumber<int>(L"  12abc").value_or(-1), 12);
    EXPECT_EQ(ParseNumber<int>(L"-7").value_or(0), -7);
    EXPECT(!ParseNumber<int>(L"abc"));
    EXPECT(!ParseNumber<int>(L""));
}

TEST_CASE(WritesHexadecimalAsInAGuid) {
    EXPECT_EQ(ToHex(0x6B0EDF80, 8), L"6B0EDF80");
    EXPECT_EQ(ToHex(0xC4, 4), L"00C4");
    EXPECT_EQ(ToHex(0, 2), L"00");
}

TEST_CASE(WritesAFileThatReadsBackTheSame) {
    const auto path = TempFile(L"utf16.txt");
    const std::wstring text = L"line one\tx\nline two \u2715\n";
    EXPECT(WriteTextFile(path, text));

    // UTF-16 with a byte-order mark, and lines that end in CR LF.
    const std::string bytes = ReadBytes(path);
    EXPECT(bytes.starts_with("\xFF\xFE"));
    EXPECT(bytes.contains(std::string_view("\r\0\n\0", 4)));
    EXPECT(!std::filesystem::exists(path.wstring() + L".tmp"));

    EXPECT_EQ(ReadTextFile(path).value_or(L""), text);
    std::filesystem::remove(path);
}

TEST_CASE(ReadsUtf8Files) {
    const auto path = TempFile(L"utf8.txt");
    {
        std::ofstream file(path, std::ios::binary);
        file << "\xEF\xBB\xBF"
                "a\tb\r\n\xC3\xA9\n";
    }
    EXPECT_EQ(ReadTextFile(path).value_or(L""), L"a\tb\n\u00E9\n");
    std::filesystem::remove(path);
}

TEST_CASE(MissingFileReadsAsNothing) {
    EXPECT(!ReadTextFile(TempFile(L"does_not_exist.txt")));
}
