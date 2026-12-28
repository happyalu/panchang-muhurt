const std = @import("std");
const testing = std.testing;

pub const Rashi = enum {
    aries,
    taurus,
    gemini,
    cancer,
    leo,
    virgo,
    libra,
    scorpio,
    sagittarius,
    capricorn,
    aquarius,
    pisces,

    pub fn quality(self: Rashi) RashiQuality {
        return switch (self) {
            .aries, .cancer, .libra, .capricorn => .movable,
            .taurus, .leo, .scorpio, .aquarius => .fixed,
            .gemini, .virgo, .sagittarius, .pisces => .dual,
        };
    }
};

pub const RashiQuality = enum { movable, fixed, dual };

pub const Graha = enum { sun, moon, mars, mercury, jupiter, venus, saturn, rahu, ketu };

pub const Tithi = enum {
    shukla_1,
    shukla_2,
    shukla_3,
    shukla_4,
    shukla_5,
    shukla_6,
    shukla_7,
    shukla_8,
    shukla_9,
    shukla_10,
    shukla_11,
    shukla_12,
    shukla_13,
    shukla_14,
    pournima,
    krishna_1,
    krishna_2,
    krishna_3,
    krishna_4,
    krishna_5,
    krishna_6,
    krishna_7,
    krishna_8,
    krishna_9,
    krishna_10,
    krishna_11,
    krishna_12,
    krishna_13,
    krishna_14,
    amavasya,
};

pub const Nakshatra = enum {
    ashwini,
    bharani,
    krittika,
    rohini,
    mrigashira,
    ardra,
    punarvasu,
    pushya,
    ashlesha,
    magha,
    purva_phalguni,
    uttara_phalguni,
    hasta,
    chitra,
    swati,
    vishakha,
    anuradha,
    jyeshtha,
    moola,
    purva_ashadha,
    uttara_ashadha,
    shravana,
    dhanishtha,
    shatabhisha,
    purva_bhadrapada,
    uttara_bhadrapada,
    revati,

    pub fn getGhatiBoundaries(self: Nakshatra) struct { visha: [2]f64, ushna: [2]f64 } {
        const ghati_array = [_]@TypeOf(getGhatiBoundaries(self)){
            .{ .visha = .{ 50, 54 }, .ushna = .{ 7.5, 15 } }, // 1
            .{ .visha = .{ 24, 28 }, .ushna = .{ 55, 60 } }, // 2
            .{ .visha = .{ 30, 34 }, .ushna = .{ 21, 30 } }, // 3
            .{ .visha = .{ 40, 44 }, .ushna = .{ 7.5, 15 } }, // 4
            .{ .visha = .{ 14, 18 }, .ushna = .{ 55, 60 } }, // 5
            .{ .visha = .{ 11, 15 }, .ushna = .{ 21, 30 } }, // 6
            .{ .visha = .{ 30, 34 }, .ushna = .{ 7.5, 15 } }, // 7
            .{ .visha = .{ 20, 24 }, .ushna = .{ 55, 60 } }, // 8
            .{ .visha = .{ 32, 36 }, .ushna = .{ 21, 30 } }, // 9
            .{ .visha = .{ 30, 34 }, .ushna = .{ 7.5, 15 } }, // 10
            .{ .visha = .{ 20, 24 }, .ushna = .{ 55, 60 } }, // 11
            .{ .visha = .{ 18, 22 }, .ushna = .{ 21, 30 } }, // 12
            .{ .visha = .{ 22, 26 }, .ushna = .{ 7.5, 15 } }, // 13
            .{ .visha = .{ 20, 24 }, .ushna = .{ 55, 60 } }, // 14
            .{ .visha = .{ 14, 18 }, .ushna = .{ 21, 30 } }, // 15
            .{ .visha = .{ 14, 18 }, .ushna = .{ 1, 8 } }, // 16
            .{ .visha = .{ 10, 14 }, .ushna = .{ 52, 60 } }, // 17
            .{ .visha = .{ 14, 18 }, .ushna = .{ 20, 30 } }, // 18
            .{ .visha = .{ 20, 24 }, .ushna = .{ 1, 8 } }, // 19
            .{ .visha = .{ 24, 28 }, .ushna = .{ 52, 60 } }, // 20
            .{ .visha = .{ 20, 24 }, .ushna = .{ 20, 30 } }, // 21
            .{ .visha = .{ 10, 14 }, .ushna = .{ 1, 8 } }, // 22
            .{ .visha = .{ 10, 14 }, .ushna = .{ 52, 60 } }, // 23
            .{ .visha = .{ 18, 22 }, .ushna = .{ 20, 30 } }, // 24
            .{ .visha = .{ 16, 20 }, .ushna = .{ 1, 8 } }, // 25
            .{ .visha = .{ 24, 28 }, .ushna = .{ 52, 60 } }, // 26
            .{ .visha = .{ 30, 34 }, .ushna = .{ 20, 30 } }, // 27
        };

        return ghati_array[@backingInt(self)];
    }
};

