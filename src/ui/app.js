"use strict";

(() => {
  // Names in the order used by the engine, which takes them by position.
  const NAKSHATRAS = "Ashwini,Bharani,Krittika,Rohini,Mrigashira,Ardra,Punarvasu,Pushya,Ashlesha,Magha,Purva Phalguni,Uttara Phalguni,Hasta,Chitra,Swati,Vishakha,Anuradha,Jyeshtha,Moola,Purva Ashadha,Uttara Ashadha,Shravana,Dhanishtha,Shatabhisha,Purva Bhadrapada,Uttara Bhadrapada,Revati".split(",");
  const RASHIS = "Aries,Taurus,Gemini,Cancer,Leo,Virgo,Libra,Scorpio,Sagittarius,Capricorn,Aquarius,Pisces".split(",");
  const YOGAS = "Vishkambha,Priti,Ayushman,Saubhagya,Shobhana,Atiganda,Sukarma,Dhriti,Shoola,Ganda,Vriddhi,Dhruva,Vyaghata,Harshana,Vajra,Siddhi,Vyatipata,Variyan,Parigha,Shiva,Siddha,Sadhya,Shubha,Shukla,Brahma,Indra,Vaidhriti".split(",");
  // Traditionally inauspicious, so avoided unless someone chooses otherwise.
  const BAD_YOGAS = ["Vishkambha", "Atiganda", "Shoola", "Ganda", "Vyaghata", "Vajra", "Vyatipata", "Parigha", "Vaidhriti"];
  const WARAS = ["raviwara", "somawara", "mangalawara", "budhawara", "guruwara", "shukrawara", "shaniwara"];

  // Engine names that need more than capital letters and spaces.
  const LABELS = {
    preeti: "Priti", vishaka: "Vishakha", mool: "Moola", shatabisha: "Shatabhisha",
    krakacha_yoga: "Krakacha yoga", rikta_tithi: "Rikta tithi", sthir_karana: "Sthira karana",
    vishti_karana: "Vishti karana", prohibited_yoga: "Yoga to avoid", bad_tarabala: "Weak tarabala",
    prohibited_nakshatra: "Nakshatra to avoid", bad_chandrabala: "Weak chandrabala",
    nakshatra_vish_ghati: "Visha ghati", nakshatra_ushna_ghati: "Ushna ghati",
    sun_in_jup_sign: "Sun in Jupiter’s sign", bad_lagna: "Lagna type you avoid", ekargala: "Ekargala",
  };

  const RULES = [
    { key: "no_krakach_yoga", label: "Krakacha yoga", on: true },
    { key: "no_rikta_tithi", label: "Rikta tithi", on: true },
    { key: "no_sthir_karan", label: "Sthira karana", on: true },
    { key: "no_vishti_karan", label: "Vishti karana", on: true },
    { key: "no_nakshatra_vish_ghati", label: "Visha ghati", on: true },
    { key: "no_nakshatra_ushna_ghati", label: "Ushna ghati", on: true },
    { key: "no_ekargala", label: "Ekargala", on: true },
    { key: "sun_not_in_jup_sign", label: "Sun in Jupiter’s sign", on: true },
    { key: "no_sthir_lagna", label: "Fixed lagna" },
    { key: "no_chara_lagna", label: "Movable lagna" },
    { key: "no_dvi_lagna", label: "Dual lagna" },
  ];

  // The five limbs of the panchanga, then the rashis.
  const LIMBS = [
    ["wara", "Wara"], ["true_tithi", "Tithi"], ["nakshatra", "Nakshatra"], ["yoga", "Yoga"], ["karana", "Karana"],
    ["lagna", "Lagna"], ["chandra_rashi", "Moon"], ["surya_rashi", "Sun"],
  ];

  const defaultFilters = () => ({
    rules: RULES.filter((rule) => rule.on).map((rule) => rule.key),
    natalNakshatras: [], natalRashis: [], houses: [4, 8, 12],
    neverNakshatras: [], neverYogas: BAD_YOGAS.map((name) => YOGAS.indexOf(name)),
  });
  const defaultSettings = () => ({ place: "Pune, India", lat: 18.5204, lon: 73.8567, autoZone: true, tz: 5.5, ...defaultFilters() });

  const STORE = "panchanga-settings";
  function loadSettings() {
    const settings = defaultSettings();
    try {
      const saved = JSON.parse(localStorage.getItem(STORE)) ?? {};
      for (const key of Object.keys(settings)) {
        if (key in saved && Array.isArray(saved[key]) === Array.isArray(settings[key])) settings[key] = saved[key];
      }
    } catch {
      // Storage can be blocked or damaged; the defaults still work.
    }
    return settings;
  }

  const label = (name) =>
    LABELS[name] ?? name.split("_").map((word) => word[0].toUpperCase() + word.slice(1)).join(" ");

  // Dates. Julian days are turned into a Date whose UTC fields hold local time.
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
  const localTime = (jd, zone) => {
    const time = Math.round((jd - 2440587.5) * 86400) * 1000;
    return new Date(time + zoneHours(zone, time) * 3600000);
  };
  const isoDate = (date) => date.toISOString().slice(0, 10);
  const clock = (date) => `${pad(date.getUTCHours())}:${pad(date.getUTCMinutes())}:${pad(date.getUTCSeconds())}`;
  const dateText = (date) =>
    date.toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", year: "numeric", timeZone: "UTC" });
  const addDays = (date, days) => new Date(date.getTime() + days * 86400000);
  function today(monthsAhead = 0) {
    const now = new Date();
    now.setMonth(now.getMonth() + monthsAhead);
    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
  }

  function durationText(days) {
    const minutes = Math.round(days * 1440);
    if (minutes < 1) return "under 1 min";
    const hours = Math.floor(minutes / 60);
    return [hours && `${hours} h`, minutes % 60 && `${minutes % 60} min`].filter(Boolean).join(" ");
  }

  // The date on which the Vedic day (sunrise to sunrise) of a slot began.
  function vedicDate(span, tz) {
    const begin = localTime(span.begin.jd_utc, tz);
    return begin.getUTCDay() === WARAS.indexOf(span.panchanga.wara) ? begin : addDays(begin, -1);
  }

  function timeRange(begin, end, tz, day) {
    const mark = (jd) => {
      const time = localTime(jd, tz);
      return clock(time) + (isoDate(time) > day ? " (+1)" : "");
    };
    return `${mark(begin)} – ${mark(end)}`;
  }

  const julianNow = () => Date.now() / 86400000 + 2440587.5;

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

  // Lays out a day's spans as rows of bars, placed in percent of the day.
  function timeline(spans, tz) {
    const begin = spans[0].begin.jd_utc;
    const length = spans.at(-1).end.jd_utc - begin;
    const at = (jd) => ((jd - begin) / length) * 100;

    const row = (kind, name, valueOf, details) => {
      const parts = [];
      let last;
      spans.forEach((span, slot) => {
        const value = valueOf(span.panchanga);
        if (parts.length && value === last) {
          parts.at(-1).end = span.end.jd_utc;
        } else {
          parts.push({ slot, begin: span.begin.jd_utc, end: span.end.jd_utc, ...details(value) });
          last = value;
        }
      });
      for (const part of parts) {
        part.at = at(part.begin);
        part.width = at(part.end) - part.at;
        part.title = `${part.name ?? part.label}, ${clock(localTime(part.begin, tz))} – ${clock(localTime(part.end, tz))}`;
      }
      return { kind, label: name, parts };
    };

    const isClear = (panchanga) => !Object.values(panchanga.dosha).some(Boolean);
    const rows = [row("status", "Clear", isClear, (clear) => ({ clear, name: clear ? "Clear" : "Has a dosha", label: "" }))];
    for (const [key, name] of LIMBS.slice(0, 6)) {
      rows.push(row(key, name, (panchanga) => panchanga[key], (value) => ({
        label: label(value), short: key === "lagna" ? label(value).slice(0, 3) : "",
      })));
    }

    const hours = [];
    const step = 3 * 3600000;
    let block;
    for (let jd = begin; at(jd) <= 100; jd += 1 / 96) {
      const local = localTime(jd, tz).getTime();
      if (block !== undefined && Math.floor(local / step) !== block) {
        const mark = jd - (local % step) / 86400000;
        if (at(mark) > 3 && at(mark) < 97) hours.push({ at: at(mark), label: clock(new Date(local - (local % step))).slice(0, 5) });
      }
      block = Math.floor(local / step);
    }

    const clear = spans.reduce((sum, span) => sum + (isClear(span.panchanga) ? span.end.jd_utc - span.begin.jd_utc : 0), 0);
    return {
      begin, end: begin + length, rows, hours,
      clear: clear ? `${durationText(clear)} clear` : "No clear time",
    };
  }

  // Prepares engine spans for display. Values equal to the previous slot's are marked.
  function describe(spans, tz) {
    return spans.map((span, id) => {
      const changed = LIMBS.filter(([key]) => id && spans[id - 1].panchanga[key] !== span.panchanga[key]);
      const previous = spans[id - 1]?.panchanga;
      const day = isoDate(vedicDate(span, tz));
      return {
        id,
        begin: span.begin.jd_utc,
        end: span.end.jd_utc,
        time: timeRange(span.begin.jd_utc, span.end.jd_utc, tz, day),
        duration: durationText(span.end.jd_utc - span.begin.jd_utc),
        doshas: Object.keys(span.panchanga.dosha).filter((key) => span.panchanga.dosha[key]).map(label),
        changes: changed.map(([key, name]) => `${name} ${label(span.panchanga[key])}`).join(", "),
        limbs: LIMBS.map(([key, name]) => ({
          label: name, value: label(span.panchanga[key]), same: previous?.[key] === span.panchanga[key],
        })),
      };
    });
  }

  // Joins slots that follow one another within the same Vedic day.
  function joinWindows(spans, tz) {
    const windows = [];
    let current = null;
    for (const span of spans) {
      const date = vedicDate(span, tz);
      const day = isoDate(date);
      const touches = current && Math.abs(span.begin.jd_utc - current.end) < 1 / 86400;
      if (touches && current.day === day) {
        current.end = span.end.jd_utc;
        current.spans.push(span);
      } else {
        current = { id: windows.length, day, date: dateText(date), begin: span.begin.jd_utc, end: span.end.jd_utc, spans: [span] };
        windows.push(current);
      }
    }
    for (const win of windows) {
      win.length = win.end - win.begin;
      win.time = timeRange(win.begin, win.end, tz, win.day);
      win.duration = durationText(win.length);
      win.lagnas = [...new Set(win.spans.map((span) => label(span.panchanga.lagna)))].join(", ");
    }
    return windows;
  }

  // On the desktop, webui needs a moment to connect the page to the engine.
  async function engineReady() {
    for (let waited = 0; waited < 10000; waited += 50) {
      const connected = window.isWebVersion || window.webui?.isConnected();
      if (connected && window.getPanchanga && window.isSwiephAvailable) return;
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
    throw new Error("the engine did not connect");
  }

  const within = (value, limit) => value !== "" && value !== null && Math.abs(value) <= limit;

  const FAILED =
    "This could not be calculated. Check the place and dates. Places inside the Arctic and Antarctic circles are not supported.";

  const app = Vue.createApp({
    data() {
      return {
        settings: loadSettings(),
        tab: "day",
        day: today(), from: today(), to: today(1),
        setupOpen: false,
        now: julianNow(),
        query: "", finding: false, matches: [], placeError: "",
        dayView: null, dayBusy: false,
        found: null, opened: {}, searching: false, order: "date", limit: 40,
        error: "",
        showDataWarning: false,
        isWeb: Boolean(window.isWebVersion),
        rules: RULES,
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
        return (this.tab === "day" ? this.day : this.from) || today();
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
      setupSummary() {
        if (!this.placeValid) return "Location needed";
        const summary = this.filterSummary;
        return `UTC${this.zoneText} · ${summary === "Nothing" ? "Nothing avoided" : `Avoiding ${summary}`}`;
      },
      nowAt() {
        const { begin, end } = this.dayView;
        return this.now >= begin && this.now < end ? ((this.now - begin) / (end - begin)) * 100 : null;
      },
      filterSummary() {
        const { rules, natalNakshatras, natalRashis, neverNakshatras, neverYogas } = this.settings;
        const count = (number, one, many) => number && `${number} ${number === 1 ? one : many}`;
        return [
          count(rules.length, "dosha", "doshas"),
          count(natalNakshatras.length, "birth nakshatra", "birth nakshatras"),
          count(natalRashis.length, "birth rashi", "birth rashis"),
          count(neverYogas.length, "yoga", "yogas"),
          count(neverNakshatras.length, "nakshatra", "nakshatras"),
        ].filter(Boolean).join(", ") || "Nothing";
      },
      filters() {
        const filters = {
          good_tarabala_for: this.settings.natalNakshatras,
          prohibited_nakshatra: this.settings.neverNakshatras,
          prohibited_yoga: this.settings.neverYogas,
          good_chandrabala_for: this.settings.natalRashis,
          bad_chandrabala_houses: this.settings.houses,
        };
        for (const { key } of RULES) filters[key] = this.settings.rules.includes(key);
        return filters;
      },
      dayRequest() {
        return this.placeValid && this.day ? this.request(0, this.day, this.day) : "";
      },
      searchRequest() {
        return this.canSearch ? this.request(1, this.from, this.to) : "";
      },
      canSearch() {
        return Boolean(this.placeValid && this.from && this.to);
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
          const { wara, uday_tithi } = group.windows[0].spans[0].panchanga;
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
          if (wrong || !this.placeValid) this.setupOpen = true;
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

      hoursFor(date) {
        return this.zone ? hoursOn(date, this.zone) : Number(this.settings.tz);
      },
      movedByHand() {
        this.settings.place = "";
        this.settings.autoZone = true;
      },
      chosen(list) {
        return this.settings[list.key].slice().sort((a, b) => a - b).map((index) => list.names[index]).join(", ") || "None";
      },
      resetFilters() {
        Object.assign(this.settings, defaultFilters());
      },
      // Details are worked out when a window is first opened; there can be hundreds.
      showSlots(win, open) {
        if (open) this.opened[win.id] ??= Vue.markRaw(describe(win.spans, this.found.tz));
      },
      stepDay(days) {
        // The date is midnight UTC, so stepping is safe across clock changes.
        this.day = isoDate(addDays(new Date(this.day || today()), days));
      },

      request(mode, start, end) {
        const { lat, lon } = this.settings;
        const tz = this.hoursFor(start);
        return JSON.stringify({
          zone: this.zone || tz, // For display only; see compute.
          lat: Number(lat), lon: Number(lon), tz,
          start_date: start, end_date: end, max_results: 100, mode, filters: this.filters,
        });
      },
      async compute(request) {
        await engineReady();
        const { zone, ...input } = JSON.parse(request);
        const response = JSON.parse(await window.getPanchanga(JSON.stringify(input)));
        if (response.err) throw new Error("engine reported an error");
        return response.data;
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
        if (!request || this.tab !== "day" || this.dayView?.request === request) return;
        const { zone: tz } = JSON.parse(request);
        this.dayBusy = true;
        try {
          const spans = await this.compute(request);
          if (request !== this.dayRequest) return; // A newer request is on its way.
          const first = spans[0];
          this.error = "";
          this.dayView = {
            request,
            ...timeline(spans, tz),
            ...this.dayHeading(vedicDate(first, tz)),
            nakshatra: label(first.panchanga.nakshatra),
            moon: moonShape(first.panchanga.uday_tithi, JSON.parse(request).lat),
            wara: label(first.panchanga.wara),
            tithi: label(first.panchanga.uday_tithi),
            sunrise: clock(localTime(first.begin.jd_utc, tz)),
            slots: describe(spans, tz),
          };
        } catch (error) {
          if (request !== this.dayRequest) return;
          console.error(error);
          this.dayView = null;
          this.error = FAILED;
        } finally {
          if (request === this.dayRequest) this.dayBusy = false;
        }
      },

      async search() {
        const request = this.searchRequest;
        const { zone: tz } = JSON.parse(request);
        this.searching = true;
        this.error = "";
        try {
          const spans = await this.compute(request);
          this.limit = 40;
          this.opened = {};
          // Large and never edited, so keep Vue from tracking every field.
          this.found = Vue.markRaw({ request, tz, spans, windows: joinWindows(spans, tz) });
        } catch (error) {
          console.error(error);
          this.found = null;
          this.error = FAILED;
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
          const response = await fetch(url);
          if (!response.ok) throw new Error(`HTTP ${response.status}`);
          this.matches = await response.json();
          if (!this.matches.length) this.placeError = "No place found with that name. Try another spelling, or enter the coordinates below.";
        } catch (error) {
          console.error(error);
          this.placeError = "Place search needs an internet connection. You can enter the coordinates below instead.";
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
        const { spans, tz } = this.found;
        const moment = (jd) => {
          const time = localTime(jd, tz);
          return `${isoDate(time)} ${clock(time)}`;
        };
        const rows = [
          ["Begin Time", "End Time", "Wara", "Nakshatra", "Yoga", "Karana", "Uday Tithi", "True Tithi", "Lagna", "Chandra Rashi", "Surya Rashi"],
          ...spans.map(({ begin, end, panchanga: p }) => [
            moment(begin.jd_utc), moment(end.jd_utc),
            ...[p.wara, p.nakshatra, p.yoga, p.karana, p.uday_tithi, p.true_tithi, p.lagna, p.chandra_rashi, p.surya_rashi].map(label),
          ]),
        ];
        const csv = rows.map((row) => row.map((cell) => `"${cell}"`).join(",")).join("\n") + "\n";
        const link = document.createElement("a");
        link.href = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }));
        link.download = "muhurta.csv";
        link.click();
        setTimeout(() => URL.revokeObjectURL(link.href), 1000);
      },

      async checkData() {
        try {
          await engineReady();
          this.showDataWarning = !Number(await window.isSwiephAvailable());
        } catch (error) {
          console.error(error);
        }
      },
    },

    mounted() {
      this.checkData();
      setInterval(() => (this.now = julianNow()), 30000);
    },
  });

  window.app = app.mount("#app");
})();
