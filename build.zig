const std = @import("std");

// zig build -Depisode=osechi   → zig-out/bin/osechi
// src/ はどの話でも共通。話ごとの中身は episodes/<名前>/ にある。
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const name = b.option([]const u8, "episode", "episodes/ の中のフォルダ名") orelse "osechi";

    const lib = b.createModule(.{ .root_source_file = b.path("src/imcook.zig"), .target = target, .optimize = .ReleaseSafe });
    const episode = b.createModule(.{
        .root_source_file = b.path(b.fmt("episodes/{s}/episode.zig", .{name})),
        .target = target,
        .optimize = .ReleaseSafe,
        .imports = &.{.{ .name = "imcook", .module = lib }},
    });
    const opt = b.addOptions();
    opt.addOption([]const u8, "episode", name);

    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
        .imports = &.{ .{ .name = "imcook", .module = lib }, .{ .name = "episode", .module = episode } },
    });
    mod.addOptions("options", opt);
    b.installArtifact(b.addExecutable(.{ .name = name, .root_module = mod }));

    const step = b.step("test", "Run the tests");
    for ([_]*std.Build.Module{ lib, mod }) |m| step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m })).step);
}
