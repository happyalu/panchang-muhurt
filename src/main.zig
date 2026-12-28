const std = @import("std");
const api = @import("api.zig");
const webui = @import("webui");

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

    var win = try webui.newWindow();
    _ = try win.binding("callEngine", callEngine);
    // Browsers keep settings per address, so use the same port each time if it is free.
    win.setPort(47825) catch {};
    _ = try win.show(page_html);

    webui.wait();
}

fn callEngine(e: *webui.Event, request: [:0]const u8) void {
    engine_mutex.lockUncancelable(io);
    defer engine_mutex.unlock(io);

    const reply = answer(request) catch return e.returnString("");
    defer alloc.free(reply);
    e.returnString(reply);
}

fn answer(request: []const u8) ![:0]u8 {
    var reply: std.Io.Writer.Allocating = .init(alloc);
    defer reply.deinit();
    try api.call(alloc, ephe_path, request, &reply.writer);
    return reply.toOwnedSliceSentinel(0);
}
