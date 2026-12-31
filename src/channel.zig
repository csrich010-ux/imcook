// チャンネルの画面。上に題字の黒い帯、まん中に 1080x1200 の絵、下は黒。
const std = @import("std");
const Film = @import("film.zig").Film;

pub const window_y = 400;
pub const window_h = 1200;

const yellow = "&H0024E4FF";
const white = "&H00FFFFFF";
const x = 470; // 右のボタンを避けて、少し左に寄せる

const header =
    \\[Script Info]
    \\ScriptType: v4.00+
    \\PlayResX: 1080
    \\PlayResY: 1920
    \\WrapStyle: 2
    \\ScaledBorderAndShadow: yes
    \\[V4+ Styles]
    \\Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
    \\
;

/// times は文ごとに字幕を出す時刻（声に合わせたもの）
pub fn build(a: std.mem.Allocator, film: Film, times: []const f64) ![]const u8 {
    var o: std.ArrayList(u8) = .empty;
    try o.appendSlice(a, header);
    const k = scale(film.font);
    const Style = struct { name: []const u8, px: f64, color: []const u8, edge: u32, shadow: u32 = 0 };
    for ([_]Style{
        .{ .name = "Title", .px = 124, .color = white, .edge = 0 },
        .{ .name = "TitleRed", .px = 124, .color = "&H003A45FF", .edge = 0 },
        .{ .name = "Caption", .px = 100, .color = white, .edge = 9, .shadow = 2 },
        .{ .name = "Count", .px = 215, .color = yellow, .edge = 15 },
        .{ .name = "Badge", .px = 80, .color = yellow, .edge = 9 },
    }) |s| try o.print(a, "Style: {s},{s},{d},{s},{s},&H00000000,&H64000000,-1,0,0,0,100,100,0,0,1,{d},{d},5,0,0,0,1\n", .{ s.name, film.font, round(s.px * k), s.color, white, s.edge, s.shadow });
    try o.appendSlice(a, "[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n");

    const end = film.seconds;
    try event(a, &o, 0, 0, end, "Title", film.hook[0], "\\pos(540,212)\\fs{d}", .{fit(film.hook[0], 124, 960, k)});
    try event(a, &o, 0, 0, end, "TitleRed", film.hook[1], "\\pos(540,328)\\fs{d}", .{fit(film.hook[1], 124, 960, k)});
    for (film.lines, times, 0..) |l, t, i| {
        const to = if (i + 1 < times.len) times[i + 1] else end;
        try event(a, &o, 4, if (i == 0) 0 else t, to, "Caption", l.text, "\\pos(470,1452)\\fs{d}{s}{s}", .{
            fit(l.text, 104, 790, k),
            if (l.hot) "\\c&H24E4FF&" else "",
            if (i == 0) "" else "\\fscx108\\fscy108\\t(0,110,\\fscx100\\fscy100)",
        });
    }

    const c = film.counter orelse return o.items;
    const until = if (c.ask) |q| q.at else end;
    var from: f64 = 0;
    var now = c.start;
    for (c.steps) |s| {
        try badge(a, &o, from, s.at, c.prefix, now);
        from = @min(s.at + Film.s_hold(s.big), end);
        now = s.text;
        try event(a, &o, 5, s.at, from, "Count", now, "\\pos(470,505)\\fs{d}\\fscx122\\fscy122\\t(0,120,\\fscx94\\fscy94)\\t(120,190,\\fscx100\\fscy100)", .{fit(now, 215, 800, k)});
    }
    if (from < until) try badge(a, &o, from, until, c.prefix, now);
    if (c.ask) |q| try event(a, &o, 2, q.at, end, "Badge", q.text, "\\pos(470,456)\\fs{d}\\fscx112\\fscy112\\t(0,140,\\fscx100\\fscy100)", .{fit(q.text, 80, 800, k)});
    return o.items;
}

fn badge(a: std.mem.Allocator, o: *std.ArrayList(u8), from: f64, to: f64, prefix: []const u8, now: []const u8) !void {
    try event(a, o, 2, from, to, "Badge", try std.mem.concat(a, u8, &.{ prefix, now }), "\\pos({d},456)", .{x});
}

fn event(a: std.mem.Allocator, o: *std.ArrayList(u8), layer: u8, from: f64, to: f64, style: []const u8, s: []const u8, comptime tag: []const u8, args: anytype) !void {
    try o.print(a, "Dialogue: {d},", .{layer});
    for ([_]f64{ from, to }) |t| {
        const cs: u32 = @intFromFloat(@round(t * 100));
        try o.print(a, "0:{d:0>2}:{d:0>2}.{d:0>2},", .{ cs / 6000, cs / 100 % 60, cs % 100 });
    }
    try o.print(a, "{s},,0,0,0,,{{" ++ tag ++ "}}{s}\n", .{style} ++ args ++ .{s});
}

// 大きさの数字はメイリオに合わせてある。メイリオは同じ数字でもほかの書体より小さく出る。
const meiryo = 0.655; // 文字の大きさに対する字幅

fn scale(font: []const u8) f64 {
    return if (std.mem.eql(u8, font, "Meiryo")) 1 else meiryo;
}

fn round(v: f64) u32 {
    return @intFromFloat(@round(v));
}

/// width に収まる文字の大きさ
fn fit(s: []const u8, max: f64, width: f64, k: f64) u32 {
    var em: f64 = 0;
    var it = (std.unicode.Utf8View.init(s) catch return 40).iterator();
    while (it.nextCodepoint()) |ch| em += switch (ch) {
        '0'...'9' => 0.58,
        ',', '.' => 0.33,
        else => if (ch < 128) 0.72 else 1,
    };
    return @intFromFloat(@min(max, width / (meiryo * em)) * k);
}

test "長い文は小さくなる" {
    try std.testing.expectEqual(@as(u32, 104), fit("転がります", 104, 790, 1));
    try std.testing.expectEqual(@as(u32, 75), fit("あいうえおかきくけこさしすせそた", 104, 790, 1));
    try std.testing.expectEqual(@as(u32, 49), fit("あいうえおかきくけこさしすせそた", 104, 790, scale("BIZ UDGothic")));
}
