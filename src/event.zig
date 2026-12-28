const std = @import("std");
const panchanga = @import("panchanga.zig");

/// Something that holds from one Julian day to another, both UTC.
pub const Span = struct {
    begin: f64,
    end: f64,
    event: Event,
};

/// A stretch of time during which the whole panchanga stays the same.
pub const Block = struct {
    /// Julian days in whole seconds, UTC.
    begin: i64,
    end: i64,
    panchanga: panchanga.Panchanga,
};

pub const Event = union(enum) {
    wara: Wara,
    nakshatra: Nakshatra,
    tithi_karana: TithiKarana,
    yoga: Yoga,
    graha: Graha,
    lagna: Lagna,
    ekargala: Ekargala,

    pub fn apply(self: *const Event, p: *panchanga.Panchanga) void {
        switch (self.*) {
            inline else => |*case| return case.apply(p),
        }
    }
};

pub const Wara = struct {
    wara: panchanga.Wara,
    tithi: panchanga.Tithi,

    fn apply(self: Wara, p: *panchanga.Panchanga) void {
        p.wara = self.wara;
        p.uday_tithi = self.tithi;
    }
};

pub const Nakshatra = struct {
    nakshatra: ?panchanga.Nakshatra = null,
    visha_ghati: ?bool = null,
    ushna_ghati: ?bool = null,

    fn apply(self: *const Nakshatra, p: *panchanga.Panchanga) void {
        if (self.nakshatra) |x| p.nakshatra = x;
        if (self.visha_ghati) |x| p.visha_ghati = x;
        if (self.ushna_ghati) |x| p.ushna_ghati = x;
    }
};

pub const Ekargala = struct {
    ekargala: ?panchanga.Nakshatra = null,

    fn apply(self: *const Ekargala, p: *panchanga.Panchanga) void {
        if (self.ekargala) |e| p.ekargala = e;
    }
};

pub const TithiKarana = struct {
    tithi: panchanga.Tithi,
    karana: panchanga.Karana,

    fn apply(self: *const TithiKarana, p: *panchanga.Panchanga) void {
        p.tithi = self.tithi;
        p.karana = self.karana;
    }
};

pub const Yoga = struct {
    yoga: panchanga.Yoga,

    fn apply(self: *const Yoga, p: *panchanga.Panchanga) void {
        p.yoga = self.yoga;
    }
};

pub const Graha = struct {
    graha: panchanga.Graha,
    rashi: panchanga.Rashi,
    retrograde: bool = false,

    fn apply(self: *const Graha, p: *panchanga.Panchanga) void {
        p.rashis.set(self.graha, self.rashi);
        p.retrograde.setPresent(self.graha, self.retrograde);
    }
};

pub const Lagna = struct {
    rashi: panchanga.Rashi,

    fn apply(self: *const Lagna, p: *panchanga.Panchanga) void {
        p.lagna = self.rashi;
    }
};

const day = 86400.0;

/// Cuts time wherever an event begins or ends, and appends the resulting blocks.
pub fn apply(alloc: std.mem.Allocator, events: []const Span, out: *std.ArrayList(Block)) !void {
    if (events.len == 0) return;

    var times: std.array_hash_map.Auto(i64, void) = .empty;
    defer times.deinit(alloc);

    for (events) |e| {
        try times.put(alloc, @intFromFloat(e.begin * day), {});
        try times.put(alloc, @intFromFloat(e.end * day), {});
    }

    const all_keys = times.keys();
    std.mem.sort(i64, all_keys, {}, std.sort.asc(i64));

    // Boundaries that coincide can be computed a fraction of a second apart and
    // land on neighbouring seconds. Merge them to avoid one-second blocks.
    var kept: usize = 1;
    for (all_keys[1..]) |key| {
        if (key - all_keys[kept - 1] <= 1) continue;
        all_keys[kept] = key;
        kept += 1;
    }
    const keys = all_keys[0..kept];

    for (keys[0 .. keys.len - 1], keys[1..]) |begin, end| {
        var block: Block = .{ .begin = begin, .end = end, .panchanga = .{} };
        const jd_begin = @as(f64, @floatFromInt(begin)) / day;
        const jd_end = @as(f64, @floatFromInt(end)) / day;
        for (events) |e| {
            if (jd_begin >= e.begin - 2.0 / day and jd_end <= e.end + 1.0 / day) e.event.apply(&block.panchanga);
        }
        try out.append(alloc, block);
    }
}
