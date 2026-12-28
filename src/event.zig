const std = @import("std");
const testing = std.testing;
const panchanga = @import("panchanga.zig");
const time = @import("time.zig");

/// Something that holds from one Julian day to another, both UTC.
pub const Span = struct {
    begin: f64,
    end: f64,
    event: Event,
};

/// A stretch of time during which the whole panchanga stays the same.
pub const Block = struct {
    /// Unix time.
    begin: i64,
    end: i64,
    panchanga: panchanga.Panchanga,
};

pub const Event = union(enum) {
    wara: struct { wara: panchanga.Wara, tithi: panchanga.Tithi },
    tithi_karana: struct { tithi: panchanga.Tithi, karana: panchanga.Karana },
    yoga: panchanga.Yoga,
    nakshatra: panchanga.Nakshatra,
    visha_ghati,
    ushna_ghati,
    ekargala: panchanga.Nakshatra,
    graha: struct { graha: panchanga.Graha, rashi: panchanga.Rashi, retrograde: bool = false },
    lagna: panchanga.Rashi,

    fn apply(self: Event, p: *panchanga.Panchanga) void {
        switch (self) {
            .wara => |e| {
                p.wara = e.wara;
                p.uday_tithi = e.tithi;
            },
            .tithi_karana => |e| {
                p.tithi = e.tithi;
                p.karana = e.karana;
            },
            .yoga => |yoga| p.yoga = yoga,
            .nakshatra => |nakshatra| p.nakshatra = nakshatra,
            .visha_ghati => p.visha_ghati = true,
            .ushna_ghati => p.ushna_ghati = true,
            .ekargala => |nakshatra| p.ekargala = nakshatra,
            .graha => |e| {
                p.rashis.set(e.graha, e.rashi);
                p.retrograde.setPresent(e.graha, e.retrograde);
            },
            .lagna => |rashi| p.lagna = rashi,
        }
    }
};

const second = 1.0 / 86400.0;

/// Cuts time wherever an event begins or ends, and appends the resulting blocks.
pub fn apply(alloc: std.mem.Allocator, events: []const Span, out: *std.ArrayList(Block)) !void {
    if (events.len == 0) return;

    var cuts: std.ArrayList(i64) = try .initCapacity(alloc, 2 * events.len);
    defer cuts.deinit(alloc);
    for (events) |e| {
        cuts.appendAssumeCapacity(time.unixFromJd(e.begin));
        cuts.appendAssumeCapacity(time.unixFromJd(e.end));
    }
    std.mem.sort(i64, cuts.items, {}, std.sort.asc(i64));

    const first_new = out.items.len;
    try out.ensureUnusedCapacity(alloc, cuts.items.len);
    var begin = cuts.items[0];
    for (cuts.items[1..]) |end| {
        // Boundaries that coincide can be computed a fraction of a second apart
        // and land on neighbouring seconds. Merge them to avoid one-second blocks.
        if (end - begin <= 1) continue;
        out.appendAssumeCapacity(.{ .begin = begin, .end = end, .panchanga = .{} });
        begin = end;
    }

    // Blocks are in order, so each event covers a run of them.
    const blocks = out.items[first_new..];
    for (events) |e| {
        const first = std.sort.lowerBound(Block, blocks, e.begin - 2 * second, beginsAfter);
        for (blocks[first..]) |*block| {
            if (time.jdFromUnix(block.end) > e.end + second) break;
            e.event.apply(&block.panchanga);
        }
    }
}

fn beginsAfter(jd: f64, block: Block) std.math.Order {
    return std.math.order(jd, time.jdFromUnix(block.begin));
}

test "apply" {
    const start = time.jdFromUnix(0) + 0.1 * second;
    const events = [_]Span{
        .{ .begin = start, .end = start + 100 * second, .event = .{ .yoga = .ganda } },
        .{ .begin = start + 100.4 * second, .end = start + 200 * second, .event = .{ .yoga = .vriddhi } },
        .{ .begin = start, .end = start + 101.2 * second, .event = .{ .lagna = .leo } },
        .{ .begin = start + 101.2 * second, .end = start + 200 * second, .event = .{ .lagna = .virgo } },
        .{ .begin = start + 50 * second, .end = start + 150 * second, .event = .visha_ghati },
    };
    var blocks: std.ArrayList(Block) = .empty;
    defer blocks.deinit(testing.allocator);
    try apply(testing.allocator, &events, &blocks);

    // The yoga and the lagna change together, about 100 seconds in.
    const expected = [_]struct { panchanga.Yoga, panchanga.Rashi, bool }{
        .{ .ganda, .leo, false }, .{ .ganda, .leo, true }, .{ .vriddhi, .virgo, true }, .{ .vriddhi, .virgo, false },
    };
    try testing.expectEqual(expected.len, blocks.items.len);
    for (expected, blocks.items, 0..) |want, block, i| {
        try testing.expectEqual(want, .{ block.panchanga.yoga, block.panchanga.lagna, block.panchanga.visha_ghati });
        try testing.expectApproxEqAbs(@as(f64, @floatFromInt(50 * i)), @as(f64, @floatFromInt(block.begin)), 1);
    }
}
