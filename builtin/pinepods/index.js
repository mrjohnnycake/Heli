// PinePods: podcasts from a self-hosted PinePods server.
//
// Subscriptions are albums (their episodes, newest first), the user's Queue,
// Saved episodes and History are three fixed playlists, and the Songs tab
// lists the newest episodes across every subscription. An episode is a
// spoken-word item (kind "podcast"): the app gives it a speed (per podcast),
// resuming and progress reports, which go back to PinePods so every client
// picks up where the listener left off.
//
// Track ids are "<podcastId>-<episodeId>", with a "y" in front for episodes
// of a YouTube channel, so stream() can look an episode up again by itself.

const CACHE_MS = 5 * 60 * 1000;
const PAGE = 1000;

function fail(code, message) {
  const e = new Error(message || code);
  e.code = code;
  return e;
}

// ───── Server and requests ─────

const SETUP = "Fill in the server address and API key in the PinePods settings";

function serverOf(raw) {
  const s = String(raw || "").trim().replace(/\/+$/, "");
  return /^https?:\/\//i.test(s) ? s : `http://${s}`;
}

function server() {
  if (!String(host.setting("server") || "").trim() || !apiKeyOrEmpty()) throw fail("setup", SETUP);
  return serverOf(host.setting("server"));
}

const apiKeyOrEmpty = () => String(host.setting("apiKey") || "").trim();

function apiKey() {
  const k = apiKeyOrEmpty();
  if (!k) throw fail("setup", SETUP);
  return k;
}

function buildUrl(base, path, params = {}) {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined && v !== null && v !== "") q.set(k, String(v));
  }
  const qs = q.toString();
  return `${base}${path}${qs ? `?${qs}` : ""}`;
}

async function request(base, key, path, { method = "GET", params = {}, body } = {}) {
  const headers = { "Api-Key": key, Accept: "application/json" };
  if (body !== undefined) headers["Content-Type"] = "application/json";
  let res;
  try {
    res = await fetch(buildUrl(base, path, params), {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(30000),
    });
  } catch (e) {
    if (e.code) throw e;
    throw new Error(`Can't reach the PinePods server: ${e.message || e}`);
  }
  if (res.status === 401 || res.status === 403) throw fail("signIn", "PinePods didn't accept the API key");
  if (res.status === 404) throw fail("unavailable", `${path}: not found`);
  if (!res.ok) throw new Error(`PinePods: ${path}: HTTP ${res.status}`);
  const text = await res.text();
  if (!text) return null;
  try {
    return JSON.parse(text);
  } catch {
    if (method !== "GET") return null;
    throw fail("setup", "That address doesn't answer as a PinePods server");
  }
}

const api = (path, opts) => request(server(), apiKey(), path, opts);

const cache = new Map();

// [load] once per [key] for a few minutes (per server and key).
async function cached(key, load) {
  const k = `${host.setting("server")}|${apiKeyOrEmpty()}|${key}`;
  const hit = cache.get(k);
  if (hit && Date.now() - hit.at < CACHE_MS) return hit.value;
  const value = await load();
  cache.set(k, { at: Date.now(), value });
  return value;
}

// The PinePods user the API key belongs to.
function userId() {
  return cached("user", async () => {
    const r = await api("/api/data/get_user");
    const id = r && r.retrieved_id;
    if (id === undefined || id === null) throw fail("signIn", "PinePods didn't say whose API key this is");
    return id;
  });
}

// ───── Mapping ─────

// Episodes come in several shapes: per-podcast lists capitalize their field
// names (Episodetitle), the others don't (episodetitle).
function field(row, name) {
  if (!row) return undefined;
  if (row[name] !== undefined) return row[name];
  const cap = name[0].toUpperCase() + name.slice(1);
  return row[cap];
}

const ms = (s) => Math.round((Number(s) || 0) * 1000);

function iso(s) {
  if (!s) return "";
  const d = new Date(String(s).includes("T") || /Z|[+-]\d\d:?\d\d$/.test(s) ? s : String(s).replace(" ", "T"));
  return Number.isNaN(d.getTime()) ? "" : d.toISOString();
}

