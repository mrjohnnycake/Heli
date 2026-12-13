// Internet Radio for YesPlayMusic: live stations from the Radio Browser
// directory (https://www.radio-browser.info). Each station is a "track" whose
// stream is the live URL, marked `live` so the app never tries to cache it.

const API = "https://all.api.radio-browser.info";
const UA = "YesPlayMusic-Radio/0.2";
const PAGE = 30;

// Genres shown on the Genres tab and Home. Radio Browser's own tag list is
// noisy (its top tags include "usa" and "music"), so these are picked by hand.
const GENRES = [
  "pop", "rock", "jazz", "classical", "electronic", "dance", "hip hop",
  "blues", "country", "folk", "indie", "alternative", "metal", "soul",
  "funk", "reggae", "latin", "ambient", "chillout", "lounge", "oldies",
  "80s", "90s", "news", "talk", "sports",
];

// ───── Radio Browser requests ─────

async function get(path, params = {}) {
  const url = new URL(API + path);
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined && v !== null && v !== "") {
      url.searchParams.set(k, String(v));
    }
  }
  const res = await fetch(url.toString(), {
    headers: { "User-Agent": UA },
    signal: AbortSignal.timeout(20000),
  });
  if (!res.ok) throw new Error(`Radio Browser: HTTP ${res.status}`);
  return res.json();
}

// Working stations only, most voted first.
const listing = (extra = {}) => ({
  hidebroken: "true",
  order: "votes",
  reverse: "true",
  ...extra,
});

async function stations(path, { limit = PAGE, offset = 0, ...extra } = {}) {
  const rows = await get(path, listing({ limit, offset, ...extra }));
  const hidden = hiddenTags();
  const ed = edits();
  return rows.map((st) => toTrack(st, hidden, ed));
}

// ───── Mapping ─────

