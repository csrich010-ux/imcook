// コマを数個の Blender に分けて描く
const std = @import("std");
const sys = @import("sys.zig");
const film = @import("episode").film;
const name = @import("options").episode;
const setup = @import("setup.zig");
const Io = std.Io;
const say = sys.say;

pub const Options = struct { quick: bool = false, procs: usize = 0, scene: ?[]const u8 = null };
pub const quick_step = 4;

const Job = struct { scene: []const u8, frames: []const u32 };

pub fn folder(quick: bool) []const u8 {
    return if (quick) "out/" ++ name ++ "/quick" else "out/" ++ name ++ "/frames";
}

pub fn run(c: sys.Ctx, opt: Options) !void {
    for (film.shots) |s| {
        const p = c.fmt("episodes/" ++ name ++ "/scenes/{s}.blend", .{s.scene});
        if (!c.exists(p)) {
            say("シーンがありません: {s}", .{p});
            return error.SceneMissing;
        }
    }
    const dir = folder(opt.quick);
    try c.mkdir(dir);
    const vram = gpuMemory(c);
    const device: []const u8 = if (vram == 0) "CPU" else if (hasOptix(c)) "OPTIX" else "CUDA";
    const procs = if (opt.procs > 0) opt.procs else std.math.clamp(vram / 7000, 1, 3);
    if (vram == 0) say("GPU が見つかりません。CPU で描くと何日もかかります", .{});

    const start = c.seconds();
    // Blender が落ちても、残ったコマだけでやり直す
    for (0..3) |_| {
        const jobs = try plan(c.a, try missing(c, dir, opt), 40);
        if (jobs.len == 0) break;
        var n: usize = 0;
        for (jobs) |j| n += j.frames.len;
        say("残り {d} コマ、{s}、Blender {d} 個", .{ n, device, @min(procs, jobs.len) });

        var q: Queue = .{ .c = c, .jobs = jobs, .dir = dir, .device = device, .quick = opt.quick };
        const threads = try c.a.alloc(std.Thread, @min(procs, jobs.len));
        for (threads) |*t| t.* = try std.Thread.spawn(.{}, Queue.work, .{&q});
        for (threads) |t| t.join();
    }
    const left = (try missing(c, dir, opt)).len;
    if (left > 0) {
        say("{d} コマ描けませんでした。out/" ++ name ++ "/log を見てください", .{left});
        return error.FramesMissing;
    }
    say("コマが揃いました（{d:.0} 秒）", .{c.seconds() - start});
}

const Queue = struct {
    c: sys.Ctx,
    jobs: []const Job,
    dir: []const u8,
    device: []const u8,
    quick: bool,
    next: std.atomic.Value(usize) = .init(0),

    fn work(q: *Queue) void {
        while (true) {
            const i = q.next.fetchAdd(1, .monotonic);
            if (i >= q.jobs.len) return;
            const j = q.jobs[i];
            const t = q.c.seconds();
            q.draw(j) catch |e| {
                say("{s} {d} から: {t}", .{ j.scene, j.frames[0], e });
                continue;
            };
            say("{s} {d}〜{d}  {d:.1} 秒/コマ", .{ j.scene, j.frames[0], j.frames[j.frames.len - 1], (q.c.seconds() - t) / @as(f64, @floatFromInt(j.frames.len)) });
        }
    }

    fn draw(q: *Queue, j: Job) !void {
        const c = q.c;
        var list: std.ArrayList(u8) = .empty;
        for (j.frames, 0..) |n, i| try list.print(c.a, "{s}{d}", .{ if (i == 0) "" else ",", n });
        const scene = c.fmt("episodes/" ++ name ++ "/scenes/{s}.blend", .{j.scene});
        const out = c.fmt("{s}/######", .{q.dir});

        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(c.a, &.{ setup.blender(c), "-b", "--factory-startup", scene, "-o", out, "-F", "PNG", "-x", "1" });
        // 本番の設定は .blend に入っている。下見のときだけ上書きする
        if (q.quick) try argv.appendSlice(c.a, &.{ "--python-expr", "import bpy; s = bpy.context.scene; s.render.resolution_percentage = 40; s.cycles.samples = 12" });
        try argv.appendSlice(c.a, &.{ "-f", list.items, "--", "--cycles-device", q.device });

        try c.mkdir("out/" ++ name ++ "/log");
        const log = try Io.Dir.cwd().createFile(c.io, c.fmt("out/" ++ name ++ "/log/{s}-{d}.txt", .{ j.scene, j.frames[0] }), .{});
        defer log.close(c.io);
        var child = try std.process.spawn(c.io, .{ .argv = argv.items, .stdin = .ignore, .stdout = .{ .file = log }, .stderr = .{ .file = log } });
        if (!(try child.wait(c.io)).success()) return error.BlenderFailed;
    }
};