function images(url) {
  if (!url) return {};
  return { imageUrl: url, images: { small: url, medium: url, large: url } };
}

// What we last heard about each episode (by track id): its flags for the
// track menu, and where its audio is for stream().
const episodes = new Map();

function trackId(podcastId, episodeId, youtube) {
  return `${youtube ? "y" : ""}${podcastId || 0}-${episodeId}`;
}

function parseId(id) {
  const m = /^(y?)(\d+)-(\d+)$/.exec(String(id));
  if (!m) throw fail("unavailable", "Not a PinePods episode");
  return { youtube: m[1] === "y", podcastId: Number(m[2]), episodeId: Number(m[3]) };
}

// An episode as a Track. The podcast takes the album's place (so the app
// remembers a playback speed per podcast) and its author is the artist.
function episodeTrack(row, podcast = {}) {
  const episodeId = field(row, "episodeid");
  const podcastId = field(row, "podcastid") || podcast.id || 0;
  const youtube = !!field(row, "is_youtube");
  const id = trackId(podcastId, episodeId, youtube);
  const art = field(row, "episodeartwork") || podcast.artwork || "";
  const info = {
    url: field(row, "episodeurl") || "",
    downloaded: !!field(row, "downloaded"),
    completed: !!field(row, "completed"),
    saved: !!field(row, "saved"),
    queued: !!field(row, "queued"),
    position: Number(field(row, "listenduration")) || 0,
    duration: Number(field(row, "episodeduration")) || 0,
  };
  episodes.set(id, info);
  const published = iso(field(row, "episodepubdate"));
  const podcastName = field(row, "podcastname") || podcast.name || "";
  const { episode, name } = splitNumber(String(field(row, "episodetitle") || "").trim());
  return {
    id,
    name: name || "Untitled episode",
    episode,
    artists: [{ id: "", name: podcast.author || podcastName || "Podcast" }],
    album: { id: podcastId ? String(podcastId) : "", name: podcastName, ...images(art) },
    duration: ms(info.duration),
    kind: "podcast",
    published,
    added: published,
    description: plainText(field(row, "episodedescription")),
  };
}

// "16 - Title", "1- Title", "12. Title", "#12 Title", "Ep. 12: Title",
// "Episode 12 - Title" → number and title. Titles that only start with a
// number ("10 Things…", "3.5 Million…") are left alone: a separator has to
// follow it, unless it's marked with "#" or "Ep". A bare year ("2024: …")
// stays part of the title.
const MARKED = /^\s*(?:#|(?:episode|ep\.?|no\.)\s*#?)\s*(\d{1,5}[a-z]?)(?:\s*[-–—:|]\s*|\.\s+|\s+)(\S.*)$/i;
const BARE = /^\s*(\d{1,5}[a-z]?)(?:\s*[-–—:|]\s*|\.\s+)(\S.*)$/i;

function splitNumber(title) {
  let m = MARKED.exec(title);
  if (!m) {
    m = BARE.exec(title);
    if (m && /^(19|20)\d\d$/.test(m[1])) m = null;
  }
  return m ? { episode: m[1], name: m[2].trim() } : { episode: "", name: title };
}

// Show notes come as HTML; the app shows plain text, paragraphs kept.
const ENTITIES = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " ", hellip: "…", mdash: "—", ndash: "–", rsquo: "’", lsquo: "‘", rdquo: "”", ldquo: "“" };

function plainText(html) {
  const text = String(html || "")
    .replace(/<(script|style)[\s\S]*?<\/\1>/gi, " ")
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<\/(p|div|li|h\d)>/gi, "\n\n")
    .replace(/<[^>]*>/g, "")
    .replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e) => {
      if (e[0] === "#") {
        const n = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
        return Number.isFinite(n) && n > 0 && n < 0x110000 ? String.fromCodePoint(n) : m;
      }
      return ENTITIES[e.toLowerCase()] ?? m;
    })
    .replace(/[ \t\r\f\v\u00a0]+/g, " ")
    .replace(/ *\n */g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  return text.length > 4000 ? `${text.slice(0, 4000).trimEnd()}…` : text;
}

