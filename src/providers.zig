//! Provider requests and response decoding. HTTP itself runs in nanoui's
//! client, off the main thread; only the small JSON decode happens in the
//! delivered callback, on the main thread.
const std = @import("std");
const nanoui = @import("nanoui");
const config = @import("config.zig");

pub const Request = struct {
    provider: config.Provider,
    api_key: []const u8,
    text: []const u8,
    source: []const u8,
    target: []const u8,
};

pub const Outcome = union(enum) {
    /// Owned by the temporary arena in `translate`; the callback copies it.
    ok: []const u8,
    err: []const u8,
};

pub fn translate(
    allocator: std.mem.Allocator,
    req: Request,
    ctx: anytype,
    comptime done: fn (@TypeOf(ctx), Outcome) void,
) void {
    switch (req.provider) {
        .google => google(allocator, req, ctx, done),
        .deepl_free, .deepl_pro => deepl(allocator, req, ctx, done),
    }
}

fn google(
    allocator: std.mem.Allocator,
    req: Request,
    ctx: anytype,
    comptime done: fn (@TypeOf(ctx), Outcome) void,
) void {
    const encoded = urlEncode(allocator, req.text) catch {
        done(ctx, .{ .err = "Out of memory" });
        return;
    };
    defer allocator.free(encoded);
    const url = std.fmt.allocPrint(
        allocator,
        "https://translate.googleapis.com/translate_a/single?client=gtx&sl={s}&tl={s}&dt=t&q={s}",
        .{ req.source, req.target, encoded },
    ) catch {
        done(ctx, .{ .err = "Out of memory" });
        return;
    };
    defer allocator.free(url);
    nanoui.http.fetch(allocator, .{ .url = url, .timeout = 8 }, ctx, Done(@TypeOf(ctx)).google);
}

/// `http.fetch` needs a concrete function pointer; instantiate one per ctx.
fn Done(comptime Ctx: type) type {
    return struct {
        fn google(c: Ctx, res: nanoui.http.Response) void {
            if (!usable(c, res)) return;
            decode(c, res, true);
        }

        fn deepl(c: Ctx, res: nanoui.http.Response) void {
            if (!usable(c, res)) return;
            decode(c, res, false);
        }
    };
}

fn deepl(
    allocator: std.mem.Allocator,
    req: Request,
    ctx: anytype,
    comptime done: fn (@TypeOf(ctx), Outcome) void,
) void {
    const encoded = urlEncode(allocator, req.text) catch {
        done(ctx, .{ .err = "Out of memory" });
        return;
    };
    defer allocator.free(encoded);
    const host = if (req.provider == .deepl_free) "api-free.deepl.com" else "api.deepl.com";
    const url = std.fmt.allocPrint(allocator, "https://{s}/v2/translate", .{host}) catch {
        done(ctx, .{ .err = "Out of memory" });
        return;
    };
    defer allocator.free(url);
    const auth = std.fmt.allocPrint(allocator, "DeepL-Auth-Key {s}", .{req.api_key}) catch {
        done(ctx, .{ .err = "Out of memory" });
        return;
    };
    defer allocator.free(auth);
    const body = if (req.source.len > 0)
        std.fmt.allocPrint(allocator, "text={s}&source_lang={s}&target_lang={s}", .{ encoded, req.source, req.target }) catch {
            done(ctx, .{ .err = "Out of memory" });
            return;
        }
    else
        std.fmt.allocPrint(allocator, "text={s}&target_lang={s}", .{ encoded, req.target }) catch {
            done(ctx, .{ .err = "Out of memory" });
            return;
        };
    defer allocator.free(body);
    const headers = [_]nanoui.http.Header{
        .{ .name = "Authorization", .value = auth },
        .{ .name = "Content-Type", .value = "application/x-www-form-urlencoded" },
    };
    nanoui.http.fetch(allocator, .{
        .url = url,
        .method = "POST",
        .headers = &headers,
        .body = body,
        .timeout = 8,
    }, ctx, Done(@TypeOf(ctx)).deepl);
}

