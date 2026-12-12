// Auto-Life TTRPG for Alexandria: a code mod (Alexandria's docs/CODE_MODS.md) that keeps a living world running behind a
// table. The world itself runs in the Auto-Life sidecar (server/life_server.gd in this repo); this mod only links an
// Alexandria world to one there, moves it on when the world clock moves, and hands each viewer what they may know.
// The sim is the only truth: nothing here invents or changes world state, it only asks the sidecar.
//
// Install: clone this repo as a folder in Alexandria's code mods folder (ALX_CODE_MODS_DIR, /data/code-mods in Docker),
// approve it under Admin > Code mods, restart, then turn on the "Auto-Life living world" house rule in a world.
// Server settings (environment): ALX_AUTO_LIFE_URL (the sidecar, default http://127.0.0.1:8095), ALX_AUTO_LIFE_TOKEN
// (the sidecar's LIFE_TOKEN), ALX_AUTO_LIFE_PARTY (the party id players count as, default "main").
//
// Routes, at /api/worlds/:world/codemods/auto-life/ (the house rule must be on):
//   GET  status                 GM: the link, the date, the kit's features, the arcs. Others: the date only.
//   POST link   { world: "continent" | "vale", seed } or { data }   (GM) make the living world for this world
//   POST unlink { delete }      (GM) stop following the clock; delete: true also deletes the sim's world
//   POST sync                   (GM) catch up with the world clock now
//   POST advance { days }       (GM) move the living world on by hand (the clock is not moved)
//   GET  news   ?limit&since_day   what the viewer may know, newest first (the GM: everything)
//   GET  digest ?place&since_day&count   "since you were here" for a place, most important first
//   GET  arcs                   (GM) every arc and how it stands
//   POST push / complete / learn   (GM) a deed of the players bending a beat / a quest they did / a party learns of an arc

const ID = 'auto-life';
const MINUTES_PER_DAY = 1440;
const MAX_DAYS = 3650;
const SYNC_EVERY_MS = 5 * 60 * 1000;

const SCHEMA = `
  CREATE TABLE IF NOT EXISTS auto_life_worlds (
    world_id TEXT PRIMARY KEY,
    life_id TEXT NOT NULL,
    synced_minutes INTEGER NOT NULL,
    linked_at TEXT NOT NULL,
    last_error TEXT
  );`;

const one = (d, sql, ...p) => d.db.prepare(sql).get(...p);
const run = (d, sql, ...p) => d.db.prepare(sql).run(...p);
const all = (d, sql, ...p) => d.db.prepare(sql).all(...p);

/** Is the house rule on in this world? */
export function ruleOn(d, worldId) {
  try { return one(d, 'SELECT enabled FROM mods WHERE world_id = ? AND id = ?', worldId, ID)?.enabled === 1; } catch { return false; }
}

/** The world clock now, in minutes (0 for a world whose clock never moved). */
export function clockMinutes(d, worldId) {
  try { return Number(one(d, 'SELECT minutes FROM clock_worlds WHERE world_id = ?', worldId)?.minutes ?? 0); } catch { return 0; }
}

/** The sim's id for an Alexandria world. */
export const lifeId = (worldId) => ('alx-' + String(worldId).replace(/[^A-Za-z0-9_-]/g, '_')).slice(0, 64);

const link = (d, worldId) => one(d, 'SELECT * FROM auto_life_worlds WHERE world_id = ?', worldId);
const gmNote = (d, worldId, text) => { try { d.hub.emit(worldId, 'mods-note', { mod: ID, text: text.slice(0, 400) }, (v) => v.role === 'gm'); } catch { /* a note never breaks anything */ } };

class SidecarError extends Error {}

