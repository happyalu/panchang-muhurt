const std = @import("std");
const testing = std.testing;

const panchanga = @import("panchanga.zig");
const event = @import("event.zig");
const time = @import("time.zig");
const Ephemeris = @import("ephemeris/ephemeris.zig").Ephemeris;

pub const Query = struct {
    /// Unix time. Covers each Vedic day whose sunrise is in this range,
    /// including from but not until.
    from: i64,
    until: i64,
    /// Seconds. Only used to find the local weekday at sunrise.
    utc_offset: i32 = 0,
    lat: f64,
    lon: f64,
};

/// Julian days, and the place.
const Range = struct {
    begin: f64,
    end: f64,
    lon: f64 = 0,
    lat: f64 = 0,
    utc_offset: i32 = 0,
};

const second = 1.0 / 86400.0;

pub const Computer = struct {
    alloc: std.mem.Allocator,
    eph: Ephemeris,
    events: std.ArrayList(event.Span) = .empty,
    all_blocks: std.ArrayList(event.Block) = .empty,

    pub fn init(eph: Ephemeris, alloc: std.mem.Allocator) Computer {
        return .{ .alloc = alloc, .eph = eph };
    }

    pub fn deinit(self: *Computer) void {
        self.events.deinit(self.alloc);
        self.all_blocks.deinit(self.alloc);
    }

    /// The result stays valid until the next call.
    pub fn compute(self: *Computer, query: Query) ![]const event.Block {
        self.events.clearRetainingCapacity();
        self.all_blocks.clearRetainingCapacity();

        const jd_until = time.jdFromUnix(query.until);
        const range: Range = .{
            .begin = try self.eph.getNextSunrise(time.jdFromUnix(query.from), query.lon, query.lat),
            .end = try self.eph.getNextSunrise(jd_until, query.lon, query.lat),
            .lon = query.lon,
            .lat = query.lat,
            .utc_offset = query.utc_offset,
        };
        if (range.begin >= jd_until) return &.{};

        try self.addWaraEvents(range);
        try self.addTithiKaranaEvents(range);
        try self.addYogaEvents(range);
        try self.addNakshatraEvents(range);
        try self.addEkargalaEvents(range);
        try self.addGrahaEvents(range);
        try self.addLagnaEvents(range);
        try event.apply(self.alloc, self.events.items, &self.all_blocks);

        // Events can reach beyond the range, so leave out the blocks there.
        const blocks = self.all_blocks.items;
        var first: usize = 0;
        while (first < blocks.len and time.jdFromUnix(blocks[first].end) <= range.begin + 2 * second) first += 1;
        var last = blocks.len;
        while (last > first and time.jdFromUnix(blocks[last - 1].begin) >= range.end - 2 * second) last -= 1;
        return blocks[first..last];
    }

    fn addEvent(self: *Computer, begin: f64, end: f64, e: event.Event) !void {
        try self.events.append(self.alloc, .{ .begin = begin, .end = end, .event = e });
    }

    fn getTithi(self: Computer, jd: f64) !panchanga.Tithi {
        const pos = try self.eph.getPosition(.{ .ptype = .moon_minus_sun }, jd);
        // The difference can round to a full circle.
        return @fromBackingInt(@min(29, @as(u5, @intFromFloat(pos.lon / (360.0 / 30.0)))));
    }

    // Each wara lasts from one sunrise to the next.
    fn addWaraEvents(self: *Computer, range: Range) !void {
        // Start early enough to be sure to find the first sunrise again.
        var sunrise = try self.eph.getNextSunrise(range.begin - 1.0 / 24.0, range.lon, range.lat);
        while (sunrise < range.end - second) {
            const next_sunrise = try self.eph.getNextSunrise(sunrise + 0.5, range.lon, range.lat);
            try self.addEvent(sunrise, next_sunrise, .{ .wara = .{
                .wara = @fromBackingInt(time.dayOfWeek(sunrise, range.utc_offset)),
                .tithi = try self.getTithi(sunrise),
            } });
            sunrise = next_sunrise;
        }
    }

    fn addTithiKaranaEvents(self: *Computer, range: Range) !void {
        var iter = self.eph.splitPosition(range.begin, range.end, 360.0 / 60.0, .{ .ptype = .moon_minus_sun });
        while (try iter.next()) |e| {
            try self.addEvent(e.jd_start, e.jd_end, .{ .tithi_karana = .{
                .tithi = @fromBackingInt(@intCast(e.idx / 2)),
                .karana = .fromIdx(@intCast(e.idx)),
            } });
        }
    }

    fn addYogaEvents(self: *Computer, range: Range) !void {
        var iter = self.eph.splitPosition(range.begin, range.end, 360.0 / 27.0, .{ .ptype = .moon_plus_sun });
        while (try iter.next()) |e| {
            try self.addEvent(e.jd_start, e.jd_end, .{ .yoga = @fromBackingInt(@intCast(e.idx)) });
        }
    }

    fn addNakshatraEvents(self: *Computer, range: Range) !void {
        // The visha and ushna ghatis are fractions of the whole nakshatra, so
        // start two days early to include all of the first one.
        var iter = self.eph.splitPosition(range.begin - 2, range.end, 360.0 / 27.0, .{ .ptype = .moon });
        while (try iter.next()) |e| {
            if (e.jd_end < range.begin) continue;

            const nakshatra: panchanga.Nakshatra = @fromBackingInt(@intCast(e.idx));
            try self.addEvent(e.jd_start, e.jd_end, .{ .nakshatra = nakshatra });

            const ghati = (e.jd_end - e.jd_start) / 60.0;
            const bounds = nakshatra.getGhatiBoundaries();
            try self.addEvent(e.jd_start + bounds.visha[0] * ghati, e.jd_start + bounds.visha[1] * ghati, .visha_ghati);
            try self.addEvent(e.jd_start + bounds.ushna[0] * ghati, e.jd_start + bounds.ushna[1] * ghati, .ushna_ghati);
        }
    }

    fn addEkargalaEvents(self: *Computer, range: Range) !void {
        var iter = self.eph.splitPosition(range.begin, range.end, 360.0 / 27.0, .{ .ptype = .sun });
        while (try iter.next()) |e| {
            // The nakshatra as far before Ashwini as the Sun's is after it.
            try self.addEvent(e.jd_start, e.jd_end, .{ .ekargala = @fromBackingInt(@intCast(26 - e.idx)) });
        }
    }

    fn addGrahaEvents(self: *Computer, range: Range) !void {
        for (std.enums.values(panchanga.Graha)) |graha| {
            // The Moon never turns retrograde, so the faster splitPosition will do.
            if (graha == .moon) continue;
            var iter = self.eph.splitMotion(graha, range.begin, range.end);
            while (try iter.next()) |e| {
                try self.addEvent(e.jd_start, e.jd_end, .{ .graha = .{
                    .graha = graha,
                    .rashi = e.motion.rashi,
                    .retrograde = e.motion.retrograde,
                } });
            }
        }

        var iter = self.eph.splitPosition(range.begin, range.end, 360.0 / 12.0, .{ .ptype = .moon });
        while (try iter.next()) |e| {
            try self.addEvent(e.jd_start, e.jd_end, .{ .graha = .{ .graha = .moon, .rashi = @fromBackingInt(@intCast(e.idx)) } });
        }
    }

    fn addLagnaEvents(self: *Computer, range: Range) !void {
        var iter = self.eph.splitPosition(range.begin, range.end, 360.0 / 12.0, .{ .ptype = .asc, .lon = range.lon, .lat = range.lat });
        while (try iter.next()) |e| {
            try self.addEvent(e.jd_start, e.jd_end, .{ .lagna = @fromBackingInt(@intCast(e.idx)) });
        }
    }
};

