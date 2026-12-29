const std = @import("std");
const sys = @import("sys.zig");
const Io = std.Io;
const Sha256 = std.crypto.hash.sha2.Sha256;
const say = sys.say;

const name = "blender-5.2.2-linux-x64";
const url = "https://download.blender.org/release/Blender5.2/" ++ name ++ ".tar.xz";
const sha256 = "84098912789dc450e95697c4184fb8a90acbe5111c2ba4aede3fecb57806a168";

pub const local_blender = "tools/" ++ name ++ "/blender";

// Blender はウィンドウを出さなくても X11 まわりのライブラリを読みに行く
const packages = [_][]const u8{ "libxi6", "libxxf86vm1", "libxfixes3", "libxrender1", "libxkbcommon0", "libsm6", "libice6", "libgl1", "libegl1", "ffmpeg", "xz-utils" };

pub fn blender(c: sys.Ctx) []const u8 {
    return c.env.get("BLENDER") orelse local_blender;
}

pub fn run(c: sys.Ctx) !void {
    const start = c.seconds();
    try libraries(c);
    if (c.exists(blender(c))) {
        say("Blender はもう入っています", .{});
    } else {
        try c.mkdir("tools");
        const file = "tools/" ++ name ++ ".tar.xz";
        say("Blender 5.2.2 をダウンロードしています（約 400 MB）", .{});
        try download(c, file);
        try c.run(&.{ "tar", "-xJf", file, "-C", "tools" });
        try Io.Dir.cwd().deleteFile(c.io, file);
    }
    say("準備ができました（{d:.0} 秒）", .{c.seconds() - start});
}

fn libraries(c: sys.Ctx) !void {
    const query = [_][]const u8{ "dpkg", "-s" } ++ packages;
    if (c.capture(&query) != null) return;
    if (std.os.linux.geteuid() != 0) {
        say("足りないものがあるかもしれません。動かなければこれを実行してください:\n  sudo apt install {s}", .{std.mem.join(c.a, " ", &packages) catch ""});
        return;
    }
    say("ライブラリを入れています", .{});
    _ = c.capture(&.{ "apt-get", "-qq", "update" });
    const install = [_][]const u8{ "apt-get", "-qq", "install", "-y" } ++ packages;
    if (c.capture(&install) == null) return error.AptFailed;
}

fn download(c: sys.Ctx, path: []const u8) !void {
    {
        var client: std.http.Client = .{ .allocator = c.a, .io = c.io };
        defer client.deinit();
        const file = try Io.Dir.cwd().createFile(c.io, path, .{});
        defer file.close(c.io);
        const buf = try c.a.alloc(u8, 1 << 20);
        var w = file.writer(c.io, buf);
        const r = try client.fetch(.{ .location = .{ .url = url }, .response_writer = &w.interface });
        try w.interface.flush();
        if (r.status != .ok) return error.DownloadFailed;
    }
    // 公式のチェックサムと違うものは展開しない
    const file = try Io.Dir.cwd().openFile(c.io, path, .{});
    defer file.close(c.io);
    var h: Sha256 = .init(.{});
    const buf = try c.a.alloc(u8, 1 << 20);
    var at: u64 = 0;
    while (true) {
        const n = try file.readPositionalAll(c.io, buf, at);
        if (n == 0) break;
        h.update(buf[0..n]);
        at += n;
    }
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&want, sha256);
    if (!std.mem.eql(u8, &want, &h.finalResult())) {
        try Io.Dir.cwd().deleteFile(c.io, path);
        say("ダウンロードした Blender のチェックサムが合いません", .{});
        return error.BadChecksum;
    }
}
