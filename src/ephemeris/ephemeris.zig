const std = @import("std");
const testing = std.testing;
const time = @import("../time.zig");
const Graha = @import("../panchanga.zig").Graha;
const Rashi = @import("../panchanga.zig").Rashi;
const Swe = @import("swisseph.zig").Swe;

pub const Position = struct { lon: f64, speed: f64 };
const lon_precision = 1.0 / 3600000.00;
// One millisecond, in days. A Julian day stored as f64 resolves about 0.04 ms.
const jd_precision = 1.0 / 86400000.0;

const PositionType = enum {
    asc,
    moon,
    sun,
    moon_minus_sun,
    moon_plus_sun,

    fn averageSpeed(self: PositionType) f64 {
        return switch (self) {
            .moon => 13.1766,
            .sun => 0.9855,
            .moon_minus_sun => 12.1911,
            .moon_plus_sun => 14.1621,
            .asc => 360.0,
        };
    }
};

const PositionContext = struct { ptype: PositionType, lat: f64 = 0, lon: f64 = 0 };

fn circularDifference(angle1: f64, angle2: f64) f64 {
    return @mod(angle1 - angle2 + 540.0, 360.0) - 180.0;
}

pub const Ephemeris = struct {
    inner: Swe,

    pub fn init(ephe_path: []const u8) Ephemeris {
        return .{ .inner = Swe.init(ephe_path) };
    }

    pub fn deinit(self: Ephemeris) void {
        return self.inner.deinit();
    }

    /// Whether the data files cover this time. If not, positions come from a
    /// built-in model that is slightly less precise.
    pub fn hasDataFor(self: Ephemeris, jd: f64) bool {
        return self.inner.hasDataFor(jd);
    }

    pub fn getNextSunrise(self: Ephemeris, jd_start: f64, lon: f64, lat: f64) !f64 {
        return self.inner.calcNextSunrise(jd_start, lon, lat);
    }

    pub fn getGrahaPosition(self: Ephemeris, graha: Graha, jd: f64) !Position {
        return self.inner.getGrahaPosition(graha, jd);
    }

    pub fn getAscendantPosition(self: Ephemeris, lon: f64, lat: f64, jd: f64) !Position {
        return self.inner.getAscendantPosition(lon, lat, jd);
    }

    pub fn getPosition(self: Ephemeris, ctx: PositionContext, jd: f64) !Position {
        switch (ctx.ptype) {
            .moon => return self.getGrahaPosition(.moon, jd),
            .sun => return self.getGrahaPosition(.sun, jd),
            .moon_minus_sun => {
                const m = try self.getGrahaPosition(.moon, jd);
                const s = try self.getGrahaPosition(.sun, jd);
                const p = Position{ .lon = @mod(m.lon - s.lon, 360), .speed = m.speed - s.speed };
                return p;
            },
            .moon_plus_sun => {
                const m = try self.getGrahaPosition(.moon, jd);
                const s = try self.getGrahaPosition(.sun, jd);
                const p = Position{ .lon = @mod(m.lon + s.lon, 360), .speed = m.speed + s.speed };
                return p;
            },
            .asc => {
                return self.getAscendantPosition(ctx.lon, ctx.lat, jd);
            },
        }
    }

    // Time of the first crossing of cross_lon after jd_start.
    pub fn getCrossing(self: Ephemeris, cross_lon: f64, jd_start: f64, ctx: PositionContext) !f64 {
        const estimate = self.newtonCrossing(cross_lon, jd_start, ctx);
        if (ctx.ptype != .asc) return estimate;

        // At high latitudes the speed of the ascendant varies so much that
        // Newton steps may never settle, or may settle on another day.
        if (estimate) |jd| {
            if (jd >= jd_start and jd <= jd_start + 1.0) return jd;
        } else |_| {}
        return self.bisectAscendantCrossing(cross_lon, jd_start, ctx);
    }

    fn bisectAscendantCrossing(self: Ephemeris, cross_lon: f64, jd_start: f64, ctx: PositionContext) !f64 {
        const start_lon = (try self.getPosition(ctx, jd_start)).lon;
        const target = @mod(cross_lon - start_lon, 360.0);

        // Step forward one minute at a time until the target is passed.
        const step = 1.0 / 1440.0;
        var lo = jd_start;
        var bracket_lon = start_lon;
        var travelled: f64 = 0;
        while (true) {
            if (lo > jd_start + 1.0) return error.CalcFailure;
            const lon = (try self.getPosition(ctx, lo + step)).lon;
            const moved = circularDifference(lon, bracket_lon);
            // Inside the polar circles the ascendant can jump or run backwards.
            if (moved < 0) return error.CalcFailure;
            if (travelled + moved >= target) break;
            travelled += moved;
            lo += step;
            bracket_lon = lon;
        }

        var hi = lo + step;
        while (hi - lo > jd_precision) {
            const mid = lo + (hi - lo) / 2.0;
            const moved = circularDifference((try self.getPosition(ctx, mid)).lon, bracket_lon);
            if (travelled + moved >= target) hi = mid else lo = mid;
        }
        return hi;
    }

    fn newtonCrossing(self: Ephemeris, cross_lon: f64, jd_start: f64, ctx: PositionContext) !f64 {
        // get the current position and iteratively find the time for next crossing.
        var jd = jd_start;
        var pos = try self.getPosition(ctx, jd);
        var diff = circularDifference(cross_lon, pos.lon);
        var speed = ctx.ptype.averageSpeed();

        if (diff < 0) diff += 360;

        var iters: i32 = 0;
        while (!std.math.approxEqAbs(f64, diff, 0, lon_precision)) : (iters += 1) {
            if (iters > 100) return error.CalcFailure;
            // the current speed is pos.speed, and we need to cover a distance of diff; therefore time taken would be t = dist/speed
            const t = (diff / speed);
            jd += t;
            // At high latitudes the ascendant moves so fast that lon_precision
            // is finer than a Julian day can express, so also stop on time.
            if (@abs(t) < jd_precision) break;
            pos = try self.getPosition(ctx, jd);
            diff = circularDifference(cross_lon, pos.lon);
            speed = pos.speed;
        }
        return jd;
    }

    // Provide an iterator that returns the time of next crossing with span boundary
    pub fn splitPosition(self: Ephemeris, jd_start: f64, jd_stop: f64, span: f64, ctx: PositionContext) PositionIterator {
        return .{
            .eph = self,
            .prev_jd = jd_start,
            .stop_jd = jd_stop,
            .span = span,
            .ctx = ctx,
        };
    }

    /// Goes through the times when a graha changes rashi or direction.
    /// Unlike splitPosition, this also works for retrograde motion.
    pub fn splitMotion(self: Ephemeris, graha: Graha, jd_start: f64, jd_stop: f64) MotionIterator {
        return .{ .eph = self, .graha = graha, .jd = jd_start, .stop = jd_stop };
    }
};

