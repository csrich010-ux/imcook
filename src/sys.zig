// ファイルとプロセスまわりの小物
const std = @import("std");
const Io = std.Io;

pub const Ctx = struct {
    io: Io,
    a: std.mem.Allocator, // 終わるまで解放しない
    env: *std.process.Environ.Map,

    pub fn fmt(c: Ctx, comptime f: []const u8, args: anytype) []const u8 {
        return std.fmt.allocPrint(c.a, f, args) catch @panic("メモリ不足");
    }

    pub fn exists(c: Ctx, path: []const u8) bool {
        Io.Dir.cwd().access(c.io, path, .{}) catch return false;
        return true;
    }

    pub fn mkdir(c: Ctx, path: []const u8) !void {
        try Io.Dir.cwd().createDirPath(c.io, path);
    }

    pub fn read(c: Ctx, path: []const u8) ![]u8 {
        return Io.Dir.cwd().readFileAlloc(c.io, path, c.a, .unlimited);
    }

    pub fn write(c: Ctx, path: []const u8, data: []const u8) !void {
        try Io.Dir.cwd().writeFile(c.io, .{ .sub_path = path, .data = data });
    }

    /// 画面に出したまま実行。失敗したらエラー。
    pub fn run(c: Ctx, argv: []const []const u8) !void {
        var child = try std.process.spawn(c.io, .{ .argv = argv, .stdin = .ignore });
        if (!(try child.wait(c.io)).success()) {
            say("失敗しました: {s}", .{argv[0]});
            return error.CommandFailed;
        }
    }

    /// 出力を受け取る。コマンドが無い、失敗した場合は null。
    pub fn capture(c: Ctx, argv: []const []const u8) ?[]const u8 {
        const r = std.process.run(c.a, c.io, .{ .argv = argv, .environ_map = c.env }) catch return null;
        return if (r.term.success()) r.stdout else null;
    }

    pub fn seconds(c: Ctx) f64 {
        return @as(f64, @floatFromInt(Io.Clock.awake.now(c.io).toMilliseconds())) / 1000;
    }
};

pub fn say(comptime f: []const u8, args: anytype) void {
    std.debug.print(f ++ "\n", args);
}
