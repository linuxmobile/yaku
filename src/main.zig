//! Yaku — a quiet two-pane translator. Type on the left, read on the right,
//! press Return to hand the translation to whatever app you came from.
const std = @import("std");
const builtin = @import("builtin");
const nanoui = @import("nanoui");
const AppState = @import("app.zig").AppState;

/// XDG app id: matches yaku.desktop, WM class and Wayland app_id.
const app_id: [:0]const u8 = "yaku";

/// GTK takes the Wayland app_id from GLib's program/application name at
/// init. nanoui does not set either, so the compositor otherwise sees the
/// default "GTK Application". No GTK link is needed: GLib is loaded lazily,
/// before the first window starts GTK.
fn declareAppId() void {
    if (builtin.os.tag != .linux) return;
    var glib = std.DynLib.open("libglib-2.0.so.0") catch return;
    defer glib.close();
    const SetName = *const fn ([*:0]const u8) callconv(.c) void;
    const set_prgname = glib.lookup(SetName, "g_set_prgname") orelse return;
    const set_application_name = glib.lookup(SetName, "g_set_application_name") orelse return;
    set_prgname(app_id);
    set_application_name(app_id);
}

/// The new spawn API scans libc's envp on first use. GTK can mutate environ
/// while it starts, leaving that captured slice with holes; prime the scan
/// before the first window so later paste keystrokes never scan stale data.
fn primeSpawnEnvironment(io: std.Io, env: *std.process.Environ.Map) void {
    var child = std.process.spawn(io, .{
        .argv = &.{"true"},
        .environ_map = env,
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch return;
    defer child.kill(io);
    _ = child.wait(io) catch {};
}

pub fn main(init: std.process.Init) !void {
    declareAppId();
    primeSpawnEnvironment(init.io, init.environ_map);
    const app = try nanoui.App.create(init, .{ .name = app_id });
    defer app.destroy();

    var state = AppState.init(init);
    defer state.deinit();

    _ = try app.newWindow(.{
        .title = "Yaku",
        .width = 760,
        .height = 460,
        .min_width = 520,
        .min_height = 320,
        .always_on_top = true,
        .content = .{ .view = .init(&state, AppState.view) },
    });
    try app.run();
}
