const std = @import("std");
const sys = @import("sys.zig");
const setup = @import("setup.zig");
const render = @import("render.zig");
const name = @import("options").episode;
const movie = @import("movie.zig");
const say = sys.say;

const usage =
    \\使い方: ./start.sh <話> <コマンド> [オプション]
    \\
    \\  setup     Blender と必要なライブラリを入れる
    \\  render    コマを描く（途中で止めても続きから）
    \\  sound     音と字幕だけ作る（out/mix.wav と out/captions.ass）
    \\  film      音と字幕を付けて mp4 にする
    \\  all       setup、render、film を順番に
    \\
    \\  --quick     下見用。小さく粗く、4 コマに 1 枚だけ描く
    \\  --procs N   Blender を同時にいくつ動かすか（省略時は VRAM で決める）
    \\  --samples N 1 コマの粗さ。減らすと、そのぶん速い（省略時はシーンの設定）
    \\  --scene S   そのシーンだけ描く（scenes/ のファイル名）
    \\
;

pub fn main(init: std.process.Init) !void {
    const c: sys.Ctx = .{ .io = init.io, .a = init.arena.allocator(), .env = init.environ_map };
    const args = try init.minimal.args.toSlice(c.a);
    if (args.len < 2) return say("{s}", .{usage});
    comptime @import("episode").film.check();
    say("話: {s}", .{name});

    var opt: render.Options = .{};
    var i: usize = 2;
    while (i < args.len) : (i += 1) {
        const value: ?[]const u8 = if (i + 1 < args.len) args[i + 1] else null;
        if (std.mem.eql(u8, args[i], "--quick")) {
            opt.quick = true;
        } else if (std.mem.eql(u8, args[i], "--procs")) {
            opt.procs = std.fmt.parseInt(usize, value orelse "", 10) catch return say("--procs には数を付けてください", .{});
            i += 1;
        } else if (std.mem.eql(u8, args[i], "--samples")) {
            opt.samples = std.fmt.parseInt(usize, value orelse "", 10) catch return say("--samples には数を付けてください", .{});
            i += 1;
        } else if (std.mem.eql(u8, args[i], "--scene")) {
            opt.scene = value orelse return say("--scene にはシーン名を付けてください", .{});
            i += 1;
        } else return say("知らないオプションです: {s}\n\n{s}", .{ args[i], usage });
    }

    const Command = enum { setup, render, sound, film, all };
    const cmd = std.meta.stringToEnum(Command, args[1]) orelse return say("知らないコマンドです: {s}\n\n{s}", .{ args[1], usage });
    if (cmd == .setup or cmd == .all) try setup.run(c);
    if (cmd == .render or cmd == .all) try render.run(c, opt);
    if (cmd == .sound) _ = try movie.sound(c);
    if (cmd == .film or cmd == .all) try movie.run(c, opt.quick);
}

test {
    _ = @import("render.zig");
    _ = @import("voice.zig");
    _ = @import("text.zig");
    _ = @import("check.zig");
}
