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
    e.returnBool(api.isSwiephAvailable(ephe_path));
}

fn getPanchanga(e: *webui.Event, input_json: [:0]const u8) void {
    var output: std.Io.Writer.Allocating = .init(alloc);
    defer output.deinit();

    api.getPanchanga(alloc, ephe_path, input_json, &output.writer) catch return e.returnString(api.error_json);
    const json = output.toOwnedSliceSentinel(0) catch return e.returnString(api.error_json);
    defer alloc.free(json);
    e.returnString(json);
}

const std = @import("std");
const api = @import("api.zig");
const webui = @import("webui");
