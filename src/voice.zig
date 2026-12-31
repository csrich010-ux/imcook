// 通しで録った声を、もう決まっているカットに合わせて並べ直す。
// 無音のところで行に割り、行の中は読みがなの拍数で割る。早さは必要なぶんしか変えない。
const std = @import("std");
const sys = @import("sys.zig");
const film = @import("episode").film;
const Line = @import("imcook").Film.Line;
const rate = @import("imcook").synth.rate;
const say = sys.say;

const hop = rate / 100; // 10 ms
const base_tempo = 1.14;
const Gap = struct {
    from: usize,
    to: usize,

    fn size(g: Gap) usize {
        return g.to - g.from;
    }
    fn longer(_: void, a: Gap, b: Gap) bool {
        return a.size() > b.size();
    }
    fn earlier(_: void, a: Gap, b: Gap) bool {
        return a.from < b.from;
    }
};

pub fn fit(c: sys.Ctx, path: []const u8) ![]f32 {
    const pcm = try decode(c, path, 1);
    const env = try envelope(c.a, pcm);
    var top: f32 = 0;
    for (env) |v| top = @max(top, v);
    const quiet = top * 0.0355; // -29 dB

    var first: usize = 0;
    while (env[first] <= quiet) first += 1;
    var last = env.len;
    while (env[last - 1] <= quiet) last -= 1;

    const gaps = try silences(c.a, env[0..last], first, quiet);
    const lines = film.lines;
    const rows: usize = lines[lines.len - 1].row + 1;
    if (gaps.len < rows - 1) return error.NotEnoughPauses;
    const by_size = try c.a.dupe(Gap, gaps);
    std.mem.sort(Gap, by_size, {}, Gap.longer);
    const between = by_size[0 .. rows - 1];
    // 行の切れ目と行の中の息つぎが同じくらいだと、どこで割るか決められない
    if (by_size.len >= rows and between[rows - 2].size() * 10 <= by_size[rows - 1].size() * 12) {
        say("行の間をもう少し空けて録ってください", .{});
        return error.RowsNotSeparated;
    }
    std.mem.sort(Gap, between, {}, Gap.earlier);

    const out = try c.a.alloc(f32, @intFromFloat(film.seconds * rate));
    @memset(out, 0);
    var k: usize = 0;
    for (0..rows) |r| {
        const from = if (r == 0) first else between[r - 1].to;
        const to = if (r == rows - 1) last else between[r].from;
        var n = k;
        while (n < lines.len and lines[n].row == r) n += 1;
        const cuts = try split(c.a, env, gaps, from, to, lines[k..n]);
        for (lines[k..n], 0..) |line, j| {
            const a = if (j == 0) from else cuts[j - 1].to;
            const b = if (j == cuts.len) to else cuts[j].from;
            // 息つぎで切れたところは、頭の子音と語尾の余韻を少し残す
            const lead: f64 = if (j == 0 or cuts[j - 1].size() > 0) 0.03 else 0;
            const tail: f64 = if (j == cuts.len or cuts[j].size() > 0) 0.05 else 0;
            const s0: usize = @intFromFloat(@max(0, seconds(a) - lead) * rate);
            const s1: usize = @min(pcm.len, @as(usize, @intFromFloat((seconds(b) + tail) * rate)));
            const next = if (k + j + 1 < lines.len) lines[k + j + 1].at else film.seconds;
            const need = @as(f64, @floatFromInt(s1 - s0)) / rate / (next - line.at - 0.03);
            const speed = @max(base_tempo, need);
            if (speed > 1.4) say("早口になります（{d:.2} 倍）: {s}", .{ speed, line.text });
            place(out, try tempo(c, pcm[s0..s1], speed), line.at - lead / speed);
        }
        k = n;
    }
    return out;
}

fn seconds(i: usize) f64 {
    return @as(f64, @floatFromInt(i)) / 100;
}

fn place(out: []f32, seg: []f32, at: f64) void {
    const from: usize = @intFromFloat(@max(0, at) * rate);
    const n = @min(seg.len, out.len - from);
    const fade = @min(rate / 125, n / 2);
    for (seg[0..n], out[from..][0..n], 0..) |v, *o, i| {
        const edge = @min(i, n - 1 - i);
        o.* += if (edge < fade) v * @as(f32, @floatFromInt(edge)) / @as(f32, @floatFromInt(fade)) else v;
    }
}

