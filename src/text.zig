// 題字、段の札、字幕（ASS 形式）
const std = @import("std");
const sys = @import("sys.zig");
const f = @import("film.zig");
const cue = f.cue;

// ショートの画面では右端にボタン、下に説明文が重なる。字幕はそこを避けた位置に置く。
const caption_x = 470;
const caption_y = 1452;
const yellow = "&H0036D6FF";
const white = "&H00FFFFFF";

const header =
    \\[Script Info]
    \\ScriptType: v4.00+
    \\PlayResX: 1080
    \\PlayResY: 1920
    \\WrapStyle: 2
    \\ScaledBorderAndShadow: yes
    \\
    \\[V4+ Styles]
    \\Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
    \\
;

fn style(c: sys.Ctx, name: []const u8, px: u32, color: []const u8, outline: u32) []const u8 {
    return c.fmt("Style: {s},BIZ UDGothic,{d},{s},{s},&H00101018,&H78000000,-1,0,0,0,100,100,0,0,1,{d},3,5,0,0,0,1\n", .{ name, px, color, white, outline });
}

pub fn build(c: sys.Ctx) ![]const u8 {
    const lines = f.film.lines;
    var o: std.ArrayList(u8) = .empty;
    try o.appendSlice(c.a, header);
    for ([_][]const u8{
        style(c, "Title", 84, white, 11),
        style(c, "Accent", 84, yellow, 11),
        style(c, "Caption", 68, white, 9),
        style(c, "Hot", 68, yellow, 9),
        style(c, "Dimension", 124, yellow, 13),
        style(c, "Badge", 52, white, 8),
    }) |s| try o.appendSlice(c.a, s);
    try o.appendSlice(c.a, "\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n");

    const first = cue(1, 0);
    for (f.film.hook, [_][]const u8{ "Title", "Accent" }, [_]u32{ 262, 404 }) |s, st, y| {
        try event(c, &o, 3, 0, first, st, c.fmt("\\pos(540,{d})\\fs{d}\\fad(0,140)", .{ y, size(s, 84, 930) }), s);
    }
    for (lines, 0..) |l, i| {
        const end = if (i + 1 < lines.len) lines[i + 1].at else f.film.seconds;
        const pop = if (i == 0) "" else "\\fscx108\\fscy108\\t(0,110,\\fscx100\\fscy100)";
        const tag = c.fmt("\\pos({d},{d})\\fs{d}{s}", .{ caption_x, caption_y, size(l.text, 68, 790), pop });
        try event(c, &o, 4, if (i == 0) 0 else l.at, end, if (l.hot) "Hot" else "Caption", tag, l.text);
    }

    const Tier = struct { n: []const u8, open: f64, reveal: ?f64, end: f64 };
    for ([_]Tier{
        .{ .n = "一", .open = first, .reveal = cue(1, 1), .end = cue(2, 0) },
        .{ .n = "二", .open = cue(2, 0), .reveal = cue(2, 1), .end = cue(3, 0) },
        .{ .n = "三", .open = cue(3, 0), .reveal = cue(3, 1), .end = cue(4, 0) },
        .{ .n = "四", .open = cue(4, 0), .reveal = cue(4, 1), .end = cue(5, 0) },
        .{ .n = "五", .open = cue(6, 0), .reveal = null, .end = cue(7, 1) },
    }) |t| {
        const badge = "\\pos(215,240)\\fad(80,0)";
        try event(c, &o, 2, t.open, t.reveal orelse t.end, "Badge", badge, c.fmt("{s}段目", .{t.n}));
        const at = t.reveal orelse continue;
        const big = "\\pos(470,330)\\fscx40\\fscy40\\t(0,90,\\fscx116\\fscy116)\\t(90,160,\\fscx100\\fscy100)\\fad(0,120)";
        try event(c, &o, 5, at, @min(t.end, at + 0.8), "Dimension", big, c.fmt("{s}次元", .{t.n}));
        if (t.end > at + 0.85) try event(c, &o, 2, at + 0.8, t.end, "Badge", badge, c.fmt("{s}次元", .{t.n}));
    }
    return o.items;
}

fn event(c: sys.Ctx, o: *std.ArrayList(u8), layer: u8, from: f64, to: f64, st: []const u8, tag: []const u8, s: []const u8) !void {
    try o.print(c.a, "Dialogue: {d},{s},{s},{s},,0,0,0,,{{{s}}}{s}\n", .{ layer, stamp(c, from), stamp(c, to), st, tag, s });
}

fn stamp(c: sys.Ctx, t: f64) []const u8 {
    const cs: u32 = @intFromFloat(@round(t * 100));
    return c.fmt("0:{d:0>2}:{d:0>2}.{d:0>2}", .{ cs / 6000, cs / 100 % 60, cs % 100 });
}

/// width に収まる文字の大きさ。半角はだいたい半分の幅。
fn size(s: []const u8, max: f64, width: f64) u32 {
    var em: f64 = 0;
    var it = (std.unicode.Utf8View.init(s) catch return 40).iterator();
    while (it.nextCodepoint()) |ch| em += if (ch < 128) 0.5 else 1;
    return @intFromFloat(@min(max, width / em));
}

test "size" {
    try std.testing.expectEqual(@as(u32, 68), size("食べます", 68, 790));
    try std.testing.expectEqual(@as(u32, 79), size("おめでとうございます", 90, 790));
}
