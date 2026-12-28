// WebAssembly entry points, called from web/worker.js.

const std = @import("std");
const api = @import("api.zig");

const alloc = std.heap.c_allocator;
const ephe_path = "/ephe";

var reply: []const u8 = "";

export fn allocate(len: usize) ?[*]u8 {
    const buf = alloc.alloc(u8, len) catch return null;
    return buf.ptr;
}

export fn release(ptr: [*]u8, len: usize) void {
    alloc.free(ptr[0..len]);
}

/// Answers a request and returns the address of the reply, which is
/// replyLength() bytes long and stays valid until the next call. The reply is
/// empty if there was not enough memory.
export fn call(ptr: [*]const u8, len: usize) [*]const u8 {
    alloc.free(reply);
    reply = answer(ptr[0..len]) catch "";
    return reply.ptr;
}

export fn replyLength() usize {
    return reply.len;
}

fn answer(request: []const u8) ![]const u8 {
    var output: std.Io.Writer.Allocating = .init(alloc);
    defer output.deinit();
    try api.call(alloc, ephe_path, request, &output.writer);
    return output.toOwnedSlice();
}
