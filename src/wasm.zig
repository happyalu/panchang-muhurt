// WebAssembly entry points, called from web/worker.js.

const std = @import("std");
const api = @import("api.zig");

const alloc = std.heap.c_allocator;
const ephe_path = "/ephe";

var result: []const u8 = "";

export fn allocate(len: usize) ?[*]u8 {
    const buf = alloc.alloc(u8, len) catch return null;
    return buf.ptr;
}

export fn release(ptr: [*]u8, len: usize) void {
    alloc.free(ptr[0..len]);
}

export fn isSwiephAvailable() bool {
    return api.isSwiephAvailable(ephe_path);
}

/// Returns the address of the JSON response, which is resultLength() bytes
/// long and stays valid until the next call.
export fn getPanchanga(ptr: [*]const u8, len: usize) [*]const u8 {
    if (result.ptr != api.error_json.ptr) alloc.free(result);
    result = compute(ptr[0..len]) catch api.error_json;
    return result.ptr;
}

export fn resultLength() usize {
    return result.len;
}

fn compute(input_json: []const u8) ![]const u8 {
    var output: std.Io.Writer.Allocating = .init(alloc);
    defer output.deinit();
    try api.getPanchanga(alloc, ephe_path, input_json, &output.writer);
    return output.toOwnedSlice();
}
