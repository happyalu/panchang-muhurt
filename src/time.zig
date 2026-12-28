const std = @import("std");
const testing = std.testing;

const Timestamp = struct {
    y: i32 = 0,
    m: u4 = 0,
    d: u5 = 0,
    hh: u5 = 0,
    mm: u6 = 0,
    ss: u6 = 0,
    tz: f64 = 0,
};

/// Seconds between the start of Julian days and the start of Unix time.
const unix_epoch = 210866760000;

pub fn jdFromUnix(seconds: i64) f64 {
    return @as(f64, @floatFromInt(seconds + unix_epoch)) / 86400.0;
}

/// The second that a moment is in.
pub fn unixFromJd(jd: f64) i64 {
    return @as(i64, @intFromFloat(jd * 86400.0)) - unix_epoch;
}

/// Day of the week of the local civil date, with Sunday = 0.
pub fn dayOfWeek(jd: f64, utc_offset: i32) u3 {
    // Julian days start at noon, and day 0 was a Monday. Shift by half a
    // day so that the weekday changes at local midnight.
    const jd_local = jd + @as(f64, @floatFromInt(utc_offset)) / 86400.0;
    return @intFromFloat(@mod(@floor(jd_local + 0.5) + 1, 7));
}

pub const Time = struct {
    jd_utc: f64,
    tz: f64,

    pub fn fromTimestamp(ts: Timestamp) Time {
        const jd = getJdn(ts);

        return .{ .jd_utc = jd, .tz = ts.tz };
    }

    pub fn fromJdn(jd: f64, tz: f64) Time {
        return .{ .jd_utc = jd, .tz = tz };
    }

    pub fn jdn(self: *const @This()) f64 {
        return self.jd_utc;
    }

    pub fn format(self: *const Time, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const jd_local = self.jd_utc + (self.tz / 24.0);

        const ts = getTimestamp(jd_local);

        try writer.print("{d}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}", .{ ts.y, ts.m, ts.d, ts.hh, ts.mm, ts.ss });

        if (self.tz == 0.0) return;

        const tz_minutes: u32 = @intFromFloat(@round(@abs(self.tz) * 60));
        const sign: u8 = if (self.tz < 0) '-' else '+';

        try writer.print("Z{c}{d:0>2}:{d:0>2}", .{ sign, tz_minutes / 60, tz_minutes % 60 });
    }
};

// Reference for jdn conversion functions: https://quasar.as.utexas.edu/BillInfo/JulianDatesG.html

fn getJdn(ts: Timestamp) f64 {
    var y: f64 = @floatFromInt(ts.y);
    var m: f64 = @floatFromInt(ts.m);
    const d: f64 = @floatFromInt(ts.d);

    // January and February are taken as months of the previous year.
    if (m < 3) {
        y -= 1;
        m += 12;
    }

    const a = @floor(y / 100.0);
    const b = @floor(a / 4.0);
    const c = 2 - a + b;
    const e = @floor(365.25 * (y + 4716.0));
    const f = @floor(30.6001 * (m + 1));

    var jdn: f64 = c + d + e + f - 1524.5;

    // add fractional day
    jdn += (@as(f64, @floatFromInt(ts.hh)) + @as(f64, @floatFromInt(ts.mm)) / 60.0 + @as(f64, @floatFromInt(ts.ss)) / 3600.0) / 24.0;

    // remove timezone component.
    jdn -= (ts.tz / 24.0);

    return jdn;
}

fn getTimestamp(jd: f64) Timestamp {
    // Add half a millisecond so that rounding noise cannot show 07:20:00 as 07:19:59.
    const q = jd + 0.5 + 0.0005 / 86400.0;
    const z = @floor(q);
    const w = @trunc((z - 1867216.25) / 36524.25);
    const x = @trunc(w / 4.0);
    const a = z + 1 + w - x;
    const b = a + 1524;
    const c = @trunc((b - 122.1) / 365.25);
    const d = @trunc(365.25 * c);
    const e = @trunc((b - d) / 30.6001);
    const f = @trunc(30.6001 * e);

    var ts = Timestamp{};
    ts.d = @intFromFloat(b - d - f + (q - z));
    ts.y = @intFromFloat(c - 4716);
    const m: u8 = @intFromFloat(e - 1);

    if (m > 12) {
        ts.m = @intCast(m - 12);
        ts.y += 1;
    } else {
        ts.m = @intCast(m);
    }

    ts.hh = @intFromFloat(@mod(q * 24, 24));
    ts.mm = @intFromFloat(@mod(q * 24 * 60, 60));
    ts.ss = @intFromFloat(@mod(q * 24 * 60 * 60, 60));

    return ts;
}

test "time" {
    const tolerance_microsecond = (1.0 / 86400.0) / 1000000.0;

    const dt1 = Time.fromTimestamp(.{ .y = 2025, .m = 7, .d = 15, .hh = 10, .mm = 45, .ss = 20, .tz = 0.0 });
    try testing.expectApproxEqRel(2460871.948148148, dt1.jdn(), tolerance_microsecond);

    const dt2 = Time.fromTimestamp(.{ .y = 2025, .m = 7, .d = 15, .hh = 10, .mm = 45, .ss = 20, .tz = 5.5 });
    try testing.expectApproxEqRel(2460871.7189814816, dt2.jdn(), tolerance_microsecond);
    try testing.expectEqual(dt2.tz, 5.5);
    try testing.expectFmt("2025-07-15T10:45:20Z+05:30", "{f}", .{dt2});

    // test january, since jdn treats that and february differently.
    const dt3 = Time.fromTimestamp(.{ .y = 2025, .m = 1, .d = 15, .hh = 10, .mm = 45, .ss = 20, .tz = 5.5 });
    try testing.expectFmt("2025-01-15T10:45:20Z+05:30", "{f}", .{dt3});
}

test "negative timezone" {
    const dt = Time.fromTimestamp(.{ .y = 2026, .m = 1, .d = 14, .hh = 7, .mm = 20, .tz = -3.5 });
    try testing.expectFmt("2026-01-14T07:20:00Z-03:30", "{f}", .{dt});
}

test "day of week uses the local date" {
    // 14 January 2026 is a Wednesday, whatever the timezone or time of day.
    for ([_]f64{ -11, -8, -5, 0, 5.5, 13 }) |tz| {
        for ([_]u5{ 0, 7, 12, 23 }) |hour| {
            const dt = Time.fromTimestamp(.{ .y = 2026, .m = 1, .d = 14, .hh = hour, .mm = 30, .tz = tz });
            try testing.expectEqual(3, dayOfWeek(dt.jdn(), @intFromFloat(tz * 3600)));
        }
    }
}