/// Local time in India, as a Julian day.
fn ist(year: i32, month: u4, day: u5, hh: u5, mm: u6, ss: u6) f64 {
    return time.Time.fromTimestamp(.{ .y = year, .m = month, .d = day, .hh = hh, .mm = mm, .ss = ss, .tz = 5.5 }).jd_utc;
}

fn expectEvents(expected: []const event.Span, actual: []const event.Span) !void {
    try testing.expectEqual(expected.len, actual.len);

    const tolerance = 2.0 / 86400.0;
    for (expected, actual) |e, a| {
        errdefer std.debug.print("expected {d} - {d}, found {d} - {d}\n", .{ e.begin, e.end, a.begin, a.end });
        try testing.expectEqualDeep(e.event, a.event);
        try testing.expectApproxEqAbs(e.begin, a.begin, tolerance);
        try testing.expectApproxEqAbs(e.end, a.end, tolerance);
    }
}

test "wara events" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    const pune_lat = 18 + 31.0 / 60.0;
    const pune_lon = 73 + 51.0 / 60.0;

    try comp.addWaraEvents(.{
        .begin = ist(2025, 7, 23, 0, 0, 0),
        .end = ist(2025, 7, 26, 0, 0, 0),
        .lon = pune_lon,
        .lat = pune_lat,
        .utc_offset = 19800,
    });

    const truth = &[_]event.Span{
        .{
            .begin = ist(2025, 7, 23, 6, 13, 1),
            .end = ist(2025, 7, 24, 6, 13, 22),
            .event = .{ .wara = .{ .wara = .wednesday, .tithi = .krishna_14 } },
        },
        .{
            .begin = ist(2025, 7, 24, 6, 13, 22),
            .end = ist(2025, 7, 25, 6, 13, 42),
            .event = .{ .wara = .{ .wara = .thursday, .tithi = .amavasya } },
        },
        .{
            .begin = ist(2025, 7, 25, 6, 13, 42),
            .end = ist(2025, 7, 26, 6, 14, 2),
            .event = .{ .wara = .{ .wara = .friday, .tithi = .shukla_1 } },
        },
    };

    try expectEvents(truth, comp.events.items);
}