pub const Yoga = enum {
    vishkambha,
    priti,
    ayushman,
    saubhagya,
    shobhana,
    atiganda,
    sukarma,
    dhriti,
    shoola,
    ganda,
    vriddhi,
    dhruva,
    vyaghata,
    harshana,
    vajra,
    siddhi,
    vyatipata,
    variyan,
    parigha,
    shiva,
    siddha,
    sadhya,
    shubha,
    shukla,
    brahma,
    indra,
    vaidhriti,
};

pub const Karana = enum {
    bava,
    balava,
    kaulava,
    taitila,
    gara,
    vanija,
    vishti,
    shakuni,
    chatushpada,
    naga,
    kimstughna,

    // There are 60 Karana for the 0--360 moon-sun difference. Based on this index, identify the Karana.
    pub fn fromIdx(idx: u6) Karana {
        switch (idx) {
            57 => return Karana.shakuni,
            58 => return Karana.chatushpada,
            59 => return Karana.naga,
            0 => return Karana.kimstughna,
            else => {},
        }

        return @fromBackingInt(@intCast((idx - 1) % 7));
    }
};

test "karana" {
    try testing.expectEqual(Karana.kimstughna, Karana.fromIdx(0));
    try testing.expectEqual(Karana.balava, Karana.fromIdx(9));
    try testing.expectEqual(Karana.kaulava, Karana.fromIdx(24));
    try testing.expectEqual(Karana.vishti, Karana.fromIdx(28));
    try testing.expectEqual(Karana.taitila, Karana.fromIdx(46));
    try testing.expectEqual(Karana.taitila, Karana.fromIdx(53));
    try testing.expectEqual(Karana.vishti, Karana.fromIdx(56));
}

pub const Wara = enum {
    sunday,
    monday,
    tuesday,
    wednesday,
    thursday,
    friday,
    saturday,
};

/// A reason to avoid a time.
pub const Dosha = enum {
    krakacha_yoga,
    rikta_tithi,
    sthira_karana,
    vishti_karana,
    yoga,
    tarabala,
    nakshatra,
    chandrabala,
    visha_ghati,
    ushna_ghati,
    sun_in_jupiter_sign,
    lagna,
    ekargala,
    occupied_house,
};

/// The doshas that are simply on or off. The others come from the lists in Avoid.
pub const Rule = enum {
    krakacha_yoga,
    rikta_tithi,
    sthira_karana,
    vishti_karana,
    visha_ghati,
    ushna_ghati,
    sun_in_jupiter_sign,
    ekargala,
};

/// What the user wants to avoid.
pub const Avoid = struct {
    doshas: []const Rule = &.{},
    yogas: []const Yoga = &.{},
    nakshatras: []const Nakshatra = &.{},
    lagnas: []const RashiQuality = &.{},
    /// Houses from the lagna, from 1 to 12, that should have no graha in them.
    occupied_houses: []const u4 = &.{},

    /// Everyone who needs good tarabala and chandrabala.
    birth_nakshatras: []const Nakshatra = &.{},
    birth_rashis: []const Rashi = &.{},
    /// Houses from the birth rashi, from 1 to 12, where the Moon is weak.
    chandrabala_houses: []const u4 = &.{ 4, 8, 12 },
};

