// Audiobookshelf: audiobooks from a self-hosted Audiobookshelf server.
//
// A book is one item (kind "audiobook") with its chapters; the app gives it a
// speed, chapter navigation and resuming, and tells us where the listener is
// (progress), which goes back to the server as a listening session. Only
// libraries of books are used (no podcasts), and books without audio
// (ebooks) are left out everywhere.

const CLIENT = "YesPlayMusic";
const VERSION = "0.1.0";
const PAGE = 500;
const CACHE_MS = 5 * 60 * 1000;

function fail(code, message) {
  const e = new Error(message || code);
  e.code = code;
  return e;
}

// ───── Server and requests ─────

function server() {
  const s = String(host.setting("server") || "").trim().replace(/\/+$/, "");
  if (!s || !apiKeyOrEmpty()) {
    throw fail("setup", "Fill in the server address and API key in the Audiobookshelf settings");
  }
  return /^https?:\/\//i.test(s) ? s : `http://${s}`;
}

const apiKeyOrEmpty = () => String(host.setting("apiKey") || "").trim();

function apiKey() {
  const k = apiKeyOrEmpty();
  if (!k) throw fail("setup", "Fill in the server address and API key in the Audiobookshelf settings");
  return k;
}

function buildUrl(path, params = {}) {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined && v !== null && v !== "") q.set(k, String(v));
  }
  const qs = q.toString();
  return `${server()}${path}${qs ? `?${qs}` : ""}`;
}

async function api(path, { method = "GET", params = {}, body } = {}) {
  const headers = { Authorization: `Bearer ${apiKey()}`, Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  let res;
  try {
    res = await fetch(buildUrl(path, params), {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(30000),
    });
  } catch (e) {
    if (e.code) throw e;
    throw new Error(`Can't reach the Audiobookshelf server: ${e.message || e}`);
  }
  if (res.status === 401 || res.status === 403) {
    throw fail("signIn", "Audiobookshelf didn't accept the API key");
  }
  if (res.status === 404) throw fail("unavailable", `${path}: not found`);
  if (!res.ok) throw new Error(`Audiobookshelf: ${path}: HTTP ${res.status}`);
  const text = await res.text();
  if (!text) return null;
  try {
    return JSON.parse(text);
  } catch {
    // Some write endpoints answer with a plain "OK"
    if (method !== "GET") return null;
    throw fail("setup", "That address doesn't answer as an Audiobookshelf server");
  }
}

// A server path (an image, an audio file) as a URL the player can open on its
// own: the key rides along as ?token=, which Audiobookshelf accepts for media.
function mediaUrl(path, params = {}) {
  const base = new URL(server());
  // Behind a sub-path the server already puts that path in front
  const prefix = base.pathname.replace(/\/+$/, "");
  const full = prefix && path.startsWith(`${prefix}/`) ? `${base.origin}${path}` : `${server()}${path}`;
  const u = new URL(full);
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined && v !== null && v !== "") u.searchParams.set(k, String(v));
  }
  u.searchParams.set("token", apiKey());
  return u.toString();
}

const cache = new Map();

// [load] once per [key] for a few minutes (per server, key and library).
async function cached(key, load) {
  const k = `${host.setting("server")}|${apiKeyOrEmpty()}|${host.setting("library")}|${key}`;
  const hit = cache.get(k);
  if (hit && Date.now() - hit.at < CACHE_MS) return hit.value;
  const value = await load();
  cache.set(k, { at: Date.now(), value });
  return value;
}

function deviceId() {
  let id = host.storage.get("deviceId");
  if (!id) {
    let hex = "";
    for (let i = 0; i < 16; i++) hex += Math.floor(Math.random() * 16).toString(16);
    id = `ypm-${hex}`;
    host.storage.set("deviceId", id);
  }
  return id;
}

// ───── Libraries ─────