test "tithi events" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    try comp.addTithiKaranaEvents(.{
        .begin = ist(2025, 7, 23, 0, 0, 0),
        .end = ist(2025, 7, 25, 0, 0, 0),
    });

    const truth = &[_]event.Span{
        .{
            .begin = ist(2025, 7, 23, 0, 0, 0),
            .end = ist(2025, 7, 23, 4, 40, 44),
            .event = .{ .tithi_karana = .{ .tithi = .krishna_13, .karana = .vanija } },
        },
        .{
            .begin = ist(2025, 7, 23, 4, 40, 44),
            .end = ist(2025, 7, 23, 15, 32, 56),
            .event = .{ .tithi_karana = .{ .tithi = .krishna_14, .karana = .vishti } },
        },
        .{
            .begin = ist(2025, 7, 23, 15, 32, 56),
            .end = ist(2025, 7, 24, 2, 29, 51),
            .event = .{ .tithi_karana = .{ .tithi = .krishna_14, .karana = .shakuni } },
        },
        .{
            .begin = ist(2025, 7, 24, 2, 29, 51),
            .end = ist(2025, 7, 24, 13, 32, 29),
            .event = .{ .tithi_karana = .{ .tithi = .amavasya, .karana = .chatushpada } },
        },
        .{
            .begin = ist(2025, 7, 24, 13, 32, 29),
            .end = ist(2025, 7, 25, 0, 41, 48),
            .event = .{ .tithi_karana = .{ .tithi = .amavasya, .karana = .naga } },
        },
    };

    try expectEvents(truth, comp.events.items);
}

test "yoga events" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    try comp.addYogaEvents(.{
        .begin = ist(2025, 7, 23, 0, 0, 0),
        .end = ist(2025, 7, 25, 0, 0, 0),
    });

    const truth = &[_]event.Span{
        .{
            .begin = ist(2025, 7, 23, 0, 0, 0),
            .end = ist(2025, 7, 23, 12, 33, 34),
            .event = .{ .yoga = .vyaghata },
        },
        .{
            .begin = ist(2025, 7, 23, 12, 33, 34),
            .end = ist(2025, 7, 24, 9, 50, 11),
            .event = .{ .yoga = .harshana },
        },
        .{
            .begin = ist(2025, 7, 24, 9, 50, 11),
            .end = ist(2025, 7, 25, 7, 27, 32),
            .event = .{ .yoga = .vajra },
        },
    };

    try expectEvents(truth, comp.events.items);
}