function podcastAlbum(p) {
  return {
    id: String(p.podcastid),
    name: p.podcastname || "",
    artists: p.author ? [{ id: "", name: p.author }] : [],
    trackCount: Number(p.episodecount) || 0,
    ...images(p.artworkurl),
  };
}

// ───── Lists ─────

function podcasts() {
  return cached("pods", async () => {
    const r = await api(`/api/data/return_pods/${await userId()}`);
    return ((r && r.pods) || []).slice().sort((a, b) => String(a.podcastname).localeCompare(String(b.podcastname)));
  });
}

// Podcast id → { id, name, author, artwork }, for lists that leave them out.
async function podcastIndex() {
  const map = new Map();
  try {
    for (const p of await podcasts()) {
      map.set(Number(p.podcastid), { id: p.podcastid, name: p.podcastname, author: p.author, artwork: p.artworkurl });
    }
  } catch {
    // the episodes still show
  }
  return map;
}

async function tracksOf(rows) {
  const index = await podcastIndex();
  return rows.map((row) => episodeTrack(row, index.get(Number(field(row, "podcastid"))) || {}));
}

async function queueRows() {
  const r = await api("/api/data/get_queued_episodes", { params: { user_id: await userId() } });
  return ((r && r.data) || [])
    .slice()
    .sort((a, b) => (a.queueposition ?? Infinity) - (b.queueposition ?? Infinity));
}

async function savedRows() {
  const r = await api(`/api/data/saved_episode_list/${await userId()}`, { params: { limit: PAGE } });
  return (r && r.saved_episodes) || [];
}

async function historyRows() {
  const r = await api(`/api/data/user_history/${await userId()}`, { params: { limit: PAGE } });
  const d = r && r.data;
  return Array.isArray(d) ? d : (d && (d.episodes || d.data || d.history)) || [];
}

async function recentRows(limit = 200) {
  const r = await api(`/api/data/return_episodes/${await userId()}`, { params: { limit } });
  return (r && r.episodes) || [];
}

async function podcastRows(podcastId) {
  const r = await api("/api/data/podcast_episodes", {
    params: { user_id: await userId(), podcast_id: podcastId, limit: PAGE, sort_by: "date", sort_order: "desc" },
  });
  return (r && r.episodes) || [];
}

const LISTS = {
  queue: { name: "Queue", subtitle: "Up next on every device", rows: queueRows },
  saved: { name: "Saved", subtitle: "Episodes you saved", rows: savedRows },
  history: { name: "History", subtitle: "Recently played", rows: historyRows },
};

function listPlaylist(id, count) {
  const l = LISTS[id];
  return { id, name: l.name, subtitle: l.subtitle, fixed: true, ...(count === undefined ? {} : { trackCount: count }) };
}

// ───── Account, home, library ─────

export async function testConnection({ settings }) {
  const s = String((settings && settings.server) || "").trim();
  const k = String((settings && settings.apiKey) || "").trim();
  if (!s || !k) throw new Error(SETUP);
  const r = await request(serverOf(s), k, "/api/data/get_user");
  if (!r || r.retrieved_id === undefined) throw new Error("That address doesn't answer as a PinePods server");
  return "Connected to PinePods";
}

export async function account() {
  if (!host.setting("server") || !apiKeyOrEmpty()) return null;
  const id = await userId();
  let name = "PinePods";
  try {
    const u = await api(`/api/data/user_details_id/${id}`);
    name = (u && (u.Fullname || u.Username)) || name;
  } catch {
    // the id is enough
  }
  return { id: String(id), name };
}

const inProgress = (t) => {
  const e = episodes.get(t.id);
  return e && !e.completed && e.position > 0;
};