fn missing(c: sys.Ctx, dir: []const u8, opt: Options) ![]const Job {
    var jobs: std.ArrayList(Job) = .empty;
    for (film.shots) |s| {
        if (opt.scene) |only| if (!std.mem.eql(u8, only, s.scene)) continue;
        var list: std.ArrayList(u32) = .empty;
        var n = s.from;
        while (n <= s.to) : (n += 1) {
            if (opt.quick and (n - 1) % quick_step != 0) continue;
            if (!complete(c, c.fmt("{s}/{d:0>6}.png", .{ dir, n }))) try list.append(c.a, n);
        }
        if (list.items.len > 0) try jobs.append(c.a, .{ .scene = s.scene, .frames = list.items });
    }
    return jobs.items;
}

/// 長いカットは size コマくらいずつに割る
fn plan(a: std.mem.Allocator, shots: []const Job, size: usize) ![]const Job {
    var jobs: std.ArrayList(Job) = .empty;
    for (shots) |s| {
        const parts = @max(1, (s.frames.len + size / 2) / size);
        for (0..parts) |i| {
            const from = i * s.frames.len / parts;
            const to = (i + 1) * s.frames.len / parts;
            if (to > from) try jobs.append(a, .{ .scene = s.scene, .frames = s.frames[from..to] });
        }
    }
    return jobs.items;
}

/// 書きかけの PNG は末尾の IEND が無いので描き直す
fn complete(c: sys.Ctx, path: []const u8) bool {
    const file = Io.Dir.cwd().openFile(c.io, path, .{}) catch return false;
    defer file.close(c.io);
    const len = file.length(c.io) catch return false;
    if (len < 12) return false;
    var tail: [12]u8 = undefined;
    const n = file.readPositionalAll(c.io, &tail, len - 12) catch return false;
    return n == 12 and std.mem.eql(u8, tail[4..8], "IEND");
}

/// 1 枚目の GPU のメモリ（MB）。無ければ 0。
fn gpuMemory(c: sys.Ctx) usize {
    const s = c.capture(&.{ "nvidia-smi", "--query-gpu=memory.total", "--format=csv,noheader,nounits" }) orelse return 0;
    var it = std.mem.tokenizeAny(u8, s, "\r\n ");
    return std.fmt.parseInt(usize, it.next() orelse return 0, 10) catch 0;
}

/// クラウドのマシンは OptiX だけ抜けていることがある
fn hasOptix(c: sys.Ctx) bool {
    var it = std.mem.tokenizeScalar(u8, c.env.get("LD_LIBRARY_PATH") orelse "", ':');
    while (it.next()) |d| if (c.exists(c.fmt("{s}/libnvoptix.so.1", .{d}))) return true;
    for ([_][]const u8{ "/usr/lib/x86_64-linux-gnu", "/usr/lib64-nvidia", "/usr/lib64" }) |d| {
        if (c.exists(c.fmt("{s}/libnvoptix.so.1", .{d}))) return true;
    }
    return false;
}

test "plan はコマを落とさない" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var frames: [115]u32 = undefined;
    for (&frames, 1..) |*x, i| x.* = @intCast(i);
    const jobs = try plan(arena.allocator(), &.{ .{ .scene = "a", .frames = &frames }, .{ .scene = "b", .frames = frames[0..3] } }, 40);
    try std.testing.expectEqual(@as(usize, 4), jobs.len);
    var n: u32 = 0;
    for (jobs[0..3]) |j| for (j.frames) |x| {
        n += 1;
        try std.testing.expectEqual(n, x);
    };
    try std.testing.expectEqual(@as(u32, 115), n);
    try std.testing.expectEqual(@as(usize, 3), jobs[3].frames.len);
}