test "nakshatra events" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    try comp.addNakshatraEvents(.{
        .begin = ist(2025, 7, 23, 0, 0, 0),
        .end = ist(2025, 7, 24, 0, 0, 0),
    });

    const truth = &[_]event.Span{
        .{
            .begin = ist(2025, 7, 22, 19, 24, 58),
            .end = ist(2025, 7, 23, 17, 54, 32),
            .event = .{ .nakshatra = .ardra },
        },
        .{
            .begin = ist(2025, 7, 22, 23, 32, 23),
            .end = ist(2025, 7, 23, 1, 2, 21),
            .event = .visha_ghati,
        },
        .{
            .begin = ist(2025, 7, 23, 3, 17, 19),
            .end = ist(2025, 7, 23, 6, 39, 45),
            .event = .ushna_ghati,
        },
        .{
            .begin = ist(2025, 7, 23, 17, 54, 32),
            .end = ist(2025, 7, 24, 16, 43, 52),
            .event = .{ .nakshatra = .punarvasu },
        },
        .{
            .begin = ist(2025, 7, 24, 5, 19, 12),
            .end = ist(2025, 7, 24, 6, 50, 30),
            .event = .visha_ghati,
        },
        .{
            .begin = ist(2025, 7, 23, 20, 45, 42),
            .end = ist(2025, 7, 23, 23, 36, 52),
            .event = .ushna_ghati,
        },
    };

    try expectEvents(truth, comp.events.items);
}

test "ekargala events" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    try comp.addEkargalaEvents(.{
        .begin = ist(2025, 7, 6, 6, 10, 0),
        .end = ist(2025, 7, 7, 6, 10, 0),
    });

    const truth = &[_]event.Span{
        .{
            .begin = ist(2025, 7, 6, 6, 10, 0),
            .end = ist(2025, 7, 20, 5, 14, 1),
            .event = .{ .ekargala = .uttara_ashadha },
        },
    };

    try expectEvents(truth, comp.events.items);
}

test "graha events" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    try comp.addGrahaEvents(.{ .begin = ist(2025, 7, 6, 0, 0, 0), .end = ist(2025, 8, 7, 0, 0, 0) });

    const sun = [_]event.Span{
        .{ .begin = ist(2025, 7, 6, 0, 0, 0), .end = ist(2025, 7, 16, 17, 23, 55), .event = .{ .graha = .{ .graha = .sun, .rashi = .gemini } } },
        .{ .begin = ist(2025, 7, 16, 17, 23, 55), .end = ist(2025, 8, 7, 0, 0, 0), .event = .{ .graha = .{ .graha = .sun, .rashi = .cancer } } },
    };
    const moon = [_]event.Span{
        .{ .begin = ist(2025, 7, 6, 0, 0, 0), .end = ist(2025, 7, 6, 16, 0, 59), .event = .{ .graha = .{ .graha = .moon, .rashi = .libra } } },
        .{ .begin = ist(2025, 7, 6, 16, 0, 59), .end = ist(2025, 7, 9, 3, 15, 16), .event = .{ .graha = .{ .graha = .moon, .rashi = .scorpio } } },
        .{ .begin = ist(2025, 7, 9, 3, 15, 16), .end = ist(2025, 7, 11, 12, 8, 40), .event = .{ .graha = .{ .graha = .moon, .rashi = .sagittarius } } },
    };

    var found: std.ArrayList(event.Span) = .empty;
    defer found.deinit(testing.allocator);
    for (comp.events.items) |e| if (e.event.graha.graha == .sun) try found.append(testing.allocator, e);
    try expectEvents(&sun, found.items);

    found.clearRetainingCapacity();
    for (comp.events.items) |e| if (e.event.graha.graha == .moon) try found.append(testing.allocator, e);
    try expectEvents(&moon, found.items[0..moon.len]);
}

