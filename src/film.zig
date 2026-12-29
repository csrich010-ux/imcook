// film.zon の形
const std = @import("std");

pub const Film = struct {
    seconds: f64,
    hook: [2][]const u8,
    shots: []const Shot,
    lines: []const Line,
    labels: []const Label = &.{},

    pub const fps: u32 = 24;
    pub const Shot = struct { scene: []const u8, from: u32, to: u32 };
    pub const Line = struct { row: u8, at: f64, text: []const u8, kana: []const u8, hot: bool = false };
    pub const Label = struct { from: f64, to: f64, text: []const u8, big: bool = false };

    pub fn frames(comptime f: Film) u32 {
        return @intFromFloat(f.seconds * @as(f64, fps));
    }

    /// row 行目の i 番目の文が出る時刻。絵と音はことばより少しだけ先に動かす。
    pub fn cue(f: Film, row: u8, i: usize) f64 {
        var k = i;
        for (f.lines) |l| {
            if (l.row != row) continue;
            if (k == 0) return @max(0, l.at - 0.05);
            k -= 1;
        }
        unreachable;
    }

    /// 台本の書き間違いをビルドのときに見つける
    pub fn check(comptime f: Film) void {
        @setEvalBranchQuota(100_000);
        var next: u32 = 1;
        for (f.shots) |s| {
            if (s.from != next or s.to < s.from) @compileError("film.zon: コマが抜けているか重なっています: " ++ s.scene);
            next = s.to + 1;
        }
        if (next != f.frames() + 1) @compileError("film.zon: shots と seconds の長さが合いません");
        for (f.lines[1..], f.lines[0 .. f.lines.len - 1]) |b, a| {
            if (b.at <= a.at) @compileError("film.zon: 時刻が前後しています: " ++ b.text);
            if (b.row != a.row and b.row != a.row + 1) @compileError("film.zon: row が飛んでいます: " ++ b.text);
        }
        for (f.labels) |l| if (l.to <= l.from or l.to > f.seconds) @compileError("film.zon: 札の時刻がおかしいです: " ++ l.text);
    }
};

test "cue" {
    const f: Film = .{ .seconds = 2, .hook = .{ "", "" }, .shots = &.{}, .lines = &.{
        .{ .row = 0, .at = 0.02, .text = "", .kana = "" },
        .{ .row = 1, .at = 1, .text = "", .kana = "" },
        .{ .row = 1, .at = 1.5, .text = "", .kana = "" },
    } };
    try std.testing.expectApproxEqAbs(@as(f64, 1.45), f.cue(1, 1), 1e-9);
    try std.testing.expectEqual(@as(f64, 0), f.cue(0, 0));
}
