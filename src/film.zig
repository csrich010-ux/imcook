// film.zon の形
const std = @import("std");

pub const Film = struct {
    seconds: f64,
    hook: [2][]const u8,
    shots: []const Shot,
    lines: []const Line,
    labels: []const Label = &.{},

    /// full は画面いっぱいの絵。channel は黒い題字の帯の下に 1080x1200 の絵を置く。
    layout: enum { full, channel } = .full,
    font: []const u8 = "BIZ UDGothic",
    /// channel のとき、題字の下に出す数字
    counter: ?Counter = null,
    /// music.mp3 のどこを、いつから鳴らすか
    music: []const Piece = &.{},
    /// 録った声をどれだけ速くするか（rec を書いたとき）
    tempo: f64 = 1.08,

    pub const fps: u32 = 24;
    pub const Shot = struct { scene: []const u8, from: u32, to: u32 };
    pub const Line = struct {
        row: u8,
        at: f64,
        text: []const u8,
        kana: []const u8 = "",
        hot: bool = false,
        /// 録音の中で、この文が始まる時刻。全部の文に書くと、行を切らずに声を並べる。
        rec: ?f64 = null,
        /// この文のあいだ、曲と効果音を余分に下げる量
        deep: f64 = 0,
    };
    pub const Label = struct { from: f64, to: f64, text: []const u8, big: bool = false };
    pub const Piece = struct { at: f64, from: f64 };
    pub const Counter = struct {
        prefix: []const u8 = "いま ",
        start: []const u8,
        steps: []const Step,
        ask: ?Ask = null,

        pub const Step = struct { at: f64, text: []const u8, big: bool = false };
        pub const Ask = struct { at: f64, text: []const u8 };
    };

    pub fn frames(comptime f: Film) u32 {
        return @intFromFloat(@round(f.seconds * @as(f64, fps)));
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
            if ((a.rec == null) != (b.rec == null)) @compileError("film.zon: rec は全部の文に書くか、どれにも書かないでください: " ++ b.text);
            if (b.rec != null and b.rec.? <= a.rec.?) @compileError("film.zon: rec が前後しています: " ++ b.text);
        }
        for (f.labels) |l| if (l.to <= l.from or l.to > f.seconds) @compileError("film.zon: 札の時刻がおかしいです: " ++ l.text);
        if (f.counter) |c| {
            if (f.layout != .channel) @compileError("film.zon: counter は layout = .channel のときだけ使えます");
            var t: f64 = 0;
            for (c.steps) |s| {
                if (s.at < t) @compileError("film.zon: 数字の時刻が近すぎます: " ++ s.text);
                t = s.at + s_hold(s.big);
            }
        }
    }

    /// 大きく出した数字が、札に戻るまでの秒数
    pub fn s_hold(big: bool) f64 {
        return if (big) 0.95 else 0.70;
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
