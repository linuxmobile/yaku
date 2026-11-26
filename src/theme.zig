//! Theme palettes. Built-ins are plain Zig values; custom palettes are read
//! from ~/.config/yaku/themes/<name>.toml with `key = "#rrggbb"` entries.
const std = @import("std");
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const config = @import("config.zig");
const util = @import("util.zig");

fn palette(
    dark: bool,
    bg: u24,
    surface: u24,
    hover: u24,
    text: u24,
    muted: u24,
    border: u24,
    accent: u24,
    accent_hover: u24,
    danger: u24,
    success: u24,
) ui.Theme {
    return .{
        .dark = dark,
        .background = ui.Color.hex(bg),
        .surface = ui.Color.hex(surface),
        .surface_hover = ui.Color.hex(hover),
        .text = ui.Color.hex(text),
        .muted = ui.Color.hex(muted),
        .border = ui.Color.hex(border),
        .accent = ui.Color.hex(accent),
        .accent_hover = ui.Color.hex(accent_hover),
        .accent_text = ui.Color.hex(bg),
        .track = ui.Color.hex(border),
        .knob = ui.Color.hex(accent),
        .danger = ui.Color.hex(danger),
        .success = ui.Color.hex(success),
        .shadow = ui.Color.black,
    };
}

pub const builtin = [_]struct { name: []const u8, theme: ui.Theme }{
    .{ .name = "catppuccin", .theme = palette(true, 0x1e1e2e, 0x313244, 0x45475a, 0xcdd6f4, 0xa6adc8, 0x45475a, 0xcba6f7, 0xb4befe, 0xf38ba8, 0xa6e3a1) },
    .{ .name = "toky-night", .theme = palette(true, 0x1a1b26, 0x24283b, 0x2f3349, 0xc0caf5, 0x9aa5ce, 0x3b4261, 0x7aa2f7, 0x7dcfff, 0xf7768e, 0x9ece6a) },
    .{ .name = "nord", .theme = palette(true, 0x2e3440, 0x3b4252, 0x434c5e, 0xeceff4, 0xd8dee9, 0x4c566a, 0x88c0d0, 0x8fbcbb, 0xbf616a, 0xa3be8c) },
    .{ .name = "gruvbox", .theme = palette(true, 0x282828, 0x32302f, 0x3c3836, 0xebdbb2, 0xa89984, 0x504945, 0xfe8019, 0xfabd2f, 0xfb4934, 0xb8bb26) },
};

pub const builtin_names = [_][]const u8{ "system", "light", "dark", "catppuccin", "toky-night", "nord", "gruvbox" };

/// `null` means "follow the system appearance" (the caller leaves
/// `c.theme_chosen` unset). Unknown names fall back to the default palette.
pub fn resolve(name: []const u8, io: std.Io, allocator: std.mem.Allocator) ?ui.Theme {
    if (std.mem.eql(u8, name, "system")) return null;
    if (std.mem.eql(u8, name, "light")) return ui.Theme.light;
    if (std.mem.eql(u8, name, "dark")) return ui.Theme.dark_theme;
    for (builtin) |entry| {
        if (std.mem.eql(u8, name, entry.name)) return entry.theme;
    }
    return custom(name, io, allocator);
}

fn custom(name: []const u8, io: std.Io, allocator: std.mem.Allocator) ?ui.Theme {
    // A name from a file or settings file must never escape its directory.
    if (name.len == 0 or std.mem.indexOfAny(u8, name, "/\\.") != null) return null;
    const dir = config.themesDir(allocator) catch return null;
    defer allocator.free(dir);
    const file_name = std.fmt.allocPrint(allocator, "{s}.toml", .{name}) catch return null;
    defer allocator.free(file_name);
    const path = std.fs.path.join(allocator, &.{ dir, file_name }) catch return null;
    defer allocator.free(path);
    const text = std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(16 * 1024)) catch return null;
    defer allocator.free(text);

    var theme = builtin[0].theme;
    const fields = [_]struct { key: []const u8, field: *ui.Color }{
        .{ .key = "background", .field = &theme.background },
        .{ .key = "surface", .field = &theme.surface },
        .{ .key = "surface_hover", .field = &theme.surface_hover },
        .{ .key = "text", .field = &theme.text },
        .{ .key = "muted", .field = &theme.muted },
        .{ .key = "border", .field = &theme.border },
        .{ .key = "accent", .field = &theme.accent },
        .{ .key = "accent_hover", .field = &theme.accent_hover },
        .{ .key = "accent_text", .field = &theme.accent_text },
        .{ .key = "track", .field = &theme.track },
        .{ .key = "knob", .field = &theme.knob },
        .{ .key = "danger", .field = &theme.danger },
        .{ .key = "success", .field = &theme.success },
        .{ .key = "shadow", .field = &theme.shadow },
    };
    for (fields) |f| {
        if (util.value(text, f.key)) |hex| {
            if (parseHex(hex)) |color| f.field.* = color;
        }
    }
    theme.dark = util.parseBool(text, "dark", theme.dark);
    return theme;
}

fn parseHex(input: []const u8) ?ui.Color {
    var s = util.trim(input);
    if (s.len > 0 and s[0] == '#') s = s[1..];
    if (s.len != 6) return null;
    const rgb = std.fmt.parseInt(u24, s, 16) catch return null;
    return ui.Color.hex(rgb);
}

/// Names for the settings picker: built-ins first, then ~/.config/yaku/themes.
pub const Catalog = struct {
    pub const max = 40;
    names: [max][]const u8 = undefined,
    owned: [max]bool = @splat(false),
    len: usize = 0,

    pub fn init(io: std.Io, allocator: std.mem.Allocator) Catalog {
        var out = Catalog{};
        for (builtin_names) |name| out.addStatic(name);
        const dir_path = config.themesDir(allocator) catch return out;
        defer allocator.free(dir_path);
        var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return out;
        defer dir.close(io);
        var it = dir.iterate();
        while (it.next(io) catch null) |entry| {
            if (out.len >= max) break;
            if (entry.kind != .file and entry.kind != .sym_link) continue;
            const ext = std.fs.path.extension(entry.name);
            if (!std.ascii.eqlIgnoreCase(ext, ".toml")) continue;
            const stem = entry.name[0 .. entry.name.len - ext.len];
            if (out.indexOf(stem) != null) continue;
            const copy = allocator.dupe(u8, stem) catch continue;
            out.names[out.len] = copy;
            out.owned[out.len] = true;
            out.len += 1;
        }
        return out;
    }

    pub fn deinit(self: *Catalog, allocator: std.mem.Allocator) void {
        for (self.names[0..self.len], 0..) |name, i| {
            if (self.owned[i]) allocator.free(name);
        }
        self.len = 0;
    }

    pub fn slice(self: *const Catalog) []const []const u8 {
        return self.names[0..self.len];
    }

    pub fn indexOf(self: *const Catalog, name: []const u8) ?usize {
        for (self.slice(), 0..) |candidate, i| {
            if (std.mem.eql(u8, candidate, name)) return i;
        }
        return null;
    }

    fn addStatic(self: *Catalog, name: []const u8) void {
        if (self.len >= max) return;
        self.names[self.len] = name;
        self.owned[self.len] = false;
        self.len += 1;
    }
};

test "hex colors and built-ins" {
    try std.testing.expect(parseHex("#1e1e2e") != null);
    try std.testing.expect(parseHex("nope!") == null);
    try std.testing.expectEqual(@as(usize, 7), builtin_names.len);
}
