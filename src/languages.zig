//! Languages shared by both providers. Each entry carries the code each API
//! expects: Google uses lowercase (zh-CN), DeepL uppercase (ZH).
const std = @import("std");

pub const Language = struct {
    name: []const u8,
    google: []const u8,
    deepl: []const u8,
};

pub const languages = [_]Language{
    .{ .name = "Auto detect", .google = "auto", .deepl = "" },
    .{ .name = "Spanish", .google = "es", .deepl = "ES" },
    .{ .name = "English", .google = "en", .deepl = "EN" },
    .{ .name = "French", .google = "fr", .deepl = "FR" },
    .{ .name = "German", .google = "de", .deepl = "DE" },
    .{ .name = "Italian", .google = "it", .deepl = "IT" },
    .{ .name = "Portuguese", .google = "pt", .deepl = "PT" },
    .{ .name = "Dutch", .google = "nl", .deepl = "NL" },
    .{ .name = "Polish", .google = "pl", .deepl = "PL" },
    .{ .name = "Swedish", .google = "sv", .deepl = "SV" },
    .{ .name = "Norwegian", .google = "no", .deepl = "NB" },
    .{ .name = "Danish", .google = "da", .deepl = "DA" },
    .{ .name = "Finnish", .google = "fi", .deepl = "FI" },
    .{ .name = "Russian", .google = "ru", .deepl = "RU" },
    .{ .name = "Ukrainian", .google = "uk", .deepl = "UK" },
    .{ .name = "Turkish", .google = "tr", .deepl = "TR" },
    .{ .name = "Arabic", .google = "ar", .deepl = "AR" },
    .{ .name = "Hebrew", .google = "iw", .deepl = "HE" },
    .{ .name = "Hindi", .google = "hi", .deepl = "HI" },
    .{ .name = "Japanese", .google = "ja", .deepl = "JA" },
    .{ .name = "Korean", .google = "ko", .deepl = "KO" },
    .{ .name = "Chinese (Simplified)", .google = "zh-CN", .deepl = "ZH" },
    .{ .name = "Chinese (Traditional)", .google = "zh-TW", .deepl = "ZH-TW" },
};

pub const names = blk: {
    var out: [languages.len][]const u8 = undefined;
    for (languages, 0..) |lang, i| out[i] = lang.name;
    break :blk out;
};

/// `code` is either a stored provider code ("ES", "es", "zh-CN") or a
/// lowercase display alias ("auto"). Unknown codes fall back to auto.
pub fn indexOfCode(code: []const u8, deepl: bool) usize {
    for (languages, 0..) |lang, i| {
        const candidate = if (deepl) lang.deepl else lang.google;
        if (candidate.len > 0 and std.ascii.eqlIgnoreCase(candidate, code)) return i;
    }
    return 0;
}

pub fn codeAt(index: usize, deepl: bool) []const u8 {
    const i = if (index < languages.len) index else 0;
    return if (deepl) languages[i].deepl else languages[i].google;
}

test "language codes round trip" {
    const es = indexOfCode("ES", true);
    try std.testing.expectEqualStrings("es", codeAt(es, false));
    const zh = indexOfCode("zh-CN", false);
    try std.testing.expectEqualStrings("ZH", codeAt(zh, true));
    try std.testing.expectEqual(@as(usize, 0), indexOfCode("klingon", true));
}
