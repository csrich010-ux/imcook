// 曲と効果音の譜面。段が変わるたびに、曲そのものの次元も変わる。
//   一次元: 弦 1 本   二次元: オルゴール   三次元: 全員   四次元: 逆再生
const std = @import("std");
const syn = @import("synth.zig");
const f = @import("film.zig");
const Synth = syn.Synth;
const rate = syn.rate;
const cue = f.cue;

const len: usize = @intFromFloat(f.film.seconds * rate);

const Bus = struct {
    l: []f32,
    r: []f32,

    fn init(a: std.mem.Allocator) Bus {
        const b: Bus = .{ .l = a.alloc(f32, len) catch @panic("メモリ不足"), .r = a.alloc(f32, len) catch @panic("メモリ不足") };
        @memset(b.l, 0);
        @memset(b.r, 0);
        return b;
    }

    /// 音 w を at 秒に、いちばん大きいところが db になるように置く
    fn put(b: Bus, w: []const f32, at: f64, db: f64, pan: f64) void {
        if (at < 0) return;
        const from: usize = @intFromFloat(at * rate);
        if (from >= len) return;
        const n = @min(w.len, len - from);
        const fade = @min(1200, n / 3);
        const g = std.math.pow(f64, 10, db / 20) / syn.peak(w);
        for (w[0..n], b.l[from..][0..n], b.r[from..][0..n], 0..) |v, *l, *r, i| {
            const end = if (n - i < fade) @as(f64, @floatFromInt(n - i)) / @as(f64, @floatFromInt(fade)) else 1;
            l.* += @floatCast(v * g * end * (1 - @max(0, pan)));
            r.* += @floatCast(v * g * end * (1 + @min(0, pan)));
        }
    }

    fn level(b: Bus, db: f64) void {
        const g: f32 = @floatCast(std.math.pow(f64, 10, db / 20) / @max(syn.rms(b.l), syn.rms(b.r)));
        for (b.l, b.r) |*l, *r| {
            l.* *= g;
            r.* *= g;
        }
    }

    fn add(b: Bus, o: Bus, parts: []const Part) void {
        for (0..len) |i| {
            const t = @as(f64, @floatFromInt(i)) / rate;
            var g: f64 = 0;
            for (parts) |p| g += p.gain * std.math.clamp((t - p.from) / 0.03, 0, 1) * std.math.clamp((p.to - t) / 0.03, 0, 1);
            b.l[i] += @floatCast(o.l[i] * g);
            b.r[i] += @floatCast(o.r[i] * g);
        }
    }
};

const Part = struct { from: f64, to: f64, gain: f64 };

// 平調子（D）。旋律は 8 分音符 32 個ぶんで一周
const scale = [_]f64{ 62, 63, 67, 69, 70, 74, 75, 79, 81, 82, 86 };
const rest = 99;
const melody = [_]u8{ 5, rest, 4, 3, 2, rest, 3, rest, 5, 6, 5, 4, 3, rest, rest, rest, 7, rest, 8, 7, 6, 5, rest, 5, 4, 3, 4, 2, 3, rest, 0, rest };
const bass = [_]f64{ 38, 45, 38, 43, 38, 45, 46, 45 };
const step = 0.25;

const Music = struct { band: Bus, string: Bus, box: Bus, back: Bus, low: Bus };

fn music(s: *Synth) Music {
    const m: Music = .{ .band = .init(s.a), .string = .init(s.a), .box = .init(s.a), .back = .init(s.a), .low = .init(s.a) };
    const steps: usize = @intFromFloat(f.film.seconds / step);
    for (0..steps) |i| {
        const t = @as(f64, @floatFromInt(i)) * step;
        const n = melody[i % melody.len];
        if (n != rest) {
            const note = scale[n];
            m.band.put(s.koto(note, 1.6, 0.7), t, -10, 0.25);
            m.band.put(s.koto(note + 12, 0.9, 0.3), t, -20, -0.35);
            m.string.put(s.koto(50, 0.8, 0.8), t, -10, 0);
            m.box.put(s.bell(note + 12, 1.0), t, -12, if (i % 2 == 0) -0.3 else 0.3);
        }
        if (i % 2 == 0) {
            m.band.put(s.koto(bass[(i / 4) % bass.len], 0.9, 0.35), t, -9, 0);
        } else {
            m.band.put(s.band(0.06, 5000, 12000), t, -27, 0.4);
        }
        if (i % 8 == 0) m.band.put(s.taiko(0.9, 58), t, -9, 0);
        if (i % 8 == 4) m.band.put(s.knock(1.5), t, -15, -0.2);
        if (i % 8 == 6) m.band.put(s.taiko(0.6, 80), t, -17, 0.1);
    }
    m.band.level(-24);
    m.string.level(-28);
    m.box.level(-26);
    for (0..len) |i| {
        const shake: f32 = @floatCast(1 + 0.5 * @sin(std.math.tau * 5 * @as(f64, @floatFromInt(i)) / rate));
        m.back.l[i] = m.band.l[len - 1 - i] * shake;
        m.back.r[i] = m.band.r[len - 1 - i] * shake;
    }
    @memcpy(m.low.l, m.band.l);
    @memcpy(m.low.r, m.band.r);
    syn.filter(m.low.l, .low, 420);
    syn.filter(m.low.r, .low, 420);
    return m;
}

