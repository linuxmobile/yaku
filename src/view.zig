//! The translator window: a full-bleed canvas, two inset panes, quiet chrome.
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const kit = nanoui.kit;
const app_mod = @import("app.zig");
const AppState = app_mod.AppState;
const LanguageSlot = app_mod.LanguageSlot;
const languages = @import("languages.zig");
const settings = @import("settings.zig");
const paste = @import("paste.zig");
const art = @import("art.zig");

const Metrics = struct {
    pad_x: f32,
    bottom_pad: f32,
    top: f32,
    bottom: f32,
    gap: f32,
    pane_pad_x: f32,
    pane_pad_y: f32,
};

fn metrics(c: *ui.Context) Metrics {
    if (c.size.h < 520 or c.size.w < 760) return .{
        .pad_x = 18,
        .bottom_pad = 12,
        .top = 52,
        .bottom = 44,
        .gap = 12,
        .pane_pad_x = 18,
        .pane_pad_y = 16,
    };
    return .{
        .pad_x = 26,
        .bottom_pad = 18,
        .top = 78,
        .bottom = 56,
        .gap = 20,
        .pane_pad_x = 26,
        .pane_pad_y = 24,
    };
}

pub fn draw(s: *AppState, c: *ui.Context) void {
    ui.column(c, .{ .width = .fill, .height = .fill });
    defer ui.end(c);

    atmosphere(c);

    const m = metrics(c);
    const pane_h = @max(@as(f32, 120), c.size.h - m.top - m.bottom - m.bottom_pad);
    const pane_w = (c.size.w - 2 * m.pad_x - m.gap) / 2;

    // A fixed band leaves the bottom strip to the status bar. No spacer can
    // let a growing text area push the panes over it.
    const panes = ui.div(c).fixed().offset(m.pad_x, m.top)
        .w(c.size.w - 2 * m.pad_x).h(pane_h).row().gap(m.gap).itemsStretch();
    defer panes.end();
    sourcePane(s, c, m, pane_h, pane_w);
    resultPane(s, c, m, pane_w);

    topChrome(s, c, m);
    statusBar(s, c, m);

    const settings_was_open = s.settings_open;
    if (!settings_was_open and c.shortcut(.{ .key = 's', .cmd = true })) s.swapLanguages();
    settings.sheet(s, c);
    if (!settings_was_open and c.shortcut(.{ .key = ui.Shortcut.escape })) c.close_request = true;

    // Hover is recomputed each frame; near an editor edge it can drop for
    // one frame and flash the arrow. Pin the cursor from geometry instead.
    if (!s.settings_open) {
        const editor_w = pane_w - 2 * m.pane_pad_x;
        const editor_h = pane_h - 2 * m.pane_pad_y - 30;
        const source = ui.Rect{
            .x = m.pad_x + m.pane_pad_x,
            .y = m.top + m.pane_pad_y,
            .w = editor_w,
            .h = editor_h,
        };
        const target = ui.Rect{
            .x = m.pad_x + pane_w + m.gap + m.pane_pad_x,
            .y = m.top + m.pane_pad_y,
            .w = editor_w,
            .h = editor_h,
        };
        if (source.contains(c.input.mouse) or target.contains(c.input.mouse)) c.cursor = .text;
    }
}

fn atmosphere(c: *ui.Context) void {
    const layer = ui.div(c).absolute().sizeFull().clip();
    defer layer.end();
    _ = ui.svg(c, .{
        .key = "yaku-atmosphere",
        .bytes = art.atmosphere,
        .width = c.size.w,
        .height = c.size.h,
        .current = c.theme.text.alpha(0.085),
    });
}

const Tool = struct {
    icon: []const u8 = "",
    custom: []const u8 = "",
    size: f32 = 16,
    box: f32 = 30,
};