export async function home() {
  const sections = [];
  const [history, queue, recent, pods] = await Promise.all([
    historyRows().catch(() => []),
    queueRows().catch(() => []),
    recentRows(30),
    podcasts(),
  ]);
  const going = (await tracksOf(history)).filter(inProgress).slice(0, 18);
  if (going.length) sections.push({ style: "shelf", title: "Continue Listening", tracks: going });
  const next = await tracksOf(queue);
  if (next.length) sections.push({ style: "songs", title: "Up Next", tracks: next.slice(0, 18) });
  const fresh = await tracksOf(recent);
  if (fresh.length) sections.push({ style: "songs", title: "New Episodes", tracks: fresh });
  if (pods.length) sections.push({ style: "shelf", title: "Your Podcasts", albums: pods.map(podcastAlbum) });
  return { sections };
}

export async function library({ kind, offset = 0 }) {
  if (offset) return { more: false };
  if (kind === "tracks") {
    const tracks = await tracksOf(await recentRows());
    return { tracks, more: false, total: tracks.length };
  }
  if (kind === "albums") {
    const albums = (await podcasts()).map(podcastAlbum);
    return { albums, more: false, total: albums.length };
  }
  if (kind === "playlists") {
    const playlists = Object.keys(LISTS).map((id) => listPlaylist(id));
    return { playlists, more: false, total: playlists.length };
  }
  return { more: false };
}

// A podcast and its episodes, newest first
export async function album({ id }) {
  const pods = await podcasts();
  const p = pods.find((x) => String(x.podcastid) === String(id)) || { podcastid: id, podcastname: "" };
  const pod = { id: p.podcastid, name: p.podcastname, author: p.author, artwork: p.artworkurl };
  const tracks = (await podcastRows(id)).map((row) => episodeTrack(row, pod));
  return { album: { ...podcastAlbum(p), description: p.description || "" }, tracks };
}

// Queue, Saved or History
export async function playlist({ id }) {
  if (!LISTS[id]) throw fail("unavailable", "No such list");
  const tracks = await tracksOf(await LISTS[id].rows());
  return { ...listPlaylist(id, tracks.length), tracks };
}

// ───── Playback ─────

// Where an episode's audio is and where the listener left it. The podcast's
// own list is asked first, so a place saved on another device wins.
async function lookUp(id) {
  const { podcastId, episodeId } = parseId(id);
  if (podcastId) {
    try {
      for (const row of await podcastRows(podcastId)) {
        if (Number(field(row, "episodeid")) === episodeId) {
          episodeTrack({ ...row, podcastid: podcastId }, { id: podcastId });
          return episodes.get(id);
        }
      }
    } catch (e) {
      if (e.code === "signIn" || e.code === "setup") throw e;
    }
  }
  if (episodes.has(id)) return episodes.get(id);
  for (const rows of [queueRows, savedRows, historyRows, recentRows]) {
    try {
      await tracksOf(await rows());
    } catch {
      continue;
    }
    if (episodes.has(id)) return episodes.get(id);
  }
  throw fail("unavailable", "PinePods doesn't have this episode any more");
}

// The last place reported, per episode, to work out time listened.
const reported = new Map();

export async function stream({ id }) {
  const { youtube, episodeId } = parseId(id);
  const e = await lookUp(id);
  const user = await userId();
  let url = e.url;
  // Downloaded episodes (and every YouTube one) come from the server itself
  if (e.downloaded || youtube || !url) {
    url = buildUrl(server(), `/api/data/stream/${episodeId}`, {
      api_key: apiKey(),
      user_id: user,
      type: youtube ? "youtube" : "",
    });
  }
  let at = e.completed ? 0 : e.position;
  // A finished one starts over
  if (e.duration && at >= e.duration - 5) at = 0;
  reported.set(id, { pos: at, at: Date.now() });
  // Into the user's history on every device
  api("/api/data/record_podcast_history", {
    method: "POST",
    body: { episode_id: episodeId, episode_pos: at, user_id: user, is_youtube: youtube },
  }).catch(() => {});
  const ext = (/\.(mp3|m4a|mp4|aac|ogg|opus|flac|wav|webm)(?:\?|$)/i.exec(e.url || "") || [])[1];
  return { url, type: ext ? ext.toLowerCase() : "", start: ms(at) };
}

