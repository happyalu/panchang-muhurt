const panchang_html = @embedFile("ui/panchang.html");

var panchang_window: webui = undefined;
var muhurt_window: webui = undefined;

var alloc: std.mem.Allocator = undefined;

// Folder that may contain the Swiss Ephemeris data files.
var ephe_path: []const u8 = undefined;

pub fn main(init: std.process.Init) !void {
    alloc = init.gpa;

    const exe_path = try std.process.executableDirPathAlloc(init.io, alloc);
    defer alloc.free(exe_path);
    ephe_path = try std.fs.path.join(alloc, &[_][]const u8{ exe_path, "ephe" });
    defer alloc.free(ephe_path);

    panchang_window = try webui.newWindow();
    muhurt_window = try webui.newWindow();

    var win = try webui.newWindow();
    _ = try win.binding("getPanchanga", getPanchanga);
    _ = try win.binding("isSwiephAvailable", isSwiephAvailable);
    //_ = try win.showBrowser(panchang_html, .AnyBrowser);
    _ = try win.show(panchang_html);

    //std.debug.print("{d}\n", .{try webui.getPort(win)});

    webui.wait();
}

fn isSwiephAvailable(e: *webui.Event) void {
    const eph = ephemeris.Swe.init(ephe_path) catch {
        return e.returnBool(false);
    };
    defer eph.deinit();
    e.returnBool(!eph.isMoshierFallback());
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

fn getPanchangaWrapped(input_json: [:0]const u8, sb: *std.Io.Writer) !void {
    //std.debug.print("{s}\n", .{input_json});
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
        try sb.writeByte(0);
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
    try sb.writeByte(0);
}

fn getPanchanga(e: *webui.Event, input_json: [:0]const u8) void {
    var output: std.Io.Writer.Allocating = .init(alloc);
    defer output.deinit();

    getPanchangaWrapped(input_json, &output.writer) catch {
        //std.debug.print("{any}", .{err});
        e.returnString("{\"err\": true}");
        return;
    };

    const json = output.written();
    e.returnString(json[0 .. json.len - 1 :0]);
}

const std = @import("std");
const panchanga = @import("panchanga.zig");
const ephemeris = @import("ephemeris/ephemeris.zig");
const time = @import("time.zig");
const computer = @import("computer.zig");
const webui = @import("webui");
