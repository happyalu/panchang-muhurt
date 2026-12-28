"use strict";

(() => {
  // Names used by the engine. The order is only for display.
  const NAKSHATRAS = "ashwini bharani krittika rohini mrigashira ardra punarvasu pushya ashlesha magha purva_phalguni uttara_phalguni hasta chitra swati vishakha anuradha jyeshtha moola purva_ashadha uttara_ashadha shravana dhanishtha shatabhisha purva_bhadrapada uttara_bhadrapada revati".split(" ");
  const RASHIS = "aries taurus gemini cancer leo virgo libra scorpio sagittarius capricorn aquarius pisces".split(" ");
  const YOGAS = "vishkambha priti ayushman saubhagya shobhana atiganda sukarma dhriti shoola ganda vriddhi dhruva vyaghata harshana vajra siddhi vyatipata variyan parigha shiva siddha sadhya shubha shukla brahma indra vaidhriti".split(" ");
  // Traditionally inauspicious, so avoided unless someone chooses otherwise.
  const BAD_YOGAS = "vishkambha atiganda shoola ganda vyaghata vajra vyatipata parigha vaidhriti".split(" ");
  const WARAS = "sunday monday tuesday wednesday thursday friday saturday".split(" ");
  const GRAHAS = { sun: "Su", moon: "Mo", mars: "Ma", mercury: "Me", jupiter: "Ju", venus: "Ve", saturn: "Sa", rahu: "Ra", ketu: "Ke" };

  // Engine names that need more than capital letters and spaces.
  const LABELS = {
    sunday: "Raviwara", monday: "Somawara", tuesday: "Mangalawara", wednesday: "Budhawara",
    thursday: "Guruwara", friday: "Shukrawara", saturday: "Shaniwara",
    yoga: "Yoga to avoid", nakshatra: "Nakshatra to avoid", lagna: "Lagna type you avoid",
    tarabala: "Weak tarabala", chandrabala: "Weak chandrabala", sun_in_jupiter_sign: "Sun in Jupiter’s sign",
  };

  const RULES = [
    { key: "krakacha_yoga", on: true },
    { key: "rikta_tithi", on: true },
    { key: "sthira_karana", on: true },
    { key: "vishti_karana", on: true },
    { key: "visha_ghati", on: true },
    { key: "ushna_ghati", on: true },
    { key: "ekargala", on: true },
    { key: "sun_in_jupiter_sign", on: true },
    { key: "fixed_lagna", lagna: "fixed" },
    { key: "movable_lagna", lagna: "movable" },
    { key: "dual_lagna", lagna: "dual" },
  ];

  // The five limbs of the panchanga, and the lagna.
  const LIMBS = [
    ["wara", "Wara"], ["tithi", "Tithi"], ["nakshatra", "Nakshatra"], ["yoga", "Yoga"], ["karana", "Karana"],
    ["lagna", "Lagna"],
  ];

  const defaultFilters = () => ({
    rules: RULES.filter((rule) => rule.on).map((rule) => rule.key),
    natalNakshatras: [], natalRashis: [], houses: [4, 8, 12], emptyHouses: [7],
    neverNakshatras: [], neverYogas: [...BAD_YOGAS],
  });
  const defaultSettings = () => ({ place: "Pune, India", lat: 18.5204, lon: 73.8567, autoZone: true, tz: 5.5, ...defaultFilters() });

  // Version 0.0.4 saved these names, and list positions instead of names.
  const OLD_RULES = {
    no_krakach_yoga: "krakacha_yoga", no_rikta_tithi: "rikta_tithi", no_sthir_karan: "sthira_karana",
    no_vishti_karan: "vishti_karana", no_nakshatra_vish_ghati: "visha_ghati", no_nakshatra_ushna_ghati: "ushna_ghati",
    no_ekargala: "ekargala", sun_not_in_jup_sign: "sun_in_jupiter_sign",
    no_sthir_lagna: "fixed_lagna", no_chara_lagna: "movable_lagna", no_dvi_lagna: "dual_lagna",
  };

  const STORE = "panchanga-settings";
  function loadSettings() {
    const settings = defaultSettings();
    try {
      const saved = JSON.parse(localStorage.getItem(STORE)) ?? {};
      for (const key of Object.keys(settings)) {
        if (key in saved && Array.isArray(saved[key]) === Array.isArray(settings[key])) settings[key] = saved[key];
      }
      const known = (key, names) => (settings[key] = settings[key].map((name) => names[name] ?? name).filter((name) => names.includes(name)));
      settings.rules = settings.rules.map((key) => OLD_RULES[key] ?? key).filter((key) => RULES.some((rule) => rule.key === key));
      settings.houses = settings.houses.filter((house) => [4, 8, 12].includes(house));
      settings.emptyHouses = settings.emptyHouses.filter((house) => Number.isInteger(house) && house >= 1 && house <= 12);
      known("natalNakshatras", NAKSHATRAS);
      known("natalRashis", RASHIS);
      known("neverNakshatras", NAKSHATRAS);
      known("neverYogas", YOGAS);
    } catch {
      // Storage can be blocked or damaged; the defaults still work.
    }
    return settings;
  }

  const label = (name) =>
    LABELS[name] ?? name.split("_").map((word) => word[0].toUpperCase() + word.slice(1)).join(" ");

  // Times are in seconds since 1970, UTC. Local time is held in the UTC fields of a Date.
  const pad = (number) => String(number).padStart(2, "0");
  // A zone is either a number of hours from UTC or a name such as "Asia/Kolkata".
  const zoneClocks = new Map();
  function zoneHours(zone, time) {
    if (typeof zone === "number") return zone;
    if (!zoneClocks.has(zone)) {
      const format = new Intl.DateTimeFormat("en-US", {
        timeZone: zone, hourCycle: "h23", era: "short",
        year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric",
      });
      zoneClocks.set(zone, { format, known: new Map() });
    }
    const { format, known } = zoneClocks.get(zone);
    // Clocks only change on a quarter of an hour, and asking the browser is slow.
    const quarter = Math.floor(time / 900000);
    if (!known.has(quarter)) {
      const parts = Object.fromEntries(format.formatToParts(quarter * 900000).map(({ type, value }) => [type, Number(value)]));
      const local = Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute, parts.second);
      known.set(quarter, (local - quarter * 900000) / 3600000);
    }
    return known.get(quarter);
  }
  // Hours from UTC at noon on a date.
  const hoursOn = (date, zone) => {
    const noon = Date.parse(`${date}T12:00Z`);
    return zoneHours(zone, noon - zoneHours(zone, noon) * 3600000);
  };
  const localTime = (seconds, zone) => new Date(seconds * 1000 + zoneHours(zone, seconds * 1000) * 3600000);
  const isoDate = (date) => date.toISOString().slice(0, 10);
  const clock = (date) => `${pad(date.getUTCHours())}:${pad(date.getUTCMinutes())}:${pad(date.getUTCSeconds())}`;
  const dateText = (date) =>
    date.toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", year: "numeric", timeZone: "UTC" });
  // Not while a year is being typed, and not beyond the ephemeris files.
  const FIRST_DATE = "1800-01-01";
  const LAST_DATE = "2399-12-31";
  const usable = (date) => /^\d{4}-/.test(date) && date >= FIRST_DATE && date <= LAST_DATE;
  const addDays = (date, days) => new Date(date.getTime() + days * 86400000);
  function today(monthsAhead = 0) {
    const now = new Date();
    now.setMonth(now.getMonth() + monthsAhead);
    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
  }

  function durationText(seconds) {
    const minutes = Math.round(seconds / 60);
    if (minutes < 1) return "under 1 min";
    const hours = Math.floor(minutes / 60);
    return [hours && `${hours} h`, minutes % 60 && `${minutes % 60} min`].filter(Boolean).join(" ");
  }

  // The date on which the Vedic day (sunrise to sunrise) of a block began.
  function vedicDate(block, zone) {
    const begin = localTime(block.begin, zone);
    return begin.getUTCDay() === WARAS.indexOf(block.wara) ? begin : addDays(begin, -1);
  }

  function timeRange(begin, end, zone, day) {
    const mark = (seconds) => {
      const time = localTime(seconds, zone);
      return clock(time) + (isoDate(time) > day ? " (+1)" : "");
    };
    return `${mark(begin)} – ${mark(end)}`;
  }

  const now = () => Date.now() / 1000;

  // Houses count from the lagna, which is in house 1.
  const houseOf = (rashi, lagna) => ((RASHIS.indexOf(rashi) - RASHIS.indexOf(lagna) + 12) % 12) + 1;
  const inHouse = (block, house) => Object.keys(GRAHAS).filter((graha) => houseOf(block.grahas[graha], block.lagna) === house);

  // "6, 7 and 8"
  const houseList = (houses) => [...houses].sort((a, b) => a - b).join(", ").replace(/, (\d+)$/, " and $1");

  function seventhHouse(block) {
    const names = inHouse(block, 7).map((graha) => label(graha) + (block.retrograde.includes(graha) ? " (R)" : ""));
    return names.length ? names.join(", ") : "empty";
  }

  // The North Indian chart, drawn in a square of 200. Houses stay in place and
  // carry the number of their rashi. For each house: its shape, the middle of
  // that shape (or of its side along the edge), and the place of the number.
  const HOUSES = [
    ["middle", 100, 44, 100, 90], ["top", 50, 0, 50, 42], ["left", 0, 50, 41, 50], ["middle", 44, 100, 88, 100],
    ["left", 0, 150, 41, 150], ["bottom", 50, 200, 50, 158], ["middle", 100, 156, 100, 110], ["bottom", 150, 200, 150, 158],
    ["right", 200, 150, 159, 150], ["middle", 156, 100, 112, 100], ["right", 200, 50, 159, 50], ["top", 150, 0, 150, 42],
  ];

  // Where to write the grahas of a house, as distances from its middle. The
  // triangles get narrower away from the edge, so their lines get shorter.
  function grahaSpots(shape, count) {
    const lines = (sizes, depths, gap) => {
      const spots = [];
      sizes.forEach((size, line) => {
        const used = Math.min(size, count - spots.length);
        for (let at = 0; at < used; at++) spots.push([(at - (used - 1) / 2) * gap, depths[line]]);
      });
      return spots;
    };
    if (shape === "middle") {
      const rows = Math.ceil(count / 3);
      return lines([3, 3, 3], [0, 1, 2].map((row) => (row - (rows - 1) / 2) * 12), 20);
    }
    if (shape === "top" || shape === "bottom") {
      const spots = count <= 3 ? lines([3], [15], 20) : lines([4, 3, 2], [9, 20, 31], 18);
      return shape === "top" ? spots : spots.map(([x, y]) => [x, -y]);
    }
    const spots = count <= 4 ? lines([4], [14], 12) : lines([6, 3], [11, 29], 10);
    return spots.map(([along, depth]) => [shape === "left" ? depth : -depth, along]);
  }

  function chart(block) {
    return HOUSES.map(([shape, x, y, numberX, numberY], index) => {
      const grahas = inHouse(block, index + 1);
      const spots = grahaSpots(shape, grahas.length);
      return {
        house: index + 1,
        number: ((RASHIS.indexOf(block.lagna) + index) % 12) + 1,
        numberX, numberY,
        grahas: grahas.map((graha, at) => ({
          name: GRAHAS[graha],
          retrograde: block.retrograde.includes(graha),
          x: x + spots[at][0],
          y: y + spots[at][1],
        })),
      };
    });
  }

  function chartText(block) {
    const grahas = Object.keys(GRAHAS).map((graha) => `${label(graha)} in house ${houseOf(block.grahas[graha], block.lagna)}${block.retrograde.includes(graha) ? ", retrograde" : ""}`);
    return `Chart with ${label(block.lagna)} lagna. ${grahas.join("; ")}.`;
  }

  // What is new in a block, compared with the one before.
  function changes(block, previous) {
    if (!previous) return "";
    const list = LIMBS.filter(([key]) => previous[key] !== block[key]).map(([key, name]) => `${name} ${label(block[key])}`);
    for (const graha of Object.keys(GRAHAS)) {
      if (previous.grahas[graha] !== block.grahas[graha]) list.push(`${label(graha)} enters ${label(block.grahas[graha])}`);
      const retrograde = block.retrograde.includes(graha);
      if (previous.retrograde.includes(graha) !== retrograde) list.push(`${label(graha)} turns ${retrograde ? "retrograde" : "direct"}`);
    }
    return list.join(", ");
  }

  // The lit part of the Moon, in a circle of radius 50, at the middle of a tithi.
  function moonShape(tithi, latitude) {
    const [paksha, number] = tithi.split("_");
    const waning = paksha === "krishna";
    let angle = (Number(number) - 0.5) * 12;
    if (waning) angle = 180 - angle;
    if (tithi === "pournima") angle = 180;
    if (tithi === "amavasya") angle = 0;
    const width = 50 * Math.abs(Math.cos((angle * Math.PI) / 180));
    return {
      path: angle ? `M0 -50A50 50 0 0 1 0 50A${width.toFixed(2)} 50 0 0 ${angle > 90 ? 1 : 0} 0 -50Z` : "",
      // It waxes from the right in the north and from the left in the south.
      flip: waning !== latitude < 0,
    };
  }

  // Lays out a day's blocks as rows of bars, placed in percent of the day.
  function timeline(blocks, zone) {
    const { begin } = blocks[0];
    const { end } = blocks.at(-1);
    const at = (seconds) => ((seconds - begin) / (end - begin)) * 100;

    const row = (kind, name, valueOf, details) => {
      const parts = [];
      let last;
      blocks.forEach((block, slot) => {
        const value = valueOf(block);
        if (parts.length && value === last) {
          parts.at(-1).end = block.end;
        } else {
          parts.push({ slot, begin: block.begin, end: block.end, ...details(value) });
          last = value;
        }
      });
      for (const part of parts) {
        part.at = at(part.begin);
        part.width = at(part.end) - part.at;
        part.title = `${part.name ?? part.label}, ${clock(localTime(part.begin, zone))} – ${clock(localTime(part.end, zone))}`;
      }
      return { kind, label: name, parts };
    };

    const isClear = (block) => !block.doshas.length;
    const rows = [row("status", "Clear", isClear, (clear) => ({ clear, name: clear ? "Clear" : "Has a dosha", label: "" }))];
    for (const [key, name] of LIMBS) {
      rows.push(row(key, name, (block) => block[key], (value) => ({
        label: label(value), short: key === "lagna" ? label(value).slice(0, 3) : "",
      })));
    }

    const hours = [];
    const step = 3 * 3600000;
    let period;
    for (let time = begin; time <= end; time += 900) {
      const local = localTime(time, zone).getTime();
      if (period !== undefined && Math.floor(local / step) !== period) {
        const mark = at(time - (local % step) / 1000);
        if (mark > 3 && mark < 97) hours.push({ at: mark, label: clock(new Date(local - (local % step))).slice(0, 5) });
      }
      period = Math.floor(local / step);
    }

    const clear = blocks.filter(isClear).reduce((sum, block) => sum + block.end - block.begin, 0);
    return { begin, end, rows, hours, clear: clear ? `${durationText(clear)} clear` : "No clear time" };
  }

  // Prepares blocks for display. Values equal to those of the block before are marked.
  function describe(blocks, zone, emptyHouses) {
    const doshaText = (block, dosha) => {
      if (dosha !== "occupied_house") return label(dosha);
      return `Graha in house ${houseList(emptyHouses.filter((house) => inHouse(block, house).length))}`;
    };
    return blocks.map((block, id) => {
      const previous = blocks[id - 1];
      const day = isoDate(vedicDate(block, zone));
      return {
        id,
        block,
        begin: block.begin,
        end: block.end,
        time: timeRange(block.begin, block.end, zone, day),
        duration: durationText(block.end - block.begin),
        doshas: block.doshas.map((dosha) => doshaText(block, dosha)),
        seventh: seventhHouse(block),
        changes: changes(block, previous),
        limbs: LIMBS.map(([key, name]) => ({ label: name, value: label(block[key]), same: previous?.[key] === block[key] })),
      };
    });
  }

  // Joins blocks that follow one another within the same Vedic day.
  function joinWindows(blocks, zone) {
    const windows = [];
    let current = null;
    for (const block of blocks) {
      const date = vedicDate(block, zone);
      const day = isoDate(date);
      if (current && current.end === block.begin && current.day === day) {
        current.end = block.end;
        current.blocks.push(block);
      } else {
        current = { id: windows.length, day, date: dateText(date), begin: block.begin, end: block.end, blocks: [block] };
        windows.push(current);
      }
    }
    for (const win of windows) {
      const lagnas = (list) => [...new Set(list.map((block) => label(block.lagna)))].join(", ");
      win.length = win.end - win.begin;
      win.time = timeRange(win.begin, win.end, zone, win.day);
      win.duration = durationText(win.length);
      win.lagnas = lagnas(win.blocks);
      win.seventhEmpty = lagnas(win.blocks.filter((block) => !inHouse(block, 7).length)) || "none";
    }
    return windows;
  }

  // On the desktop, webui needs a moment to connect the page to the engine.
  async function engineReady() {
    for (let waited = 0; waited < 10000; waited += 50) {
      const connected = window.isWebVersion || window.webui?.isConnected();
      if (connected && window.callEngine) return;
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
    throw new Error("the engine did not connect");
  }

  const within = (value, limit) => value !== "" && value !== null && Math.abs(value) <= limit;

  const FAILED = "This could not be calculated. Check the place and dates.";
  // In milliseconds.
  const PLACE_TIMEOUT = 15000;

  // An error whose message can be shown as it is.
  class EngineError extends Error {}
  const errorText = (error) => (error instanceof EngineError ? error.message : FAILED);

  const KundaliChart = {
    props: ["block"],
    computed: {
      houses() {
        return chart(this.block);
      },
      text() {
        return chartText(this.block);
      },
    },
    template: "#kundali-chart",
  };

  const app = Vue.createApp({
    components: { KundaliChart },

    data() {
      return {
        settings: loadSettings(),
        tab: "day",
        day: today(), from: today(), to: today(1),
        FIRST_DATE, LAST_DATE,
        openPanel: "", // "place" or "filters"
        now: now(),
        query: "", finding: false, matches: [], placeError: "",
        dayView: null, dayBusy: false,
        openSlots: {},
        found: null, opened: {}, searching: false, order: "date", limit: 40,
        error: "",
        builtInEphemeris: false,
        dataWarningDismissed: false,
        isWeb: Boolean(window.isWebVersion),
        rules: RULES.map(({ key }) => ({ key, label: label(key) })),
        peopleLists: [
          { key: "natalNakshatras", label: "Birth nakshatras", names: NAKSHATRAS },
          { key: "natalRashis", label: "Birth rashis", names: RASHIS },
        ],
        neverLists: [
          { key: "neverYogas", label: "Yogas", names: YOGAS },
          { key: "neverNakshatras", label: "Nakshatras", names: NAKSHATRAS },
        ],
      };
    },

    computed: {
      showDataWarning() {
        return this.builtInEphemeris && !this.dataWarningDismissed;
      },
      locationValid() {
        return within(this.settings.lat, 90) && within(this.settings.lon, 180);
      },
      placeValid() {
        return this.locationValid && within(this.hours, 16);
      },
      // The location's time zone, or "" when the hours are set by hand.
      zone() {
        if (!this.settings.autoZone || !this.locationValid) return "";
        try {
          const zone = tzlookup(this.settings.lat, this.settings.lon);
          zoneHours(zone, 0);
          return zone;
        } catch (error) {
          console.warn("No time zone for this location:", error);
          return "";
        }
      },
      // Hours from UTC on the date being viewed.
      hours: {
        get() {
          return this.zone ? Number(this.hoursFor(this.shownDate).toFixed(2)) : this.settings.tz;
        },
        set(hours) {
          this.settings.tz = hours;
          this.settings.autoZone = false;
        },
      },
      shownDate() {
        const date = this.tab === "day" ? this.day : this.from;
        return usable(date) ? date : today();
      },
      zoneText() {
        const minutes = Math.round(Math.abs(this.hours) * 60);
        return `${this.hours < 0 ? "−" : "+"}${Math.floor(minutes / 60)}:${pad(minutes % 60)}`;
      },
      // Clock time rarely strays more than three hours from the sun.
      zoneLooksWrong() {
        if (!this.placeValid || this.zone) return false;
        const gap = Math.abs(this.hours - this.settings.lon / 15);
        return Math.min(gap, 24 - gap) > 3.25;
      },
      coordinateSummary() {
        if (!this.placeValid) return "Enter a latitude, longitude and time zone";
        const { lat, lon } = this.settings;
        return `${Math.abs(lat).toFixed(2)}°${lat < 0 ? "S" : "N"} ${Math.abs(lon).toFixed(2)}°${lon < 0 ? "W" : "E"}, UTC${this.zoneText}`;
      },
      nowAt() {
        const { begin, end } = this.dayView;
        return this.now >= begin && this.now < end ? ((this.now - begin) / (end - begin)) * 100 : null;
      },
      filterSummary() {
        const { rules, natalNakshatras, natalRashis, neverNakshatras, neverYogas, emptyHouses } = this.settings;
        const count = (number, one, many) => number && `${number} ${number === 1 ? one : many}`;
        return [
          count(rules.length, "dosha", "doshas"),
          count(natalNakshatras.length, "birth nakshatra", "birth nakshatras"),
          count(natalRashis.length, "birth rashi", "birth rashis"),
          count(neverYogas.length, "yoga", "yogas"),
          count(neverNakshatras.length, "nakshatra", "nakshatras"),
          emptyHouses.length && `grahas in house ${houseList(emptyHouses)}`,
        ].filter(Boolean).join(", ") || "Nothing";
      },
      filtersAreDefault() {
        const sorted = (list) => JSON.stringify([...list].sort());
        return Object.entries(defaultFilters()).every(([key, list]) => sorted(list) === sorted(this.settings[key]));
      },
      avoid() {
        const { rules, neverYogas, neverNakshatras, natalNakshatras, natalRashis, houses, emptyHouses } = this.settings;
        const chosen = RULES.filter(({ key }) => rules.includes(key));
        return {
          doshas: chosen.filter(({ lagna }) => !lagna).map(({ key }) => key),
          lagnas: chosen.filter(({ lagna }) => lagna).map(({ lagna }) => lagna),
          occupied_houses: emptyHouses,
          yogas: neverYogas,
          nakshatras: neverNakshatras,
          birth_nakshatras: natalNakshatras,
          birth_rashis: natalRashis,
          chandrabala_houses: houses,
        };
      },
      dayRequest() {
        return this.placeValid && usable(this.day) ? this.request(this.day, this.day, false) : "";
      },
      searchRequest() {
        return this.canSearch ? this.request(this.from, this.to, true) : "";
      },
      canSearch() {
        return this.placeValid && usable(this.from) && usable(this.to);
      },
      searchChanged() {
        return this.found.request !== this.searchRequest;
      },
      foundSummary() {
        const { windows } = this.found;
        if (!windows.length) return "No good times found";
        const days = new Set(windows.map((win) => win.day)).size;
        return `${windows.length} ${windows.length === 1 ? "window" : "windows"} on ${days} ${days === 1 ? "day" : "days"}`;
      },
      groups() {
        const { windows } = this.found;
        if (this.order === "length") {
          return [...windows].sort((a, b) => b.length - a.length).map((win) => ({ key: win.id, windows: [win] }));
        }
        const groups = new Map();
        for (const win of windows) {
          if (!groups.has(win.day)) groups.set(win.day, { key: win.day, title: win.date, windows: [] });
          groups.get(win.day).windows.push(win);
        }
        return [...groups.values()].map((group) => {
          const { wara, uday_tithi } = group.windows[0].blocks[0];
          return { ...group, detail: `${label(wara)}, ${label(uday_tithi)}` };
        });
      },
      shownGroups() {
        return this.groups.slice(0, this.limit);
      },
    },

    watch: {
      settings: {
        deep: true,
        handler(settings) {
          try {
            localStorage.setItem(STORE, JSON.stringify(settings));
          } catch {
            // Not remembered; everything else still works.
          }
        },
      },
      // Opened when it needs attention, but never closed while someone is typing.
      zoneLooksWrong: {
        immediate: true,
        handler(wrong) {
          if (wrong || !this.placeValid) this.openPanel = "place";
        },
      },
      dayRequest: { immediate: true, handler: "scheduleDay" },
      tab() {
        this.error = "";
        if (this.tab === "day") this.scheduleDay();
      },
      order() {
        this.limit = 40;
      },
    },

    methods: {
      today,
      label,

      hoursFor(date) {
        return this.zone ? hoursOn(date, this.zone) : Number(this.settings.tz);
      },
      movedByHand() {
        this.settings.place = "";
        this.settings.autoZone = true;
      },
      chosen(list) {
        return this.settings[list.key].slice().sort((a, b) => list.names.indexOf(a) - list.names.indexOf(b)).map(label).join(", ") || "None";
      },
      // Opening one panel closes the other, whose toggle event comes later.
      panelToggled(panel, open) {
        if (open) this.openPanel = panel;
        else if (this.openPanel === panel) this.openPanel = "";
      },
      async closePanel() {
        this.openPanel = "";
        await this.$nextTick();
        // The button was far down the page.
        this.$refs.setup.scrollIntoView({ block: "start" });
        this.$refs.setup.querySelector("details:last-child summary").focus({ preventScroll: true });
      },
      resetFilters() {
        Object.assign(this.settings, defaultFilters());
      },
      // Details are worked out when a window is first opened; there can be hundreds.
      showSlots(win, open) {
        if (open) this.opened[win.id] ??= Vue.markRaw(describe(win.blocks, this.found.zone, []));
      },
      stepDay(days) {
        // The date is midnight UTC, so stepping is safe across clock changes.
        this.day = isoDate(addDays(new Date(this.day || today()), days));
      },

      // The key of a calculation: the call to the engine, and the zone to show it in.
      request(first, last, onlyClear) {
        if (first > last) [first, last] = [last, first];
        const { lat, lon } = this.settings;
        const offset = (date) => Math.round(this.hoursFor(date) * 3600);
        const midnight = (date) => Date.parse(date) / 1000 - offset(date);
        return JSON.stringify({
          zone: this.zone || this.hoursFor(first),
          call: {
            blocks: {
              from: midnight(first),
              until: midnight(isoDate(addDays(new Date(last), 1))),
              utc_offset: offset(first),
              place: { lat: Number(lat), lon: Number(lon) },
              only_clear: onlyClear,
              avoid: this.avoid,
            },
          },
        });
      },
      async compute(request) {
        await engineReady();
        const reply = JSON.parse(await window.callEngine(JSON.stringify(JSON.parse(request).call)));
        if (reply.error) {
          const { code, message } = reply.error;
          console.error(code, message);
          throw new EngineError(code === "invalid_request" ? `These settings could not be used: ${message}.` : message);
        }
        this.builtInEphemeris = reply.ok.ephemeris === "built_in";
        return reply.ok.blocks;
      },

      dayHeading(date) {
        const text = (options) => date.toLocaleDateString("en-GB", { ...options, timeZone: "UTC" });
        return {
          weekday: text({ weekday: "long" }),
          date: text({ day: "numeric", month: "long", year: "numeric" }),
        };
      },
      openSlot(id) {
        const slot = document.getElementById(`slot-${id}`);
        slot.open = true;
        slot.scrollIntoView({ block: "center" });
      },

      scheduleDay() {
        clearTimeout(this.dayTimer);
        this.dayTimer = setTimeout(() => this.showDay(), 150);
      },
      async showDay() {
        const request = this.dayRequest;
        if (this.tab !== "day") return;
        // No usable date, or back to a day that is still showing.
        if (!request || this.dayView?.request === request) {
          this.dayBusy = false;
          return;
        }
        const { zone, call } = JSON.parse(request);
        this.dayBusy = true;
        try {
          const blocks = await this.compute(request);
          if (request !== this.dayRequest) return; // A newer request is on its way.
          if (!blocks.length) throw new EngineError("The Sun does not rise on this date at this place.");
          const first = blocks[0];
          this.error = "";
          this.openSlots = {};
          // Never edited, so keep Vue from tracking every field.
          this.dayView = Vue.markRaw({
            request,
            ...timeline(blocks, zone),
            ...this.dayHeading(vedicDate(first, zone)),
            nakshatra: label(first.nakshatra),
            moon: moonShape(first.uday_tithi, call.blocks.place.lat),
            wara: label(first.wara),
            tithi: label(first.uday_tithi),
            sunrise: clock(localTime(first.begin, zone)),
            slots: describe(blocks, zone, call.blocks.avoid.occupied_houses),
          });
        } catch (error) {
          if (request !== this.dayRequest || this.tab !== "day") return;
          console.error(error);
          this.dayView = null;
          this.error = errorText(error);
        } finally {
          if (request === this.dayRequest) this.dayBusy = false;
        }
      },

      async search() {
        const request = this.searchRequest;
        const { zone } = JSON.parse(request);
        this.searching = true;
        this.error = "";
        try {
          const blocks = await this.compute(request);
          this.limit = 40;
          this.opened = {};
          // Large and never edited, so keep Vue from tracking every field.
          this.found = Vue.markRaw({ request, zone, blocks, windows: joinWindows(blocks, zone) });
        } catch (error) {
          console.error(error);
          this.found = null;
          this.error = errorText(error);
        } finally {
          this.searching = false;
        }
      },

      async findPlace() {
        this.finding = true;
        this.placeError = "";
        this.matches = [];
        try {
          // Usage policy: https://operations.osmfoundation.org/policies/nominatim/
          const url = `https://nominatim.openstreetmap.org/search?q=${encodeURIComponent(this.query)}&format=json&limit=5`;
          const response = await fetch(url, { signal: AbortSignal.timeout(PLACE_TIMEOUT) });
          if (!response.ok) throw new Error(`HTTP ${response.status}`);
          this.matches = await response.json();
          if (!this.matches.length) this.placeError = "No place found with that name. Try another spelling, or enter the coordinates below.";
        } catch (error) {
          console.error(error);
          this.placeError = "Place search needs a working internet connection. You can enter the coordinates below instead.";
        } finally {
          this.finding = false;
        }
      },
      choosePlace(match) {
        Object.assign(this.settings, { place: match.display_name, lat: Number(match.lat), lon: Number(match.lon), autoZone: true });
        this.matches = [];
        this.query = "";
      },

      downloadCsv() {
        const { blocks, zone } = this.found;
        const moment = (seconds) => {
          const time = localTime(seconds, zone);
          return `${isoDate(time)} ${clock(time)}`;
        };
        const rows = [
          ["Begin Time", "End Time", "Wara", "Nakshatra", "Yoga", "Karana", "Uday Tithi", "True Tithi", "Lagna", "Chandra Rashi", "Surya Rashi", "7th House"],
          ...blocks.map((block) => [
            moment(block.begin), moment(block.end),
            ...[block.wara, block.nakshatra, block.yoga, block.karana, block.uday_tithi, block.tithi, block.lagna, block.grahas.moon, block.grahas.sun].map(label),
            seventhHouse(block),
          ]),
        ];
        const csv = rows.map((row) => row.map((cell) => `"${cell}"`).join(",")).join("\n") + "\n";
        const link = document.createElement("a");
        link.href = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }));
        link.download = "muhurta.csv";
        link.click();
        setTimeout(() => URL.revokeObjectURL(link.href), 1000);
      },
    },

    mounted() {
      setInterval(() => (this.now = now()), 30000);
    },
  });

  window.app = app.mount("#app");
})();
