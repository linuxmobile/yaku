//! DeepL key storage. On Linux the key lives in the Secret Service via
//! libsecret, never in settings.toml. If the keyring is unavailable the key
//! stays in memory only and the UI reports that it was not saved.
const std = @import("std");
const builtin = @import("builtin");

const schema_name = "org.yaku.deepl";
const attribute_name = "account";
const account = "api";
const label = "Yaku DeepL API key";

/// Mirrors libsecret's SecretSchema (secret-schema.h). Only the first
/// attribute is used; the rest must be NULL-terminated.
const SecretSchemaAttribute = extern struct {
    name: ?[*:0]const u8,
    type: c_int,
};
const SecretSchema = extern struct {
    name: ?[*:0]const u8,
    flags: c_int,
    attributes: [32]SecretSchemaAttribute,
    reserved: c_int = 0,
    reserved1: ?*anyopaque = null,
    reserved2: ?*anyopaque = null,
    reserved3: ?*anyopaque = null,
    reserved4: ?*anyopaque = null,
    reserved5: ?*anyopaque = null,
    reserved6: ?*anyopaque = null,
    reserved7: ?*anyopaque = null,
};

const schema: SecretSchema = .{
    .name = schema_name,
    .flags = 0,
    .attributes = blk: {
        var out: [32]SecretSchemaAttribute = undefined;
        for (&out) |*a| a.* = .{ .name = null, .type = 0 };
        out[0] = .{ .name = attribute_name, .type = 0 };
        break :blk out;
    },
};

const secret = if (builtin.os.tag == .linux) struct {
    extern fn secret_password_store_sync(*const SecretSchema, ?[*:0]const u8, [*:0]const u8, [*:0]const u8, ?*anyopaque, ?*?*anyopaque, ...) c_int;
    extern fn secret_password_lookup_sync(*const SecretSchema, ?*anyopaque, ?*?*anyopaque, ...) ?[*:0]u8;
    extern fn secret_password_clear_sync(*const SecretSchema, ?*anyopaque, ?*?*anyopaque, ...) c_int;
    extern fn secret_password_free([*:0]u8) void;
} else struct {};

fn endArgs() ?[*:0]const u8 {
    return null;
}

/// Returns an owned copy of the stored key, or null when unavailable/unset.
pub fn load(allocator: std.mem.Allocator) ?[]u8 {
    if (builtin.os.tag != .linux) return null;
    const found = secret.secret_password_lookup_sync(&schema, null, null, attribute_name, account, endArgs()) orelse return null;
    defer secret.secret_password_free(found);
    const key = std.mem.span(found);
    if (key.len == 0) return null;
    return allocator.dupe(u8, key) catch null;
}

/// Stores the key in the keyring; an empty key removes it.
pub fn store(allocator: std.mem.Allocator, key: []const u8) bool {
    if (builtin.os.tag != .linux) return false;
    if (key.len == 0) {
        return secret.secret_password_clear_sync(&schema, null, null, attribute_name, account, endArgs()) != 0;
    }
    const value = allocator.dupeSentinel(u8, key, 0) catch return false;
    defer {
        @memset(value, 0);
        allocator.free(value);
    }
    return secret.secret_password_store_sync(&schema, null, label, value.ptr, null, null, attribute_name, account, endArgs()) != 0;
}