// The book libraries in use: every one, or the one named in settings.
// Podcast libraries are never used.
function bookLibraries() {
  return cached("libraries", async () => {
    const r = await api("/api/libraries");
    const all = Array.isArray(r) ? r : (r && r.libraries) || [];
    let books = all.filter((l) => l.mediaType === "book");
    const want = String(host.setting("library") || "").trim().toLowerCase();
    if (want) {
      books = books.filter((l) => l.id.toLowerCase() === want || String(l.name || "").toLowerCase() === want);
      if (!books.length) throw fail("setup", `There's no audiobook library called "${host.setting("library")}"`);
    }
    if (!books.length) throw fail("setup", "This server has no audiobook library");
    return books.map((l) => ({ id: l.id, name: l.name || "" }));
  });
}

// Every page of [path] (results/total style).
async function allPages(path, params = {}) {
  const out = [];
  for (let page = 0; ; page++) {
    const r = await api(path, { params: { ...params, limit: PAGE, page } });
    const rows = (r && r.results) || [];
    out.push(...rows);
    const total = (r && r.total) || 0;
    if (!rows.length || out.length >= total || rows.length < PAGE) return out;
  }
}

// ───── Mapping ─────

// Ebooks are books without audio
function hasAudio(item) {
  const m = (item && item.media) || {};
  const n = [m.numAudioFiles, m.numTracks, m.audioFiles && m.audioFiles.length, m.tracks && m.tracks.length].find(
    (x) => typeof x === "number",
  );
  return n === undefined ? (m.duration || 0) > 0 : n > 0;
}

const isBook = (item) => item && item.mediaType !== "podcast" && hasAudio(item);

function coverOf(item) {
  if (!item.media || !item.media.coverPath) return {};
  const path = `/api/items/${item.id}/cover`;
  return {
    imageUrl: mediaUrl(path, { format: "jpeg" }),
    images: {
      small: mediaUrl(path, { width: 256, format: "jpeg" }),
      medium: mediaUrl(path, { width: 512, format: "jpeg" }),
      large: mediaUrl(path, { width: 1024, format: "jpeg" }),
    },
  };
}

function splitNames(s) {
  return String(s || "")
    .split(/\s*,\s*|\s+&\s+/)
    .map((x) => x.trim())
    .filter(Boolean);
}

// Series as it reads after the title: "Mistborn #1"
function seriesOf(md) {
  const s = Array.isArray(md.series) ? md.series[0] : md.series;
  if (s && s.name) return `${s.name}${s.sequence ? ` #${s.sequence}` : ""}`;
  return md.seriesName || "";
}

