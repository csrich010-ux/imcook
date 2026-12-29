// コマ + 音 + 字幕 → mp4
const std = @import("std");
const sys = @import("sys.zig");
const imcook = @import("imcook");
const episode = @import("episode");
const name = @import("options").episode;
const fps = imcook.Film.fps;
const render = @import("render.zig");
const voice = @import("voice.zig");
const text = @import("text.zig");
const say = sys.say;

const master = "acompressor=threshold=-16dB:ratio=2.2:attack=8:release=110:makeup=2,loudnorm=I=-14:TP=-2:LRA=9,alimiter=limit=0.80:level=disabled";

pub fn run(c: sys.Ctx, quick: bool) !void {
    const start = c.seconds();
    try c.mkdir("out");
    const spoken: ?[]const f32 = for ([_][]const u8{ "episodes/" ++ name ++ "/voice.mp3", "episodes/" ++ name ++ "/voice.wav" }) |p| {
        if (c.exists(p)) break try voice.fit(c, p);
    } else null;
    if (spoken == null) say("voice.mp3 が無いので、声なしで作ります", .{});

    var mixer: imcook.Mixer = .init(c.a, episode.film.seconds);
    episode.score(&mixer);
    try c.write("out/mix.f32", std.mem.sliceAsBytes(mixer.finish(spoken)));
    try c.write("out/captions.ass", try text.build(c));
    say("音と字幕ができました（{d:.1} 秒）", .{c.seconds() - start});

    const out = if (quick) "out/" ++ name ++ "-quick.mp4" else "out/" ++ name ++ ".mp4";
    const dir = render.folder(quick);
    const rate = c.fmt("{d}", .{if (quick) fps / render.quick_step else fps});
    const seconds = c.fmt("{d}", .{episode.film.seconds});
    // 夜明けの空に縞が出ないよう、本番だけごく薄い粒子を足す
    const grain = if (quick) "" else "noise=alls=3:allf=t,";
    const picture = c.fmt("scale=1080:1920:flags=lanczos,{s}ass=out/captions.ass:fontsdir=fonts,format=yuv420p", .{grain});
    try c.run(&.{
        "ffmpeg",       "-v",        "error",                    "-y",
        "-framerate",   rate,        "-pattern_type",            "glob",
        "-i",           c.fmt("{s}/*.png", .{dir}),              "-f",
        "f32le",        "-ar",       "48000",                    "-ac",
        "2",            "-i",        "out/mix.f32",              "-vf",
        picture,        "-af",       master,                     "-t",
        seconds,        "-r",        "24",                       "-c:v",
        "libx264",      "-crf",      if (quick) "22" else "15",  "-preset",
        if (quick) "veryfast" else "slow",                       "-colorspace",
        "bt709",        "-color_primaries", "bt709",             "-color_trc",
        "bt709",        "-c:a",      "aac",                      "-b:a",
        "256k",         "-ar",       "48000",                    "-movflags",
        "+faststart",   out,
    });
    say("{s}（{d:.0} 秒）", .{ out, c.seconds() - start });
}
