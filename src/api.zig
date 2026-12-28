//! The engine's API, shared by the desktop and web versions. Requests and
//! replies are JSON. All times are Unix time in UTC.
//!
//! Request: {"blocks": BlocksRequest}
//! Reply:   {"ok": {"ephemeris": "swiss" or "built_in", "blocks": [...]}}
//!       or {"error": {"code": ErrorCode, "message": "..."}}
//!
//! See ReplyBlock for what a block holds. Everything is named as in
//! panchanga.zig. "built_in" means that the data files are missing for these
//! dates, so times can be a few seconds out.

const std = @import("std");
const computer = @import("computer.zig");
const event = @import("event.zig");
const panchanga = @import("panchanga.zig");
const time = @import("time.zig");
const Ephemeris = @import("ephemeris/ephemeris.zig").Ephemeris;

const Request = union(enum) {
    blocks: BlocksRequest,
};

const BlocksRequest = struct {
    /// Covers each Vedic day whose sunrise is from this time on, and before until.
    from: i64,
    until: i64,
    /// Seconds. Only used to find the local weekday at sunrise.
    utc_offset: i32,
    place: struct { lat: f64, lon: f64 },
    /// Leave out the blocks that have a dosha.
    only_clear: bool = false,
    avoid: panchanga.Avoid = .{},

    /// Says what is wrong, or returns null.
    fn problem(self: BlocksRequest) ?[]const u8 {
        // Years 1 to 9999.
        if (self.from < -62135596800 or self.until > 253402300800) return "from and until must be between the years 1 and 9999";
        if (self.from >= self.until) return "from must be before until";
        if (self.until - self.from > max_years * 366 * 86400) return std.fmt.comptimePrint("from and until must be at most {d} years apart", .{max_years});
        if (@abs(self.utc_offset) > 16 * 3600) return "utc_offset must be within 16 hours";
        if (!(@abs(self.place.lat) <= 90)) return "place.lat must be between -90 and 90";
        if (!(@abs(self.place.lon) <= 180)) return "place.lon must be between -180 and 180";
        for (self.avoid.chandrabala_houses) |house| {
            if (house < 1 or house > 12) return "avoid.chandrabala_houses must be between 1 and 12";
        }
        for (self.avoid.occupied_houses) |house| {
            if (house < 1 or house > 12) return "avoid.occupied_houses must be between 1 and 12";
        }
        return null;
    }
};

/// Keeps a mistyped date from keeping the engine busy for hours.
const max_years = 5;

const ErrorCode = enum { invalid_request, no_sunrise, calculation_failed };

/// Answers one request. Problems with the request or the calculation are part
/// of the reply; only running out of memory or space is returned as an error.
pub fn call(alloc: std.mem.Allocator, ephe_path: []const u8, request_json: []const u8, reply: *std.Io.Writer) error{ OutOfMemory, WriteFailed }!void {
    var scanner: std.json.Scanner = .initCompleteInput(alloc, request_json);
    defer scanner.deinit();
    var diagnostics: std.json.Diagnostics = .{};
    scanner.enableDiagnostics(&diagnostics);

    const request = std.json.parseFromTokenSource(Request, alloc, &scanner, .{}) catch |err| {
        if (err == error.OutOfMemory) return error.OutOfMemory;
        var buf: [128]u8 = undefined;
        const message = std.mem.print(&buf, "{s} at byte {d}", .{ @errorName(err), diagnostics.getByteOffset() }) catch @errorName(err);
        return writeError(reply, .invalid_request, message);
    };
    defer request.deinit();

    switch (request.value) {
        .blocks => |blocks| {
            if (blocks.problem()) |message| return writeError(reply, .invalid_request, message);
            answerBlocks(alloc, ephe_path, blocks, reply) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.WriteFailed => return error.WriteFailed,
                error.NoSunrise => return writeError(reply, .no_sunrise, "The Sun does not rise every day at this place on these dates."),
                error.CalcFailure => return writeError(reply, .calculation_failed, "The positions could not be calculated for this place and these dates."),
            };
        },
    }
}

