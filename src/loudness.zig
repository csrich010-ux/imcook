// 仕上げの音量。測り方は ITU-R BS.1770（LUFS）。波形はどれも左右交互。
const std = @import("std");
const rate = @import("synth.zig").rate;

/// 全体の大きさ（LUFS）。静かなところは数えない。
pub fn integrated(a: std.mem.Allocator, y: []const f32) !f64 {
    const step = rate / 10;
    const n = y.len / 2 / step; // 100 ms ごとのエネルギー
    if (n < 4) return -70;
    const e = try a.alloc(f64, n);
    defer a.free(e);
    @memset(e, 0);
    for (0..2) |ch| {
        var shelf: Biquad = .{ .b0 = 1.53512485958697, .b1 = -2.69169618940638, .b2 = 1.19839281085285, .a1 = -1.69065929318241, .a2 = 0.73248077421585 };
        var high: Biquad = .{ .b0 = 1, .b1 = -2, .b2 = 1, .a1 = -1.99004745483398, .a2 = 0.99007225036621 };
        for (e, 0..) |*v, k| for (0..step) |i| {
            const s = high.next(shelf.next(y[2 * (k * step + i) + ch]));
            v.* += s * s / step;
        };
    }
    // 400 ms の窓を 100 ms ずつずらす
    const first = gated(e, power(-70));
    if (first == 0) return -70;
    return lufs(gated(e, @max(power(-70), first * 0.1)));
}

fn gated(e: []const f64, floor: f64) f64 {
    var sum: f64 = 0;
    var n: f64 = 0;
    for (0..e.len - 3) |i| {
        const m = (e[i] + e[i + 1] + e[i + 2] + e[i + 3]) / 4;
        if (m <= floor) continue;
        sum += m;
        n += 1;
    }
    return if (n == 0) 0 else sum / n;
}

fn lufs(e: f64) f64 {
    return -0.691 + 10 * @log10(e);
}

fn power(l: f64) f64 {
    return std.math.pow(f64, 10, (l + 0.691) / 10);
}

const Biquad = struct {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    z1: f64 = 0,
    z2: f64 = 0,

    fn next(q: *Biquad, x: f64) f64 {
        const o = q.b0 * x + q.z1;
        q.z1 = q.b1 * x - q.a1 * o + q.z2;
        q.z2 = q.b2 * x - q.a2 * o;
        return o;
    }
};

/// サンプルのあいだも含めた、いちばん大きいところ（4 倍に補って見る）
pub fn truePeak(y: []const f32) f64 {
    const taps = 12;
    var fir: [3][taps]f64 = undefined;
    for (&fir, 1..) |*f, p| for (f, 0..) |*v, i| {
        const d = @as(f64, @floatFromInt(i)) - (taps / 2 - 1) - @as(f64, @floatFromInt(p)) / 4;
        v.* = @sin(std.math.pi * d) / (std.math.pi * d) * (0.5 + 0.5 * @cos(std.math.pi * d / (taps / 2 + 0.5)));
    };
    var top: f64 = 0;
    for (y) |v| top = @max(top, @abs(v));
    const near = top * 0.6; // 小さいところのあいだに山は隠れない
    var k: usize = 0;
    while (k + 2 * taps <= y.len) : (k += 1) {
        if (@abs(y[k + taps - 2]) < near and @abs(y[k + taps]) < near) continue;
        for (fir) |f| {
            var s: f64 = 0;
            for (f, 0..) |g, i| s += g * y[k + 2 * i];
            top = @max(top, @abs(s));
        }
    }
    return top;
}

/// target LUFS、山は ceiling まで。大きいところを軽くまとめてから、はみ出す山だけを抑える。
pub fn master(a: std.mem.Allocator, mix: []const f32, target: f64, ceiling: f64) ![]f32 {
    const out = try a.alloc(f32, mix.len);
    var g: f64 = target - try integrated(a, mix);
    for (0..5) |_| {
        const k: f32 = @floatCast(std.math.pow(f64, 10, g / 20));
        for (out, mix) |*o, v| o.* = v * k;
        compress(out);
        try limit(a, out, ceiling);
        const off = target - try integrated(a, out);
        if (@abs(off) < 0.05) break;
        g += off;
    }
    return out;
}

