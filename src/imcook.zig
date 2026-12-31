// 話ごとの episode.zig から使うもの
pub const Film = @import("film.zig").Film;
pub const Mixer = @import("mixer.zig").Mixer;
pub const Bus = @import("mixer.zig").Bus;
pub const synth = @import("synth.zig");
pub const channel = @import("channel.zig");
pub const flow = @import("flow.zig");
pub const loudness = @import("loudness.zig");

test {
    _ = @import("film.zig");
    _ = @import("mixer.zig");
    _ = @import("synth.zig");
    _ = channel;
    _ = flow;
    _ = loudness;
}