// Where the listener is, from the app, sent to PinePods. Servers before the
// batch /progress endpoint get the older calls instead.
export async function progress({ track, position, duration, playing, speed = 1, finished }) {
  const { youtube, episodeId } = parseId(track.id);
  const dur = (Number(duration) || 0) / 1000;
  const cur = finished ? dur : (Number(position) || 0) / 1000;
  const last = reported.get(track.id) || { pos: cur, at: Date.now() };
  const wall = (Date.now() - last.at) / 1000;
  const listened = Math.max(0, Math.min(wall, (cur - last.pos) / (Number(speed) || 1)));
  try {
    await api("/api/data/progress", {
      method: "POST",
      body: {
        sent_at: Date.now(),
        client: "desktop",
        updates: [
          {
            episode_id: episodeId,
            is_youtube: youtube,
            position: cur,
            at: Date.now(),
            listened,
            duration: dur || undefined,
            finished: !!finished,
          },
        ],
      },
    });
  } catch (e) {
    if (e.code !== "unavailable") throw e;
    const user = await userId();
    await api("/api/data/record_listen_duration", {
      method: "POST",
      body: { episode_id: episodeId, user_id: user, listen_duration: cur, is_youtube: youtube, episode_duration: dur || undefined },
    });
    if (finished) {
      await api("/api/data/mark_episode_completed", {
        method: "POST",
        body: { episode_id: episodeId, user_id: user, is_youtube: youtube },
      });
    }
  }
  reported.set(track.id, { pos: cur, at: Date.now() });
  const e = episodes.get(track.id);
  if (e) {
    e.position = cur;
    if (finished) e.completed = true;
  }
  if (!playing || finished) afterChange();
}

// Home's Continue Listening and the lists follow the server
function afterChange() {
  host.cache.invalidate(["home", "playlist/history", "playlist/queue", "playlist/saved"]);
}

// ───── Track menu ─────

export async function trackMenu({ track }) {
  const e = episodes.get(track.id) || {};
  return {
    items: [
      e.completed
        ? { id: "unplayed", title: "Mark as Unplayed", icon: "check-circle" }
        : { id: "played", title: "Mark as Played", icon: "check-circle" },
      e.saved ? { id: "unsave", title: "Remove from Saved", icon: "heart-filled" } : { id: "save", title: "Save Episode", icon: "heart" },
      e.queued
        ? { id: "unqueue", title: "Remove from PinePods Queue", icon: "queue" }
        : { id: "queue", title: "Add to PinePods Queue", icon: "queue" },
    ],
    hide: ["like", "addToPlaylist", "artist", "similar", "dislike"],
  };
}

const ACTIONS = {
  played: { path: "/api/data/mark_episode_completed", flag: ["completed", true], toast: "Marked as played" },
  unplayed: { path: "/api/data/mark_episode_uncompleted", flag: ["completed", false], toast: "Marked as unplayed" },
  save: { path: "/api/data/save_episode", flag: ["saved", true], toast: "Saved" },
  unsave: { path: "/api/data/remove_saved_episode", flag: ["saved", false], toast: "Removed from Saved" },
  queue: { path: "/api/data/queue_pod", flag: ["queued", true], toast: "Added to the PinePods queue" },
  unqueue: { path: "/api/data/remove_queued_pod", flag: ["queued", false], toast: "Removed from the PinePods queue" },
};

export async function menuAction({ id, track }) {
  const a = ACTIONS[id];
  if (!a) return {};
  const { youtube, episodeId } = parseId(track.id);
  await api(a.path, {
    method: "POST",
    body: { episode_id: episodeId, user_id: await userId(), is_youtube: youtube },
  });
  const e = episodes.get(track.id);
  if (e) e[a.flag[0]] = a.flag[1];
  if (id === "unplayed" && e) e.position = 0;
  afterChange();
  return { toast: a.toast };
}
