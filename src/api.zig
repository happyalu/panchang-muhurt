// Backend calls used by the UI, shared by the desktop and web versions.

const std = @import("std");
const panchanga = @import("panchanga.zig");
const ephemeris = @import("ephemeris/ephemeris.zig");
const time = @import("time.zig");
const computer = @import("computer.zig");

pub const error_json = "{\"err\": true}";

/// Whether the Swiss Ephemeris data files were found in ephe_path.
pub fn isSwiephAvailable(ephe_path: []const u8) bool {
    const eph = ephemeris.Swe.init(ephe_path) catch return false;
    defer eph.deinit();
    return !eph.isMoshierFallback();
}

const UserInput = struct {
    lat: f64,
    lon: f64,
    start_date: []const u8,
    end_date: []const u8,
    tz: f64,
    max_results: u32,
    mode: u1,
    filters: panchanga.DoshaOptions,
};

/// Handles one request from the UI: takes JSON and writes JSON.
pub fn getPanchanga(alloc: std.mem.Allocator, ephe_path: []const u8, input_json: []const u8, sb: *std.Io.Writer) !void {
    const input = try std.json.parseFromSlice(UserInput, alloc, input_json, .{});
    defer input.deinit();

    const date_str = input.value.start_date;
    var parts = std.mem.splitAny(u8, date_str, "-");
    const year_str = parts.next() orelse return error.InvalidDate;
    const month_str = parts.next() orelse return error.InvalidDate;
    const day_str = parts.next() orelse return error.InvalidDate;

    const year = try std.fmt.parseInt(i32, year_str, 10);
    const month = try std.fmt.parseInt(u4, month_str, 10);
    const day = try std.fmt.parseInt(u5, day_str, 10);

    const d1 = time.Time.fromTimestamp(.{ .y = year, .m = month, .d = day, .tz = input.value.tz });

    const eph = try ephemeris.Swe.init(ephe_path);
    defer eph.deinit();

    var comp = computer.Computer(ephemeris.Swe).init(eph, alloc);
    defer comp.deinit();

    if (input.value.mode == 0) {
        try comp.compute(.{ .begin = d1, .end = d1, .lat = input.value.lat, .lon = input.value.lon });
        const p = try comp.results(.{ .remove_dushit = false, .dosha_options = input.value.filters });
        try std.json.Stringify.value(.{ .data = p, .err = false }, .{}, sb);
        return;
    }

    const end_date_str = input.value.end_date;
    parts = std.mem.splitAny(u8, end_date_str, "-");
    const end_year_str = parts.next() orelse return error.InvalidDate;
    const end_month_str = parts.next() orelse return error.InvalidDate;
    const end_day_str = parts.next() orelse return error.InvalidDate;

    const end_year = try std.fmt.parseInt(i32, end_year_str, 10);
    const end_month = try std.fmt.parseInt(u4, end_month_str, 10);
    const end_day = try std.fmt.parseInt(u5, end_day_str, 10);

    const d2 = time.Time.fromTimestamp(.{ .y = end_year, .m = end_month, .d = end_day, .tz = input.value.tz });

    var s = d1;
    var e = d2;
    if (s.jdn() > e.jdn()) {
        s = d2;
        e = d1;
    }

    try comp.compute(.{ .begin = s, .end = e, .lat = input.value.lat, .lon = input.value.lon });
    const p = try comp.results(.{ .remove_dushit = true, .dosha_options = input.value.filters });

    try std.json.Stringify.value(.{ .data = p, .err = false }, .{}, sb);
}