/// -14 dB を超えたぶんを半分に
fn compress(y: []f32) void {
    const attack = @exp(-1.0 / (0.012 * rate));
    const release = @exp(-1.0 / (0.120 * rate));
    var level: f64 = 0;
    var i: usize = 0;
    while (i + 1 < y.len) : (i += 2) {
        const p: f64 = @max(@abs(y[i]), @abs(y[i + 1]));
        level = p + (level - p) * @as(f64, if (p > level) attack else release);
        const t = 0.1995; // -14 dB
        if (level > t) {
            const g: f32 = @floatCast(@sqrt(t / level));
            y[i] *= g;
            y[i + 1] *= g;
        }
    }
}

/// 5 ms 先を見て、はみ出す前に下げはじめる
fn limit(a: std.mem.Allocator, y: []f32, ceiling: f64) !void {
    const look = rate / 200;
    const n = y.len / 2;
    const need = try a.alloc(f32, n + look);
    defer a.free(need);
    for (need, 0..) |*v, i| {
        const p: f32 = if (i < n) @max(@abs(y[2 * i]), @abs(y[2 * i + 1])) else 0;
        v.* = if (p > ceiling) @as(f32, @floatCast(ceiling)) / p else 1;
    }
    // 先の look 個でいちばん小さい値 → 同じ幅でならす、の順なら、山には必ず間に合う
    const low = try a.alloc(f32, n + look);
    defer a.free(low);
    var hold: usize = 0;
    var i: usize = n + look;
    while (i > 0) {
        i -= 1;
        if (i + 1 == n + look or need[i] <= low[i + 1]) {
            low[i] = need[i];
            hold = 0;
        } else if (hold < look) {
            low[i] = low[i + 1];
            hold += 1;
        } else {
            var m: f32 = 1;
            var at = i;
            for (need[i..@min(need.len, i + look + 1)], i..) |v, j| if (v < m) {
                m = v;
                at = j;
            };
            low[i] = m;
            hold = at - i;
        }
    }
    const back = @exp(-1.0 / (0.060 * rate));
    var env: f64 = 1;
    for (low) |*v| { // 戻りはゆっくり
        env = if (v.* < env) v.* else v.* + (env - v.*) * back;
        v.* = @floatCast(@min(env, v.*));
    }
    var sum: f64 = 0;
    for (0..look) |_| sum += low[0];
    for (0..n) |k| {
        sum += low[k];
        sum -= if (k >= look) low[k - look] else low[0];
        const g: f32 = @floatCast(sum / look);
        y[2 * k] *= g;
        y[2 * k + 1] *= g;
    }
}

test "997 Hz の正弦波は -3.01 LUFS（片側だけ、0 dB）" {
    const a = std.testing.allocator;
    const y = try a.alloc(f32, rate * 4);
    defer a.free(y);
    for (0..y.len / 2) |i| {
        y[2 * i] = @floatCast(@sin(std.math.tau * 997 * @as(f64, @floatFromInt(i)) / rate));
        y[2 * i + 1] = 0;
    }
    try std.testing.expectApproxEqAbs(@as(f64, -3.01), try integrated(a, y), 0.05);
}

test "master は音量と山を守る" {
    const a = std.testing.allocator;
    const y = try a.alloc(f32, rate * 4);
    defer a.free(y);
    for (0..y.len / 2) |i| {
        const t = @as(f64, @floatFromInt(i)) / rate;
        const hit: f64 = if (i % 24000 < 200) 0.9 else 0.08; // ときどき鋭い山
        y[2 * i] = @floatCast(hit * @sin(std.math.tau * 440 * t));
        y[2 * i + 1] = y[2 * i];
    }
    const w = try master(a, y, -14, 0.78);
    defer a.free(w);
    var top: f32 = 0;
    for (w) |v| top = @max(top, @abs(v));
    try std.testing.expect(top <= 0.781);
    try std.testing.expectApproxEqAbs(@as(f64, -14), try integrated(a, w), 0.1);
}