fn envelope(a: std.mem.Allocator, pcm: []const f32) ![]f32 {
    const raw = try a.alloc(f32, pcm.len / hop);
    for (raw, 0..) |*v, i| {
        var sum: f32 = 0;
        for (pcm[i * hop ..][0..hop]) |x| sum += x * x;
        v.* = @sqrt(sum / hop);
    }
    const y = try a.alloc(f32, raw.len);
    for (y, 0..) |*v, i| v.* = (raw[i -| 1] + raw[i] + raw[@min(raw.len - 1, i + 1)]) / 3;
    return y;
}

fn silences(a: std.mem.Allocator, env: []const f32, first: usize, quiet: f32) ![]Gap {
    var list: std.ArrayList(Gap) = .empty;
    var start: ?usize = null;
    for (env[first..], first..) |v, i| {
        if (v <= quiet) {
            if (start == null) start = i;
        } else if (start) |s| {
            if (i - s >= 5) try list.append(a, .{ .from = s, .to = i });
            start = null;
        }
    }
    return list.items;
}

/// 1 行を文の数に割る。近くに息つぎがあればそこで、無ければいちばん静かなところで。
fn split(a: std.mem.Allocator, env: []const f32, gaps: []const Gap, from: usize, to: usize, lines: []const Line) ![]Gap {
    const cuts = try a.alloc(Gap, lines.len - 1);
    var total: f64 = 0;
    for (lines) |l| total += mora(l.kana);
    var sum: f64 = 0;
    const width: f64 = @floatFromInt(to - from);
    for (cuts, 0..) |*cut, i| {
        sum += mora(lines[i].kana);
        const guess = @as(f64, @floatFromInt(from)) + width * sum / total;
        var best: ?Gap = null;
        var score = std.math.inf(f64);
        for (gaps) |g| {
            if (g.from <= from or g.to >= to) continue;
            const off = @abs(@as(f64, @floatFromInt(g.from + g.to)) / 2 - guess);
            const s = off - 0.8 * @as(f64, @floatFromInt(g.size()));
            if (off < 0.16 * width + 12 and s < score) {
                best = g;
                score = s;
            }
        }
        cut.* = best orelse blk: {
            const mid: usize = @intFromFloat(guess);
            var m = mid -| 14;
            for (mid -| 14..@min(env.len, mid + 15)) |j| if (env[j] < env[m]) {
                m = j;
            };
            break :blk .{ .from = m, .to = m };
        };
    }
    return cuts;
}

/// 拍数。小さい「ゃゅょ」などは前の字とまとめて 1 拍。
fn mora(kana: []const u8) f64 {
    var n: f64 = 0;
    var it = (std.unicode.Utf8View.init(kana) catch return 1).iterator();
    while (it.nextCodepointSlice()) |ch| {
        if (std.mem.indexOf(u8, "ゃゅょぁぃぅぇぉ、。 ", ch) == null) n += 1;
    }
    return @max(1, n);
}

pub fn decode(c: sys.Ctx, path: []const u8, channels: u8) ![]f32 {
    if (std.mem.endsWith(u8, path, ".f32")) return floats(c, path);
    return convert(c, &.{ "-i", path }, &.{ "-ac", c.fmt("{d}", .{channels}) });
}

/// 高さを変えずに早さだけ変える
fn tempo(c: sys.Ctx, pcm: []const f32, speed: f64) ![]f32 {
    try c.write("out/tmp-in.f32", std.mem.sliceAsBytes(pcm));
    return convert(c, &.{ "-f", "f32le", "-ar", "48000", "-ac", "1", "-i", "out/tmp-in.f32" }, &.{ "-af", c.fmt("atempo={d:.4}", .{speed}) });
}

fn convert(c: sys.Ctx, input: []const []const u8, extra: []const []const u8) ![]f32 {
    const tmp = "out/tmp.f32";
    const argv = try std.mem.concat(c.a, []const u8, &.{ &.{ "ffmpeg", "-v", "error", "-y" }, input, extra, &.{ "-ar", "48000", "-f", "f32le", tmp } });
    try c.run(argv);
    return floats(c, tmp);
}

fn floats(c: sys.Ctx, path: []const u8) ![]f32 {
    const bytes = try c.read(path);
    const y = try c.a.alloc(f32, bytes.len / 4);
    @memcpy(std.mem.sliceAsBytes(y), bytes[0 .. y.len * 4]);
    return y;
}

test "mora" {
    try std.testing.expectEqual(@as(f64, 4), mora("しょうがつ"));
    try std.testing.expectEqual(@as(f64, 6), mora("いちだんめは"));
}