// Capitalize each word; letters like "ä" don't start a new word ("Pfälz", not "PfäLz")
const cap = (s) => s.replace(/(^|[^\p{L}\p{N}'’])(\p{L})/gu, (_, b, c) => b + c.toUpperCase());

// Radio Browser uses official country names; shorten the long ones.
const SHORT_COUNTRY = {
  "The United States Of America": "United States",
  "The United Kingdom Of Great Britain And Northern Ireland": "United Kingdom",
  "The Russian Federation": "Russia",
  "Korea, Republic Of": "South Korea",
  "Iran (Islamic Republic Of)": "Iran",
  "Taiwan, Republic Of China": "Taiwan",
  "Venezuela (Bolivarian Republic Of)": "Venezuela",
  "Bolivia (Plurinational State Of)": "Bolivia",
};
const country = (name) => SHORT_COUNTRY[name] || (name || "").replace(/^The /, "");

function codecLabel(st) {
  const codec = (st.codec || "").trim().toUpperCase();
  if (!codec || codec === "UNKNOWN") return "";
  return st.bitrate > 0 ? `${st.bitrate} kbps ${codec}` : codec;
}

// ───── Genres ─────
// A station's genres are its directory tags minus the ones that aren't genres:
// places (its own country, code and state, plus common countries, regions,
// US states and big cities), stream quality and format, two-letter codes, and
// anything listed in the "Hidden tags" setting.

// Lowercase, accents and punctuation stripped: "Rheinland-Pfälz" = "rheinlandpfalz"
const norm = (s) =>
  String(s || "")
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9]/g, "");

const PLACES = new Set(
  [
    // Countries and common names for them (not "country": that's a genre)
    "usa", "us", "america", "united states", "united states of america", "uk",
    "united kingdom", "great britain", "britain", "england", "scotland", "wales",
    "ireland", "northern ireland", "germany", "deutschland", "france", "italy",
    "italia", "spain", "espana", "portugal", "netherlands", "holland", "belgium",
    "switzerland", "schweiz", "austria", "osterreich", "denmark", "sweden",
    "norway", "finland", "iceland", "poland", "polska", "czech republic",
    "czechia", "slovakia", "hungary", "romania", "bulgaria", "greece", "turkey",
    "russia", "ukraine", "serbia", "croatia", "slovenia", "canada", "mexico",
    "brazil", "brasil", "argentina", "chile", "colombia", "peru", "venezuela",
    "cuba", "jamaica", "australia", "new zealand", "japan", "china", "korea",
    "south korea", "india", "indonesia", "philippines", "thailand", "vietnam",
    "malaysia", "singapore", "israel", "egypt", "morocco", "nigeria", "kenya",
    "south africa",
    // Regions
    "europe", "western europe", "eastern europe", "northern europe",
    "southern europe", "central europe", "scandinavia", "nordic", "balkans",
    "benelux", "north america", "south america", "latin america",
    "central america", "caribbean", "asia", "east asia", "southeast asia",
    "middle east", "africa", "oceania", "pacific northwest", "new england",
    "midwest", "west coast", "east coast",
    // US states
    "alabama", "alaska", "arizona", "arkansas", "california", "colorado",
    "connecticut", "delaware", "florida", "georgia", "hawaii", "idaho",
    "illinois", "indiana", "iowa", "kansas", "kentucky", "louisiana", "maine",
    "maryland", "massachusetts", "michigan", "minnesota", "mississippi",
    "missouri", "montana", "nebraska", "nevada", "new hampshire", "new jersey",
    "new mexico", "new york", "north carolina", "north dakota", "ohio",
    "oklahoma", "oregon", "pennsylvania", "rhode island", "south carolina",
    "south dakota", "tennessee", "texas", "utah", "vermont", "virginia",
    "washington", "west virginia", "wisconsin", "wyoming",
    // German states
    "baden-wurttemberg", "bayern", "bavaria", "brandenburg", "bremen",
    "hessen", "hesse", "mecklenburg-vorpommern", "niedersachsen",
    "lower saxony", "nordrhein-westfalen", "north rhine-westphalia", "nrw",
    "rheinland-pfalz", "rhineland-palatinate", "saarland", "sachsen", "saxony",
    "sachsen-anhalt", "schleswig-holstein", "thuringen", "thuringia",
    // Big cities
    "london", "paris", "berlin", "hamburg", "munich", "cologne", "vienna",
    "amsterdam", "brussels", "zurich", "madrid", "barcelona", "rome", "milan",
    "lisbon", "dublin", "manchester", "liverpool", "glasgow", "stockholm",
    "oslo", "copenhagen", "helsinki", "warsaw", "prague", "budapest", "moscow",
    "new york city", "nyc", "los angeles", "san francisco", "seattle",
    "portland", "chicago", "boston", "philadelphia", "miami", "atlanta",
    "dallas", "houston", "austin", "denver", "detroit", "nashville",
    "new orleans", "las vegas", "toronto", "montreal", "vancouver",
    "mexico city", "sao paulo", "rio de janeiro", "buenos aires", "sydney",
    "melbourne", "tokyo", "seoul",
  ].map(norm),
);

const FORMATS = new Set(
  [
    "mp3", "aac", "aac+", "aacp", "he-aac", "heaac", "ogg", "vorbis", "opus",
    "flac", "wma", "hls", "m3u", "m3u8", "pls", "hd", "hq", "sd", "lossless",
    "hi-fi", "hifi", "high quality", "low bitrate", "stereo", "mono",
    "320", "256", "192", "160", "128", "112", "96", "64", "48", "32",
  ].map(norm),
);

function hiddenTags() {
  return new Set(
    (host.setting("hideTags") || "").split(",").map(norm).filter(Boolean),
  );
}

// [raw tags, the station's own places] kept with each favorite, so the filter
// (and the Hidden tags setting) applies again without asking the directory.
function stationInfo(st) {
  return {
    tags: st.tags || "",
    places: [st.country, st.countrycode, st.state, country(st.country)].filter(Boolean),
    codec: st.codec || "",
    bitrate: st.bitrate || 0,
  };
}

function isGenre(tag, places, hidden) {
  const k = norm(tag);
  if (!k || hidden.has(k) || PLACES.has(k) || places.has(k)) return false;
  if (FORMATS.has(k)) return false;
  // Bitrates and sample rates: "64kbps", "128 k", "320kbit", "44.1khz"
  if (/^\d+(k|kb|kbs|kbps|kbit|kbits|khz)$/.test(k)) return false;
  // Two-letter tags are almost always country or state codes ("de", "ny")
  if (/^[a-z]{2}$/.test(k)) return false;
  return true;
}

// ───── Genres from the station name ─────
// Stations with no usable tags often say what they play in their name
// ("Comedy Beast Radio", "RADIO BOB! EMO", "Radio 10 80's hits"). Known genres
// are matched as whole words, longest phrase first ("punk rock" before "punk").

// Spelling as matched (words separated by spaces) -> how it's shown.
const NAME_GENRES = Object.fromEntries(
  [
    "classic rock", "hard rock", "soft rock", "punk rock", "indie rock",
    "alternative rock", "glam rock", "prog rock", "progressive rock",
    "rock n roll=Rock'n'Roll", "rocknroll=Rock'n'Roll", "rock", "hair metal",
    "heavy metal", "death metal", "black metal", "metal", "metalcore",
    "pop punk", "indie pop", "synthpop", "synth pop=Synthpop", "kpop=K-Pop",
    "k pop=K-Pop", "pop", "jazz", "smooth jazz", "blues", "soul", "funk",
    "disco", "house", "deep house", "techno", "trance", "drum and bass",
    "drum n bass=Drum and Bass", "dnb=Drum and Bass", "dubstep", "edm=EDM",
    "electronic", "electronica", "electro", "dance", "ambient", "chillout",
    "chill out=Chillout", "chillhop", "chill", "lofi=Lo-Fi", "lo fi=Lo-Fi",
    "lounge", "downtempo", "hip hop", "hiphop=Hip Hop", "rap", "rnb=R&B",
    "r and b=R&B", "reggae", "ska", "dub", "punk", "post punk=Post-Punk",
    "postpunk=Post-Punk", "emo", "emocore", "hardcore", "grunge", "new wave",
    "goth", "gothic", "industrial", "folk", "americana", "country", "bluegrass",
    "classical", "opera", "baroque", "orchestral", "latin", "salsa",
    "reggaeton", "bossa nova", "world", "gospel", "christian", "christmas",
    "xmas=Christmas", "oldies", "50s", "60s", "70s", "80s", "90s", "00s",
    "top 40", "top40=Top 40", "news", "talk", "sports", "comedy", "freeform",
    "eclectic", "indie", "alternative", "psychedelic", "schlager", "chanson",
    "swing", "big band", "jungle", "garage", "soundtrack", "soundtracks",
    "piano", "acoustic", "instrumental",
  ].map((e) => {
    const [k, shown] = e.split("=");
    return [k, shown || cap(k)];
  }),
);
const NAME_MAX_WORDS = 4;

function nameWords(name) {
  return String(name || "")
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/['’]s\b/g, "s") // 80's -> 80s
    .replace(/r\s*&\s*b/g, "rnb")
    .replace(/&/g, " and ")
    .split(/[^a-z0-9]+/)
    .filter(Boolean)
    // A genre stuck to "radio" or "fm": "radiofreeform", "punkradio", "rockfm"
    .map((w) => {
      const m = /^(?:radio)?(.+?)(?:radio|fm)?$/.exec(w);
      const core = m && m[1];
      return core && core !== w && NAME_GENRES[core] ? core : w;
    });
}

function genresFromName(name, hidden, max = 3) {
  const words = nameWords(name);
  const out = [];
  for (let i = 0; i < words.length && out.length < max; ) {
    let hit = 0;
    for (let n = Math.min(NAME_MAX_WORDS, words.length - i); n > 0; n--) {
      const shown = NAME_GENRES[words.slice(i, i + n).join(" ")];
      if (shown) {
        if (!hidden.has(norm(shown)) && !out.includes(shown)) out.push(shown);
        hit = n;
        break;
      }
    }
    i += hit || 1;
  }
  return out;
}

// A station's genres: its first three real genre tags, as shown on its row,
// or, when it has none, genres named in the station's name. A station the
// user edited shows their own genres first, then every genre they didn't hide.
function genresOf(info, hidden = hiddenTags(), name = "", edit = null) {
  if (!edit || (!(edit.hide || []).length && !(edit.add || []).length)) {
    const tagged = tagGenres(info, hidden);
    return tagged.length ? tagged : genresFromName(name, hidden);
  }
  const off = new Set(edit.hide || []);
  const out = [...(edit.add || [])];
  const have = new Set(out.map(norm));
  for (const g of allGenres(info, hidden, name)) {
    if (off.has(norm(g)) || have.has(norm(g))) continue;
    have.add(norm(g));
    out.push(g);
  }
  return out;
}

// Every genre a station has (no limit), as offered in the Edit dialog.
function allGenres(info, hidden, name) {
  const tagged = tagGenres(info, hidden, Infinity);
  return tagged.length ? tagged : genresFromName(name, hidden, Infinity);
}

function tagGenres(info, hidden, max = 3) {
  const places = new Set(info.places.map(norm));
  const out = [];
  const seen = new Set();
  for (const raw of info.tags.split(",")) {
    const t = raw.trim();
    if (!isGenre(t, places, hidden) || seen.has(norm(t))) continue;
    seen.add(norm(t));
    out.push(cap(t));
    if (out.length >= max) break;
  }
  return out;
}

const codecOf = (info) => codecLabel({ codec: info.codec, bitrate: info.bitrate });

// The line under the station name (where an artist would be): its genres plus
// the stream quality.
const subtitleOf = (genres, info) =>
  [genres.join(", "), codecOf(info)].filter(Boolean).join(" · ") || "Internet radio";

// A station as a Track. The country takes the album's place, and `genres`
// feeds the Library's Genres A-Z (a station shows under each of its genres).
// `station` keeps what's needed to redo the genres later. [ed] holds the
// user's edits (see Editing); leave it empty to get the station as listed.
function toTrack(st, hidden = hiddenTags(), ed = edits()) {
  const info = stationInfo(st);
  const edit = ed[st.stationuuid];
  const genres = genresOf(info, hidden, st.name, edit);
  const image = (edit && edit.cover) || (st.favicon || "").trim();
  return {
    id: st.stationuuid,
    name: (st.name || "").trim() || "Unnamed station",
    artists: [{ id: "", name: subtitleOf(genres, info) }],
    album: {
      id: "",
      name: country(st.country) || st.countrycode || "",
      imageUrl: /^https?:\/\//.test(image) || (edit && image === edit.cover) ? image : "",
    },
    url: st.homepage || "",
    genres,
    station: info,
  };
}

// A saved favorite with its genres, subtitle and cover worked out again from
// its stored station info and the user's edits (picks up filter, Hidden tags
// and Edit changes). The stored favorite itself keeps the directory's values.
function refreshed(t, hidden, ed = edits()) {
  const edit = ed[t.id];
  const cover = edit && edit.cover;
  const out = cover ? { ...t, album: { ...t.album, imageUrl: cover } } : t;
  if (!t.station) return out;
  const genres = genresOf(t.station, hidden, t.name, edit);
  return { ...out, genres, artists: [{ id: "", name: subtitleOf(genres, t.station) }] };
}

// ───── Editing (the app's Edit dialog) ─────
// Per station: { cover: image path the app copied into our data folder,
// hide: genres turned off (normalized), add: the user's own genres }.

const EDITS = "edits";
const edits = () => host.storage.get(EDITS) || {};

// The directory's view of a station: its info, name and own cover.
async function stationFor(id) {
  const fav = favorites().find((t) => t.id === id);
  if (fav && fav.station) {
    return { info: fav.station, name: fav.name, image: fav.album.imageUrl || "" };
  }
  const [st] = await get(`/json/stations/byuuid/${encodeURIComponent(id)}`);
  if (!st) throw new Error("Station not found");
  const image = (st.favicon || "").trim();
  return {
    info: stationInfo(st),
    name: (st.name || "").trim(),
    image: /^https?:\/\//.test(image) ? image : "",
    st,
  };
}

export async function trackEdit({ track }) {
  const { info, name, image } = await stationFor(track.id);
  const e = edits()[track.id] || {};
  const off = new Set(e.hide || []);
  return {
    cover: e.cover || "",
    original: image,
    genres: allGenres(info, hiddenTags(), name).map((g) => ({
      name: g,
      hidden: off.has(norm(g)),
    })),
    custom: e.add || [],
  };
}

export async function saveTrackEdit({ track, cover = "", hidden = [], custom = [] }) {
  const id = track.id;
  const e = {};
  if (cover) e.cover = String(cover);
  const hide = [...new Set(hidden.map(norm).filter(Boolean))];
  if (hide.length) e.hide = hide;
  const add = [...new Set(custom.map((g) => String(g).trim()).filter(Boolean))].slice(0, 20);
  if (add.length) e.add = add;
  const ed = edits();
  if (Object.keys(e).length) ed[id] = e;
  else delete ed[id];
  host.storage.set(EDITS, ed);
  // Every list showing this station has to pick up the change
  host.cache.invalidate();
  const fav = favorites().find((t) => t.id === id);
  if (fav) return { track: refreshed(fav, hiddenTags(), ed) };
  const { st } = await stationFor(id);
  return { track: st ? toTrack(st, hiddenTags(), ed) : null };
}

// ───── Favorites (stored locally) ─────

const FAV = "favorites";
const favorites = () => host.storage.get(FAV) || [];
const saveFavorites = (list) => host.storage.set(FAV, list);

// Favorites saved before station info was stored get it once, in one
// request; then every favorite's genres are worked out from it.
async function withGenres(favs) {
  const hidden = hiddenTags();
  const missing = favs.filter((t) => !t.station);
  if (missing.length) {
    try {
      const rows = await get("/json/stations/byuuid", {
        uuids: missing.map((t) => t.id).join(","),
      });
      const found = new Map(rows.map((st) => [st.stationuuid, stationInfo(st)]));
      favs = favs.map((t) =>
        t.station
          ? t
          : { ...t, station: found.get(t.id) || { tags: "", places: [], codec: "", bitrate: 0 } },
      );
      saveFavorites(favs);
    } catch {
      // offline: try again next time
    }
  }
  const ed = edits();
  return favs.map((t) => refreshed(t, hidden, ed));
}

// ───── Genres and countries as cards ─────

async function genreCards() {
  const tags = await get("/json/tags", { order: "stationcount", reverse: "true", hidebroken: "true", limit: 1000 });
  const counts = new Map(tags.map((t) => [t.name.toLowerCase(), t.stationcount]));
  return GENRES.map((g) => ({
    id: `tag:${g}`,
    name: cap(g),
    subtitle: counts.has(g) ? `${counts.get(g)} stations` : "",
    trackCount: counts.get(g) || 0,
  }));
}

async function countryCards() {
  const rows = await get("/json/countries", { order: "stationcount", reverse: "true", hidebroken: "true", limit: 60 });
  return rows
    .filter((c) => c.iso_3166_1 && c.stationcount > 0)
    .map((c) => ({
      id: `country:${c.iso_3166_1}`,
      name: country(c.name),
      subtitle: `${c.stationcount} stations`,
      trackCount: c.stationcount,
    }));
}

// ───── Exported functions ─────

export async function home() {
  const code = host.setting("country").trim().toUpperCase();
  const [popular, trending, near] = await Promise.all([
    stations("/json/stations/topvote", { limit: 24 }),
    stations("/json/stations/topclick", { limit: 24 }),
    /^[A-Z]{2}$/.test(code)
      ? stations(`/json/stations/bycountrycodeexact/${code}`, { limit: 24 })
      : Promise.resolve([]),
  ]);
  const favs = favorites();
  return {
    sections: [
      favs.length && { title: "My Stations", style: "songs", tracks: favs },
      near.length && { title: "Stations Near You", style: "songs", tracks: near },
      { title: "Most Popular", style: "songs", tracks: popular },
      { title: "Trending Now", style: "songs", tracks: trending },
    ].filter(Boolean),
  };
}

const TABS = [
  { title: "Stations", page: "" },
  { title: "Genres", page: "genres" },
  { title: "Countries", page: "countries" },
];

export async function browse({ page = "" }) {
  const tabs = TABS.map((t) => ({ ...t, selected: t.page === page }));
  if (page === "genres") {
    return { tabs, sections: [{ title: "Genres", style: "grid", playlists: await genreCards() }] };
  }
  if (page === "countries") {
    return { tabs, sections: [{ title: "Countries", style: "grid", playlists: await countryCards() }] };
  }
  const [popular, trending, recent] = await Promise.all([
    stations("/json/stations/topvote", { limit: 36 }),
    stations("/json/stations/topclick", { limit: 36 }),
    stations("/json/stations/lastchange", { limit: 24, order: "", reverse: "" }),
  ]);
  return {
    tabs,
    sections: [
      { title: "Most Popular", tracks: popular },
      { title: "Trending Now", tracks: trending },
      { title: "Recently Updated", tracks: recent },
    ],
  };
}

// A genre or a country, opened from its card.
export async function playlist({ id }) {
  const [kind, value] = [id.slice(0, id.indexOf(":")), id.slice(id.indexOf(":") + 1)];
  if (kind === "tag") {
    return {
      id,
      name: cap(value),
      description: `${cap(value)} stations, most popular first.`,
      tracks: await stations(`/json/stations/bytagexact/${encodeURIComponent(value)}`, { limit: 200 }),
    };
  }
  if (kind === "country") {
    const [info] = await get(`/json/countries/${encodeURIComponent(value)}`).catch(() => []);
    return {
      id,
      name: country(info && info.name) || value,
      description: "Stations from this country, most popular first.",
      tracks: await stations(`/json/stations/bycountrycodeexact/${encodeURIComponent(value)}`, { limit: 200 }),
    };
  }
  const e = new Error("Unknown station list");
  e.code = "unsupported";
  throw e;
}

export async function search({ query, kind = "tracks", offset = 0 }) {
  if (kind !== "tracks" || !query.trim()) return { tracks: [] };
  const tracks = await stations("/json/stations/search", { name: query.trim(), limit: PAGE, offset });
  return { tracks, more: tracks.length === PAGE };
}

export async function stream({ id }) {
  // Counts a listen on Radio Browser and returns the current stream URL
  const r = await get(`/json/url/${encodeURIComponent(id)}`);
  if (!r || !r.ok || !r.url) {
    const e = new Error("This station isn't available right now");
    e.code = "unavailable";
    throw e;
  }
  const hls = /\.m3u8(\?|$)/i.test(r.url);
  return { url: r.url, type: hls ? "hls" : "", live: true };
}

export async function liked() {
  return { tracks: await withGenres(favorites()), more: false };
}

export async function isLiked({ ids }) {
  const favs = new Set(favorites().map((t) => t.id));
  return ids.map((id) => favs.has(id));
}

export async function like({ id, on }) {
  const favs = favorites().filter((t) => t.id !== id);
  if (on) {
    const [st] = await get(`/json/stations/byuuid/${encodeURIComponent(id)}`);
    if (!st) throw new Error("Station not found");
    // `added` lets the library sort My Stations by Date Added
    // Stored as listed (no edits): edits are applied when it's read back
    favs.unshift({ ...toTrack(st, hiddenTags(), {}), added: new Date().toISOString() });
  }
  saveFavorites(favs);
  host.cache.invalidate(["home", "library/tracks"]);
}