fn usable(ctx: anytype, res: nanoui.http.Response) bool {
    if (res.err.len > 0) {
        ctx.onProviderOutcome(.{ .err = if (res.err.len > 90) res.err[0..90] else res.err });
        return false;
    }
    if (res.status < 200 or res.status >= 300) {
        var buffer: [120]u8 = undefined;
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        var detail: []const u8 = "";
        if (std.json.parseFromSliceLeaky(std.json.Value, arena.allocator(), res.body, .{})) |parsed| {
            if (parsed == .object) {
                if (parsed.object.get("message")) |v| {
                    if (v == .string) detail = v.string;
                }
            }
        } else |_| {}
        if (detail.len == 0) {
            detail = std.fmt.bufPrint(&buffer, "HTTP {d} — check the provider and API key", .{res.status}) catch "HTTP error";
        } else {
            const n = @min(detail.len, buffer.len);
            @memcpy(buffer[0..n], detail[0..n]);
            detail = buffer[0..n];
        }
        ctx.onProviderOutcome(.{ .err = detail });
        return false;
    }
    return true;
}

fn decode(ctx: anytype, res: nanoui.http.Response, google_response: bool) void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const parsed = std.json.parseFromSliceLeaky(std.json.Value, a, res.body, .{}) catch {
        ctx.onProviderOutcome(.{ .err = "Provider sent an unreadable answer" });
        return;
    };
    const text = if (google_response) googleText(a, parsed) else deeplText(parsed);
    if (text) |t| {
        if (t.len > 0) {
            ctx.onProviderOutcome(.{ .ok = t });
            return;
        }
    }
    ctx.onProviderOutcome(.{ .err = "No translation in the answer" });
}

/// Google's response is [[["Hola","Hello",...], ...], null, "es"]: every
/// sentence lives at [0][0][n][0].
pub fn googleText(allocator: std.mem.Allocator, root: std.json.Value) ?[]const u8 {
    if (root != .array or root.array.items.len == 0) return null;
    const sentences = root.array.items[0];
    if (sentences != .array or sentences.array.items.len == 0) return null;
    var total: usize = 0;
    for (sentences.array.items) |item| {
        if (item != .array or item.array.items.len == 0) continue;
        const first = item.array.items[0];
        if (first == .string) total += first.string.len;
    }
    if (total == 0) return null;
    const out = allocator.alloc(u8, total) catch return null;
    var at: usize = 0;
    for (sentences.array.items) |item| {
        if (item != .array or item.array.items.len == 0) continue;
        const first = item.array.items[0];
        if (first != .string) continue;
        @memcpy(out[at .. at + first.string.len], first.string);
        at += first.string.len;
    }
    return out;
}

pub fn deeplText(root: std.json.Value) ?[]const u8 {
    const translations = root.object.get("translations") orelse return null;
    if (translations != .array or translations.array.items.len == 0) return null;
    const text = translations.array.items[0].object.get("text") orelse return null;
    if (text != .string) return null;
    return text.string;
}

/// Form/query encoding, including UTF-8 bytes. `-_.~` stay literal.
pub fn urlEncode(allocator: std.mem.Allocator, text: []const u8) ![]u8 {
    const hex = "0123456789ABCDEF";
    var out = std.ArrayList(u8).empty;
    errdefer out.deinit(allocator);
    for (text) |b| {
        const safe = std.ascii.isAlphanumeric(b) or b == '-' or b == '_' or b == '.' or b == '~';
        if (safe) {
            try out.append(allocator, b);
        } else {
            try out.append(allocator, '%');
            try out.append(allocator, hex[b >> 4]);
            try out.append(allocator, hex[b & 0xf]);
        }
    }
    return out.toOwnedSlice(allocator);
}

test "Google segments are joined" {
    const raw = "[[[\"[\",\"\",\"[\",null,0],[\"Hola\",\"Hello\",null,null,0]],null,\"en\"]";
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, arena.allocator(), raw, .{});
    const text = googleText(arena.allocator(), parsed).?;
    try std.testing.expectEqualStrings("[Hola", text);
}

test "DeepL text is read from the first translation" {
    const raw = "{\"translations\":[{\"detected_source_language\":\"ES\",\"text\":\"Hello\"}]}";
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, arena.allocator(), raw, .{});
    try std.testing.expectEqualStrings("Hello", deeplText(parsed).?);
}

test "URL encoding handles spaces and UTF-8" {
    const encoded = try urlEncode(std.testing.allocator, "hola mundo ñ");
    defer std.testing.allocator.free(encoded);
    try std.testing.expectEqualStrings("hola%20mundo%20%C3%B1", encoded);
}
