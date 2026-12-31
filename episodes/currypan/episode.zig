// カレーうどんの汁が、よけて、爆発して、パンに閉じこめられて、反対側から出てくる
const std = @import("std");
const imcook = @import("imcook");

pub const film: imcook.Film = @import("film.zon");

pub fn score(mixer: *imcook.Mixer) void {
    const s = &mixer.synth;
    const tune = mixer.music;
    const fx = mixer.fx;
    const end = film.seconds;
    // 絵のほうで決まっている時刻
    const slurp = 0.38;
    const drop = 1.45;
    const hit = 2.0;
    const apron = 3.11;
    const line_up = 4.52;
    const dodge = 5.18;
    const lid = 6.25;
    const bang = 7.30;
    const quiet = 7.92;
    const idea = 8.70;
    const fold = 9.39;
    const pot = 10.93;
    const oil = 11.13;
    const peek = 12.45;
    const lift = 13.28;
    const proof = 14.0;
    const cell = 15.01;
    const shop = 15.85;
    const cheers = 16.40;
    const beside = 17.97;
    const bite = 18.87;
    const free = 19.35;
    const silence = 20.37;
    const leap = 21.38;

    // ---- 曲。当たった後、爆発の後、揚げあがりで息を止める ----
    tune.add(if (mixer.track != null) mixer.pieces(film.music) else band(mixer), &.{
        .{ .from = 0, .to = hit, .gain = 1.05 },
        .{ .from = hit, .to = apron, .gain = 0.35 },
        .{ .from = apron, .to = lid, .gain = 0.95 },
        .{ .from = lid, .to = bang, .gain = 0.7 },
        .{ .from = bang, .to = quiet, .gain = 0.9 },
        .{ .from = quiet, .to = idea, .gain = 0.12 },
        .{ .from = idea, .to = pot, .gain = 1 },
        .{ .from = pot, .to = lift, .gain = 0.7 },
        .{ .from = proof, .to = cell, .gain = 1.15 },
        .{ .from = cell, .to = shop, .gain = 0.55 },
        .{ .from = shop, .to = beside, .gain = 0.85 },
        .{ .from = beside, .to = free, .gain = 0.65 },
        .{ .from = free, .to = silence, .gain = 1.1 },
        .{ .from = silence, .to = leap, .gain = 0.3 },
        .{ .from = leap, .to = end + 1, .gain = 1 },
    });
    for ([_][2]f64{ .{ hit, -11 }, .{ dodge + 0.32, -13 }, .{ bang, -6 }, .{ idea, -14 }, .{ proof, -7 }, .{ cheers, -13 }, .{ free, -10 } }) |x|
        tune.put(s.taiko(1.4, 54), x[0], x[1], 0);

    // ---- すすって、飛ぶ ----
    fx.put(s.slurp(1.24 - slurp), slurp, -13, 0);
    fx.put(s.blip(0.14, 380, 1100, 0), drop + 0.02, -17, -0.2);
    fx.put(s.swoop(hit - drop - 0.08, 300, 900), drop + 0.06, -22, 0);
    fx.put(s.splat(1.2), hit, -8, 0.1);

    // ---- 紙エプロン ----
    fx.put(s.paper(0.35), apron + 0.02, -17, 0);
    for (0..5) |i| fx.put(s.pat(300), apron + 0.29 + 0.263 * num(i), -21, 0);
    for (0..7) |i| {
        const pan = (num(i) - 3) * 0.2;
        fx.put(s.blip(0.09, 500 + 70 * num(i), 900 + 90 * num(i), 0), line_up + 0.02 + 0.035 * num(i), -22, pan);
        fx.put(s.splat(1.5 + 0.08 * num(i)), dodge + 0.32 + 0.045 * num(i), -13, -pan);
    }
    fx.put(s.whoosh(), dodge, -15, 0);

    // ---- ふた ----
    fx.put(s.knock(0.8), lid + 0.15, -10, 0);
    var t: f64 = lid + 0.42;
    var gap: f64 = 0.11;
    var level: f64 = -24;
    while (t < bang - 0.04) : (t += gap) {
        fx.put(s.knock(0.9), t, level, if (level > -18) 0.3 else -0.3);
        gap = @max(0.045, gap * 0.9);
        level = @min(-13, level + 1);
    }
    fx.put(s.swoop(bang - lid - 0.3, 90, 620), lid + 0.3, -19, 0);
    fx.put(s.crash(1.4), bang, -4, 0);
    fx.put(s.splat(0.6), bang + 0.02, -8, 0);
    for (0..14) |i| fx.put(s.splat(0.9 + 0.09 * num(i % 7)), bang + 0.12 + 0.04 * num(i), -16 - 0.4 * num(i), if (i % 2 == 0) -0.6 else 0.6);
    for ([_]f64{ 0.10, 0.31, 0.44 }, 0..) |d, i| fx.put(s.blip(0.07, 900 + 160 * num(i), 1500, 0), quiet + d, -21, if (i == 1) 0.5 else -0.4);
    for ([_]f64{ 0.52, 0.60, 0.66, 0.70 }, 0..) |d, i| fx.put(s.knock(0.7), quiet + d, -18 - 3 * num(i), 0.6);

    // ---- 包む ----
    fx.put(s.bell(84, 1), idea + 0.12, -19, 0);
    fx.put(s.pat(220), fold + 0.05, -14, 0);
    for ([_]f64{ 0.32, 0.46, 0.66, 0.80 }, 0..) |d, i| fx.put(s.blip(0.08, 900 + 120 * num(i), 1300 + 160 * num(i), 0), fold + d, -23, if (i % 2 == 0) -0.3 else 0.3);
    fx.put(s.slide(1.0), fold + 0.32, -24, 0);
    fx.put(s.blip(0.12, 620, 240, 0), pot - 0.12, -14, 0);

    // ---- 揚げる ----
    fx.put(s.whoosh(), pot - 0.10, -18, 0);
    fx.put(s.splat(0.7), oil, -13, 0);
    fx.put(s.sizzle(proof - oil), oil, -12, 0);
    fx.put(s.pat(180), peek + 0.10, -18, 0);
    fx.put(s.blip(0.2, 260, 620, 0), peek + 0.22, -21, 0);
    fx.put(s.swoop(proof - lift - 0.12, 220, 1000), lift + 0.08, -22, 0);

    // ---- 振っても飛ばない ----
    fx.put(s.sparkle(), proof + 0.02, -17, 0);
    for (0..7) |i| fx.put(s.crunch(0.1), proof + 0.10 + 0.096 * num(i), -18, if (i % 2 == 0) -0.4 else 0.4);
    for (0..5) |i| fx.put(s.pat(150), cell + 0.06 + 0.156 * num(i), -15, if (i % 2 == 0) -0.5 else 0.5);
    fx.put(s.blip(0.5, 420, 190, 0.02), cell + 0.28, -20, 0);

    // ---- パン屋 ----
    for ([_]f64{ 88, 84 }, 0..) |n, i| fx.put(s.bell(n, 1.2), cheers + 0.05 + 0.16 * num(i), -21, 0.3);
    for ([_]f64{ 62, 67, 69, 74, 79 }, 0..) |n, i| fx.put(s.koto(n, 1.2, 0.9), cheers + 0.06 * num(i), -20, -0.3);

    // ---- 反対側 ----
    fx.put(s.crunch(0.4), bite, -11, -0.3);
    fx.put(s.swoop(free - bite - 0.05, 160, 900), bite + 0.05, -19, 0);
    for (0..3) |i| fx.put(s.blip(0.08, 700 + 150 * num(i), 1200 + 200 * num(i), 0), bite + 0.14 + 0.05 * num(i), -18, 0.2);
    fx.put(s.squirt(0.8), free, -9, 0);
    fx.put(s.splat(0.8), free + 0.13, -8, 0.4);
    for (0..7) |i| fx.put(s.splat(1.1 + 0.1 * num(i % 4)), free + 0.25 + 0.075 * num(i), -15, 0.5);
    for (0..5) |i| fx.put(s.blip(0.12, 800, 1500, 0), free + 0.08 + 0.13 * num(i), -23, 0.2);

    // ---- 最後の一滴がこっちを見る ----
    fx.put(s.blip(0.1, 600, 800, 0), silence + 0.42, -21, 0.3);
    fx.put(s.blip(0.14, 340, 1050, 0), leap, -13, 0.2);
    fx.put(s.swoop(end - leap - 0.12, 240, 1100), leap + 0.02, -17, 0);
}

