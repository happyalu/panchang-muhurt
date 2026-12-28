// This provides zig bindings to some functions of Swiss Ephemeris.

const std = @import("std");
const testing = std.testing;

const c = @import("swisseph_c");

const ephemeris = @import("ephemeris.zig");
const Graha = @import("../panchanga.zig").Graha;

const Error = error{
    CalcFailure,
    /// The Sun stays above or below the horizon.
    NoSunrise,
};

fn bodyNumber(graha: Graha) c_int {
    return switch (graha) {
        .sun => c.SE_SUN,
        .moon => c.SE_MOON,
        .mars => c.SE_MARS,
        .mercury => c.SE_MERCURY,
        .jupiter => c.SE_JUPITER,
        .venus => c.SE_VENUS,
        .saturn => c.SE_SATURN,
        // Ketu is always opposite Rahu.
        .rahu, .ketu => c.SE_MEAN_NODE,
    };
}

// Without its files, swisseph switches to a built-in model and says so in the
// flags it returns.
fn usedDataFiles(retcode: c_int) bool {
    return retcode > 0 and (retcode & c.SEFLG_SWIEPH) != 0;
}

// A modern date: the files for other eras are optional.
const jd_j2000 = 2451545.0;

pub const Swe = struct {
    iflags: c_int,

    pub fn init(ephe_path: []const u8) @This() {
        // set path to the ephemeris files and initialize swieph.
        var buf: [c.AS_MAXCH]u8 = @splat(0);
        // swisseph cannot use longer paths; fall back to its default location.
        const ephe_path_z: [:0]const u8 = std.mem.printSentinel(&buf, "{s}", .{ephe_path}, 0) catch "";
        c.swe_set_ephe_path(ephe_path_z);

        // set sidereal mode with Lahiri Ayanamsh
        const reference_epoch = 0;
        const initial_ayanamsh = 0;
        c.swe_set_sid_mode(c.SE_SIDM_LAHIRI, reference_epoch, initial_ayanamsh);

        // Without its files, do not search for them at every calculation.
        const swe: @This() = .{ .iflags = c.SEFLG_SWIEPH | c.SEFLG_SIDEREAL };
        if (swe.hasDataFor(jd_j2000)) return swe;
        return .{ .iflags = c.SEFLG_MOSEPH | c.SEFLG_SIDEREAL };
    }

    pub fn deinit(_: *const @This()) void {
        c.swe_close();
    }

    /// The files for the Moon and for the planets each cover some centuries.
    pub fn hasDataFor(self: *const @This(), jd: f64) bool {
        for ([_]Graha{ .moon, .sun }) |graha| {
            var result: [6]f64 = undefined;
            var errmsg: [c.AS_MAXCH]u8 = undefined;
            if (!usedDataFiles(c.swe_calc_ut(jd, bodyNumber(graha), self.iflags, result[0..], &errmsg))) return false;
        }
        return true;
    }

    pub fn calcNextSunrise(self: *const @This(), jd_start: f64, lon: f64, lat: f64) !f64 {
        var jd_sunrise: f64 = 0;

        var lon_lat = [3]f64{ lon, lat, 0 };
        var errmsg: [c.AS_MAXCH]u8 = undefined;

        const ignore_param = 0;
        const retcode = c.swe_rise_trans(jd_start, c.SE_SUN, null, self.iflags, c.SE_CALC_RISE | c.SE_BIT_HINDU_RISING, lon_lat[0..].ptr, ignore_param, ignore_param, &jd_sunrise, &errmsg);

        return switch (retcode) {
            0 => jd_sunrise,
            -2 => Error.NoSunrise,
            else => Error.CalcFailure,
        };
    }

    pub fn getGrahaPosition(self: *const @This(), graha: Graha, jd: f64) !ephemeris.Position {
        var result: [6]f64 = undefined;
        var errmsg: [c.AS_MAXCH]u8 = undefined;
        const retcode = c.swe_calc_ut(jd, bodyNumber(graha), self.iflags | c.SEFLG_SPEED | c.SEFLG_TRUEPOS | c.SEFLG_NOGDEFL, result[0..], &errmsg);
        if (retcode < 0) {
            return Error.CalcFailure;
        }

        if (graha == .ketu) {
            result[0] = @mod(180.0 + result[0], 360);
        }

        return .{ .lon = result[0], .speed = result[3] };
    }

    pub fn getAscendantPosition(self: *const @This(), lon: f64, lat: f64, jd: f64) !ephemeris.Position {
        var cusps: [13]f64 = undefined;
        var cusps_speed: [13]f64 = undefined;
        var ascmc: [10]f64 = undefined;
        var ascmc_speed: [10]f64 = undefined;
        var errmsg: [c.AS_MAXCH]u8 = undefined;

        const retcode = c.swe_houses_ex2(jd, self.iflags, lat, lon, 'W', cusps[0..], ascmc[0..], cusps_speed[0..], ascmc_speed[0..], &errmsg);
        if (retcode < 0) return Error.CalcFailure;

        return .{ .lon = ascmc[0], .speed = ascmc_speed[0] };
    }
};