/// 左右交互に並んだ波形を返す。voice はモノラル（無ければ null）。
pub fn mix(a: std.mem.Allocator, voice: ?[]const f32) []f32 {
    var s: Synth = .{ .a = a };
    const end = f.film.seconds;
    const open1 = cue(1, 0);
    const line = cue(1, 1);
    const open2 = cue(2, 0);
    const flat = cue(2, 1);
    const open3 = cue(3, 0);
    const real = cue(3, 1);
    const eat = cue(3, 2);
    const open4 = cue(4, 0);
    const back = cue(4, 1);
    const twin = cue(5, 0);
    const gone = cue(5, 1);
    const open5 = cue(6, 0);
    const empty = cue(6, 1);
    const inside = cue(7, 0);
    const dive = cue(7, 1);
    const dawn = cue(8, 0);
    const bow = cue(9, 0);
    const thanks = cue(9, 1);
    const close = end - 0.62;

    // ---- 曲 ----
    const m = music(&s);
    const tune: Bus = .init(a);
    tune.add(m.band, &.{
        .{ .from = 0, .to = line, .gain = 0.85 },
        .{ .from = open2, .to = flat, .gain = 0.8 },
        .{ .from = open3, .to = back, .gain = 1 },
        .{ .from = gone + 0.55, .to = empty, .gain = 0.75 },
        .{ .from = dawn, .to = end + 1, .gain = 1.12 },
    });
    tune.add(m.string, &.{.{ .from = line, .to = open2, .gain = 1 }});
    tune.add(m.box, &.{.{ .from = flat, .to = open3, .gain = 1.05 }});
    tune.add(m.back, &.{ .{ .from = back, .to = twin, .gain = 0.85 }, .{ .from = twin, .to = gone + 0.35, .gain = 0.45 } });
    tune.add(m.low, &.{.{ .from = inside, .to = dive, .gain = 0.7 }});

    for ([_]usize{ 0, 2, 4, 5, 7 }, 0..) |k, i| tune.put(s.koto(scale[k], 2.2, 0.5), 0.10 + 0.055 * num(i), -20 - num(i), -0.3 + 0.15 * num(i));
    for (0..6) |i| tune.put(s.koto(([_]f64{ 38, 50, 57 })[i % 3], 1.6, 0.9), line + 0.22 + 0.19 * num(i), -15 - 1.6 * num(i), 0);
    for ([_]f64{ open1, open2, open3, open4, open5 }) |t| tune.put(s.taiko(1.1, 62), t + 0.02, -13, 0);
    tune.put(s.pad(&.{ 50, 57 }, dawn - inside), inside, -27, 0);
    tune.put(s.pad(&.{ 62, 69, 74, 76, 81 }, end - dawn + 0.1), dawn, -24, 0);
    for (0..9) |i| tune.put(s.koto(scale[i], 2.4, 0.5), dawn + 0.05 + 0.06 * num(i), -17, -0.5 + 0.12 * num(i));
    for ([_]usize{ 10, 8, 7, 5, 4, 2 }, 0..) |k, i| tune.put(s.koto(scale[k], 2.2, 0.5), bow + 0.08 * num(i), -20, 0.4 - 0.15 * num(i));
    for ([_]f64{ 0, 0.12, 0.62, 0.74 }, 0..) |d, i| tune.put(s.taiko(1.4, 55), dawn + d, if (i % 2 == 0) -10 else -15, 0);

    // ---- 効果音 ----
    const fx: Bus = .init(a);
    fx.put(s.slide(0.45), 0.01, -17, 0);
    fx.put(s.knock(0.8), 0.42, -14, 0);
    fx.put(s.sparkle(), 0.30, -23, 0);
    for ([_]f64{ line - 0.32, open2 + 0.02, open3 + 0.02, open4 + 0.02 }) |t| {
        fx.put(s.knock(1.1), t, -12, 0);
        fx.put(s.slide(0.28), t + 0.03, -21, 0);
    }
    // 一次元
    fx.put(s.swoop(0.34, 90, 900), line - 0.34, -15, 0);
    fx.put(s.bell(88, 1.2), line + 0.22, -16, 0);
    fx.put(s.blip(0.7, 170, 260, 0.35), line + 0.24, -19, 0);
    // 二次元
    fx.put(s.swoop(0.36, 120, 700), flat - 0.36, -16, 0);
    fx.put(s.paper(0.9), flat + 0.45, -17, 0);
    fx.put(s.wind(open3 - flat), flat, -27, 0);
    // 三次元
    for ([_]f64{ 50, 62, 69, 74 }) |n| fx.put(s.koto(n, 1.4, 0.8), real, -22, 0);
    fx.put(s.blip(0.28, 260, 620, 0.1), eat + 0.10, -22, 0);
    fx.put(s.blip(0.09, 320, 1050, 0), eat + 0.45, -15, 0);
    for ([_]f64{ 86, 93 }, 0..) |n, i| fx.put(s.bell(n, 0.8), eat + 0.62 + 0.11 * num(i), -23, 0);
    // 四次元。秒針だけは前に進む
    fx.put(s.swoop(0.50, 60, 1500), back - 0.50, -13, 0);
    fx.put(reversed(s.koto(38, 2.2, 1)), back, -13, 0);
    fx.put(reversed(s.koto(45, 1.8, 1)), back + 0.35, -16, 0.5);
    var tick: usize = 0;
    while (back + 0.25 * num(tick) < gone) : (tick += 1) {
        const odd = tick % 2 == 1;
        fx.put(s.knock(if (odd) 1.9 else 1.6), back + 0.25 * num(tick), -25, if (odd) 0.5 else -0.5);
    }
    fx.put(s.whoosh(), twin + 0.05, -17, 0);
    fx.put(s.blip(0.28, 260, 620, 0.1), gone + 0.12, -18, 0);
    fx.put(s.blip(0.09, 320, 1050, 0), gone + 0.57, -15, 0);
    for ([_]f64{ 233, 220, 175 }, 0..) |h, i| fx.put(s.blip(0.35, h, h * 0.94, 0.02), gone + 0.72 + 0.2 * num(i), -20, 0);
    // 五段目から初日の出まで
    fx.put(s.whoosh(), open5, -20, 0);
    fx.put(s.taiko(0.6, 45), empty, -15, 0);
    fx.put(s.wind(dive - empty), empty, -31, 0);
    fx.put(s.swoop(@max(0.4, dawn - dive), 50, 1900), dive, -12, 0);
    fx.put(s.sparkle(), dawn, -15, 0);
    fx.put(s.wind(end - dawn), dawn, -29, 0);
    fx.put(s.bell(74, 2.4), thanks, -20, 0);
    fx.put(s.slide(0.52), close, -16, 0);
    fx.put(s.knock(0.7), end - 0.09, -12, 0);

    // ---- 声が出ているあいだは少し下げて、まとめる ----
    const say = a.alloc(f32, len) catch @panic("メモリ不足");
    @memset(say, 0);
    if (voice) |v| {
        const n = @min(len, v.len);
        const g: f32 = @floatCast(std.math.pow(f64, 10, -19.0 / 20.0) / syn.rms(v[0..n]));
        for (say[0..n], v[0..n]) |*o, x| o.* = x * g;
    }
    const duck = follow(a, say);
    const out = a.alloc(f32, len * 2) catch @panic("メモリ不足");
    for (0..len) |i| {
        const music_gain = 1 - 0.32 * duck[i];
        const fx_gain = 1.8 * (1 - 0.40 * duck[i]);
        out[2 * i] = say[i] + tune.l[i] * music_gain + fx.l[i] * fx_gain;
        out[2 * i + 1] = say[i] + tune.r[i] * music_gain + fx.r[i] * fx_gain;
    }
    return out;
}

/// 声の大きさを 0〜1 でなめらかに追う
fn follow(a: std.mem.Allocator, voice: []const f32) []f32 {
    const y = a.alloc(f32, voice.len) catch @panic("メモリ不足");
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

fn reversed(y: []f32) []f32 {
    std.mem.reverse(f32, y);
    return y;
}

fn num(i: usize) f64 {
    return @floatFromInt(i);
}