// music.mp3 が無いときの曲。ト長調のヨナ抜きで、2 小節をくりかえす。0.25 秒で 1 音
const scale = [_]f64{ 67, 69, 71, 74, 76, 79, 81, 83, 86 };
const rest = 99;
const melody = [_]u8{ 5, rest, 5, 4, 3, rest, 4, rest, 5, 6, 7, 6, 5, rest, 3, rest, 4, rest, 4, 3, 2, rest, 3, rest, 4, 5, 4, 3, 2, 1, 0, rest };
const bass = [_]f64{ 43, 50, 43, 50, 40, 47, 38, 45 };

fn band(mixer: *imcook.Mixer) imcook.Bus {
    const s = &mixer.synth;
    const b = mixer.bus();
    const steps: usize = @intFromFloat(film.seconds / 0.25);
    for (0..steps) |i| {
        const t = 0.25 * num(i);
        const n = melody[i % melody.len];
        if (n != rest) {
            b.put(s.koto(scale[n], 0.7, 0.9), t, -10, 0.2);
            b.put(s.bell(scale[n] + 12, 0.4), t, -23, -0.3);
        }
        if (i % 2 == 0) b.put(s.koto(bass[(i / 4) % bass.len], 0.5, 0.3), t, -8, 0) else b.put(s.band(0.05, 5000, 12000), t, -26, 0.4);
        if (i % 4 == 0) b.put(s.taiko(0.4, 62), t, -14, 0);
        if (i % 4 == 2) b.put(s.knock(1.4), t, -17, -0.2);
        if (i % 16 == 15) b.put(s.knock(1.9), t + 0.125, -20, 0.3);
    }
    b.level(-23);
    return b;
}

fn num(i: usize) f64 {
    return @floatFromInt(i);
}
