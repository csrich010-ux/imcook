// 録った声を、行を切らずに絵へ載せる。
// 早さは全部の行で同じ。行の頭だけを絵に合わせ、字幕のほうを声に合わせる。
const std = @import("std");
const Film = @import("film.zig").Film;
const rate = @import("synth.zig").rate;

const hop = rate / 100; // 10 ms

pub const Take = struct { from: usize, to: usize, at: usize, speed: f64 };
pub const Plan = struct {
    takes: []Take, // 1 行に 1 つ
    times: []f64, // 1 文に 1 つ。字幕を出す時刻
};

pub fn plan(a: std.mem.Allocator, film: Film, pcm: []const f32) !Plan {
    const env = try envelope(a, pcm);
    var top: f32 = 0;
    for (env) |v| top = @max(top, v);
    const quiet = top * 0.0355; // -29 dB

    const lines = film.lines;
    const rows: usize = @as(usize, lines[lines.len - 1].row) + 1;
    const p: Plan = .{ .takes = try a.alloc(Take, rows), .times = try a.alloc(f64, lines.len) };
    var end: f64 = 0;
    var k: usize = 0;
    var edge: usize = 0;
    for (p.takes, 0..) |*take, r| {
        var n = k;
        while (n < lines.len and lines[n].row == r) n += 1;
        const last = n == lines.len;
        const next = if (last) env.len else quietest(env, lines[n].rec.?);

        var i = edge;
        while (i < next and env[i] <= quiet) i += 1;
        var j = next;
        while (j > i and env[j - 1] <= quiet) j -= 1;
        if (i == j) return error.LineIsSilent;
        const x = sec(i);
        const y = sec(j);
        const from = @max(sec(edge), x - 0.04);
        const to = @min(sec(next), y + 0.08);

        const start = @max(lines[k].at, end + 0.04);
        const room = (if (last) film.seconds - 0.25 else lines[n].at + 0.10) - start;
        const speed = @max(film.tempo, (y - x) / room);
        take.* = .{ .from = sample(from), .to = @min(pcm.len, sample(to)), .at = sample(@max(0, start - (x - from) / speed)), .speed = speed };
        for (lines[k..n], p.times[k..n]) |l, *t| t.* = @round((start + @max(0, l.rec.? - x) / speed) * 100) / 100;

        end = start + (y - x) / speed;
        edge = next;
        k = n;
    }
    return p;
}

pub fn lay(a: std.mem.Allocator, film: Film, pcm: []const f32, takes: []const Take) ![]f32 {
    const out = try a.alloc(f32, @intFromFloat(film.seconds * rate));
    @memset(out, 0);
    for (takes) |t| {
        const cut = try a.dupe(f32, pcm[t.from..t.to]);
        const fade = @min(rate / 125, cut.len / 2);
        for (0..fade) |i| {
            const g = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(fade));
            cut[i] *= g;
            cut[cut.len - 1 - i] *= g;
        }
        const w = try faster(a, cut, t.speed);
        const n = @min(w.len, out.len -| t.at);
        for (w[0..n], out[@min(t.at, out.len)..][0..n]) |v, *o| o.* += v;
    }
    return out;
}

