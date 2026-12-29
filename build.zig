const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = .ReleaseSafe,
    });
    const exe = b.addExecutable(.{ .name = "osechi", .root_module = mod });
    b.installArtifact(exe);

    const t = b.addRunArtifact(b.addTest(.{ .root_module = mod }));
    b.step("test", "Run the tests").dependOn(&t.step);
}