test "lagna events" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    const pune_lat = 18 + 31.0 / 60.0;
    const pune_lon = 73 + 51.0 / 60.0;

    try comp.addLagnaEvents(.{
        .begin = ist(2025, 7, 6, 0, 0, 0),
        .end = ist(2025, 7, 6, 8, 0, 0),
        .lon = pune_lon,
        .lat = pune_lat,
    });

    const truth = &[_]event.Span{
        .{
            .begin = ist(2025, 7, 6, 0, 0, 0),
            .end = ist(2025, 7, 6, 0, 55, 24),
            .event = .{ .lagna = .pisces },
        },
        .{
            .begin = ist(2025, 7, 6, 0, 55, 24),
            .end = ist(2025, 7, 6, 2, 39, 17),
            .event = .{ .lagna = .aries },
        },
        .{
            .begin = ist(2025, 7, 6, 2, 39, 17),
            .end = ist(2025, 7, 6, 4, 39, 24),
            .event = .{ .lagna = .taurus },
        },
        .{
            .begin = ist(2025, 7, 6, 4, 39, 24),
            .end = ist(2025, 7, 6, 6, 51, 56),
            .event = .{ .lagna = .gemini },
        },
        .{
            .begin = ist(2025, 7, 6, 6, 51, 56),
            .end = ist(2025, 7, 6, 9, 4, 47),
            .event = .{ .lagna = .cancer },
        },
    };

    try expectEvents(truth, comp.events.items);
}

test "wara follows the local date in every timezone" {
    const City = struct { lat: f64, lon: f64, utc_offset: i32 };
    const cities = [_]City{
        .{ .lat = 18.52, .lon = 73.85, .utc_offset = 19800 }, // Pune
        .{ .lat = 40.71, .lon = -74.0, .utc_offset = -18000 }, // New York
        .{ .lat = 34.05, .lon = -118.24, .utc_offset = -28800 }, // Los Angeles
        .{ .lat = -36.85, .lon = 174.76, .utc_offset = 46800 }, // Auckland
        .{ .lat = 64.13, .lon = -21.9, .utc_offset = 0 }, // Reykjavik
    };
    for (cities) |city| {
        const eph = Ephemeris.init("");
        defer eph.deinit();
        var comp = Computer.init(eph, testing.allocator);
        defer comp.deinit();

        // 14 January 2026 is a Wednesday.
        const midnight = 1768348800 - city.utc_offset;
        const blocks = try comp.compute(.{ .from = midnight, .until = midnight + 86400, .utc_offset = city.utc_offset, .lat = city.lat, .lon = city.lon });
        try testing.expect(blocks.len > 0);
        for (blocks) |block| try testing.expectEqual(.wednesday, block.panchanga.wara);
    }
}

test "every moment of the day is covered once" {
    const eph = Ephemeris.init("");
    defer eph.deinit();
    var comp = Computer.init(eph, testing.allocator);
    defer comp.deinit();

    // Pune, from 26 February 2026. Mercury turns retrograde that day.
    const midnight = 1772044200;
    const blocks = try comp.compute(.{ .from = midnight, .until = midnight + 3 * 86400, .utc_offset = 19800, .lat = 18.52, .lon = 73.86 });

    const sunrise = try eph.getNextSunrise(time.jdFromUnix(midnight), 73.86, 18.52);
    const last_sunrise = try eph.getNextSunrise(time.jdFromUnix(midnight + 3 * 86400), 73.86, 18.52);
    try testing.expectApproxEqAbs(sunrise, time.jdFromUnix(blocks[0].begin), 2 * second);
    try testing.expectApproxEqAbs(last_sunrise, time.jdFromUnix(blocks[blocks.len - 1].end), 2 * second);
    for (blocks[0 .. blocks.len - 1], blocks[1..]) |block, next| try testing.expectEqual(block.end, next.begin);

    // Mean Rahu and Ketu always move backwards.
    const first = blocks[0].panchanga;
    try testing.expect(first.retrograde.eql(.initMany(&.{ .jupiter, .rahu, .ketu })));
    try testing.expect(blocks[blocks.len - 1].panchanga.retrograde.eql(.initMany(&.{ .mercury, .jupiter, .rahu, .ketu })));
    try testing.expectEqual(.pisces, first.rashis.get(.saturn));
    try testing.expectEqual(.gemini, first.rashis.get(.jupiter));
    try testing.expectEqual(.aquarius, first.rashis.get(.rahu));
    try testing.expectEqual(.leo, first.rashis.get(.ketu));
}