/** One request to the sidecar: the answer's JSON, or a SidecarError saying what went wrong. */
export async function sidecar(d, method, path, body) {
  const base = (d.env.ALX_AUTO_LIFE_URL || 'http://127.0.0.1:8095').replace(/\/$/, '');
  const headers = { 'content-type': 'application/json' };
  if (d.env.ALX_AUTO_LIFE_TOKEN) headers['x-life-token'] = d.env.ALX_AUTO_LIFE_TOKEN;
  let res;
  try {
    res = await (d.fetch ?? fetch)(base + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(180000) });
  } catch (e) {
    throw new SidecarError(`The Auto-Life sidecar is not reachable at ${base} (${e?.cause?.code ?? e?.name ?? 'error'})`);
  }
  let out = {};
  try { out = await res.json(); } catch { /* an empty or broken answer */ }
  if (!res.ok) throw new SidecarError(out?.error ?? `The sidecar answered ${res.status}`);
  return out;
}

// One sync at a time per world: a clock that moves twice fast must not advance the sim twice for the same days.
const busy = new Map();

/** Catch the living world up with the world clock: whole days passed since it was last synced. */
export function sync(d, worldId) {
  const prev = busy.get(worldId) ?? Promise.resolve();
  const next = prev.then(() => syncNow(d, worldId)).catch(() => null);
  busy.set(worldId, next);
  next.finally(() => { if (busy.get(worldId) === next) busy.delete(worldId); });
  return next;
}

async function syncNow(d, worldId) {
  const row = link(d, worldId);
  if (!row || !ruleOn(d, worldId)) return null;
  const minutes = clockMinutes(d, worldId);
  if (minutes < row.synced_minutes) {
    // The clock went back. The living world does not go back in time; it counts on from here.
    run(d, 'UPDATE auto_life_worlds SET synced_minutes = ? WHERE world_id = ?', minutes, worldId);
    gmNote(d, worldId, 'Auto-Life: the world clock went back. The living world keeps what happened and counts on from the new date.');
    return { days: 0 };
  }
  const days = Math.min(MAX_DAYS, Math.floor((minutes - row.synced_minutes) / MINUTES_PER_DAY));
  if (days <= 0) return { days: 0 };
  try {
    const out = await sidecar(d, 'POST', `/w/${row.life_id}/advance`, { days });
    run(d, 'UPDATE auto_life_worlds SET synced_minutes = ?, last_error = NULL WHERE world_id = ?', row.synced_minutes + days * MINUTES_PER_DAY, worldId);
    gmNote(d, worldId, `Auto-Life: the world lived ${days} day${days === 1 ? '' : 's'} (${out.events ?? 0} things happened). See the living world's news.`);
    return { days, ...out };
  } catch (e) {
    run(d, 'UPDATE auto_life_worlds SET last_error = ? WHERE world_id = ?', String(e.message).slice(0, 300), worldId);
    gmNote(d, worldId, `Auto-Life could not catch up: ${e.message}`);
    throw e;
  }
}

// --- Routes ---------------------------------------------------------------------------------------------------------

const viewer = (res) => res.locals?.w?.viewer ?? { role: 'guest', accountId: '' };
const worldOf = (res) => res.locals?.w?.world?.id;
const isGM = (res) => viewer(res).role === 'gm';
/** Who the asker is, for the sim's "may know": the GM, else the party and the asker's own account. */
const whoOf = (d, res) => (isGM(res) ? 'gm' : [d.env.ALX_AUTO_LIFE_PARTY || 'main', viewer(res).accountId].filter(Boolean).join(','));
const q = (v) => encodeURIComponent(String(v ?? ''));

function handler(fn) {
  return (req, res) => {
    Promise.resolve().then(() => fn(req, res)).then((out) => { if (out !== undefined && !res.headersSent) res.json(out); }).catch((e) => {
      if (res.headersSent) return;
      if (e instanceof SidecarError) res.status(502).json({ error: e.message });
      else res.status(e.status ?? 500).json({ error: e.message ?? 'error' });
    });
  };
}

const fail = (status, message) => Object.assign(new Error(message), { status });
const needGM = (res) => { if (!isGM(res)) throw fail(403, 'Only the Game Master can do that'); };
const needLink = (d, res) => { const row = link(d, worldOf(res)); if (!row) throw fail(409, 'This world has no living world yet: the GM links one first (POST link)'); return row; };