// The sequence number of a book in [seriesId] (for ordering a series).
function sequenceOf(item, seriesId) {
  const md = (item.media && item.media.metadata) || {};
  const list = Array.isArray(md.series) ? md.series : md.series ? [md.series] : [];
  const s = list.find((x) => x.id === seriesId) || list[0];
  const raw = (s && s.sequence) || item.seriesSequence || (String(md.seriesName || "").match(/#\s*([\d.]+)/) || [])[1];
  const n = parseFloat(raw);
  return Number.isFinite(n) ? n : Infinity;
}

const seconds = (s) => Math.round((Number(s) || 0) * 1000);

function chaptersOf(list) {
  if (!Array.isArray(list)) return undefined;
  return list.map((c) => ({ title: String(c.title || "").trim(), start: seconds(c.start), end: seconds(c.end) }));
}

// A book as a Track. Authors are its artists (linked when we know their ids)
// and the series takes the album's place.
function bookTrack(item, authorIds) {
  const md = (item.media && item.media.metadata) || {};
  let artists = Array.isArray(md.authors) && md.authors.length
    ? md.authors.map((a) => ({ id: a.id || "", name: a.name || "" }))
    : splitNames(md.authorName).map((name) => ({ id: (authorIds && authorIds.get(name.toLowerCase())) || "", name }));
  if (!artists.length) artists = [{ id: "", name: "Unknown author" }];
  return {
    id: item.id,
    name: md.title || "Untitled",
    artists,
    album: { id: "", name: seriesOf(md), ...coverOf(item) },
    duration: seconds(item.media && item.media.duration),
    kind: "audiobook",
    chapters: chaptersOf(item.media && item.media.chapters),
    added: item.addedAt ? new Date(item.addedAt).toISOString() : "",
    genres: Array.isArray(md.genres) ? md.genres : [],
    description: md.description || "",
  };
}

const books = (items, authorIds) => items.filter(isBook).map((x) => bookTrack(x, authorIds));

function authorArtist(a) {
  const out = { id: a.id, name: a.name || "" };
  if (a.imagePath) {
    const path = `/api/authors/${a.id}/image`;
    out.imageUrl = mediaUrl(path);
    out.images = { small: mediaUrl(path, { width: 256 }), medium: mediaUrl(path, { width: 512 }) };
  }
  return out;
}

// Series ids are kept with their library: "libraryId:seriesId"
function seriesPlaylist(libId, s, items) {
  const withAudio = (items || s.books || []).filter(isBook);
  const first = withAudio[0];
  return {
    id: `${libId}:${s.id}`,
    name: s.name || "",
    trackCount: withAudio.length,
    subtitle: withAudio.length === 1 ? "1 book" : `${withAudio.length} books`,
    ...(first ? coverOf(first) : {}),
  };
}

// Author name → id, so books from lists (which only carry names) link to
// their authors.
function authorIndex() {
  return cached("authorIndex", async () => {
    const map = new Map();
    for (const lib of await bookLibraries()) {
      try {
        for (const a of await authorsOf(lib.id)) map.set(String(a.name || "").toLowerCase(), a.id);
      } catch {
        // without links, then
      }
    }
    return map;
  });
}

async function authorsOf(libId) {
  const r = await api(`/api/libraries/${libId}/authors`);
  return (r && r.authors) || (Array.isArray(r) ? r : []);
}

// ───── Listening progress (from the server) ─────

let known = { at: 0, map: new Map() };

async function progressMap(fresh = false) {
  if (!fresh && Date.now() - known.at < 60000) return known.map;
  const me = await api("/api/me");
  const map = new Map();
  for (const p of (me && me.mediaProgress) || []) {
    if (!p.episodeId) map.set(p.libraryItemId, p);
  }
  known = { at: Date.now(), map };
  return map;
}

// ───── Account, home, library, search ─────

export async function account() {
  if (!host.setting("server") || !apiKeyOrEmpty()) return null;
  const me = await api("/api/me");
  return { id: (me && me.id) || "abs", name: (me && me.username) || "Audiobookshelf" };
}

export async function home() {
  progressMap().catch(() => {}); // for the track menu's finished marks
  const libs = await bookLibraries();
  const ids = await authorIndex();
  const sections = [];
  for (const lib of libs) {
    const shelves = await api(`/api/libraries/${lib.id}/personalized`, { params: { limit: 18 } });
    for (const sh of Array.isArray(shelves) ? shelves : []) {
      const title = libs.length > 1 ? `${sh.label} · ${lib.name}` : sh.label;
      const list = sh.entities || [];
      if (sh.type === "book") {
        const tracks = books(list, ids);
        if (tracks.length) sections.push({ style: "shelf", title, tracks });
      } else if (sh.type === "series") {
        const playlists = list.map((s) => seriesPlaylist(lib.id, s)).filter((p) => p.trackCount > 0);
        if (playlists.length) sections.push({ style: "shelf", title, playlists });
      } else if (sh.type === "authors") {
        const artists = list.map(authorArtist);
        if (artists.length) sections.push({ style: "shelf", title, artists });
      }
    }
  }
  return { sections };
}

export async function library({ kind, offset = 0 }) {
  if (offset) return { more: false };
  const libs = await bookLibraries();
  if (kind === "tracks") {
    progressMap().catch(() => {});
    const ids = await authorIndex();
    const items = [];
    for (const lib of libs) {
      items.push(...(await allPages(`/api/libraries/${lib.id}/items`, { minified: 1, sort: "media.metadata.title" })));
    }
    const tracks = books(items, ids);
    return { tracks, more: false, total: tracks.length };
  }
  if (kind === "artists") {
    const artists = [];
    for (const lib of libs) {
      for (const a of await authorsOf(lib.id)) {
        if (a.numBooks === undefined || a.numBooks > 0) artists.push(authorArtist(a));
      }
    }
    return { artists, more: false, total: artists.length };
  }
  if (kind === "playlists") {
    const playlists = [];
    for (const lib of libs) {
      for (const s of await allPages(`/api/libraries/${lib.id}/series`, { sort: "name" })) {
        const p = seriesPlaylist(lib.id, s);
        if (p.trackCount > 0) playlists.push(p);
      }
    }
    return { playlists, more: false, total: playlists.length };
  }
  return { more: false };
}

export async function search({ query, kind = "tracks", offset = 0 }) {
  if (offset) return { more: false };
  const libs = await bookLibraries();
  const ids = await authorIndex();
  const out = { tracks: [], artists: [], playlists: [], more: false };
  for (const lib of libs) {
    const r = await api(`/api/libraries/${lib.id}/search`, { params: { q: query.trim(), limit: 25 } });
    if (!r) continue;
    out.tracks.push(...books((r.book || []).map((b) => b.libraryItem || b), ids));
    out.artists.push(...(r.authors || []).map(authorArtist));
    for (const x of r.series || []) {
      const s = x.series || x;
      const p = seriesPlaylist(lib.id, s, x.books);
      if (p.trackCount > 0) out.playlists.push(p);
    }
  }
  if (kind === "artists") return { artists: out.artists, more: false };
  if (kind === "playlists") return { playlists: out.playlists, more: false };
  return { tracks: out.tracks, more: false };
}

// An author's books, by series and then title
export async function artist({ id }) {
  const a = await api(`/api/authors/${encodeURIComponent(id)}`, { params: { include: "items" } });
  const ids = await authorIndex();
  const tracks = books((a && a.libraryItems) || [], ids).sort(
    (x, y) => x.album.name.localeCompare(y.album.name, undefined, { numeric: true }) || x.name.localeCompare(y.name),
  );
  return { artist: authorArtist(a || { id, name: "" }), tracks, albums: [], related: [] };
}

// A series as a playlist, in reading order
export async function playlist({ id }) {
  const [libId, seriesId] = String(id).split(":");
  const items = await allPages(`/api/libraries/${libId}/items`, {
    minified: 1,
    filter: `series.${base64(seriesId)}`,
  });
  const ids = await authorIndex();
  const inOrder = items.filter(isBook).sort((a, b) => sequenceOf(a, seriesId) - sequenceOf(b, seriesId));
  let name = "";
  try {
    const s = await api(`/api/series/${encodeURIComponent(seriesId)}`);
    name = (s && s.name) || "";
  } catch {
    // the books still show
  }
  const p = seriesPlaylist(libId, { id: seriesId, name }, inOrder);
  return { ...p, tracks: inOrder.map((x) => bookTrack(x, ids)) };
}

// ───── Playback ─────

// Open listening sessions by book; at most one stays open.
const sessions = new Map();

async function closeSessions() {
  for (const [item, s] of [...sessions]) {
    sessions.delete(item);
    try {
      await api(`/api/session/${s.id}/close`, {
        method: "POST",
        body: { currentTime: s.pos, timeListened: 0, duration: s.duration },
      });
    } catch {
      // the server closes forgotten sessions itself
    }
  }
}

const MIME = ["audio/flac", "audio/mpeg", "audio/mp4", "audio/ogg", "audio/aac", "audio/webm", "audio/x-m4b"];

export async function stream({ id }) {
  await closeSessions();
  const sess = await api(`/api/items/${encodeURIComponent(id)}/play`, {
    method: "POST",
    body: {
      deviceInfo: { deviceId: deviceId(), clientName: CLIENT, clientVersion: VERSION },
      forceDirectPlay: true,
      forceTranscode: false,
      supportedMimeTypes: MIME,
      mediaPlayer: "mpv",
    },
  });
  const tracks = ((sess && sess.audioTracks) || []).slice().sort((a, b) => (a.index || 0) - (b.index || 0));
  if (!tracks.length) throw fail("unavailable", "This book has no audio to play");
  const duration = Number(sess.duration) || tracks.reduce((n, t) => n + (Number(t.duration) || 0), 0);
  let at = Number(sess.currentTime) || 0;
  // A finished book starts over
  if (duration && at >= duration - 5) at = 0;
  sessions.set(id, { id: sess.id, pos: at, at: Date.now(), duration });
  const urls = tracks.map((t) => mediaUrl(t.contentUrl));
  const ext = (String(tracks[0].metadata && tracks[0].metadata.ext) || "").replace(/^\./, "");
  return {
    url: urls[0],
    type: ext || String(tracks[0].mimeType || "").split("/").pop() || "",
    headers: { Authorization: `Bearer ${apiKey()}` },
    start: seconds(at),
    parts: tracks.length > 1 ? tracks.map((t, i) => ({ url: urls[i], duration: seconds(t.duration) })) : undefined,
    chapters: chaptersOf(sess.chapters),
  };
}

// Where the listener is, from the app: synced into the open session (which
// also records listening time), or saved as progress when there's none.
export async function progress({ track, position, duration, playing, speed = 1, finished }) {
  const id = track.id;
  const cur = (Number(position) || 0) / 1000;
  const dur = (Number(duration) || 0) / 1000;
  const s = sessions.get(id);
  if (finished) {
    await api(`/api/me/progress/${encodeURIComponent(id)}`, {
      method: "PATCH",
      body: { isFinished: true, currentTime: dur, duration: dur, progress: 1 },
    });
    if (s) s.pos = dur;
    await closeSessions();
    afterChange();
    return;
  }
  if (s) {
    const wall = (Date.now() - s.at) / 1000;
    const listened = Math.max(0, Math.min(wall, (cur - s.pos) / (Number(speed) || 1)));
    try {
      await api(`/api/session/${s.id}/sync`, {
        method: "POST",
        body: { currentTime: cur, timeListened: listened, duration: dur || s.duration },
      });
      s.pos = cur;
      s.at = Date.now();
      if (!playing) afterChange();
      return;
    } catch (e) {
      if (e.code !== "unavailable") throw e;
      sessions.delete(id); // the server dropped it (restarted)
    }
  }
  await api(`/api/me/progress/${encodeURIComponent(id)}`, {
    method: "PATCH",
    body: { currentTime: cur, duration: dur, progress: dur ? Math.min(1, cur / dur) : 0, isFinished: false },
  });
  if (!playing) afterChange();
}

// Home's Continue Listening and the finished marks follow the server
function afterChange() {
  known.at = 0;
  host.cache.invalidate(["home"]);
}

// ───── Track menu: finished or not ─────

export async function trackMenu({ track }) {
  const p = known.map.get(track.id);
  return {
    items: [
      p && p.isFinished
        ? { id: "unfinish", title: "Mark as Not Finished", icon: "check-circle" }
        : { id: "finish", title: "Mark as Finished", icon: "check-circle" },
    ],
    hide: ["like", "addToPlaylist", "similar", "dislike"],
  };
}

export async function menuAction({ id, track }) {
  const finish = id === "finish";
  await api(`/api/me/progress/${encodeURIComponent(track.id)}`, {
    method: "PATCH",
    body: finish ? { isFinished: true } : { isFinished: false, currentTime: 0, progress: 0 },
  });
  afterChange();
  await progressMap(true).catch(() => {});
  return { toast: finish ? "Marked as finished" : "Marked as not finished" };
}

// ───── Helpers ─────

// Base64 (series filters are written as series.<base64 id>)
function base64(s) {
  // Ids are ASCII (UUIDs or similar)
  const bytes = [...String(s)].map((c) => c.charCodeAt(0) & 255);
  const abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  let out = "";
  for (let i = 0; i < bytes.length; i += 3) {
    const [a, b = 0, c = 0] = bytes.slice(i, i + 3);
    const n = (a << 16) | (b << 8) | c;
    out += abc[(n >> 18) & 63] + abc[(n >> 12) & 63];
    out += i + 1 < bytes.length ? abc[(n >> 6) & 63] : "=";
    out += i + 2 < bytes.length ? abc[n & 63] : "=";
  }
  return out;
}