pub const Panchanga = struct {
    wara: Wara = .sunday,
    uday_tithi: Tithi = .shukla_1,
    tithi: Tithi = .shukla_1,
    nakshatra: Nakshatra = .ashwini,
    yoga: Yoga = .vishkambha,
    karana: Karana = .bava,

    visha_ghati: bool = false,
    ushna_ghati: bool = false,
    ekargala: Nakshatra = .ashwini,

    lagna: Rashi = .aries,
    rashis: std.EnumArray(Graha, Rashi) = .initFill(.aries),
    retrograde: std.EnumSet(Graha) = .empty,

    pub fn doshas(self: Panchanga, avoid: Avoid) std.EnumSet(Dosha) {
        var found: std.EnumSet(Dosha) = .empty;

        for (avoid.doshas) |rule| switch (rule) {
            .krakacha_yoga => if (self.isKrakacha()) found.insert(.krakacha_yoga),
            .rikta_tithi => if (self.isRikta()) found.insert(.rikta_tithi),
            .sthira_karana => switch (self.karana) {
                .kimstughna, .naga, .chatushpada, .shakuni => found.insert(.sthira_karana),
                else => {},
            },
            .vishti_karana => if (self.karana == .vishti) found.insert(.vishti_karana),
            .visha_ghati => if (self.visha_ghati) found.insert(.visha_ghati),
            .ushna_ghati => if (self.ushna_ghati) found.insert(.ushna_ghati),
            .sun_in_jupiter_sign => switch (self.rashis.get(.sun)) {
                .sagittarius, .pisces => found.insert(.sun_in_jupiter_sign),
                else => {},
            },
            .ekargala => if (self.isEkargala()) found.insert(.ekargala),
        };

        for (avoid.yogas) |yoga| if (self.yoga == yoga) found.insert(.yoga);
        for (avoid.nakshatras) |nakshatra| if (self.nakshatra == nakshatra) found.insert(.nakshatra);
        for (avoid.lagnas) |quality| if (self.lagna.quality() == quality) found.insert(.lagna);
        for (avoid.occupied_houses) |house| if (self.isOccupied(house)) found.insert(.occupied_house);

        for (avoid.birth_nakshatras) |birth| switch (stepsBetween(birth, self.nakshatra) % 9) {
            0, 2, 4, 6 => found.insert(.tarabala),
            else => {},
        };
        for (avoid.birth_rashis) |birth| {
            const house = stepsBetween(birth, self.rashis.get(.moon)) + 1;
            for (avoid.chandrabala_houses) |bad| if (house == bad) found.insert(.chandrabala);
        }

        return found;
    }

    fn isKrakacha(self: Panchanga) bool {
        const tithi: usize = @backingInt(self.uday_tithi);
        const wara: usize = @backingInt(self.wara);
        return tithi % 15 + wara + 2 == 13;
    }

    fn isRikta(self: Panchanga) bool {
        const tithi: usize = @backingInt(self.uday_tithi);
        return self.uday_tithi == .amavasya or (tithi + 1) % 5 == 4;
    }

    /// Houses count from the lagna, which is in house 1.
    fn isOccupied(self: Panchanga, house: u4) bool {
        for (self.rashis.values) |rashi| {
            if (stepsBetween(self.lagna, rashi) + 1 == house) return true;
        }
        return false;
    }

    fn isEkargala(self: Panchanga) bool {
        return switch (stepsBetween(self.ekargala, self.nakshatra)) {
            0, 1, 6, 9, 13, 15, 17, 19, 20 => true,
            else => false,
        };
    }
};

/// Steps forward around the zodiac between two nakshatras or two rashis.
fn stepsBetween(from: anytype, to: @TypeOf(from)) usize {
    const count = std.enums.values(@TypeOf(from)).len;
    const start: usize = @backingInt(from);
    const end: usize = @backingInt(to);
    return (end + count - start) % count;
}