/// Where a graha is and which way it moves.
const Motion = struct {
    rashi: Rashi,
    retrograde: bool,

    fn at(eph: Ephemeris, graha: Graha, jd: f64) !Motion {
        const pos = try eph.getGrahaPosition(graha, jd);
        return .{ .rashi = @fromBackingInt(@intFromFloat(pos.lon / 30.0)), .retrograde = pos.speed < 0 };
    }
};

const MotionSpan = struct { motion: Motion, jd_start: f64, jd_end: f64 };

const MotionIterator = struct {
    eph: Ephemeris,
    graha: Graha,
    jd: f64,
    stop: f64,

    // Days. A change could only hide between two samples if the graha turned
    // around twice in that time, and grahas turn weeks apart at the least.
    const step = 0.25;

    pub fn next(self: *MotionIterator) !?MotionSpan {
        if (self.jd >= self.stop) return null;

        const start = self.jd;
        const motion = try Motion.at(self.eph, self.graha, start);

        var before = start;
        while (before < self.stop) {
            var after = @min(before + step, self.stop);
            if (std.meta.eql(motion, try Motion.at(self.eph, self.graha, after))) {
                before = after;
                continue;
            }
            while (after - before > jd_precision) {
                const middle = before + (after - before) / 2.0;
                if (std.meta.eql(motion, try Motion.at(self.eph, self.graha, middle))) before = middle else after = middle;
            }
            self.jd = after;
            return .{ .motion = motion, .jd_start = start, .jd_end = after };
        }

        self.jd = self.stop;
        return .{ .motion = motion, .jd_start = start, .jd_end = self.stop };
    }
};

