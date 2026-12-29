const std = @import("std");

pub const fps: u32 = 24;
pub const Shot = struct { scene: []const u8, from: u32, to: u32 };
pub const Line = struct { row: u8, at: f64, text: []const u8, kana: []const u8, hot: bool = false };
pub const Film = struct { seconds: f64, hook: [2][]const u8, shots: []const Shot, lines: []const Line };

pub const film: Film = @import("film.zon");
pub const frames: u32 = @intFromFloat(film.seconds * fps);

// 台本の書き間違いはビルドのときに止める
comptime {
    @setEvalBranchQuota(20000);
    var next: u32 = 1;
    for (film.shots) |s| {
        if (s.from != next or s.to < s.from) @compileError("film.zon: コマが抜けているか重なっています: " ++ s.scene);
        next = s.to + 1;
    }
    if (next != frames + 1) @compileError("film.zon: shots と seconds の長さが合いません");
    for (film.lines[1..], film.lines[0 .. film.lines.len - 1]) |b, a| {
        if (b.at <= a.at) @compileError("film.zon: 時刻が前後しています: " ++ b.text);
        if (b.row != a.row and b.row != a.row + 1) @compileError("film.zon: row が飛んでいます: " ++ b.text);
    }
}

/// row 行目の i 番目の文が出る時刻。絵と音はことばより少しだけ先に動かす。
pub fn cue(row: u8, i: usize) f64 {
    var k = i;
    for (film.lines) |l| {
        if (l.row != row) continue;
        if (k == 0) return @max(0, l.at - 0.05);
        k -= 1;
    }
    unreachable;
}

test "cue" {
    try std.testing.expectApproxEqAbs(@as(f64, 2.95), cue(1, 1), 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 0.01), cue(0, 0), 1e-9);
}