/// 高さを変えずに早さだけ変える（WSOLA）。
/// 半分ずつ重ねて継ぐとき、前の続きにいちばん似ているところを探して継ぐ。
pub fn faster(a: std.mem.Allocator, y: []const f32, speed: f64) ![]f32 {
    const size = 2048;
    const half = size / 2;
    const reach = 480; // 前後 10 ms まで探す
    if (@abs(speed - 1) < 0.001 or y.len < 2 * size) return a.dupe(f32, y);

    const pad = try a.alloc(f32, y.len + 2 * size);
    @memset(pad, 0);
    @memcpy(pad[0..y.len], y);
    const out = try a.alloc(f32, @as(usize, @intFromFloat(@as(f64, @floatFromInt(y.len)) / speed)) + size);
    @memset(out, 0);

    var from: usize = 0;
    var k: usize = 0;
    while (true) : (k += 1) {
        const to = k * half;
        const want: usize = @intFromFloat(@as(f64, @floatFromInt(to)) * speed);
        if (to + size > out.len or want >= y.len) break;
        if (k == 0) {
            for (pad[0..half], out[0..half]) |v, *o| o.* += v; // 頭は重ねる相手がいない
        } else {
            const ideal = pad[@min(from + half, y.len)..][0..half];
            const lo = want -| reach;
            const hi = @min(want + reach, y.len);
            var at = search(pad, ideal, lo, hi, 4);
            at = search(pad, ideal, @max(lo, at -| 4), @min(hi, at + 4), 1);
            for (ideal, pad[at..][0..half], out[to..][0..half], 0..) |p, q, *o, i| {
                const w: f32 = @floatCast(0.5 - 0.5 * @cos(std.math.pi * (@as(f64, @floatFromInt(i)) + 0.5) / half));
                o.* = p * (1 - w) + q * w;
            }
            from = at;
        }
    }
    const n: usize = @intFromFloat(@as(f64, @floatFromInt(y.len)) / speed);
    return out[0..n];
}

fn search(pad: []const f32, ideal: []const f32, lo: usize, hi: usize, step: usize) usize {
    var best = lo;
    var top: f32 = -std.math.inf(f32);
    var at = lo;
    while (at <= hi) : (at += step) {
        const w = pad[at..][0..ideal.len];
        var dot: f32 = 0;
        var power: f32 = 1e-9;
        var i: usize = 0;
        while (i < w.len) : (i += step) {
            dot += w[i] * ideal[i];
            power += w[i] * w[i];
        }
        const s = dot / @sqrt(power);
        if (s > top) {
            top = s;
            best = at;
        }
    }
    return best;
}

fn sec(i: usize) f64 {
    return @as(f64, @floatFromInt(i)) / 100;
}

fn sample(t: f64) usize {
    return @intFromFloat(@round(t * rate));
}

/// t 秒のそばで、いちばん静かなところ
fn quietest(env: []const f32, t: f64) usize {
    const mid: usize = @intFromFloat(@round(t * 100));
    var best = @min(mid -| 16, env.len - 1);
    for (best..@min(env.len, best + 17)) |i| if (env[i] < env[best]) {
        best = i;
    };
    return best;
}

fn envelope(a: std.mem.Allocator, pcm: []const f32) ![]f32 {
    const raw = try a.alloc(f32, pcm.len / hop + 2);
    raw[0] = 0;
    raw[raw.len - 1] = 0;
    for (raw[1 .. raw.len - 1], 0..) |*v, i| {
        var sum: f32 = 0;
        for (pcm[i * hop ..][0..hop]) |x| sum += x * x;
        v.* = @sqrt(sum / hop);
    }
    const y = try a.alloc(f32, raw.len - 2);
    for (y, 0..) |*v, i| v.* = (raw[i] + raw[i + 1] + raw[i + 2]) / 3;
    return y;
}

test "faster は長さだけ変えて、高さは変えない" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var y: [rate]f32 = undefined;
    for (&y, 0..) |*v, i| v.* = @floatCast(@sin(std.math.tau * 220 * @as(f64, @floatFromInt(i)) / rate));
    const w = try faster(arena.allocator(), &y, 1.25);
    try std.testing.expectEqual(@as(usize, rate * 4 / 5), w.len);
    var crossings: f64 = 0;
    const body = w[4800..33600]; // 0.6 秒
    for (body[1..], body[0 .. body.len - 1]) |q, p| {
        if (p < 0 and q >= 0) crossings += 1;
        try std.testing.expect(@abs(q - p) < 0.05); // 継ぎ目で飛ばない
    }
    try std.testing.expectApproxEqAbs(@as(f64, 220 * 0.6), crossings, 1.5);
}