const PositionSpan = struct { idx: u8, jd_start: f64, jd_end: f64 };

const PositionIterator = struct {
    eph: Ephemeris,
    stop_jd: f64,
    prev_jd: f64,
    prev_idx: ?u8 = null,
    span: f64,
    ctx: PositionContext,

    pub fn next(self: *PositionIterator) !?PositionSpan {
        if (self.prev_jd > self.stop_jd) return null;

        const count: u8 = @intFromFloat(@round(360.0 / self.span));
        const idx = self.prev_idx orelse blk: {
            const pos = try self.eph.getPosition(self.ctx, self.prev_jd);
            break :blk @as(u8, @intFromFloat(pos.lon / self.span)) % count;
        };
        const next_idx = (idx + 1) % count;

        const jd_start = self.prev_jd;
        const jd_end = try self.eph.getCrossing(@as(f64, @floatFromInt(next_idx)) * self.span, jd_start, self.ctx);
        self.prev_jd = jd_end;
        self.prev_idx = next_idx;
        return .{ .idx = idx, .jd_start = jd_start, .jd_end = jd_end };
    }
};

test "getCrossing" {
    const x = Ephemeris.init("");
    defer x.deinit();
    const t = time.Time.fromTimestamp(.{ .y = 2025, .m = 7, .d = 23, .tz = 5.5 });
    const jd = t.jdn();

    const pune_lat = 18 + 31.0 / 60.0;
    const pune_lon = 73 + 51.0 / 60.0;

    var buf: [255]u8 = undefined;

    try testing.expectEqualStrings("2025-07-26T15:52:19Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(120, jd, .{ .ptype = .moon }), 5.5)}));
    try testing.expectEqualStrings("2025-08-17T01:44:29Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(120, jd, .{ .ptype = .sun }), 5.5)}));
    try testing.expectEqualStrings("2025-08-04T11:42:55Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(120, jd, .{ .ptype = .moon_minus_sun }), 5.5)}));
    try testing.expectEqualStrings("2025-08-14T13:11:39Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(120, jd, .{ .ptype = .moon_plus_sun }), 5.5)}));
    try testing.expectEqualStrings("2025-07-23T07:57:57Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(120, jd, .{ .ptype = .asc, .lat = pune_lat, .lon = pune_lon }), 5.5)}));

    try testing.expectEqualStrings("2025-08-14T09:06:04Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(0, jd, .{ .ptype = .moon }), 5.5)}));
    try testing.expectEqualStrings("2026-04-14T09:24:18Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(0, jd, .{ .ptype = .sun }), 5.5)}));
    try testing.expectEqualStrings("2025-07-25T00:41:48Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(0, jd, .{ .ptype = .moon_minus_sun }), 5.5)}));
    try testing.expectEqualStrings("2025-08-06T07:17:00Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(0, jd, .{ .ptype = .moon_plus_sun }), 5.5)}));
    try testing.expectEqualStrings("2025-07-23T23:44:38Z+05:30", try std.mem.print(&buf, "{f}", .{time.Time.fromJdn(try x.getCrossing(0, jd, .{ .ptype = .asc, .lat = pune_lat, .lon = pune_lon }), 5.5)}));
}

test "split position" {
    const x = Ephemeris.init("");
    defer x.deinit();
    const t = time.Time.fromTimestamp(.{ .y = 2025, .m = 7, .d = 23, .tz = 5.5 });
    const jd = t.jdn();

    // Half tithis over three days.
    const truth = &[_]PositionSpan{
        .{ .idx = 55, .jd_start = 2460879.2708333335, .jd_end = 2460879.4657932227 },
        .{ .idx = 56, .jd_start = 2460879.4657932227, .jd_end = 2460879.9187042895 },
        .{ .idx = 57, .jd_start = 2460879.9187042895, .jd_end = 2460880.3749009036 },
        .{ .idx = 58, .jd_start = 2460880.3749009036, .jd_end = 2460880.8350659553 },
        .{ .idx = 59, .jd_start = 2460880.8350659553, .jd_end = 2460881.299868836 },
        .{ .idx = 0, .jd_start = 2460881.299868836, .jd_end = 2460881.7699494716 },
        .{ .idx = 1, .jd_start = 2460881.7699494716, .jd_end = 2460882.2459005318 },
        .{ .idx = 2, .jd_start = 2460882.2459005318, .jd_end = 2460882.728247857 },
    };

    var iter = x.splitPosition(jd, jd + 3, 360.0 / 60.0, .{ .ptype = .moon_minus_sun });
    var idx: u32 = 0;
    while (try iter.next()) |p| : (idx += 1) {
        try testing.expectEqualDeep(truth[idx], p);
    }
    try testing.expectEqual(8, idx);
}

test "ascendant crossings at high latitude" {
    const x = Ephemeris.init("");
    defer x.deinit();

    const jd = time.Time.fromTimestamp(.{ .y = 2026, .m = 3, .d = 20 }).jdn();
    for ([_]f64{ 60.17, 64.13, 66.0, -64.0 }) |lat| {
        const ctx = PositionContext{ .ptype = .asc, .lat = lat, .lon = -21.9 };
        for (0..12) |rashi| {
            const cross_lon: f64 = @floatFromInt(rashi * 30);
            const crossing = try x.getCrossing(cross_lon, jd, ctx);
            try testing.expect(crossing >= jd and crossing <= jd + 1.0);
            const pos = try x.getPosition(ctx, crossing);
            try testing.expectApproxEqAbs(0, circularDifference(cross_lon, pos.lon), 0.001);
        }
    }
}

test "splitMotion follows retrograde grahas" {
    const x = Ephemeris.init("");
    defer x.deinit();

    const jd_start = time.Time.fromTimestamp(.{ .y = 2025, .m = 1, .d = 1 }).jdn();
    const jd_stop = time.Time.fromTimestamp(.{ .y = 2026, .m = 1, .d = 1 }).jdn();

    for (std.enums.values(Graha)) |graha| {
        if (graha == .moon) continue;
        var iter = x.splitMotion(graha, jd_start, jd_stop);
        var expected_start = jd_start;
        while (try iter.next()) |span| {
            try testing.expectEqual(expected_start, span.jd_start);
            expected_start = span.jd_end;

            // Look at every hour in between, away from the edges.
            var jd = span.jd_start + 1.0 / 86400.0;
            while (jd < span.jd_end - 1.0 / 86400.0) : (jd += 1.0 / 24.0) {
                const pos = try x.getGrahaPosition(graha, jd);
                try testing.expectEqual(@as(Rashi, @fromBackingInt(@intFromFloat(pos.lon / 30.0))), span.motion.rashi);
                try testing.expectEqual(pos.speed < 0, span.motion.retrograde);
            }
        }
        try testing.expectEqual(jd_stop, expected_start);
    }
}

test "splitMotion around a change" {
    const x = Ephemeris.init("");
    defer x.deinit();

    // Mercury turns retrograde on 26 February 2026.
    const jd = time.Time.fromTimestamp(.{ .y = 2026, .m = 2, .d = 26 }).jdn();
    var iter = x.splitMotion(.mercury, jd, jd + 1);
    const change = (try iter.next()).?.jd_end;

    for ([_]f64{ -2, -0.001, 0, 0.001, 2 }) |seconds| {
        const edge = change + seconds / 86400.0;
        var after = x.splitMotion(.mercury, edge, edge + 1);
        var span = (try after.next()).?;
        try testing.expectEqual(edge, span.jd_start);
        if (!span.motion.retrograde) span = (try after.next()).?;
        try testing.expect(span.motion.retrograde);
        try testing.expectApproxEqAbs(@max(edge, change), span.jd_start, 2 * jd_precision);
        try testing.expectEqual(edge + 1, span.jd_end);
        try testing.expectEqual(null, try after.next());
    }
}
