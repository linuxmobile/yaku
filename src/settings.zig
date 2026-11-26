//! A single quiet settings sheet: provider, key, languages and theme.
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const kit = nanoui.kit;
const AppState = @import("app.zig").AppState;
const config = @import("config.zig");
const languages = @import("languages.zig");

const providers = [_][]const u8{
    config.providerName(.google),
    config.providerName(.deepl_free),
    config.providerName(.deepl_pro),
};

pub fn sheet(s: *AppState, c: *ui.Context) void {
    if (!s.settings_open) return;
    const width = @min(@as(f32, 340), @max(@as(f32, 260), c.size.w - 24));
    const control_w = width - 46;
    const panel = kit.sheet(c, "yaku-settings", &s.settings_open, .{
        .title = "Settings",
        .side = .right,
        .size = width,
    }) orelse return;
    defer panel.end();

    ui.scroll(c, .{ .width = .fill, .height = .fill });
    defer ui.end(c);
    ui.column(c, .{ .width = .fill, .gap = 7 });
    defer ui.end(c);

    section(c, "Provider");
    if (kit.select(c, "provider", &providers, &s.provider_index, .{ .width = control_w })) {
        if (s.provider_index) |index| {
            const provider = config.providerAt(index);
            s.setProvider(provider);
        }
    }
    if (s.cfg.provider != .google) {
        section(c, "API key");
        const key = ui.textField(c, &s.key_buffer, .{
            .placeholder = "Paste your DeepL key",
            .width = .fill,
            .size = 13,
            .password = true,
        });
        if (key.changed) s.setApiKey(s.key_buffer.text());
        ui.text(c, "Never in settings.toml; on Linux, saved in your system keyring.", .{
            .size = 10,
            .color = c.theme.muted,
            .wrap = true,
        });
    }

    section(c, "Languages");
    if (kit.select(c, "preferred-source", &languages.names, &s.source_index, .{ .width = control_w })) {
        if (s.source_index) |index| s.setLanguage(.source, index);
    }
    if (kit.select(c, "preferred-target", &languages.names, &s.target_index, .{ .width = control_w })) {
        if (s.target_index) |index| s.setLanguage(.target, index);
    }

    section(c, "Theme");
    if (kit.select(c, "theme", s.themes.slice(), &s.theme_index, .{ .width = control_w })) {
        if (s.theme_index) |index| {
            const names = s.themes.slice();
            if (index < names.len) s.setTheme(names[index]);
        }
    }
    ui.text(c, "Custom themes: ~/.config/yaku/themes/<name>.toml", .{
        .size = 10,
        .color = c.theme.muted,
        .wrap = true,
    });
    ui.spacer(c);
    ui.text(c, "Saved when you close this panel.", .{
        .size = 10,
        .color = c.theme.muted,
    });
}

fn section(c: *ui.Context, label: []const u8) void {
    ui.text(c, label, .{
        .size = 10,
        .weight = .semibold,
        .color = c.theme.muted,
    });
}
