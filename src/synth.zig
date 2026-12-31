// 楽器と効果音。録音した素材は使わず、全部その場で計算する。
const std = @import("std");

pub const rate = 48000;
const tau = std.math.tau;
const Buf = []f32;

pub const Synth = struct {
    a: std.mem.Allocator,
    prng: std.Random.DefaultPrng = .init(9),

    fn buf(s: *Synth, sec: f64) Buf {
        return s.a.alloc(f32, @intFromFloat(sec * rate)) catch @panic("メモリ不足");
    }

    fn noise(s: *Synth) f64 {
        return s.prng.random().float(f64) * 2 - 1;
    }

    /// lo〜hi Hz あたりだけ残した雑音
    pub fn band(s: *Synth, sec: f64, lo: f64, hi: f64) Buf {
        const y = s.buf(sec);
        for (y) |*v| v.* = @floatCast(s.noise());
        for (0..2) |_| {
            filter(y, .high, lo);
            filter(y, .low, hi);
        }
        normalize(y);
        return y;
    }

    /// 弦をはじく音（Karplus–Strong）
    pub fn koto(s: *Synth, note: f64, sec: f64, bright: f64) Buf {
        const y = s.buf(sec);
        const p: usize = @intFromFloat(rate / hz(note));
        var last: f64 = 0;
        for (y[0..p]) |*v| {
            const n = s.noise();
            last += (n - last) * (0.25 + 0.75 * bright);
            v.* = @floatCast(last);
        }
        for (p..y.len) |i| {
            const before = if (i == p) y[0] else y[i - p - 1];
            y[i] = 0.5 * 0.9965 * (y[i - p] + before);
        }
        normalize(y);
        for (y, 0..) |*v, i| {
            const t = time(i);
            v.* *= @floatCast(@min(1, t * 1200) * @exp(-t));
        }
        return y;
    }

    pub fn bell(s: *Synth, note: f64, sec: f64) Buf {
        const y = s.buf(sec);
        const w = tau * hz(note);
        for (y, 0..) |*v, i| {
            const t = time(i);
            v.* = @floatCast(@sin(w * t) * @exp(-2.6 * t) + 0.5 * @sin(w * 2.76 * t) * @exp(-4.5 * t) + 0.28 * @sin(w * 5.4 * t) * @exp(-8 * t));
        }
        return y;
    }

    pub fn taiko(s: *Synth, sec: f64, f0: f64) Buf {
        const y = s.band(sec, 150, 1800);
        var ph: f64 = 0;
        for (y, 0..) |*v, i| {
            const t = time(i);
            ph += tau * (f0 + 85 * @exp(-30 * t)) / rate;
            v.* = @floatCast(@sin(ph) * @exp(-5.5 * t) + 0.35 * v.* * @exp(-38 * t));
        }
        return y;
    }

    /// 笙のような長い和音
    pub fn pad(s: *Synth, notes: []const f64, sec: f64) Buf {
        const y = s.buf(sec);
        @memset(y, 0);
        for (notes) |n| for (1..5) |k| {
            const r: f64 = @floatFromInt(k);
            const phase = s.prng.random().float(f64) * 6;
            const slow = 0.2 + 0.4 * s.prng.random().float(f64);
            for (y, 0..) |*v, i| {
                const t = time(i);
                v.* += @floatCast(@sin(tau * hz(n) * r * t + phase) / r * (1 + 0.15 * @sin(tau * slow * t)));
            }
        };
        normalize(y);
        for (y, 0..) |*v, i| v.* *= @floatCast(@min(1, time(i) / 0.5) * @min(1, (sec - time(i)) / 0.5));
        return y;
    }

    // ---- 効果音 ----

    /// 木のふたがすべる音
    pub fn slide(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 180, 2400);
        for (y, 0..) |*v, i| v.* *= @floatCast(std.math.pow(f64, @sin(std.math.pi * part(i, y)), 0.6));
        return y;
    }

    /// 木がぶつかる音
    pub fn knock(s: *Synth, pitch: f64) Buf {
        const y = s.band(0.35, 800, 5000);
        for (y, 0..) |*v, i| {
            const t = time(i);
            v.* = @floatCast(@sin(tau * 330 * pitch * t) * @exp(-34 * t) + 0.6 * @sin(tau * 820 * pitch * t) * @exp(-60 * t) + 0.4 * v.* * @exp(-90 * t));
        }
        return y;
    }

    /// 吸い込まれる音。f0 から f1 へ上がる（下がる）
    pub fn swoop(s: *Synth, sec: f64, f0: f64, f1: f64) Buf {
        const y = s.band(sec, 120, 3800);
        var ph: f64 = 0;
        for (y, 0..) |*v, i| {
            const u = part(i, y);
            ph += tau * f0 * std.math.pow(f64, f1 / f0, u) / rate;
            v.* = @floatCast(v.* * std.math.pow(f64, u, 1.3) * 0.8 + 0.6 * @sin(ph) * std.math.pow(f64, u, 0.8));
        }
        return y;
    }

    pub fn whoosh(s: *Synth) Buf {
        const y = s.band(0.45, 300, 5000);
        for (y, 0..) |*v, i| v.* *= @floatCast(std.math.pow(f64, @sin(std.math.pi * part(i, y)), 2));
        return y;
    }

    /// 紙がはためく音
    pub fn paper(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 900, 7500);
        var ph: f64 = 0;
        for (y, 0..) |*v, i| {
            const u = part(i, y);
            ph += tau * (6 + 10 * u) / rate;
            v.* *= @floatCast(@sin(ph) * @sin(ph) * @sqrt(@sin(std.math.pi * u)));
        }
        return y;
    }

    pub fn wind(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 90, 900);
        for (y, 0..) |*v, i| {
            const t = time(i);
            v.* *= @floatCast((0.65 + 0.2 * @sin(tau * 0.31 * t) + 0.15 * @sin(tau * 0.83 * t + 1)) * @min(1, t / 0.4));
        }
        return y;
    }

    /// 音の高さが f0→f1 と動く、まるい音。pop、びよーん、しょんぼり、に使う
    pub fn blip(s: *Synth, sec: f64, f0: f64, f1: f64, wobble: f64) Buf {
        const y = s.buf(sec);
        var ph: f64 = 0;
        for (y, 0..) |*v, i| {
            const u = part(i, y);
            ph += tau * f0 * std.math.pow(f64, f1 / f0, u) * (1 + wobble * @sin(tau * 14 * time(i))) / rate;
            v.* = @floatCast((@sin(ph) + 0.25 * @sin(2 * ph)) * @min(1, time(i) * 400) * (1 - u) * (1 - u));
        }
        return y;
    }

    /// 丸くて重いものが転がる音。1 回転ごとに 1 拍。turns は 1 秒の回転数で、a から b へ変わる
    pub fn roll(s: *Synth, sec: f64, a: f64, b: f64, lo: f64, hi: f64) Buf {
        const y = s.band(sec, lo, hi);
        const grit = s.band(sec, 500, 2600);
        var ph: f64 = 0;
        for (y, grit, 0..) |*v, g, i| {
            ph += std.math.pi * a * std.math.pow(f64, b / a, part(i, y)) / rate;
            v.* = @floatCast((v.* + 0.3 * g) * (0.45 + 0.55 * @abs(@sin(ph))) * @min(1, time(i) * 50));
        }
        return y;
    }

    /// 土をふむ足音
    pub fn step(s: *Synth) Buf {
        const y = s.band(0.12, 500, 5200);
        const low = s.band(0.12, 90, 300);
        for (y, low, 0..) |*v, w, i| v.* = @floatCast(v.* * @exp(-34 * time(i)) + 0.5 * w * @exp(-26 * time(i)));
        return y;
    }

    /// やわらかいものをぽんと置く、たたく
    pub fn pat(s: *Synth, f0: f64) Buf {
        const y = s.band(0.16, 150, 2600);
        var ph: f64 = 0;
        for (y, 0..) |*v, i| {
            const t = time(i);
            ph += tau * f0 * @exp(-8 * t) / rate;
            v.* = @floatCast(v.* * @exp(-30 * t) + 0.7 * @sin(ph) * @exp(-24 * t));
        }
        return y;
    }

    /// 海苔がぱりっと割れる
    pub fn crunch(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 1800, 11000);
        for (y, 0..) |*v, i| {
            const t = time(i);
            v.* *= @floatCast(@exp(-9 * t) * @as(f64, if (@sin(tau * 43 * t) > 0) 1 else 0));
        }
        return y;
    }

    /// 大きなものがぶつかって崩れる
    pub fn crash(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 32, 600);
        const top = s.band(sec, 500, 9000);
        for (y, top, 0..) |*v, w, i| v.* = @floatCast((v.* + 0.5 * w) * @exp(-5 * time(i)));
        return y;
    }

    /// 油で揚げる音。細かい泡の上に、ときどき大きくはじける音がのる
    pub fn sizzle(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 2600, 13000);
        const pops = s.buf(sec);
        @memset(pops, 0);
        var i: usize = 0;
        while (i < pops.len) : (i += 60 + s.prng.random().uintLessThan(usize, 1500)) {
            const size = std.math.pow(f64, s.prng.random().float(f64), 3);
            const len = @min(pops.len - i, 260);
            for (pops[i..][0..len], 0..) |*v, k| v.* += @floatCast(size * s.noise() * @exp(-1100 * time(k)));
        }
        filter(pops, .high, 900);
        normalize(pops);
        for (y, pops, 0..) |*v, p, k| {
            const t = time(k);
            const breath = 0.8 + 0.2 * @sin(tau * 3.1 * t) * @sin(tau * 0.7 * t);
            v.* = @floatCast((0.35 * v.* * breath + 0.65 * p) * @min(1, t * 60) * @min(1, (sec - t) * 12));
        }
        return y;
    }

    /// 汁がべちゃっと当たる音。pitch が小さいほど大きいしずく
    pub fn splat(s: *Synth, pitch: f64) Buf {
        const y = s.band(0.4, 250, 4200);
        var ph: f64 = 0;
        for (y, 0..) |*v, i| {
            const t = time(i);
            ph += tau * pitch * (70 + 260 * @exp(-45 * t)) / rate;
            const second = if (t > 0.045) @exp(-32 * (t - 0.045)) else 0;
            v.* = @floatCast(v.* * (@exp(-42 * t) + 0.5 * second) + 0.8 * @sin(ph) * @exp(-20 * t));
        }
        return y;
    }

    /// 細い穴から勢いよく飛びだす音
    pub fn squirt(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 700, 7000);
        const low = s.band(sec, 180, 900);
        for (y, low, 0..) |*v, w, i| {
            const u = part(i, y);
            const gurgle = 0.6 + 0.4 * @sin(tau * (34 * time(i) + 1.5 * @sin(tau * 5 * time(i))));
            v.* = @floatCast((v.* + 0.7 * w * gurgle) * @min(1, time(i) * 160) * std.math.pow(f64, 1 - u, 0.8));
        }
        return y;
    }

    /// 麺をすする音
    pub fn slurp(s: *Synth, sec: f64) Buf {
        const y = s.band(sec, 500, 3600);
        const air = s.band(sec, 3000, 9000);
        var ph: f64 = 0;
        for (y, air, 0..) |*v, w, i| {
            const u = part(i, y);
            ph += tau * (22 + 26 * u) / rate;
            v.* = @floatCast((v.* * (0.55 + 0.45 * @sin(ph)) + 0.35 * w) * @min(1, u * 9) * @min(1, (1 - u) * 14) * (0.6 + 0.4 * u));
        }
        return y;
    }

    pub fn sparkle(s: *Synth) Buf {
        const y = s.buf(1.2);
        @memset(y, 0);
        for ([_]f64{ 98, 101, 105, 103, 110, 108, 113 }, 0..) |n, k| {
            const w = s.bell(n, 0.7);
            const from = k * rate / 14;
            for (w, y[from .. from + w.len]) |v, *o| o.* += v;
        }
        return y;
    }
};

