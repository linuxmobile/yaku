//! Small helpers for the flat `key = value` files Yaku uses for settings
//! and custom themes. No dependency on nanoui: these are easy to unit test.
const std = @import("std");

pub fn trim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

/// Zig 0.17 has no global getenv; the app links libc through nanoui.
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

pub fn env(name: [*:0]const u8) ?[]const u8 {
    return if (getenv(name)) |raw| std.mem.span(raw) else null;
}

/// Looks up a key in a flat TOML-like file. Quoted values lose their quotes;
/// comments, section headers and unknown keys are ignored. The returned slice
/// points into `text`, which must outlive it.
pub fn value(text: []const u8, key: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = trim(raw);
        if (line.len == 0 or line[0] == '#' or line[0] == '[') continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        if (!std.mem.eql(u8, trim(line[0..eq]), key)) continue;
        var v = trim(line[eq + 1 ..]);
        // A trailing comment is only a comment after whitespace.
        if (std.mem.indexOf(u8, v, " #")) |at| v = trim(v[0..at]);
        if (v.len >= 2 and (v[0] == '"' or v[0] == '\'') and v[v.len - 1] == v[0]) {
            return v[1 .. v.len - 1];
        }
        return v;
    }
    return null;
}

pub fn parseBool(text: []const u8, key: []const u8, fallback: bool) bool {
    const v = value(text, key) orelse return fallback;
    if (std.ascii.eqlIgnoreCase(v, "true") or std.mem.eql(u8, v, "1")) return true;
    if (std.ascii.eqlIgnoreCase(v, "false") or std.mem.eql(u8, v, "0")) return false;
    return fallback;
}

pub fn parseU64(text: []const u8, key: []const u8, fallback: u64) u64 {
    const v = value(text, key) orelse return fallback;
    return std.fmt.parseInt(u64, v, 10) catch fallback;
}

test "value ignores comments and strips quotes" {
    const text =
        \\# settings
        \\provider = "deepl_pro" # paid account
        \\api_key = 'abc-123'
        \\[unused]
        \\theme = catppuccin
        \\
    ;
    try std.testing.expectEqualStrings("deepl_pro", value(text, "provider").?);
    try std.testing.expectEqualStrings("abc-123", value(text, "api_key").?);
    try std.testing.expectEqualStrings("catppuccin", value(text, "theme").?);
    try std.testing.expect(value(text, "missing") == null);
    try std.testing.expect(parseBool(text, "enabled", true));
    try std.testing.expectEqual(@as(u64, 350), parseU64(text, "debounce_ms", 350));
}