fn answerBlocks(alloc: std.mem.Allocator, ephe_path: []const u8, request: BlocksRequest, reply: *std.Io.Writer) !void {
    const eph = Ephemeris.init(ephe_path);
    defer eph.deinit();

    var comp: computer.Computer = .init(eph, alloc);
    defer comp.deinit();

    // Nothing is written before the calculation has succeeded.
    const blocks = try comp.compute(.{
        .from = request.from,
        .until = request.until,
        .utc_offset = request.utc_offset,
        .lat = request.place.lat,
        .lon = request.place.lon,
    });

    var json: std.json.Stringify = .{ .writer = reply };
    try json.beginObject();
    try json.objectField("ok");
    try json.beginObject();
    try json.objectField("ephemeris");
    try json.write(if (eph.hasDataFor(time.jdFromUnix(request.from)) and eph.hasDataFor(time.jdFromUnix(request.until))) "swiss" else "built_in");
    try json.objectField("blocks");
    try json.beginArray();
    // Blocks also end where only a dosha that nobody avoids does. Join those.
    var last: ?ReplyBlock = null;
    for (blocks) |block| {
        const next: ReplyBlock = .init(block, request.avoid);
        if (request.only_clear and next.doshas.count() > 0) continue;
        if (last) |*previous| {
            if (previous.join(next)) continue;
            try previous.write(&json);
        }
        last = next;
    }
    if (last) |block| try block.write(&json);
    try json.endArray();
    try json.endObject();
    try json.endObject();
}

const ReplyBlock = struct {
    begin: i64,
    end: i64,
    panchanga: panchanga.Panchanga,
    doshas: std.EnumSet(panchanga.Dosha),

    fn init(block: event.Block, avoid: panchanga.Avoid) ReplyBlock {
        var self: ReplyBlock = .{
            .begin = block.begin,
            .end = block.end,
            .panchanga = block.panchanga,
            .doshas = block.panchanga.doshas(avoid),
        };
        // These only show as doshas, so they should not tell blocks apart.
        self.panchanga.visha_ghati = false;
        self.panchanga.ushna_ghati = false;
        self.panchanga.ekargala = .ashwini;
        return self;
    }

    /// Extends this block if the next one follows it and says the same.
    fn join(self: *ReplyBlock, next: ReplyBlock) bool {
        if (self.end != next.begin or !std.meta.eql(self.panchanga, next.panchanga) or !self.doshas.eql(next.doshas)) return false;
        self.end = next.end;
        return true;
    }

    fn write(self: ReplyBlock, json: *std.json.Stringify) !void {
        const p = self.panchanga;
        try json.beginObject();
        try writeField(json, "begin", self.begin);
        try writeField(json, "end", self.end);
        try writeField(json, "wara", p.wara);
        try writeField(json, "uday_tithi", p.uday_tithi);
        try writeField(json, "tithi", p.tithi);
        try writeField(json, "nakshatra", p.nakshatra);
        try writeField(json, "yoga", p.yoga);
        try writeField(json, "karana", p.karana);
        try writeField(json, "lagna", p.lagna);

        try json.objectField("grahas");
        try json.beginObject();
        for (std.enums.values(panchanga.Graha)) |graha| try writeField(json, @tagName(graha), p.rashis.get(graha));
        try json.endObject();

        try writeSet(json, "retrograde", panchanga.Graha, p.retrograde);
        try writeSet(json, "doshas", panchanga.Dosha, self.doshas);
        try json.endObject();
    }
};

fn writeField(json: *std.json.Stringify, name: []const u8, value: anytype) !void {
    try json.objectField(name);
    try json.write(value);
}

fn writeSet(json: *std.json.Stringify, name: []const u8, comptime E: type, set: std.EnumSet(E)) !void {
    try json.objectField(name);
    try json.beginArray();
    var iter = set.iterator();
    while (iter.next()) |item| try json.write(item);
    try json.endArray();
}

fn writeError(reply: *std.Io.Writer, code: ErrorCode, message: []const u8) error{WriteFailed}!void {
    try std.json.Stringify.value(.{ .@"error" = .{ .code = code, .message = message } }, .{}, reply);
}

const testing = std.testing;