pub fn hz(note: f64) f64 {
    return 440 * std.math.pow(f64, 2, (note - 69) / 12);
}

fn time(i: usize) f64 {
    return @as(f64, @floatFromInt(i)) / rate;
}

fn part(i: usize, y: []const f32) f64 {
    return @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(y.len));
}

pub fn peak(y: []const f32) f32 {
    var m: f32 = 1e-9;
    for (y) |v| m = @max(m, @abs(v));
    return m;
}

pub fn rms(y: []const f32) f64 {
    var sum: f64 = 0;
    for (y) |v| sum += @as(f64, v) * v;
    return @max(1e-7, @sqrt(sum / @as(f64, @floatFromInt(@max(1, y.len)))));
}

fn normalize(y: Buf) void {
    const m = peak(y);
    for (y) |*v| v.* /= m;
}

/// 2 次のバターワース
pub fn filter(y: []f32, kind: enum { low, high }, cut: f64) void {
    const w = tau * cut / rate;
    const cs = @cos(w);
    const al = @sin(w) / @sqrt(2.0);
    const k = if (kind == .low) (1 - cs) else (1 + cs);
    const b0 = k / 2 / (1 + al);
    const b1 = (if (kind == .low) k else -k) / (1 + al);
    const a1 = -2 * cs / (1 + al);
    const a2 = (1 - al) / (1 + al);
    var x1: f64 = 0;
    var x2: f64 = 0;
    var y1: f64 = 0;
    var y2: f64 = 0;
    for (y) |*v| {
        const x: f64 = v.*;
        const o = b0 * x + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2;
        x2 = x1;
        x1 = x;
        y2 = y1;
        y1 = o;
        v.* = @floatCast(o);
    }
}

