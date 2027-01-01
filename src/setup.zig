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
    // ライブラリを入れているあいだに、Blender を落としておく
    var failed: ?anyerror = null;
    const thread = try std.Thread.spawn(.{}, inBackground, .{ c, &failed });
    const file = "tools/" ++ name ++ ".tar.xz";
    const have = c.exists(blender(c));
    const got = if (have) {} else fetch(c, file);
    thread.join();
    if (failed) |e| return e;
    try got;
    if (!have) {
        try c.run(&.{ "tar", "-xJf", file, "-C", "tools" });
        try Io.Dir.cwd().deleteFile(c.io, file);
    }
    try drawOne(c);
    say("準備ができました（{d:.0} 秒）", .{c.seconds() - start});
}

fn inBackground(c: sys.Ctx, failed: *?anyerror) void {
    libraries(c) catch |e| {
        failed.* = e;
    };
}

fn fetch(c: sys.Ctx, file: []const u8) !void {
    try c.mkdir("tools");
    say("Blender 5.2.2 をダウンロードしています（約 400 MB）", .{});
    try download(c, file);
}

/// Colab は GPU のドライバをふつうと違う場所に置いている。教えないと Blender が GPU を見つけられない。
pub fn driver(c: sys.Ctx) !void {
    const file = "/libnvoptix.so.1";
    const old = c.env.get("LD_LIBRARY_PATH") orelse "";
    var it = std.mem.tokenizeScalar(u8, old, ':');
    while (it.next()) |d| if (c.exists(c.fmt("{s}" ++ file, .{d}))) return;
    if (c.exists("/usr/lib/x86_64-linux-gnu" ++ file)) return;
    for ([_][]const u8{ "/usr/lib64-nvidia", "/usr/lib64", "/usr/lib/wsl/lib" }) |d| {
        if (!c.exists(c.fmt("{s}" ++ file, .{d}))) continue;
        return c.env.put("LD_LIBRARY_PATH", if (old.len > 0) c.fmt("{s}:{s}", .{ d, old }) else d);
    }
}

/// 長い本番の前に、小さい絵を 1 枚だけ GPU で描いてみる
fn drawOne(c: sys.Ctx) !void {
    try driver(c); // nvidia-smi も同じ場所のライブラリを使う
    const gpu = c.capture(&.{ "nvidia-smi", "--query-gpu=name", "--format=csv,noheader" }) orelse {
        say("GPU が見つかりません。Colab なら「ランタイムのタイプを変更」で GPU を選んでください", .{});
        return error.NoGpu;
    };
    try c.mkdir("out");
    const script = c.fmt("{s}; s.render.resolution_percentage = 10; s.cycles.samples = 1", .{useDevice(c, if (hasOptix(c)) "OPTIX" else "CUDA")});
    const argv = [_][]const u8{ blender(c), "-b", "--factory-startup", "-E", "CYCLES", "--python-exit-code", "1", "--python-expr", script, "-o", "out/check-##", "-x", "1", "-f", "1" };
    const r = try std.process.run(c.a, c.io, .{ .argv = &argv, .environ_map = c.env });
    if (std.mem.indexOf(u8, r.stdout, "Saved:") == null) {
        say("Blender が GPU を使えません。\n{s}{s}", .{ r.stdout, r.stderr });
        return error.GpuNotUsable;
    }
    say("GPU で描けます: {s}", .{std.mem.trim(u8, gpu, " \r\n")});
}

/// Blender に使う装置を決める 1 行。--cycles-device で渡すと CPU まで働いて、1 コマが倍近く遅くなる。
pub fn useDevice(c: sys.Ctx, device: []const u8) []const u8 {
    if (std.mem.eql(u8, device, "CPU")) return "import bpy; s = bpy.context.scene; s.cycles.device = 'CPU'";
    return c.fmt("import bpy; s = bpy.context.scene; s.cycles.device = 'GPU'; p = bpy.context.preferences.addons['cycles'].preferences; " ++
        "p.compute_device_type = '{0s}'; p.get_devices(); [setattr(d, 'use', d.type == '{0s}') for d in p.devices]; assert any(d.use for d in p.devices)", .{device});
}

/// クラウドのマシンは OptiX だけ抜けていることがある
pub fn hasOptix(c: sys.Ctx) bool {
    var it = std.mem.tokenizeScalar(u8, c.env.get("LD_LIBRARY_PATH") orelse "", ':');
    while (it.next()) |d| if (c.exists(c.fmt("{s}/libnvoptix.so.1", .{d}))) return true;
    return c.exists("/usr/lib/x86_64-linux-gnu/libnvoptix.so.1");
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
