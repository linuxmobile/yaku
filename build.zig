const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // nanoui's own build.zig wires its lazy HTTP dependency (http-zig on
    // Linux/Windows) into this module, so no separate dependency is needed.
    const nanoui = b.dependency("nanoui", .{
        .target = target,
        .optimize = optimize,
    }).module("nanoui");

    const root = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "nanoui", .module = nanoui }},
    });
    const exe = b.addExecutable(.{ .name = "yaku", .root_module = root });
    b.installArtifact(exe);
    b.installFile("yaku.desktop", "share/applications/yaku.desktop");

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run yaku").dependOn(&run.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("src/tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "nanoui", .module = nanoui }},
    });
    const tests = b.addTest(.{ .root_module = test_module });
    const run_tests = b.addRunArtifact(tests);
    b.step("test", "Run parser and configuration tests").dependOn(&run_tests.step);
}
