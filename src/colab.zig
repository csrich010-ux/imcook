// 手元の PC から Colab の GPU を借りて、描かせて、動画を受け取って、返す
//   zig build colab -- osechi --quick
const std = @import("std");
const builtin = @import("builtin");
const sys = @import("sys.zig");
const Io = std.Io;
const say = sys.say;

const repo = "https://github.com/csrich010-ux/imcook";
const session = "imcook";
const piece = 6 << 20; // これより大きいファイルは途中で切れることがある

const usage =
    \\使い方: zig build colab -- <話> [オプション]
    \\
    \\  --quick       下見。小さく粗い動画を作る
    \\  --samples N   1 コマの粗さ
    \\  --gpu A,B     借りる GPU を、ほしい順に（省略時は L4,G4,A100）
    \\  --here        GitHub ではなく、このフォルダの中身を送って使う
    \\  --keep        終わっても GPU を返さない
    \\
    \\途中で止まっても、同じコマンドで続きから受け取ります。
    \\
;

const Options = struct {
    episode: []const u8 = "",
    gpu: []const u8 = "L4,G4,A100",
    flags: []const u8 = "",
    quick: bool = false,
    here: bool = false,
    keep: bool = false,
};

pub fn main(init: std.process.Init) !void {
    const c: sys.Ctx = .{ .io = init.io, .a = init.arena.allocator(), .env = init.environ_map };
    const args = try init.minimal.args.toSlice(c.a);
    const opt = parse(c, args[1..]) orelse return say("{s}", .{usage});
    if (!c.exists(c.fmt("episodes/{s}/episode.zig", .{opt.episode}))) return say("episodes/ にありません: {s}", .{opt.episode});
    try c.mkdir("out");
    try c.env.put("PYTHONUTF8", "1");
    try c.env.put("COLAB_CLI_ASSIGN_RETRIES", "0");

    const m: Machine = .{ .c = c, .cli = c.env.get("COLAB") orelse "colab" };
    if (m.call(30, &.{"version"}) == null) return say("Colab CLI が動きません。pip install google-colab-cli で入れて、一度ログインしてください。\n場所が違うときは、環境変数 COLAB に書いてください", .{});
    try m.rent(opt.gpu);
    const start = c.seconds();
    work(m, opt) catch |e| {
        if (e == error.NoAnswer) {
            say("Colab から返事がありません。描くのは向こうで続いています。同じコマンドで続きから受け取れます。\nやめるときは colab stop -s " ++ session, .{});
            return e;
        }
        if (!opt.keep) m.giveBack();
        return e;
    };
    if (!opt.keep) m.giveBack();
    say("借りてから {d:.0} 分でした", .{(c.seconds() - start) / 60});
}

fn parse(c: sys.Ctx, args: []const []const u8) ?Options {
    var o: Options = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const is = struct {
            fn is(a: []const u8, b: []const u8) bool {
                return std.mem.eql(u8, a, b);
            }
        }.is;
        const a = args[i];
        if (is(a, "--quick")) {
            o.quick = true;
            o.flags = c.fmt("{s} --quick", .{o.flags});
        } else if (is(a, "--here")) {
            o.here = true;
        } else if (is(a, "--keep")) {
            o.keep = true;
        } else if (is(a, "--samples") or is(a, "--gpu")) {
            i += 1;
            if (i == args.len) return null;
            if (is(a, "--gpu")) o.gpu = args[i] else o.flags = c.fmt("{s} --samples {d}", .{ o.flags, std.fmt.parseInt(u16, args[i], 10) catch return null });
        } else {
            if (o.episode.len > 0 or a.len == 0) return null;
            // そのままシェルに渡すので、フォルダ名に使う字だけ
            for (a) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '_' and ch != '-') return null;
            if (a[0] == '-') return null;
            o.episode = a;
        }
    }
    return if (o.episode.len == 0) null else o;
}