test "missing data files are noticed" {
    var result: [6]f64 = undefined;
    var errmsg: [c.AS_MAXCH]u8 = undefined;

    // The built-in model gives the same answer as a request without data files.
    const without = c.swe_calc_ut(jd_j2000, c.SE_MOON, c.SEFLG_MOSEPH | c.SEFLG_SIDEREAL, result[0..], &errmsg);
    try testing.expect(!usedDataFiles(without));

    const with = c.swe_calc_ut(jd_j2000, c.SE_MOON, c.SEFLG_SWIEPH | c.SEFLG_SIDEREAL, result[0..], &errmsg);
    try testing.expect(usedDataFiles(with));
}

test "dates beyond the data files are noticed" {
    const swe = Swe.init("");
    defer swe.deinit();
    try testing.expect(swe.hasDataFor(jd_j2000));
    try testing.expect(!swe.hasDataFor(jd_j2000 + 20000 * 365.25));
}

test "calcNextSunrise" {
    const swe = Swe.init("");
    try testing.expect(swe.hasDataFor(jd_j2000));

    const tolerance_1_second = 1.0 / 86400.0;

    // Test Sunrise in Pune on 23 July 2025
    const pune_lon = 73 + 51.0 / 60.0;
    const pune_lat = 18 + 31.0 / 60.0;
    const jd_start = 2460879.5; // midnight UTC on Jul 23.
    const jd_expected = 2460879.529872685; // 06:13:01 local time, as produced by JyotishApp
    const jd_actual = try swe.calcNextSunrise(jd_start, pune_lon, pune_lat);
    try testing.expectApproxEqAbs(jd_expected, jd_actual, tolerance_1_second); // accurate to a second

    // verify that an error occurs if sun is circumpolar
    try testing.expectError(Error.NoSunrise, swe.calcNextSunrise(jd_start, 0, 89));
}

test "getGrahaPosition" {
    const swe = Swe.init("");
    try testing.expect(swe.hasDataFor(jd_j2000));

    const tolerance_lon = 1.0 / 36000.0;
    const tolerance_speed = 1.0 / 100.0;

    const jd = 2460879.5; // midnight UTC on Jul 23.

    const TestCase = struct {
        graha: Graha,
        position: ephemeris.Position,
    };

    // These values are taken from Jyotish App unless specified otherwise.
    const cases = [_]TestCase{
        .{ .graha = .sun, .position = .{ .lon = 96.2101, .speed = 0.9547 } },
        .{ .graha = .moon, .position = .{ .lon = 72.6651, .speed = 14.3096 } },
        .{ .graha = .mars, .position = .{ .lon = 146.5947, .speed = 0.6051 } },
        .{ .graha = .mercury, .position = .{ .lon = 110.4281, .speed = -0.38 } }, // jyotish app speed: -0.345, this value taken from drik
        .{ .graha = .jupiter, .position = .{ .lon = 75.5508, .speed = 0.2202 } },
        .{ .graha = .venus, .position = .{ .lon = 56.4071, .speed = 1.1415 } },
        .{ .graha = .saturn, .position = .{ .lon = 337.6371, .speed = -0.0167 } }, // jyotish app speed: -0.0158, this value taken from drik
        .{ .graha = .rahu, .position = .{ .lon = 326.5334, .speed = -0.053 } },
        .{ .graha = .ketu, .position = .{ .lon = 146.5334, .speed = -0.053 } },
    };

    for (cases) |case| {
        const actual = try swe.getGrahaPosition(case.graha, jd);
        try std.testing.expectApproxEqRel(case.position.lon, actual.lon, tolerance_lon);
        try std.testing.expectApproxEqRel(case.position.speed, actual.speed, tolerance_speed);
    }
}

test "getAscendantPosition" {
    const swe = Swe.init("");
    try testing.expect(swe.hasDataFor(jd_j2000));

    const tolerance_lon = 1.0 / 100.0;
    const tolerance_speed = 1.0 / 100.0;

    // Test Position in Pune on 23 July 2025
    const pune_lon = 73 + 51.0 / 60.0;
    const pune_lat = 18 + 31.0 / 60.0;

    const jd = 2460879.5; // midnight UTC on Jul 23.

    const actual = try swe.getAscendantPosition(pune_lon, pune_lat, jd);
    try std.testing.expectApproxEqRel(86.635, actual.lon, tolerance_lon);
    try std.testing.expectApproxEqRel(321.05, actual.speed, tolerance_speed);
}
