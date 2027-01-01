// コマ + 音 + 字幕 → mp4
const std = @import("std");
const sys = @import("sys.zig");
const imcook = @import("imcook");
const film = @import("episode").film;
const episode = @import("episode");
const name = @import("options").episode;
const fps = imcook.Film.fps;
const rate = imcook.synth.rate;
const Mixer = imcook.Mixer;
const render = @import("render.zig");
const voice = @import("voice.zig");
const text = @import("text.zig");
const check = @import("check.zig");
const say = sys.say;

const home = "episodes/" ++ name;
const master = "acompressor=threshold=-16dB:ratio=2.2:attack=8:release=110:makeup=2,loudnorm=I=-14:TP=-2:LRA=9,alimiter=limit=0.80:level=disabled";

/// mp3 か wav。.f32（48 kHz の生の波形）なら FFmpeg が無くても読める。
fn find(c: sys.Ctx, comptime file: []const u8) ?[]const u8 {
    inline for (.{ ".f32", ".mp3", ".wav" }) |ext| {
        const p = home ++ "/" ++ file ++ ext;
        if (c.exists(p)) return p;
    }
    return null;
}

/// 音と字幕を out/ に書く。返すのは、仕上げを FFmpeg に任せるかどうか。
pub fn sound(c: sys.Ctx) !bool {
    const start = c.seconds();
    try c.mkdir("out");
    var mixer: Mixer = .init(c.a, film.seconds);
    if (find(c, "music")) |p| {
        const y = try voice.decode(c, p, 2);
        const n = y.len / 2;
        const tr: imcook.Bus = .{ .l = try c.a.alloc(f32, n), .r = try c.a.alloc(f32, n) };
        for (tr.l, tr.r, 0..) |*l, *r, i| {
            l.* = y[2 * i];
            r.* = y[2 * i + 1];
        }
        tr.level(-23);
        mixer.track = tr;
    } else if (film.music.len > 0) say("music.mp3 が無いので、episode.zig の譜面だけで作ります", .{});

    const recorded = find(c, "voice");
    if (recorded == null) say("voice.mp3 が無いので、声なしで作ります", .{});
    episode.score(&mixer);

    const by_ear = film.lines[0].rec != null;
    const times = try c.a.alloc(f64, film.lines.len);
    for (times, film.lines) |*t, l| t.* = l.at;
    if (by_ear and recorded != null) {
        const pcm = try voice.decode(c, recorded.?, 1);
        const plan = try imcook.flow.plan(c.a, film, pcm);
        @memcpy(times, plan.times);
        for (plan.takes, 0..) |t, i| if (t.speed > 1.25) say("早口になります（{d:.2} 倍）: {d} 行目", .{ t.speed, i });
        const spoken = try imcook.flow.lay(c.a, film, pcm, plan.takes);
        const phrases = try c.a.alloc(Mixer.Phrase, times.len);
        for (phrases, film.lines, 0..) |*p, l, i| p.* = .{
            .from = @max(0, times[i] - 0.03),
            .to = if (i + 1 < times.len) times[i + 1] - 0.03 else film.seconds,
            .deep = l.deep,
        };
        const mix = mixer.blend(spoken, phrases);
        const done = try imcook.loudness.master(c.a, mix.all, -14, 0.78);
        try c.write("out/mix.f32", std.mem.sliceAsBytes(done));
        try c.write("out/mix.wav", try wav(c, done));
        try check.sound(c, done, mix, phrases);
    } else {
        const spoken: ?[]const f32 = if (recorded) |p| try voice.fit(c, p) else null;
        try c.write("out/mix.f32", std.mem.sliceAsBytes(mixer.finish(spoken)));
    }
    try c.write("out/captions.ass", if (film.layout == .channel) try imcook.channel.build(c.a, film, times) else try text.build(c));
    say("音と字幕ができました（{d:.1} 秒）", .{c.seconds() - start});
    return !(by_ear and recorded != null);
}

pub fn run(c: sys.Ctx, quick: bool) !void {
    const start = c.seconds();
    const raw = try sound(c);
    const out = if (quick) "out/" ++ name ++ "-quick.mp4" else "out/" ++ name ++ ".mp4";
    const dir = render.folder(quick);
    const step = c.fmt("{d}", .{if (quick) fps / render.quick_step else fps});
    const seconds = c.fmt("{d}", .{film.seconds});
    // 夜明けの空に縞が出ないよう、本番だけごく薄い粒子を足す
    const grain = if (quick) "" else "noise=alls=3:allf=t,";
    const frame = switch (film.layout) {
        .full => c.fmt("scale=1080:1920:flags=lanczos,{s}", .{grain}),
        .channel => c.fmt("scale=1080:{d}:flags=lanczos,{s}pad=1080:1920:0:{d}:black,", .{ imcook.channel.window_h, grain, imcook.channel.window_y }),
    };
    const picture = c.fmt("{s}ass=out/captions.ass:fontsdir=fonts,format=yuv420p", .{frame});
    try c.run(&.{
        "ffmpeg",      "-v",                         "error",            "-y",
        "-framerate",  step,                         "-pattern_type",    "glob",
        "-i",          c.fmt("{s}/*.png", .{dir}),   "-f",               "f32le",
        "-ar",         "48000",                      "-ac",              "2",
        "-i",          "out/mix.f32",                "-vf",              picture,
        "-af",         if (raw) master else "anull", "-t",               seconds,
        "-r",          "24",                         "-c:v",             "libx264",
        "-crf",        if (quick) "22" else "15",    "-preset",          if (quick) "veryfast" else "slow",
        "-colorspace", "bt709",                      "-color_primaries", "bt709",
        "-color_trc",  "bt709",                      "-c:a",             "aac",
        "-b:a",        "256k",                       "-ar",              "48000",
        "-movflags",   "+faststart",                 out,
    });
    try check.picture(c, out, quick);
    say("{s}（{d:.0} 秒）", .{ out, c.seconds() - start });
}

fn wav(c: sys.Ctx, y: []const f32) ![]const u8 {
    const size: u32 = @intCast(y.len * 2);
    const out = try c.a.alloc(u8, 44 + size);
    @memcpy(out[0..4], "RIFF");
    std.mem.writeInt(u32, out[4..8], 36 + size, .little);
    @memcpy(out[8..16], "WAVEfmt ");
    std.mem.writeInt(u32, out[16..20], 16, .little);
    std.mem.writeInt(u16, out[20..22], 1, .little);
    std.mem.writeInt(u16, out[22..24], 2, .little);
    std.mem.writeInt(u32, out[24..28], rate, .little);
    std.mem.writeInt(u32, out[28..32], rate * 4, .little);
    std.mem.writeInt(u16, out[32..34], 4, .little);
    std.mem.writeInt(u16, out[34..36], 16, .little);
    @memcpy(out[36..40], "data");
    std.mem.writeInt(u32, out[40..44], size, .little);
    for (y, 0..) |v, i| std.mem.writeInt(i16, out[44 + 2 * i ..][0..2], @intFromFloat(@round(std.math.clamp(v, -1, 1) * 32767)), .little);
    return out;
}
