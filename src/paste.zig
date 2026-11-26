//! Enter copies the result and sends a paste keystroke to the app that had
//! focus before Yaku. The clipboard is the portable part; the keystroke is
//! best-effort and uses tools the user already has installed.
const std = @import("std");
const nanoui = @import("nanoui");
const builtin = @import("builtin");
const util = @import("util.zig");

pub fn copy(text: []const u8) void {
    if (text.len > 0) nanoui.clipboard.writeText(text);
}

/// Returns true when the clipboard was written and a paste was attempted.
pub fn copyAndPaste(text: []const u8, io: std.Io, env: *const std.process.Environ.Map) bool {
    if (text.len == 0) return false;
    copy(text);
    return keystroke(text, io, env);
}

fn keystroke(text: []const u8, io: std.Io, env: *const std.process.Environ.Map) bool {
    if (builtin.os.tag == .linux) {
        if (util.env("WAYLAND_DISPLAY") != null) {
            // wtype sends to whoever is focused, which is still Yaku on Enter.
            // Focus the app the user came from, then type the result: many
            // terminal emulators ignore synthetic Ctrl+V, but they all accept
            // the characters themselves. The clipboard still holds the text
            // as a fallback.
            _ = run(io, env, &.{ "umbriel", "msg", "window-focus-previous" });
            return run(io, env, &.{ "wtype", "--", text });
        }
        return run(io, env, &.{ "xdotool", "type", "--clearmodifiers", "--", text });
    }
    if (builtin.os.tag == .macos) {
        return run(io, env, &.{
            "osascript",                                                                "-e",
            "tell application \"System Events\" to keystroke \"v\" using command down",
        });
    }
    return false;
}

fn run(io: std.Io, env: *const std.process.Environ.Map, argv: []const []const u8) bool {
    var child = std.process.spawn(io, .{
        .argv = argv,
        .environ_map = env,
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch return false;
    defer child.kill(io);
    const term = child.wait(io) catch return false;
    return switch (term) {
        .exited => |code| code == 0,
        else => false,
    };
}