fn expectReply(expected: []const u8, request: []const u8) !void {
    var reply: std.Io.Writer.Allocating = .init(testing.allocator);
    defer reply.deinit();
    try call(testing.allocator, "", request, &reply.writer);
    try testing.expectEqualStrings(expected, reply.written());
}

test "blocks" {
    // The clear times with a movable lagna on 14 January 2026 in Pune.
    try expectReply(
        \\{"ok":{"ephemeris":"swiss","blocks":[{"begin":1768400711,"end":1768402556,"wara":"wednesday","uday_tithi":"krishna_11","tithi":"krishna_12","nakshatra":"anuradha","yoga":"vriddhi","karana":"kaulava","lagna":"cancer","grahas":{"sun":"capricorn","moon":"scorpio","mars":"sagittarius","mercury":"sagittarius","jupiter":"gemini","venus":"capricorn","saturn":"pisces","rahu":"aquarius","ketu":"leo"},"retrograde":["jupiter","rahu","ketu"],"doshas":[]},{"begin":1768441253,"end":1768441414,"wara":"wednesday","uday_tithi":"krishna_11","tithi":"krishna_12","nakshatra":"jyeshtha","yoga":"vriddhi","karana":"taitila","lagna":"capricorn","grahas":{"sun":"capricorn","moon":"scorpio","mars":"sagittarius","mercury":"sagittarius","jupiter":"gemini","venus":"capricorn","saturn":"pisces","rahu":"aquarius","ketu":"leo"},"retrograde":["jupiter","rahu","ketu"],"doshas":[]}]}}
    ,
        \\{"blocks":{"from":1768329000,"until":1768415400,"utc_offset":19800,"place":{"lat":18.52,"lon":73.86},"only_clear":true,"avoid":{"doshas":["krakacha_yoga","rikta_tithi","sthira_karana","vishti_karana","visha_ghati","ushna_ghati","sun_in_jupiter_sign","ekargala"],"yogas":["ganda"],"lagnas":["fixed","dual"]}}}
    );
}

test "invalid requests" {
    const cases = [_][2][]const u8{
        .{ "", "UnexpectedEndOfInput at byte 0" },
        .{ "{\"blocks\":{\"fro", "UnexpectedEndOfInput at byte 15" },
        .{ "{\"charts\":{}}", "UnknownField at byte 9" },
        .{ blocksRequest("\"from\":5,\"until\":5", "18", "[4]"), "from must be before until" },
        .{ blocksRequest("\"from\":0,\"until\":999999999999", "18", "[4]"), "from and until must be between the years 1 and 9999" },
        .{ blocksRequest("\"from\":0,\"until\":200000000", "18", "[4]"), "from and until must be at most 5 years apart" },
        .{ blocksRequest("\"from\":0,\"until\":5", "90.5", "[4]"), "place.lat must be between -90 and 90" },
        .{ blocksRequest("\"from\":0,\"until\":5", "18", "[0]"), "avoid.chandrabala_houses must be between 1 and 12" },
    };
    for (cases) |case| {
        var reply: std.Io.Writer.Allocating = .init(testing.allocator);
        defer reply.deinit();
        try call(testing.allocator, "", case[0], &reply.writer);

        const Reply = struct { @"error": struct { code: ErrorCode, message: []const u8 } };
        const parsed = try std.json.parseFromSlice(Reply, testing.allocator, reply.written(), .{});
        defer parsed.deinit();
        try testing.expectEqual(.invalid_request, parsed.value.@"error".code);
        try testing.expectEqualStrings(case[1], parsed.value.@"error".message);
    }
}

fn blocksRequest(comptime times: []const u8, comptime lat: []const u8, comptime houses: []const u8) []const u8 {
    return "{\"blocks\":{" ++ times ++ ",\"utc_offset\":0,\"place\":{\"lat\":" ++ lat ++ ",\"lon\":0},\"avoid\":{\"chandrabala_houses\":" ++ houses ++ "}}}";
}

test "no sunrise" {
    // Tromsø, 21 June 2026.
    try expectReply(
        \\{"error":{"code":"no_sunrise","message":"The Sun does not rise every day at this place on these dates."}}
    ,
        \\{"blocks":{"from":1781992800,"until":1782079200,"utc_offset":7200,"place":{"lat":69.65,"lon":18.96}}}
    );
}
