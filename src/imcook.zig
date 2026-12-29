// 話ごとの episode.zig から使うもの
pub const Film = @import("film.zig").Film;
pub const Mixer = @import("mixer.zig").Mixer;
pub const Bus = @import("mixer.zig").Bus;
pub const synth = @import("synth.zig");

test {
    _ = @import("film.zig");
    _ = @import("mixer.zig");
    _ = @import("synth.zig");
}
