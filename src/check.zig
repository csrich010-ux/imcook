// できたものを数字で確かめる
const std = @import("std");
const sys = @import("sys.zig");
const imcook = @import("imcook");
const film = @import("episode").film;
const Mixer = imcook.Mixer;
const say = sys.say;

pub fn sound(c: sys.Ctx, y: []const f32, mix: Mixer.Mix, phrases: []const Mixer.Phrase) !void {
    say("音量 {d:.1} LUFS、山 {d:.1} dBTP", .{ try imcook.loudness.integrated(c.a, y), 20 * @log10(imcook.loudness.truePeak(y)) });
    var worst: f64 = std.math.inf(f64);
    var at: usize = 0;
    for (phrases, 0..) |p, i| {
        const d = Mixer.clarity(mix, p);
        if (d < 5) say("声が埋もれています（{d:.1} dB）: {s}", .{ d, film.lines[i].text });
        if (d < worst) {
            worst = d;
            at = i;
        }
    }
    say("声とほかの音の差は、いちばん小さいところで {d:.1} dB: {s}", .{ worst, film.lines[at].text });
}

const w = 54;
const h = 96;

/// 仕上がった mp4 を小さく読み直して、コマの数、真っ黒、止まった絵を探す
pub fn picture(c: sys.Ctx, path: []const u8, quick: bool) !void {
    const tmp = "out/tmp.gray";
    try c.run(&.{ "ffmpeg", "-v", "error", "-y", "-i", path, "-vf", std.fmt.comptimePrint("scale={d}:{d}:flags=area,format=gray", .{ w, h }), "-f", "rawvideo", tmp });
    const r = inspect(try c.read(tmp));
    const total = comptime film.frames();
    // 下見は 4 コマに 1 枚なので、終わりが少し欠けることがある
    const whole = r.frames == total or (quick and r.frames < total and r.frames + 4 > total);
    if (!whole) say("コマの数が違います: {d}（{d} のはず）", .{ r.frames, total });
    if (r.black) |n| say("真っ黒なコマがあります: {d}", .{n});
    if (r.still) |n| say("半秒以上止まっています: {d} コマ目から", .{n});
    if (whole and r.black == null and r.still == null) say("絵は {d} コマ、黒も止まりもありません", .{r.frames});
}

const Report = struct { frames: usize, black: ?usize = null, still: ?usize = null };

fn inspect(all: []const u8) Report {
    // 題字と字幕は動かないので、絵のところだけを見る
    const top: usize = if (film.layout == .channel) h * imcook.channel.window_y / 1920 + 6 else 0;
    const bottom: usize = if (film.layout == .channel) h * 1400 / 1920 else h;
    var r: Report = .{ .frames = all.len / (w * h) };
    var same: usize = 0;
    for (0..r.frames) |n| {
        const f = all[n * w * h ..][top * w .. bottom * w];
        var sum: usize = 0;
        for (f) |v| sum += v;
        if (sum < f.len * 18 and r.black == null) r.black = n + 1;
        if (n == 0) continue;
        const g = all[(n - 1) * w * h ..][top * w .. bottom * w];
        var diff: usize = 0;
        for (f, g) |p, q| diff += if (p > q) p - q else q - p;
        same = if (diff * 20 < f.len) same + 1 else 0; // 平均 0.05 段より小さい
        if (same == 12 and r.still == null) r.still = n - 10;
    }
    return r;
}

test "inspect は黒と止まりを見つける" {
    const a = std.testing.allocator;
    const y = try a.alloc(u8, 40 * w * h);
    defer a.free(y);
    for (0..40) |n| @memset(y[n * w * h ..][0 .. w * h], @intCast(100 + 5 * (n % 3)));
    try std.testing.expectEqual(Report{ .frames = 40 }, inspect(y));
    @memset(y[7 * w * h ..][0 .. w * h], 16);
    for (20..36) |n| @memset(y[n * w * h ..][0 .. w * h], 90);
    try std.testing.expectEqual(Report{ .frames = 40, .black = 8, .still = 22 }, inspect(y));
}