fn chromeButton(c: *ui.Context, label: []const u8, o: Tool, x: f32, y: f32) ui.Interaction {
    const f = ui.motion.frame(c, .{
        .hover = .{ .scale = 1.08 },
        .press = .{ .scale = 0.92 },
        .transition = .{ .tween = .{ .duration = 0.16, .ease = .ease_out } },
    });
    var box = ui.div(c).fixed().offset(x, y).size(o.box, o.box).center().rounded(8).control()
        .tooltip(label, .{});
    box = box.hover(c.theme.surface_hover.alpha(0.35)).motion(f);
    const it = box.interaction();
    defer box.end();
    ui.access.describe(c, box.index, .{ .label = label });

    const color = c.theme.muted.alpha(0.72);
    if (o.custom.len > 0) {
        _ = ui.svg(c, .{
            .key = label,
            .bytes = o.custom,
            .size = o.size,
            .color = color,
        });
    } else {
        ui.icon(c, o.icon, .{ .size = o.size, .color = color });
    }
    return it;
}

fn paneIcon(c: *ui.Context, label: []const u8, o: Tool) ui.Interaction {
    var box = ui.div(c).size(26, 26).center().rounded(7).control()
        .tooltip(label, .{});
    box = box.hover(c.theme.surface_hover.alpha(0.32));
    const it = box.interaction();
    defer box.end();
    ui.access.describe(c, box.index, .{ .label = label });
    const color = c.theme.muted.alpha(0.62);
    if (o.custom.len > 0) {
        _ = ui.svg(c, .{ .key = label, .bytes = o.custom, .size = o.size, .color = color });
    } else {
        ui.icon(c, o.icon, .{ .size = o.size, .color = color });
    }
    return it;
}

fn providerButton(c: *ui.Context, s: *AppState, x: f32, y: f32, width: f32) ui.Interaction {
    const label = switch (s.cfg.provider) {
        .google => "Google",
        .deepl_free => "DeepL",
        .deepl_pro => "DeepL Pro",
    };
    const f = ui.motion.frame(c, .{
        .hover = .{ .scale = 1.03 },
        .press = .{ .scale = 0.95 },
        .transition = .{ .tween = .{ .duration = 0.16, .ease = .ease_out } },
    });
    var box = ui.div(c).fixed().offset(x, y).w(width).h(30).center().rounded(8)
        .control().tooltip("Click to switch provider", .{});
    box = box.hover(c.theme.surface_hover.alpha(0.35)).motion(f);
    const it = box.interaction();
    defer box.end();
    ui.access.describe(c, box.index, .{
        .label = "Provider",
        .value = label,
        .hint = "Click to switch",
    });
    ui.text(c, label, .{ .size = 11, .color = c.theme.muted.alpha(0.82) });
    return it;
}

fn topChrome(s: *AppState, c: *ui.Context, m: Metrics) void {
    const side: f32 = 30;
    const y = (m.top - side) / 2;
    if (chromeButton(c, "Settings", .{ .custom = art.logo, .size = 21, .box = side }, m.pad_x, y).clicked) {
        s.settings_open = true;
    }
    const provider_w: f32 = 84;
    const right = @max(m.pad_x, c.size.w - m.pad_x - provider_w);
    if (providerButton(c, s, right, y, provider_w).clicked) s.cycleProvider();
}

fn sourcePane(s: *AppState, c: *ui.Context, m: Metrics, pane_h: f32, pane_w: f32) void {
    const pane = ui.div(c).column().w(pane_w).px(m.pane_pad_x).py(m.pane_pad_y).rounded(16)
        .bg(c.theme.surface.alpha(0.42)).border(c.theme.border.alpha(0.35)).borderW(1).clip();
    defer pane.end();

    const text_style: ui.TextStyle = .{ .size = 23 };
    const line_h = c.text.font(text_style).lineHeight();
    const room = pane_h - 2 * m.pane_pad_y - 30 - 6;
    const lines: u8 = @intFromFloat(@min(@as(f32, 40), @max(@as(f32, 3), @floor(room / line_h))));
    const area = ui.textArea(c, &s.source, .{
        .placeholder = "Type text to translate",
        .size = 23,
        .min_lines = lines,
        .max_lines = lines,
        .bare = true,
        .caret_color = c.theme.text.alpha(0.85),
        .color = c.theme.text.alpha(0.94),
    });
    if (area.changed) s.textChanged();
    if (area.submitted) s.pasteResult();

    // Keep the action row on the same baseline as the result pane's row.
    ui.spacer(c);

    const row = ui.div(c).row().wFull().h(30).itemsCenter().gap(10);
    defer row.end();
    if (paneIcon(c, "Copy source", .{ .icon = "doc.on.doc", .size = 14 }).clicked) {
        paste.copy(s.source.text());
    }
    if (paneIcon(c, "Clear source", .{ .icon = "arrow.clockwise", .size = 14 }).clicked) {
        s.clearSource();
    }
    ui.spacer(c);
    languageButton(c, s, .source, &s.source_lang_open, "source-language");
}

