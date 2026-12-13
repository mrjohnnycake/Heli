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
  return rows.map(toTrack);
}

// ───── Mapping ─────

const cap = (s) => s.replace(/\b\w/g, (c) => c.toUpperCase());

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

// A station's genres: its first few directory tags, as shown on its row.
function stationGenres(st) {
  return (st.tags || "")
    .split(",")
    .map((t) => t.trim())
    .filter(Boolean)
    .slice(0, 3)
    .map(cap);
}

// A station as a Track. The subtitle (shown where an artist would be) is the
// genres plus the stream quality; the country takes the album's place. `genres`
// feeds the Library's Genres A-Z (a station shows under each of its genres).
function toTrack(st) {
  const tags = stationGenres(st);
  const subtitle = [tags.join(", "), codecLabel(st)].filter(Boolean).join(" · ");
  const image = (st.favicon || "").trim();
  return {
    id: st.stationuuid,
    name: (st.name || "").trim() || "Unnamed station",
    artists: [{ id: "", name: subtitle || "Internet radio" }],
    album: {
      id: "",
      name: country(st.country) || st.countrycode || "",
      imageUrl: /^https?:\/\//.test(image) ? image : "",
    },
    url: st.homepage || "",
    genres: tags,
  };
}

// ───── Favorites (stored locally) ─────

const FAV = "favorites";
const favorites = () => host.storage.get(FAV) || [];
const saveFavorites = (list) => host.storage.set(FAV, list);

// Favorites saved before genres were stored get them once, in one request.
async function withGenres(favs) {
  const missing = favs.filter((t) => !Array.isArray(t.genres));
  if (!missing.length) return favs;
  try {
    const rows = await get("/json/stations/byuuid", {
      uuids: missing.map((t) => t.id).join(","),
    });
    const found = new Map(rows.map((st) => [st.stationuuid, stationGenres(st)]));
    const out = favs.map((t) =>
      Array.isArray(t.genres) ? t : { ...t, genres: found.get(t.id) || [] },
    );
    saveFavorites(out);
    return out;
  } catch {
    return favs; // offline: try again next time
  }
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
    favs.unshift({ ...toTrack(st), added: new Date().toISOString() });
  }
  saveFavorites(favs);
  host.cache.invalidate(["home", "library/tracks"]);
}