function routes(d) {
  try { d.db.exec(SCHEMA); } catch { /* the registry made it already */ }
  const r = d.Router();
  r.use((req, res, next) => {
    if (!ruleOn(d, worldOf(res))) return res.status(409).json({ error: 'Turn on the "Auto-Life living world" house rule under Mods first' });
    next();
  });

  r.get('/status', handler(async (_req, res) => {
    const row = link(d, worldOf(res));
    if (!row) return { linked: false };
    const st = await sidecar(d, 'GET', `/w/${row.life_id}/status`);
    if (!isGM(res)) return { linked: true, day: st.day, date: st.date };
    return { linked: true, lifeId: row.life_id, linkedAt: row.linked_at, lastError: row.last_error, syncedMinutes: row.synced_minutes, clockMinutes: clockMinutes(d, worldOf(res)), ...st };
  }));

  r.post('/link', handler(async (req, res) => {
    needGM(res);
    const b = req.body ?? {};
    const body = b.data && typeof b.data === 'object' ? { data: b.data } : { world: String(b.world ?? 'continent') };
    if (b.seed !== undefined) body.seed = Number(b.seed) | 0;
    const w = worldOf(res);
    const id = lifeId(w);
    const out = await sidecar(d, 'POST', `/w/${id}/create`, body);
    run(d, `INSERT INTO auto_life_worlds (world_id, life_id, synced_minutes, linked_at, last_error) VALUES (?, ?, ?, ?, NULL)
      ON CONFLICT(world_id) DO UPDATE SET life_id = excluded.life_id, synced_minutes = excluded.synced_minutes, linked_at = excluded.linked_at, last_error = NULL`,
    w, id, clockMinutes(d, w), new Date().toISOString());
    return { linked: true, lifeId: id, ...out };
  }));

  r.post('/unlink', handler(async (req, res) => {
    needGM(res);
    const row = needLink(d, res);
    if (req.body?.delete === true) await sidecar(d, 'POST', `/w/${row.life_id}/delete`, {});
    run(d, 'DELETE FROM auto_life_worlds WHERE world_id = ?', worldOf(res));
    return { linked: false, deleted: req.body?.delete === true };
  }));

  r.post('/sync', handler(async (_req, res) => { needGM(res); needLink(d, res); return (await sync(d, worldOf(res))) ?? { days: 0 }; }));

  r.post('/advance', handler(async (req, res) => {
    needGM(res);
    const row = needLink(d, res);
    const days = Number(req.body?.days);
    if (!Number.isInteger(days) || days < 1 || days > MAX_DAYS) throw fail(400, `days must be a whole number from 1 to ${MAX_DAYS}`);
    return sidecar(d, 'POST', `/w/${row.life_id}/advance`, { days });
  }));

  r.get('/news', handler(async (req, res) => {
    const row = needLink(d, res);
    return sidecar(d, 'GET', `/w/${row.life_id}/events?who=${q(whoOf(d, res))}&limit=${q(req.query?.limit ?? 30)}&since_day=${q(req.query?.since_day ?? 0)}`);
  }));

  r.get('/digest', handler(async (req, res) => {
    const row = needLink(d, res);
    if (!req.query?.place) throw fail(400, 'place is needed');
    return sidecar(d, 'GET', `/w/${row.life_id}/digest?place=${q(req.query.place)}&since_day=${q(req.query.since_day ?? 0)}&count=${q(req.query.count ?? 10)}&who=${q(whoOf(d, res))}`);
  }));

  r.get('/arcs', handler(async (_req, res) => {
    needGM(res);
    const row = needLink(d, res);
    const st = await sidecar(d, 'GET', `/w/${row.life_id}/status`);
    return { arcs: st.arcs ?? [] };
  }));

  for (const what of ['push', 'complete', 'learn']) {
    r.post('/' + what, handler(async (req, res) => {
      needGM(res);
      const row = needLink(d, res);
      const b = req.body ?? {};
      if (!b.arc) throw fail(400, 'arc is needed');
      return sidecar(d, 'POST', `/w/${row.life_id}/${what}`, b);
    }));
  }
  return r;
}