fn resultPane(s: *AppState, c: *ui.Context, m: Metrics, pane_w: f32) void {
    const pane = ui.div(c).column().w(pane_w).px(m.pane_pad_x).py(m.pane_pad_y).rounded(16)
        .bg(c.theme.surface.alpha(0.42)).border(c.theme.border.alpha(0.35)).borderW(1).clip();
    defer pane.end();

    ui.scroll(c, .{ .width = .fill, .height = .fill });
    if (s.result) |text| {
        ui.text(c, text, .{
            .size = 20,
            .wrap = true,
            .leading = 1.45,
            .color = c.theme.text.alpha(0.94),
        });
    } else {
        ui.text(c, "Translation", .{ .size = 20, .color = c.theme.muted.alpha(0.35) });
    }
    ui.end(c);

    const row = ui.div(c).row().wFull().h(30).itemsCenter().gap(10);
    defer row.end();
    if (paneIcon(c, "Copy translation", .{ .icon = "doc.on.doc", .size = 14 }).clicked) {
        s.copyResult();
    }
    ui.spacer(c);
    languageButton(c, s, .target, &s.target_lang_open, "target-language");
}

fn languageButton(
    c: *ui.Context,
    s: *AppState,
    slot: LanguageSlot,
    open: *bool,
    id: []const u8,
) void {
    const index = switch (slot) {
        .source => s.source_index,
        .target => s.target_index,
    };
    const label = if (index) |i|
        if (i < languages.names.len) languages.names[i] else "Auto detect"
    else
        "Auto detect";

    var box = ui.div(c).row().h(30).px(8).itemsCenter().gap(6).rounded(8).control()
        .tooltip("Translation language", .{});
    box = box.hover(c.theme.surface_hover.alpha(0.32));
    const it = box.interaction();
    defer box.end();

    ui.text(c, label, .{ .size = 13, .color = c.theme.muted.alpha(0.88) });
    ui.icon(c, "chevron.down", .{ .size = 9, .color = c.theme.muted.alpha(0.65) });
    if (it.clicked) {
        open.* = !open.*;
        c.changed = true;
    }
    if (!open.*) return;

    var items: [languages.names.len]kit.MenuItem = undefined;
    for (languages.names, 0..) |name, i| {
        items[i] = .{ .label = name, .checked = if (index) |sel| sel == i else false };
    }
    if (kit.menu(c, id, open, it.rect, &items, .{
        .placement = .top_end,
        .width = if (c.size.w < 760) 170 else 205,
    })) |chosen| {
        s.setLanguage(slot, chosen);
        s.saveSettings();
    }
}

fn statusBar(s: *AppState, c: *ui.Context, m: Metrics) void {
    const bar = ui.div(c).fixed().offset(m.pad_x, c.size.h - m.bottom_pad - m.bottom)
        .w(c.size.w - 2 * m.pad_x).h(m.bottom).row().itemsCenter().gap(12);
    defer bar.end();

    const status = s.statusText();
    const max_status: usize = if (c.size.w < 620) 24 else 48;
    ui.text(c, if (status.len > max_status) status[0..max_status] else status, .{
        .size = 11,
        .color = if (s.phase == .failed) c.theme.danger.alpha(0.85) else c.theme.muted.alpha(0.65),
    });
    ui.spacer(c);

    const hints = if (c.size.w < 620)
        ui.keys.label("⏎ paste · ⌘S swap · ⌘, settings")
    else
        ui.keys.label("⏎ paste · ⇧⏎ line · ⌘S swap · ⌘, settings · Esc quit");
    ui.text(c, hints, .{ .size = 11, .color = c.theme.muted.alpha(0.6) });
}