test "panchanga dosha" {
    var p = Panchanga{};

    {
        p.wara = .monday;
        p.uday_tithi = .krishna_11;
        try testing.expect(p.doshas(.{ .doshas = &.{.krakacha_yoga} }).contains(.krakacha_yoga));

        p.wara = .saturday;
        p.uday_tithi = .shukla_6;
        try testing.expect(p.doshas(.{ .doshas = &.{.krakacha_yoga} }).contains(.krakacha_yoga));
    }

    {
        p.uday_tithi = .shukla_9;
        try testing.expect(p.doshas(.{ .doshas = &.{.rikta_tithi} }).contains(.rikta_tithi));
    }

    {
        p.karana = .shakuni;
        try testing.expect(p.doshas(.{ .doshas = &.{.sthira_karana} }).contains(.sthira_karana));
    }

    {
        p.karana = .vishti;
        try testing.expect(p.doshas(.{ .doshas = &.{.vishti_karana} }).contains(.vishti_karana));
    }

    {
        p.nakshatra = .vishakha;
        const bad_list = [_]Nakshatra{ .ashwini, .krittika, .mrigashira, .punarvasu, .magha, .uttara_phalguni, .chitra, .vishakha, .moola, .uttara_ashadha, .dhanishtha, .purva_bhadrapada };
        const good_list = [_]Nakshatra{ .bharani, .rohini, .ardra, .pushya, .ashlesha, .purva_phalguni, .hasta, .swati, .anuradha, .jyeshtha, .purva_ashadha, .shravana, .shatabhisha, .uttara_bhadrapada, .revati };

        for (bad_list) |bad| {
            try testing.expect(p.doshas(.{ .birth_nakshatras = &.{bad} }).contains(.tarabala));
        }
        for (good_list) |good| {
            try testing.expect(!p.doshas(.{ .birth_nakshatras = &.{good} }).contains(.tarabala));
        }
    }

    {
        p.rashis.set(.moon, .pisces);
        const bad_list = [_]Rashi{ .aries, .leo, .sagittarius };
        const good_list = [_]Rashi{ .taurus, .gemini, .cancer, .virgo, .libra, .scorpio, .capricorn, .aquarius, .pisces };

        for (bad_list) |bad| {
            try testing.expect(p.doshas(.{ .birth_rashis = &.{bad} }).contains(.chandrabala));
        }
        for (good_list) |good| {
            try testing.expect(!p.doshas(.{ .birth_rashis = &.{good} }).contains(.chandrabala));
        }
    }

    {
        p.ekargala = .uttara_ashadha;

        const bad_list = [_]Nakshatra{ .krittika, .punarvasu, .ashlesha, .purva_phalguni, .hasta, .chitra, .uttara_ashadha, .shravana, .revati };
        const good_list = [_]Nakshatra{ .ashwini, .bharani, .rohini, .mrigashira, .ardra, .pushya, .magha, .uttara_phalguni, .swati, .vishakha, .anuradha, .jyeshtha, .moola, .purva_ashadha, .dhanishtha, .shatabhisha, .purva_bhadrapada, .uttara_bhadrapada };

        for (bad_list) |bad| {
            p.nakshatra = bad;
            try testing.expect(p.doshas(.{ .doshas = &.{.ekargala} }).contains(.ekargala));
        }

        for (good_list) |good| {
            p.nakshatra = good;
            try testing.expect(!p.doshas(.{ .doshas = &.{.ekargala} }).contains(.ekargala));
        }
    }
}

test "occupied houses" {
    // Taurus lagna, with only the Moon in the 7th house and only Saturn in the 11th.
    var p: Panchanga = .{ .lagna = .taurus, .rashis = .initFill(.taurus) };
    p.rashis.set(.moon, .scorpio);
    p.rashis.set(.saturn, .pisces);

    for (1..13) |house| {
        const occupied = house == 1 or house == 7 or house == 11;
        const found = p.doshas(.{ .occupied_houses = &.{@intCast(house)} });
        try testing.expectEqual(occupied, found.contains(.occupied_house));
    }
    try testing.expect(p.doshas(.{ .occupied_houses = &.{ 6, 7, 8 } }).contains(.occupied_house));
    try testing.expect(!p.doshas(.{ .occupied_houses = &.{ 6, 8 } }).contains(.occupied_house));
    try testing.expect(!p.doshas(.{}).contains(.occupied_house));
}
