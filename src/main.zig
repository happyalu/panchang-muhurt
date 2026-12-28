// The page with its style sheet and scripts inlined, as webui serves one file.
const page_html: [:0]const u8 = blk: {
    var html: []const u8 = @embedFile("ui/index.html");
    html = inlined(html, "<link rel=\"stylesheet\" href=\"style.css\" />", "<style>", @embedFile("ui/style.css"), "</style>");
    html = inlined(html, "<script src=\"vue.js\"></script>", "<script>", @embedFile("ui/vendor/vue.js"), "</script>");
    html = inlined(html, "<script src=\"tz-lookup.js\"></script>", "<script>", @embedFile("ui/vendor/tz-lookup.js"), "</script>");
    // This script needs the page to exist, so it goes last.
    html = inlined(html, "<script defer src=\"app.js\"></script>", "", "", "");
    html = inlined(html, "</body>", "<script>", @embedFile("ui/app.js"), "</script></body>");
    break :blk html ++ "";
};

fn inlined(comptime html: []const u8, comptime tag: []const u8, comptime open: []const u8, comptime content: []const u8, comptime close: []const u8) []const u8 {
    @setEvalBranchQuota(10_000_000);
    if (std.mem.indexOf(u8, content, "</script") != null) @compileError("inlined file would end its script tag early");
    const at = std.mem.indexOf(u8, html, tag) orelse @compileError("missing from index.html: " ++ tag);
    return html[0..at] ++ open ++ content ++ close ++ html[at + tag.len ..];
}

var panchang_window: webui = undefined;
var muhurt_window: webui = undefined;

var alloc: std.mem.Allocator = undefined;
var io: std.Io = undefined;

// webui answers each request on its own thread, but on Windows and macOS all
// threads share the state of Swiss Ephemeris. Hold this while using the engine.
var engine_mutex: std.Io.Mutex = .init;

// Folder that may contain the Swiss Ephemeris data files.
var ephe_path: []const u8 = undefined;

pub fn main(init: std.process.Init) !void {
    alloc = init.gpa;
    io = init.io;

    const exe_path = try std.process.executableDirPathAlloc(io, alloc);
    defer alloc.free(exe_path);
    ephe_path = try std.fs.path.join(alloc, &[_][]const u8{ exe_path, "ephe" });
    defer alloc.free(ephe_path);

    panchang_window = try webui.newWindow();
    muhurt_window = try webui.newWindow();

    var win = try webui.newWindow();
    _ = try win.binding("getPanchanga", getPanchanga);
    _ = try win.binding("isSwiephAvailable", isSwiephAvailable);
    // Browsers keep settings per address, so use the same port each time if it is free.
    win.setPort(47825) catch {};
    _ = try win.show(page_html);

    //std.debug.print("{d}\n", .{try webui.getPort(win)});

    webui.wait();
}

fn isSwiephAvailable(e: *webui.Event) void {
    engine_mutex.lockUncancelable(io);
    defer engine_mutex.unlock(io);

    e.returnBool(api.isSwiephAvailable(ephe_path));
}

fn getPanchanga(e: *webui.Event, input_json: [:0]const u8) void {
    engine_mutex.lockUncancelable(io);
    defer engine_mutex.unlock(io);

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