fn work(m: Machine, o: Options) !void {
    const c = m.c;
    if (o.here) try m.send(o.episode) else try m.must("[ -d /content/imcook/src ] || git clone -q --depth 1 " ++ repo ++ " /content/imcook");

    // 向こうで独りで走らせて、こちらは記録を読むだけにする。線が切れても止まらない
    const name = c.fmt("{s}{s}", .{ o.episode, if (o.quick) "-quick" else "" });
    const job = c.fmt("/content/{s}", .{name});
    try m.must(c.fmt(
        \\cd /content/imcook; J={0s}
        \\if ! {{ [ -f $J.pid ] && kill -0 $(cat $J.pid) 2>/dev/null; }}; then
        \\  rm -f $J.done
        \\  setsid nohup bash -c 'bash start.sh {1s} all{2s} > {0s}.log 2>&1; echo $? > {0s}.done' > /dev/null 2>&1 < /dev/null &
        \\  echo $! > $J.pid
        \\fi
    , .{ job, o.episode, o.flags }));

    var line: usize = 1;
    var drawn: usize = 0;
    var told = c.seconds();
    const code = while (true) {
        try Io.sleep(c.io, .fromSeconds(10), .awake);
        const r = try m.bash(c.fmt(
            \\D=$(cat {0s}.done 2>/dev/null); N=$(ls /content/imcook/out/{1s}/{2s} 2>/dev/null | wc -l)
            \\tail -n +{3d} {0s}.log | head -200; echo "@$N $D"
        , .{ job, o.episode, if (o.quick) "quick" else "frames", line }));
        const at = std.mem.lastIndexOfScalar(u8, r.text, '@') orelse continue;
        var it = std.mem.splitScalar(u8, std.mem.trimEnd(u8, r.text[0..at], "\r\n"), '\n');
        if (at > 0) while (it.next()) |l| {
            say("{s}", .{l});
            line += 1;
        };
        var end = std.mem.tokenizeAny(u8, r.text[at + 1 ..], " \r\n");
        const n = std.fmt.parseInt(usize, end.next() orelse "0", 10) catch 0;
        if (n != drawn and c.seconds() - told > 60) {
            say("  {d} コマ", .{n});
            drawn = n;
            told = c.seconds();
        }
        if (end.next()) |d| break std.fmt.parseInt(u8, d, 10) catch 1;
    };
    if (code != 0) return error.RenderFailed;
    try m.fetch(c.fmt("/content/imcook/out/{s}.mp4", .{name}), c.fmt("out/{s}.mp4", .{name}));
    say("受け取りました: out/{s}.mp4", .{name});
}