// --- The feature -----------------------------------------------------------------------------------------------------

const path = (p) => `codemods/${ID}/${p}`;

export default {
  id: ID,
  schema: SCHEMA,
  houseRules: [{
    kit: 2, id: ID, name: 'Auto-Life living world', version: '0.5.0', author: 'Zenth',
    summary: 'The world lives on between sessions: rulers rise and fall, plots move, news travels. Run by the Auto-Life sidecar.',
    rules: [{ term: 'Living world (house rule)', text: 'When days pass on the world clock, the world **lives them**: the Auto-Life simulation moves its people, realms and plots on, and what reaches you comes as news and rumour.' }],
    assistant: {
      words: ['living world', 'auto-life', 'news', 'rumour', 'rumor'],
      gm: 'Auto-Life is on: the world lives on as the clock moves. Use auto_life_news, auto_life_digest and auto_life_arcs for what the simulation did; never invent world events it did not report.',
      player: 'At this table the world lives on between sessions. auto_life_news says what you have heard; it can be wrong, as rumours are.',
    },
  }],
  start: (d) => {
    try { d.db.exec(SCHEMA); } catch { /* the registry made it already */ }
    const untap = d.hub.tap((worldId, type) => { if (type === 'clock' && link(d, worldId)) sync(d, worldId); });
    const timer = setInterval(() => {
      for (const row of all(d, 'SELECT world_id FROM auto_life_worlds')) sync(d, row.world_id);
    }, SYNC_EVERY_MS);
    timer.unref?.();
    return () => { untap(); clearInterval(timer); };
  },
  worldRoutes: (d) => routes(d),
  mcpTools: [
    { name: 'auto_life_news', description: 'What has happened in the living world (Auto-Life) that the caller may know, newest first. For a player, only what reached them, as it is told.',
      props: { limit: { type: 'integer', description: 'How many (default 30)' }, since_day: { type: 'integer', description: 'Only from this sim day on' } },
      call: (a) => ({ method: 'GET', path: path(`news?limit=${q(a.limit ?? 30)}&since_day=${q(a.since_day ?? 0)}`) }) },
    { name: 'auto_life_digest', description: 'Since you were last at a place: what happened there, the most important first (only what the caller may know).',
      props: { place: { type: 'string', description: "The sim's place id" }, since_day: { type: 'integer', description: 'The sim day they were last there' } }, required: ['place'],
      call: (a) => ({ method: 'GET', path: path(`digest?place=${q(a.place)}&since_day=${q(a.since_day ?? 0)}`) }) },
    { name: 'auto_life_status', description: "The living world's date, its kit features and whether it is in step with the world clock.", gmOnly: true, props: {},
      call: () => ({ method: 'GET', path: path('status') }) },
    { name: 'auto_life_arcs', description: 'Every arc, plot and quest in the living world and how it stands (on track, wobbling, rerouted, turned, done).', gmOnly: true, props: {},
      call: () => ({ method: 'GET', path: path('arcs') }) },
    { name: 'auto_life_push', description: "Record a deed of the players that bends an arc beat (the sim works out by how much). deed: 0 failed, 0.5 partial, 1 done, 1.5 brilliant; relevance: beat, main or side.", write: true, gmOnly: true,
      props: { arc: { type: 'string' }, beat: { type: 'string' }, deed: { type: 'number' }, relevance: { type: 'string', enum: ['beat', 'main', 'side'] }, by: { type: 'string', description: 'Who did it (a party or character id)' }, why: { type: 'string' }, against: { type: 'boolean', description: 'true (default): against the beat; false: making it surer' } },
      required: ['arc', 'beat'],
      call: (a) => ({ method: 'POST', path: path('push'), body: a }) },
  ],
};