test "koto の音程" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var s: Synth = .{ .a = arena.allocator() };
    const y = s.koto(62, 1, 0.5);
    // 0 を上向きに横切る間隔ではなく、自己相関の山で周期を見る
    var best: usize = 0;
    var top: f64 = 0;
    for (100..400) |lag| {
        var sum: f64 = 0;
        for (y[4800..9600], y[4800 + lag .. 9600 + lag]) |p, q| sum += p * q;
        if (sum > top) {
            top = sum;
            best = lag;
        }
    }
    try std.testing.expectApproxEqAbs(@as(f64, rate) / hz(62), @as(f64, @floatFromInt(best)), 2);
}

test "sizzle は途切れない" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var s: Synth = .{ .a = arena.allocator() };
    const y = s.sizzle(1);
    try std.testing.expect(peak(y) <= 1);
    var i: usize = 4800;
    while (i + 4800 < y.len - 4800) : (i += 4800) try std.testing.expect(rms(y[i..][0..4800]) > 0.02);
}

test "low は高い音を消す" {
    var y: [4800]f32 = undefined;
    for (&y, 0..) |*v, i| v.* = @floatCast(@sin(tau * 8000 * time(i)));
    filter(&y, .low, 300);
    try std.testing.expect(rms(y[2400..]) < 0.01);
}
