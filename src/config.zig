//! Settings stored at ~/.config/yaku/settings.toml. The format is the flat
//! key = value subset documented in README; there is no TOML dependency.
const std = @import("std");
const util = @import("util.zig");

pub const Provider = enum { google, deepl_free, deepl_pro };
pub const provider_count: usize = @backingInt(Provider.deepl_pro) + 1;

pub fn providerName(p: Provider) []const u8 {
    return switch (p) {
        .google => "Google (free)",
        .deepl_free => "DeepL (free API)",
        .deepl_pro => "DeepL Pro",
    };
}

pub fn providerIndex(p: Provider) usize {
    return @intCast(@backingInt(p));
}

pub fn providerAt(index: usize) Provider {
    return switch (index) {
        0 => .google,
        1 => .deepl_free,
        2 => .deepl_pro,
        else => .google,
    };
}

pub fn parseProvider(s: []const u8) ?Provider {
    if (std.mem.eql(u8, s, "google") or std.ascii.eqlIgnoreCase(s, "Google (free)")) return .google;
    if (std.mem.eql(u8, s, "deepl_free") or std.ascii.eqlIgnoreCase(s, "DeepL (free API)")) return .deepl_free;
    if (std.mem.eql(u8, s, "deepl_pro") or std.ascii.eqlIgnoreCase(s, "DeepL Pro")) return .deepl_pro;
    return null;
}

pub const Config = struct {
    provider: Provider = .google,
    /// Never written to disk; loaded from the keyring on Linux when available.
    api_key: []const u8 = "",
    source: []const u8 = "ES",
    target: []const u8 = "EN",
    theme: []const u8 = "catppuccin",
    debounce_ms: u64 = 350,
    /// Each string is freed only when it was duplicated by `load` or a setter.
    owns_api_key: bool = false,
    owns_source: bool = false,
    owns_target: bool = false,
    owns_theme: bool = false,

    pub fn load(io: std.Io, allocator: std.mem.Allocator) Config {
        var cfg = Config{};
        own(allocator, &cfg.api_key, &cfg.owns_api_key, "");
        own(allocator, &cfg.source, &cfg.owns_source, "ES");
        own(allocator, &cfg.target, &cfg.owns_target, "EN");
        own(allocator, &cfg.theme, &cfg.owns_theme, "catppuccin");
        const path = configPath(allocator) catch return cfg;
        defer allocator.free(path);
        const text = std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(64 * 1024)) catch return cfg;
        defer allocator.free(text);

        if (util.value(text, "provider")) |v| cfg.provider = parseProvider(v) orelse cfg.provider;
        if (util.value(text, "source")) |v| own(allocator, &cfg.source, &cfg.owns_source, v);
        if (util.value(text, "target")) |v| own(allocator, &cfg.target, &cfg.owns_target, v);
        if (util.value(text, "theme")) |v| own(allocator, &cfg.theme, &cfg.owns_theme, v);
        cfg.debounce_ms = util.parseU64(text, "debounce_ms", cfg.debounce_ms);
        // Keep typing responsive even if a hand-edited file asks for minutes.
        if (cfg.debounce_ms > 2000) cfg.debounce_ms = 2000;
        return cfg;
    }

    pub fn deinit(self: *Config, allocator: std.mem.Allocator) void {
        if (self.owns_api_key) allocator.free(self.api_key);
        if (self.owns_source) allocator.free(self.source);
        if (self.owns_target) allocator.free(self.target);
        if (self.owns_theme) allocator.free(self.theme);
        self.owns_api_key = false;
        self.owns_source = false;
        self.owns_target = false;
        self.owns_theme = false;
    }

    /// Replaces one owned string. `field` must be one of the four string fields.
    pub fn set(self: *Config, allocator: std.mem.Allocator, field: Field, next: []const u8) !void {
        switch (field) {
            .api_key => {
                const copy = try allocator.dupe(u8, next);
                if (self.owns_api_key) allocator.free(self.api_key);
                self.api_key = copy;
                self.owns_api_key = true;
            },
            .source => {
                const copy = try allocator.dupe(u8, next);
                if (self.owns_source) allocator.free(self.source);
                self.source = copy;
                self.owns_source = true;
            },
            .target => {
                const copy = try allocator.dupe(u8, next);
                if (self.owns_target) allocator.free(self.target);
                self.target = copy;
                self.owns_target = true;
            },
            .theme => {
                const copy = try allocator.dupe(u8, next);
                if (self.owns_theme) allocator.free(self.theme);
                self.theme = copy;
                self.owns_theme = true;
            },
        }
    }

    pub const Field = enum { api_key, source, target, theme };

    pub fn save(self: *const Config, io: std.Io, allocator: std.mem.Allocator) !void {
        const dir = configDir(allocator) catch return error.OutOfMemory;
        defer allocator.free(dir);
        try std.Io.Dir.cwd().createDirPath(io, dir);
        const path = try std.fs.path.join(allocator, &.{ dir, "settings.toml" });
        defer allocator.free(path);
        const body = try std.fmt.allocPrint(allocator,
            \\# Yaku settings — edit while the app is closed.
            \\provider = "{s}"
            \\source = "{s}"
            \\target = "{s}"
            \\theme = "{s}"
            \\debounce_ms = {d}
            \\
        , .{
            providerName(self.provider),
            self.source,
            self.target,
            self.theme,
            self.debounce_ms,
        });
        defer allocator.free(body);
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = body });
    }
};

/// Old releases wrote the key here. Returns it once so it can be moved to the
/// keyring; the next save rewrites the file without that field.
pub fn legacyApiKey(io: std.Io, allocator: std.mem.Allocator) ?[]u8 {
    const path = configPath(allocator) catch return null;
    defer allocator.free(path);
    const text = std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(64 * 1024)) catch return null;
    defer allocator.free(text);
    const value = util.value(text, "api_key") orelse return null;
    if (value.len == 0) return null;
    return allocator.dupe(u8, value) catch null;
}

fn own(allocator: std.mem.Allocator, slot: *[]const u8, flag: *bool, source: []const u8) void {
    const copy = allocator.dupe(u8, source) catch return;
    slot.* = copy;
    flag.* = true;
}

pub fn homeDir(allocator: std.mem.Allocator) ![]u8 {
    if (util.env("HOME")) |home| return allocator.dupe(u8, home);
    return allocator.dupe(u8, "/tmp");
}

pub fn configDir(allocator: std.mem.Allocator) ![]u8 {
    const home = try homeDir(allocator);
    defer allocator.free(home);
    return std.fs.path.join(allocator, &.{ home, ".config", "yaku" });
}

pub fn configPath(allocator: std.mem.Allocator) ![]u8 {
    const dir = try configDir(allocator);
    defer allocator.free(dir);
    return std.fs.path.join(allocator, &.{ dir, "settings.toml" });
}

pub fn themesDir(allocator: std.mem.Allocator) ![]u8 {
    const dir = try configDir(allocator);
    defer allocator.free(dir);
    return std.fs.path.join(allocator, &.{ dir, "themes" });
}

test "provider names round trip" {
    for ([_]Provider{ .google, .deepl_free, .deepl_pro }) |p| {
        try std.testing.expectEqual(p, parseProvider(providerName(p)).?);
    }
    try std.testing.expect(parseProvider("nope") == null);
}