const Machine = struct {
    c: sys.Ctx,
    cli: []const u8,

    const Reply = struct { text: []const u8, code: u8 };

    fn rent(m: Machine, list: []const u8) !void {
        const now = m.call(40, &.{"sessions"}) orelse return error.NoAnswer;
        if (std.mem.indexOf(u8, now, "[" ++ session ++ "]") != null) return say("借りたままの GPU があるので、それを使います", .{});
        for (0..60) |n| {
            var it = std.mem.tokenizeScalar(u8, list, ',');
            while (it.next()) |gpu| if (m.call(150, &.{ "new", "-s", session, "--gpu", gpu }) != null) return say("{s} を借りました", .{gpu});
            if (n == 0) say("{s} は、いま空きがありません。2 分おきに聞いてみます", .{list});
            try Io.sleep(m.c.io, .fromSeconds(120), .awake);
        }
        return error.NoGpu;
    }

    fn giveBack(m: Machine) void {
        for (0..3) |_| {
            _ = m.call(60, &.{ "stop", "-s", session });
            const left = m.call(40, &.{"sessions"}) orelse continue;
            if (std.mem.indexOf(u8, left, "[" ++ session ++ "]") == null) return say("GPU を返しました", .{});
        }
        say("GPU を返せたか確かめられません。colab sessions で見てください", .{});
    }

    /// このフォルダのうち、描くのに要るものだけを送る
    fn send(m: Machine, episode: []const u8) !void {
        const c = m.c;
        const file = "out/here.tgz";
        try c.run(&.{ "tar", "-czf", file, "build.zig", "start.sh", "src", "fonts", c.fmt("episodes/{s}", .{episode}) });
        const all = try c.read(file);
        say("送っています（{d:.1} MB）", .{@as(f64, @floatFromInt(all.len)) / (1 << 20)});
        try m.must("mkdir -p /content/imcook; rm -f /content/here.*");
        var n: usize = 0;
        while (n * piece < all.len) : (n += 1) {
            try c.write("out/here.part", all[n * piece .. @min(all.len, (n + 1) * piece)]);
            const to = c.fmt("/content/here.{d:0>3}", .{n});
            for (0..4) |_| {
                if (m.call(60, &.{ "upload", "-s", session, "out/here.part", to }) != null) break;
            } else return error.NoAnswer;
        }
        var sum: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(all, &sum, .{});
        try m.must(c.fmt("cd /content; cat here.* > h.tgz; rm here.*; echo '{x}  h.tgz' | sha256sum -c && tar -xzf h.tgz -C imcook && sed -i 's/\\r$//' imcook/start.sh", .{&sum}));
    }

    fn fetch(m: Machine, from: []const u8, to: []const u8) !void {
        const c = m.c;
        const size = std.fmt.parseInt(u64, std.mem.trim(u8, (try m.bash(c.fmt("stat -c %s {s}", .{from}))).text, " \r\n"), 10) catch return error.NoFilm;
        for (0..4) |_| {
            _ = m.call(240, &.{ "download", "-s", session, from, to });
            const file = Io.Dir.cwd().openFile(c.io, to, .{}) catch continue;
            defer file.close(c.io);
            if (try file.length(c.io) == size) return;
        }
        return error.NoAnswer;
    }

    fn must(m: Machine, script: []const u8) !void {
        const r = try m.bash(script);
        if (r.code == 0) return;
        say("{s}", .{r.text});
        return error.RemoteFailed;
    }

    /// 向こうで bash を動かす。Colab に渡せるのは Python のセルだけなので、そこだけ包む
    fn bash(m: Machine, script: []const u8) !Reply {
        const c = m.c;
        const b64 = std.base64.standard.Encoder;
        const code = b64.encode(try c.a.alloc(u8, b64.calcSize(script.len)), script);
        try c.write("out/cell.py", c.fmt(
            \\import base64, subprocess
            \\r = subprocess.run(["bash", "-c", base64.b64decode("{s}").decode()], stdout=-1, stderr=-2)
            \\print(r.stdout.decode(errors="replace") + "\nEXIT", r.returncode)
            \\
        , .{code}));
        for (0..6) |_| {
            const out = m.call(75, &.{ "exec", "-s", session, "-f", "out/cell.py", "--timeout", "70" }) orelse continue;
            const at = std.mem.lastIndexOf(u8, out, "EXIT ") orelse continue;
            const n = std.fmt.parseInt(u8, std.mem.trim(u8, out[at + 5 ..], " \r\n"), 10) catch continue;
            return .{ .text = std.mem.trimEnd(u8, out[0..at], "\r\n"), .code = n };
        }
        return error.NoAnswer;
    }

    /// Colab CLI を 1 回だけ動かす。返事が来ないまま固まることがあるので、時間を切る
    fn call(m: Machine, seconds: u32, args: []const []const u8) ?[]const u8 {
        return m.start(seconds, args) catch null;
    }

    fn start(m: Machine, seconds: u32, args: []const []const u8) !?[]const u8 {
        const c = m.c;
        const path = "out/colab.txt";
        const argv = try std.mem.concat(c.a, []const u8, &.{ &.{m.cli}, args });
        const file = try Io.Dir.cwd().createFile(c.io, path, .{});
        var child = std.process.spawn(c.io, .{ .argv = argv, .stdin = .ignore, .stdout = .{ .file = file }, .stderr = .{ .file = file }, .environ_map = c.env }) catch |e| {
            file.close(c.io);
            return e;
        };
        var timer: Timer = .{ .c = c, .id = child.id.?, .seconds = seconds };
        const thread = try std.Thread.spawn(.{}, Timer.watch, .{&timer});
        const term = child.wait(c.io);
        timer.done.store(true, .release);
        thread.join();
        file.close(c.io);
        if (timer.late or !(try term).success()) return null;
        return try c.read(path);
    }
};

const Timer = struct {
    c: sys.Ctx,
    id: std.process.Child.Id,
    seconds: u32,
    late: bool = false,
    done: std.atomic.Value(bool) = .init(false),

    fn watch(t: *Timer) void {
        const end = t.c.seconds() + @as(f64, @floatFromInt(t.seconds));
        while (!t.done.load(.acquire)) {
            Io.sleep(t.c.io, .fromMilliseconds(100), .awake) catch return;
            if (t.c.seconds() < end or t.late) continue;
            t.late = true;
            if (builtin.os.tag == .windows) {
                // colab.exe は中で python を起こすので、子もまとめて止める
                _ = t.c.capture(&.{ "taskkill", "/T", "/F", "/PID", t.c.fmt("{d}", .{GetProcessId(t.id)}) });
            } else std.posix.kill(t.id, .KILL) catch {};
        }
    }
};

extern "kernel32" fn GetProcessId(std.os.windows.HANDLE) callconv(.winapi) u32;

test "parse" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const c: sys.Ctx = .{ .io = std.testing.io, .a = arena.allocator(), .env = undefined };
    const o = parse(c, &.{ "osechi", "--quick", "--samples", "32", "--gpu", "G4" }).?;
    try std.testing.expectEqualStrings("osechi", o.episode);
    try std.testing.expectEqualStrings(" --quick --samples 32", o.flags);
    try std.testing.expectEqualStrings("G4", o.gpu);
    try std.testing.expect(parse(c, &.{}) == null);
    try std.testing.expect(parse(c, &.{"a;b"}) == null);
    try std.testing.expect(parse(c, &.{ "osechi", "--samples", "x" }) == null);
    try std.testing.expect(parse(c, &.{ "osechi", "--gpu" }) == null);
}
