// 音を時刻に置いていって、声・曲・効果音を 1 本にまとめる
const std = @import("std");
const syn = @import("synth.zig");
const rate = syn.rate;

pub const Bus = struct {
    l: []f32,
    r: []f32,

    pub const Part = struct { from: f64, to: f64, gain: f64 };

    /// 音 w を at 秒に、いちばん大きいところが db になるように置く。pan は -1（左）〜 1（右）。
    pub fn put(b: Bus, w: []const f32, at: f64, db: f64, pan: f64) void {
        if (at < 0) return;
        const from: usize = @intFromFloat(at * rate);
        if (from >= b.l.len) return;
        const n = @min(w.len, b.l.len - from);
        const fade = @min(1200, n / 3);
        const g = gain(db) / syn.peak(w);
        for (w[0..n], b.l[from..][0..n], b.r[from..][0..n], 0..) |v, *l, *r, i| {
            const end = if (n - i < fade) @as(f64, @floatFromInt(n - i)) / @as(f64, @floatFromInt(fade)) else 1;
            l.* += @floatCast(v * g * end * (1 - @max(0, pan)));
            r.* += @floatCast(v * g * end * (1 + @min(0, pan)));
        }
    }

    /// 全体の大きさ（RMS）を db に揃える
    pub fn level(b: Bus, db: f64) void {
        const g: f32 = @floatCast(gain(db) / @max(syn.rms(b.l), syn.rms(b.r)));
        for (b.l, b.r) |*l, *r| {
            l.* *= g;
            r.* *= g;
        }
    }

    /// o のうち parts の区間だけを重ねる
    pub fn add(b: Bus, o: Bus, parts: []const Part) void {
        for (b.l, b.r, o.l, o.r, 0..) |*l, *r, x, y, i| {
            const t = @as(f64, @floatFromInt(i)) / rate;
            var g: f64 = 0;
            for (parts) |p| g += p.gain * std.math.clamp((t - p.from) / 0.03, 0, 1) * std.math.clamp((p.to - t) / 0.03, 0, 1);
            l.* += @floatCast(x * g);
            r.* += @floatCast(y * g);
        }
    }
};

pub const Mixer = struct {
    a: std.mem.Allocator,
    synth: syn.Synth,
    seconds: f64,
    music: Bus,
    fx: Bus,

    pub fn init(a: std.mem.Allocator, seconds: f64) Mixer {
        var m: Mixer = .{ .a = a, .synth = .{ .a = a }, .seconds = seconds, .music = undefined, .fx = undefined };
        m.music = m.bus();
        m.fx = m.bus();
        return m;
    }

    pub fn bus(m: *Mixer) Bus {
        const n: usize = @intFromFloat(m.seconds * rate);
        const b: Bus = .{ .l = alloc(m.a, n), .r = alloc(m.a, n) };
        @memset(b.l, 0);
        @memset(b.r, 0);
        return b;
    }

    /// 声が出ているあいだは曲と効果音を少し下げて重ねる。返すのは左右交互に並んだ波形。
    pub fn finish(m: *Mixer, voice: ?[]const f32) []f32 {
        const speech = alloc(m.a, m.music.l.len);
        @memset(speech, 0);
        if (voice) |v| {
            const n = @min(speech.len, v.len);
            const g: f32 = @floatCast(gain(-19) / syn.rms(v[0..n]));
            for (speech[0..n], v[0..n]) |*o, x| o.* = x * g;
        }
        const duck = follow(m.a, speech);
        const out = alloc(m.a, speech.len * 2);
        for (speech, duck, 0..) |s, d, i| {
            const mg = 1 - 0.32 * d;
            const fg = 1.8 * (1 - 0.40 * d);
            out[2 * i] = s + m.music.l[i] * mg + m.fx.l[i] * fg;
            out[2 * i + 1] = s + m.music.r[i] * mg + m.fx.r[i] * fg;
        }
        return out;
    }
};

fn alloc(a: std.mem.Allocator, n: usize) []f32 {
    return a.alloc(f32, n) catch @panic("メモリ不足");
}

fn gain(db: f64) f64 {
    return std.math.pow(f64, 10, db / 20);
}

/// 声の大きさを 0〜1 でなめらかに追う
fn follow(a: std.mem.Allocator, voice: []const f32) []f32 {
    const y = alloc(a, voice.len);
    for (y, voice) |*o, v| o.* = @abs(v);
    average(a, y, rate / 4);
    for (y) |*v| v.* = std.math.clamp((v.* - 0.010) / 0.040, 0, 1);
    average(a, y, rate * 3 / 10);
    return y;
}

fn average(a: std.mem.Allocator, y: []f32, n: usize) void {
    const sum = a.alloc(f64, y.len + 1) catch @panic("メモリ不足");
    sum[0] = 0;
    for (y, 0..) |v, i| sum[i + 1] = sum[i] + v;
    for (y, 0..) |*v, i| v.* = @floatCast((sum[@min(y.len, i + n / 2)] - sum[i -| n / 2]) / @as(f64, @floatFromInt(n)));
}

test "put は指定した大きさで置く" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var m: Mixer = .init(arena.allocator(), 1);
    m.fx.put(&.{ 0.1, -0.2, 0.1, 0, 0, 0, 0, 0, 0, 0 }, 0.5, -20, 1);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), syn.peak(m.fx.r), 1e-5);
    try std.testing.expect(syn.peak(m.fx.l) < 1e-6);
}
