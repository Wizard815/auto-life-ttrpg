// The Architect: a model that steers the living world day by day, with the GM (owner, 2026-12-18: "autolife needs a LLM
// working as its architect as it goes, so autolife will depend on LLMs"). The simulation stays the only truth: the
// Architect reads a brief of what happened (sidecar GET brief), then proposes moves, and every move goes through the
// Director (act, goal, beat), which keeps the world's own rules and protections. Nothing it says becomes true by itself.
//
// How it runs: when the world lives days (sync, from the world clock), it lives them in steps of `every` days; after
// each step the Architect reads that step's brief and answers { summary, hooks, moves }. The GM's mode decides what
// happens to the moves:
//   off      it doesn't run
//   suggest  every move waits for the GM (Living world → Architect: approve or deny)
//   half     small nudges happen at once (a thought, a memory, a mood, someone setting off, a goal to go or meet);
//            big ones wait for the GM (a death, a war, a town changing hands, a new lord, an assassin, a story beat)
//   auto     it all happens; the GM reads the log
// The GM's story notes (intent) go into every call: what the story is building toward, what must not happen.
// Model calls go through Alexandria (d.ai, core/ai.ts: the GM's model job by default, its queue and fallbacks). A
// sync makes at most MAX_CALLS calls; longer gaps live the rest in one go and say so.

export const MODES = ['off', 'suggest', 'half', 'custom', 'auto'];
/** What the GM can let the Architect do on its own in "custom" mode: act kinds, goal:<kind>, and front. */
export const ALLOW_KEYS = [...ACTS_LIST(), 'goal:go', 'goal:meet', 'goal:marry', 'goal:join', 'goal:kill', 'front'];
function ACTS_LIST() { return ['thought', 'memory', 'mood', 'move', 'money', 'trait', 'unrest', 'aggression', 'join', 'marry', 'owner', 'set_lord', 'war', 'peace', 'death', 'assassinate']; }
/** Ticked when the GM first picks "custom": the small nudges. */
export const ALLOW_DEFAULT = ['thought', 'memory', 'mood', 'move', 'money', 'trait', 'goal:go', 'goal:meet'];
/** The key a move is allowed by. */
export const moveKey = (m) => (m.op === 'act' ? String(m.body?.kind ?? '') : m.op === 'goal' ? `goal:${m.body?.kind ?? ''}` : m.op);
const ACTS = new Set(['thought', 'memory', 'mood', 'move', 'join', 'marry', 'money', 'trait', 'aggression', 'unrest', 'war', 'peace', 'owner', 'set_lord', 'death', 'assassinate']);
const BIG_ACTS = new Set(['death', 'assassinate', 'war', 'peace', 'owner', 'set_lord', 'join', 'marry']);
const GOALS = new Set(['go', 'meet', 'marry', 'join', 'kill']);
const BIG_GOALS = new Set(['kill', 'marry', 'join']);
const MAX_CALLS = 12;
const STALE_DAYS = 28;
const MAX_WAITING = 5;
const JOBS = ['gm', 'alt', 'chat'];

export const ARCHITECT_SCHEMA = `
  CREATE TABLE IF NOT EXISTS auto_life_architect (
    world_id TEXT PRIMARY KEY,
    mode TEXT NOT NULL DEFAULT 'half',
    every INTEGER NOT NULL DEFAULT 7,
    max_moves INTEGER NOT NULL DEFAULT 3,
    intent TEXT NOT NULL DEFAULT '',
    job TEXT NOT NULL DEFAULT 'gm',
    last_day INTEGER
  );
  CREATE TABLE IF NOT EXISTS auto_life_moves (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    world_id TEXT NOT NULL,
    run_id INTEGER,
    day INTEGER NOT NULL,
    op TEXT NOT NULL,
    body TEXT NOT NULL,
    why TEXT NOT NULL DEFAULT '',
    size TEXT NOT NULL,
    state TEXT NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    at TEXT NOT NULL
  );
  CREATE TABLE IF NOT EXISTS auto_life_architect_allow (
    world_id TEXT PRIMARY KEY,
    allow TEXT NOT NULL DEFAULT '[]'
  );
  CREATE TABLE IF NOT EXISTS auto_life_move_log (
    move_id INTEGER PRIMARY KEY,
    log_id INTEGER NOT NULL
  );
  CREATE TABLE IF NOT EXISTS auto_life_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    world_id TEXT NOT NULL,
    day INTEGER NOT NULL,
    date TEXT NOT NULL DEFAULT '',
    since_day INTEGER NOT NULL,
    summary TEXT NOT NULL DEFAULT '',
    hooks TEXT NOT NULL DEFAULT '[]',
    error TEXT,
    at TEXT NOT NULL
  );
`;

const now = () => new Date().toISOString();

/** A move's size: big ones wait for the GM in half mode. */
export function sizeOf(m) {
  if (m.op === 'beat' || m.op === 'front') return 'big';
  if (m.op === 'goal') return BIG_GOALS.has(m.body.kind) ? 'big' : 'small';
  return BIG_ACTS.has(m.body.kind) ? 'big' : 'small';
}

/** Every id a move may cite: the brief's news (e123), plots (plot:p1), groups (group:group_2) and clocks. */
export function knownIds(brief) {
  const ids = new Set();
  for (const k of ['news', 'plots', 'groups', 'clocks', 'fronts']) for (const x of brief?.[k] ?? []) if (x?.id) ids.add(String(x.id));
  return ids;
}

/**
 * The model's moves, checked: only Director steps the Architect may take, with their fields. Bad ones are dropped.
 * known: the ids the brief gave (knownIds). When there are any, a move must cite at least one of them in "because"
 * (what in the world it answers): a move that cites nothing real is the model making things up, and is dropped.
 * Returns the moves; dropped.ungrounded counts the ones dropped for that.
 */
export function cleanMoves(raw, max, known = new Set()) {
  const out = [];
  out.ungrounded = 0;
  for (const m of Array.isArray(raw) ? raw : []) {
    if (!m || typeof m !== 'object') continue;
    const because = (Array.isArray(m.because) ? m.because : m.because ? [m.because] : []).map(String).filter((x) => known.has(x)).slice(0, 5);
    if (known.size && !because.length) { out.ungrounded++; continue; }
    const why = (String(m.why ?? '').slice(0, 280) + (because.length ? ` [${because.join(', ')}]` : '')).slice(0, 300);
    const secret = m.secret === true;
    if (m.op === 'act' && ACTS.has(m.kind) && m.args && typeof m.args === 'object') {
      const args = { ...m.args };
      delete args.force; // the Architect never overrides the world's protections
      out.push({ op: 'act', body: { kind: m.kind, args, why, secret }, why });
    } else if (m.op === 'goal' && GOALS.has(m.kind) && typeof m.agent === 'string' && typeof m.target === 'string') {
      out.push({ op: 'goal', body: { agent: m.agent, kind: m.kind, target: m.target, why, secret, ...(Number.isInteger(m.by_day) ? { by_day: m.by_day } : {}) }, why });
    } else if (m.op === 'front' && typeof m.id === 'string' && known.has(m.id) && !m.id.startsWith('war:')) {
      // A portent comes true: one of the world's own threats moves a step on (the sim does it; wars move by armies).
      out.push({ op: 'front', body: { id: m.id, why, secret }, why });
    } else if (m.op === 'beat' && typeof m.text === 'string' && m.text.trim()) {
      const body = { text: m.text.slice(0, 300), why, secret };
      for (const k of ['in_days', 'place', 'roles', 'do', 'protect']) if (m[k] !== undefined) body[k] = m[k];
      if (!Number.isInteger(body.in_days) || body.in_days < 1) body.in_days = 14;
      out.push({ op: 'beat', body, why });
    }
    if (out.length >= max) break;
  }
  const done = out.map((x) => ({ ...x, size: sizeOf(x) }));
  done.ungrounded = out.ungrounded;
  return done;
}

/** Levenshtein distance, small strings only. */
function dist(a, b) {
  if (Math.abs(a.length - b.length) > 2) return 9;
  const row = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    let prev = row[0]; row[0] = i;
    for (let j = 1; j <= b.length; j++) { const t = row[j]; row[j] = Math.min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] === b[j - 1] ? 0 : 1)); prev = t; }
  }
  return row[b.length];
}

const ID_ARGS = ['of', 'about', 'agent', 'a', 'b', 'faction', 'place', 'target', 'hired_by', 'to'];

/**
 * Models misspell ids now and then ("aleel_rosell" for "alel_rosell") or give a name. ids: Map id -> name. Each id
 * field of a move that is no known id becomes the known id it plainly means: the same name, or one or two letters off
 * with no other id as close. Anything else is left for the world to refuse.
 */
export function fixIds(moves, ids) {
  const byName = new Map([...ids].map(([id, name]) => [String(name).toLowerCase(), id]));
  const fix = (v) => {
    if (typeof v !== 'string' || ids.has(v)) return v;
    const n = byName.get(v.toLowerCase().replace(/_/g, ' '));
    if (n) return n;
    const flat = v.toLowerCase().trim().replace(/\s+/g, '_');
    if (ids.has(flat)) return flat;
    let best = null; let bd = 9; let ties = 0;
    for (const id of ids.keys()) { const x = dist(flat, id); if (x < bd) { bd = x; best = id; ties = 0; } else if (x === bd) ties++; }
    return bd <= 2 && ties === 0 ? best : v;
  };
  for (const m of moves) {
    if (m.op === 'goal') { m.body.agent = fix(m.body.agent); m.body.target = fix(m.body.target); }
    if (m.op === 'act') for (const k of ID_ARGS) if (k in m.body.args) m.body.args[k] = fix(m.body.args[k]);
  }
  return moves;
}

/** The same move again (op and what it does, not the why): already waiting, or twice in one answer. */
export function sameMove(a, b) {
  const key = (m) => { const { why, secret, ...rest } = typeof m.body === 'string' ? JSON.parse(m.body) : m.body; return `${m.op}|${JSON.stringify(rest)}`; };
  return key(a) === key(b);
}

const SYSTEM = `You are the Architect of a living world for a tabletop role-playing game. A simulation runs the world day by day: people, towns, sides, markets, wars, plots. It is the only truth. You read what it did and steer it a little, so the world stays alive, surprising and useful to the Game Master's story.

Rules:
- Never decide what the players' characters do, think or know. You steer the world around them.
- Follow the Game Master's story notes. Never break what they say must not happen.
- Prefer small nudges: a thought (someone's opinion of someone, with a reason), a memory, a mood, a goal (go somewhere, meet someone). Use big moves (a death, a war, a town changing hands, a new lord, an assassin, a story beat) only when the story clearly needs them, at most one per brief.
- Use only ids from the lists you are given. Every move has a short "why" in plain words.
- Mark a move secret when the players should not hear of it yet.
- dm_goals in the brief are goals someone already works toward: never give the same person the same goal again.
- Fewer good moves beat many. An empty list is fine when the world is already moving well.
- Never invent events in the summary: only what the brief says happened.
- Build on what the world already runs: its plots (a plot near striking, one being found out), its groups (what they want, against whom), its clocks near filling, how the sides feel about the party. Don't start a second plot or group for the same thing.
- When a front (one of the world's top threats) should press on the party's story, move it a step with a "front" move instead of making a new threat. Only fronts with can_press true.
- Every move says "because": the ids from the brief it answers (news "e123", "plot:...", "group:...", a clock id). A move that answers nothing in the brief is dropped.

Answer with JSON only:
{ "summary": "3 to 6 plain sentences for the Game Master: what happened, what is brewing, what to watch",
  "hooks": ["up to 3 short adventure hooks the party could meet, from what happened"],
  "moves": [ { "op": "act", "kind": "thought|memory|mood|move|money|trait|aggression|unrest|marry|join|war|peace|owner|set_lord|death|assassinate", "args": { ... }, "why": "...", "because": ["e123"], "secret": false },
             { "op": "goal", "agent": "<person id>", "kind": "go|meet|marry|join|kill", "target": "<place, person or side id>", "why": "...", "because": ["plot:p1"], "secret": false },
             { "op": "front", "id": "<a front id from the brief>", "why": "...", "because": ["<that front id>"], "secret": true },
             { "op": "beat", "text": "what will happen", "in_days": 14, "place": "<place id>", "roles": { "role": "<person id>" }, "why": "...", "because": ["e123"], "secret": true } ] }
Act args: thought { of, about, value -100..100, why } · memory { agent, text } · mood { agent, value -1..1, why } · move { agent, to } · money { agent, coins } · trait { agent, trait: greed|bravery|loyalty|honor|ambition, value 0..1 } · aggression { faction, value 0..1 } · unrest { place, value 0..1 } · marry { a, b } · join { agent, faction } · war/peace { a, b } · owner { place, faction } · set_lord { faction, agent } · death { agent, why: how they die, as the townsfolk would tell it } · assassinate { target, hired_by? }`;

const JSON_SCHEMA = {
  name: 'architect',
  schema: {
    type: 'object',
    properties: {
      summary: { type: 'string' },
      hooks: { type: 'array', items: { type: 'string' } },
      moves: { type: 'array', items: { type: 'object' } },
    },
    required: ['summary', 'moves'],
  },
};

/** The parts of the Architect that need the bridge's helpers (index.mjs passes them in: no import loop). */
export function makeArchitect(h) {
  const { one, run, all, sidecar, gmNote, pluginOn } = h;

  const settings = (d, worldId) => {
    const r = one(d, 'SELECT * FROM auto_life_architect WHERE world_id = ?', worldId);
    return r ?? { world_id: worldId, mode: 'half', every: 7, max_moves: 3, intent: '', job: 'gm', last_day: null };
  };
  const save = (d, s) => run(d, `INSERT INTO auto_life_architect (world_id, mode, every, max_moves, intent, job, last_day) VALUES (?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(world_id) DO UPDATE SET mode = excluded.mode, every = excluded.every, max_moves = excluded.max_moves, intent = excluded.intent, job = excluded.job, last_day = excluded.last_day`,
  s.world_id, s.mode, s.every, s.max_moves, s.intent, s.job, s.last_day ?? null);
  const allowOf = (d, worldId) => {
    const r = one(d, 'SELECT allow FROM auto_life_architect_allow WHERE world_id = ?', worldId);
    try { return r ? JSON.parse(r.allow) : ALLOW_DEFAULT; } catch { return ALLOW_DEFAULT; }
  };
  const goesAlone = (s, allow, m) => s.mode === 'auto' || (s.mode === 'half' && m.size === 'small') || (s.mode === 'custom' && allow.includes(moveKey(m)));
  const active = (d, worldId) => pluginOn(d, worldId, 'architect') && settings(d, worldId).mode !== 'off' && !!d.ai?.json;

  /** Do one move through the Director. Returns { ok, note }. */
  async function apply(d, row, move) {
    try {
      const out = await sidecar(d, 'POST', move.op === 'front' ? `/w/${row.life_id}/front` : `/w/${row.life_id}/director/${move.op}`, { ...move.body, by: 'architect' });
      return { ok: out?.ok !== false, note: String(out?.note ?? ''), log_id: Number.isInteger(out?.log_id) ? out.log_id : null };
    } catch (e) { return { ok: false, note: String(e.message) }; }
  }

  /** Waiting moves the world has moved past: a front that can't move now, a copy of an older card, or a card
   *  left for more than STALE_DAYS world days. They become 'expired' with a note, so the GM's list stays short. */
  function expire(d, worldId, today, stuck = new Set()) {
    const seen = [];
    let n = 0;
    for (const m of all(d, "SELECT * FROM auto_life_moves WHERE world_id = ? AND state = 'waiting' ORDER BY id", worldId)) {
      const body = JSON.parse(m.body || '{}');
      const why = m.op === 'front' && stuck.has(body.id) ? 'expired: that front can no longer be pressed'
        : seen.some((o) => sameMove(o, m)) ? 'expired: the same move was already waiting'
          : Number.isFinite(today) && today - m.day > STALE_DAYS ? `expired: waited more than ${STALE_DAYS} days`
            : '';
      if (why) { run(d, "UPDATE auto_life_moves SET state = 'expired', note = ? WHERE id = ?", why, m.id); n++; } else seen.push(m);
    }
    return n;
  }

  /** One look at the world: brief → model → moves (done, queued or dropped by mode). */
  async function look(d, worldId, row, sinceDay) {
    const s = settings(d, worldId);
    const brief = await sidecar(d, 'GET', `/w/${row.life_id}/brief?since_day=${sinceDay}&count=15`);
    try { brief.fronts = (await sidecar(d, 'GET', `/w/${row.life_id}/fronts`)).fronts.map((f) => ({ id: f.id, name: f.name, impulse: f.impulse, next: f.portents[0] ?? '', doom: f.doom, can_press: f.can_advance !== false })); } catch { brief.fronts = []; }
    // The GM's locks: the world won't kill these people, so the Architect isn't asked to try.
    let locked = new Set();
    try { locked = new Set(((await sidecar(d, 'GET', `/w/${row.life_id}/locks`)).locks ?? []).filter((l) => l.who && (l.against ?? ['death']).includes('death') && l.mode !== 'fate_bound').map((l) => l.who)); } catch { /* no world rules */ }
    // The people the GM plays: the sidecar refuses any move of the Architect's on them; what they do is the GM's story.
    let played = [];
    try { played = (await sidecar(d, 'GET', `/w/${row.life_id}/played`)).played ?? []; } catch { /* an older sidecar */ }
    // Dooms that wait for the GM's word (LifeDooms): the Architect must not bring them about another way.
    let dooms = [];
    try { dooms = (await sidecar(d, 'GET', `/w/${row.life_id}/dooms`)).waiting ?? []; } catch { /* an older sidecar */ }
    let lists = {};
    try {
      const v = await sidecar(d, 'GET', `/w/${row.life_id}/director`);
      // The GM's own edits since the last look, with their reasons: the Architect works with them, never against them.
      const edits = (v.log ?? []).filter((l) => l.ok && ['gm', 'minerva'].includes(l.by ?? 'gm') && !String(l.kind).startsWith('undo') && Number(l.day) >= sinceDay)
        .slice(-12).map((l) => `day ${l.day}: ${l.kind} ${JSON.stringify(l.args)}${l.why ? ` (${l.why})` : ''}${l.undone ? ` [taken back: ${l.undone_why || 'no reason'}]` : ''}`);
      lists = { ids: new Map([...(v.people ?? []).map((p) => [p.id, p.name]), ...(v.factions ?? []).map((f) => [f.id, f.name]), ...(v.towns ?? []).map((t) => [t.id, t.name])]),
        people: (v.people ?? []).slice(0, 80).map((p) => `${p.id} (${p.name}, ${p.role}${p.faction ? `, ${p.faction}` : ''}, at ${p.at_name ?? p.at})`), sides: (v.factions ?? []).map((f) => `${f.id} (${f.name})`), towns: (v.towns ?? []).map((t) => `${t.id} (${t.name}, held by ${t.owner || 'nobody'})`) };
      lists.edits = edits;
      // Every place too (caves, ruins, wild places), so a goal to go somewhere can be mended.
      try { for (const p of (await sidecar(d, 'GET', `/w/${row.life_id}/places`)).places ?? []) if (!lists.ids.has(p.id)) lists.ids.set(p.id, p.name); } catch { /* towns only */ }
    } catch { /* a world with no Director: the Architect only summarises */ }
    expire(d, worldId, brief.day, new Set((brief.fronts ?? []).filter((f) => !f.can_press).map((f) => f.id)));
    const waiting = all(d, "SELECT op, body FROM auto_life_moves WHERE world_id = ? AND state = 'waiting' ORDER BY id DESC LIMIT 10", worldId).map((m) => `${m.op} ${m.body}`);
    const undone = all(d, "SELECT op, body, note FROM auto_life_moves WHERE world_id = ? AND state = 'undone' ORDER BY id DESC LIMIT 8", worldId).map((m) => `${m.op} ${m.body} (${m.note.replace(/^undone: /, '')})`);
    const denied = all(d, "SELECT op, body, note FROM auto_life_moves WHERE world_id = ? AND state = 'denied' AND note != '' ORDER BY id DESC LIMIT 8", worldId).map((m) => `${m.op} ${m.body} (${m.note.replace(/^denied: /, '')})`);
    const user = [
      s.intent ? `The Game Master's story notes:\n${s.intent}` : 'The Game Master left no story notes: keep the world lively and plausible.',
      `Brief (today is day ${brief.day}, ${brief.date}; ${brief.happened} things happened since day ${brief.since_day}):\n${JSON.stringify({ news: brief.news, wars: brief.wars, dm_goals: brief.dm_goals, arcs: brief.arcs, plots: brief.plots, groups: brief.groups, clocks: brief.clocks, fronts: brief.fronts, party_standing: brief.standing, movers: brief.movers })}`,
      lists.people ? `Ids you may use:\npeople: ${lists.people.join('; ')}\nsides: ${lists.sides.join('; ')}\ntowns: ${lists.towns.join('; ')}` : 'This world has no Director: give a summary and hooks, and no moves.',
      lists.edits?.length ? `The Game Master changed the world by hand since your last look (it is the GM's story: build on these, never undo them):\n${lists.edits.join('\n')}` : '',
      undone.length ? `The Game Master took back these moves of yours, and why (the world has adapted; don't make them again): ${undone.join(' | ')}` : '',
      waiting.length >= MAX_WAITING ? `${waiting.length} cards already wait for the Game Master: make only small moves now.` : '',
      dooms.length ? `Waiting for the Game Master's word (never make a move that brings these about or stops them): ${dooms.map((x) => `${x.text} [${x.id}]`).join('; ')}` : '',
      locked.size ? `Locked by the Game Master (they can't die; never make a move to kill them): ${[...locked].join(', ')}` : '',
      played.length ? `Played by the Game Master (never move them, speak for them, or act against them; have the world answer what they do): ${played.map((p) => `${p.id} (${p.name}${p.note ? `: ${p.note}` : ''})`).join('; ')}` : '',
      waiting.length ? `Already waiting for the Game Master (don't repeat): ${waiting.join(' | ')}` : '',
      denied.length ? `The Game Master said no to these, and why (don't make moves like them): ${denied.join(' | ')}` : '',
      brief.moods === false ? 'This world has no moods: never use the mood act.' : '',
      `Make at most ${s.max_moves} moves.`,
    ].filter(Boolean).join('\n\n');
    const at = now();
    let ans = null;
    let error = null;
    try {
      ans = await d.ai.json(JOBS.includes(s.job) ? s.job : 'gm', [{ role: 'system', content: SYSTEM }, { role: 'user', content: user }], { schema: JSON_SCHEMA, maxTokens: 1500 });
    } catch (e) { error = String(e.message ?? e); }
    if (!ans && !error) error = 'The model gave no usable answer';
    const runId = Number(run(d, 'INSERT INTO auto_life_runs (world_id, day, date, since_day, summary, hooks, error, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      worldId, brief.day, brief.date ?? '', sinceDay, String(ans?.summary ?? '').slice(0, 2000), JSON.stringify((ans?.hooks ?? []).slice(0, 3).map((x) => String(x).slice(0, 300))), error, at).lastInsertRowid);
    const found = lists.people ? fixIds(cleanMoves(ans?.moves, Math.max(0, s.max_moves), knownIds(brief)), lists.ids) : [];
    // Never queue the same move twice: once waiting for the GM is enough.
    const queued = all(d, "SELECT op, body FROM auto_life_moves WHERE world_id = ? AND state = 'waiting'", worldId);
    const stuck = new Set((brief.fronts ?? []).filter((f) => !f.can_press).map((f) => f.id));
    // A move that would do what a waiting doom does: it cites the doom, or it is a kill by its plotters or on its target.
    const held = dooms.filter((x) => x.kind === 'plot').map((x) => (brief.plots ?? []).find((p) => p.id === x.id)).filter(Boolean);
    const heldIds = dooms.map((x) => x.id);
    const heldLeaders = new Set(held.map((p) => p.leader_id));
    const heldTargets = new Set(held.map((p) => String(p.goal ?? '').replace(/^\w+ /, '').toLowerCase()));
    const nameOf = (id) => String(lists.ids?.get?.(id) ?? id ?? '').toLowerCase();
    const killish = (m) => (m.op === 'act' && ['death', 'assassinate'].includes(m.body.kind)) || (m.op === 'goal' && m.body.kind === 'kill');
    const doomed = (m) => heldIds.some((id) => String(m.why ?? '').includes(id))
      || (killish(m) && (heldLeaders.has(m.body.agent) || heldLeaders.has(m.body.args?.hired_by) || [m.body.target, m.body.args?.agent, m.body.args?.target].some((x) => x && heldTargets.has(nameOf(x)))));
    const kills = (m) => (m.op === 'act' && ['death', 'assassinate'].includes(m.body.kind) && [m.body.args?.agent, m.body.args?.target].some((x) => locked.has(x)))
      || (m.op === 'goal' && m.body.kind === 'kill' && locked.has(m.body.target));
    const moves = found.filter((m, i) => !(m.op === 'front' && stuck.has(m.body.id)) && !kills(m) && !doomed(m) && !queued.some((q) => sameMove(q, m)) && !found.slice(0, i).some((o) => sameMove(o, m)));
    moves.ungrounded = found.ungrounded;
    const lockDrops = found.filter(kills).length;
    const doomDrops = found.filter((m) => !kills(m) && doomed(m)).length;
    const repeats = found.length - moves.length - lockDrops - doomDrops;
    let done = 0; let waitingNow = 0; let failed = 0; let full = 0;
    // A few cards at a time (research report: approval cards arrive a few at a time): past MAX_WAITING, a move that
    // would wait is dropped, and the GM is told.
    let open = all(d, "SELECT id FROM auto_life_moves WHERE world_id = ? AND state = 'waiting'", worldId).length;
    const allow = allowOf(d, worldId);
    for (const m of moves) {
      const go = goesAlone(s, allow, m);
      if (!go && open >= MAX_WAITING) { full++; continue; }
      if (!go) open++;
      let state = 'waiting'; let note = '';
      let logId = null;
      if (go) { const r = await apply(d, row, m); state = r.ok ? 'done' : 'failed'; note = r.note; logId = r.log_id; if (r.ok) done++; else failed++; } else waitingNow++;
      const mid = Number(run(d, 'INSERT INTO auto_life_moves (world_id, run_id, day, op, body, why, size, state, note, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        worldId, runId, brief.day, m.op, JSON.stringify(m.body), m.why, m.size, state, note.slice(0, 300), at).lastInsertRowid);
      if (logId) run(d, 'INSERT OR REPLACE INTO auto_life_move_log (move_id, log_id) VALUES (?, ?)', mid, logId);
    }
    gmNote(d, worldId, error ? `Auto-Life Architect (day ${brief.day}): ${error}` : `Auto-Life Architect (${brief.date}): ${String(ans.summary ?? '').slice(0, 220)}${moves.length ? ` · ${done} move${done === 1 ? '' : 's'} made${waitingNow ? `, ${waitingNow} waiting for you` : ''}${failed ? `, ${failed} refused by the world` : ''}` : ''}${moves.ungrounded ? ` · ${moves.ungrounded} dropped: they answered nothing that happened` : ''}${repeats ? ` · ${repeats} already waiting for you` : ''}${lockDrops ? ` · ${lockDrops} dropped: they'd kill someone you locked` : ''}${full ? ` · ${full} left out: ${MAX_WAITING} cards already wait for you` : ''}${doomDrops ? ` · ${doomDrops} dropped: a doom already waits for your word` : ''}`);
    save(d, { ...s, last_day: brief.day });
    return { run: runId, day: brief.day, summary: ans?.summary ?? '', moves: moves.length, done, waiting: waitingNow, failed, ungrounded: moves.ungrounded ?? 0, error };
  }

  /**
   * Live `days` days, looking every `every` days (counted from the last look, across syncs). advance(n) moves the sim
   * n days and returns { day, events }. Returns { day, events, looks }. With the Architect off it is one advance.
   */
  async function live(d, worldId, row, days, advance) {
    if (!active(d, worldId)) { const out = await advance(days); return { ...out, looks: 0 }; }
    const s = settings(d, worldId);
    const every = Math.max(1, Math.min(90, Number(s.every) || 7));
    let cur = Number((await sidecar(d, 'GET', `/w/${row.life_id}/status`)).day);
    // The first look comes `every` days after the Architect starts. A world made again (a new link, the world builder)
    // starts its days from 0: a last look from the old world's later day would hold the Architect back for weeks.
    let lastLook = s.last_day == null || s.last_day > cur ? cur : s.last_day;
    if (lastLook !== s.last_day) save(d, { ...s, last_day: lastLook });
    let left = days; let looks = 0; let events = 0; let out = null;
    while (left > 0) {
      const step = looks >= MAX_CALLS ? left : Math.min(left, Math.max(1, every - (cur - lastLook)));
      out = await advance(step);
      cur = Number(out?.day ?? cur + step);
      events += Number(out?.events ?? 0);
      left -= step;
      if (looks < MAX_CALLS && cur - lastLook >= every) {
        await look(d, worldId, row, lastLook).catch((e) => gmNote(d, worldId, `Auto-Life Architect: ${e.message}`));
        lastLook = cur;
        looks++;
      }
    }
    if (looks >= MAX_CALLS && left === 0 && days > every * MAX_CALLS) gmNote(d, worldId, `Auto-Life Architect: the world lived ${days} days at once; it looked ${looks} times and let the rest live on its own.`);
    return { ...out, events, looks };
  }

  /** The GM's routes, mounted on the mod's router. */
  function mount(r, d, { handler, needGM, needLink, worldOf, fail }) {
    r.get('/architect', handler(async (_req, res) => {
      needGM(res);
      const w = worldOf(res);
      expire(d, w, settings(d, w).last_day ?? NaN);
      return {
        on: pluginOn(d, w, 'architect'), model: !!d.ai?.json, settings: settings(d, w), modes: MODES, jobs: JOBS, allow: allowOf(d, w), allow_keys: ALLOW_KEYS,
        waiting: all(d, "SELECT * FROM auto_life_moves WHERE world_id = ? AND state = 'waiting' ORDER BY id", w).map(outMove),
        runs: all(d, 'SELECT * FROM auto_life_runs WHERE world_id = ? ORDER BY id DESC LIMIT 10', w).map((x) => ({ ...x, hooks: JSON.parse(x.hooks || '[]') })),
        moves: all(d, "SELECT * FROM auto_life_moves WHERE world_id = ? AND state != 'waiting' ORDER BY id DESC LIMIT 30", w).map(outMove),
      };
    }));
    r.put('/architect', handler(async (req, res) => {
      needGM(res);
      const w = worldOf(res);
      const b = req.body ?? {};
      const s = settings(d, w);
      if (b.mode !== undefined) { if (!MODES.includes(b.mode)) throw fail(400, `mode is one of ${MODES.join(', ')}`); s.mode = b.mode; }
      if (b.every !== undefined) { const n = Number(b.every); if (!Number.isInteger(n) || n < 1 || n > 90) throw fail(400, 'every is 1 to 90 days'); s.every = n; }
      if (b.max_moves !== undefined) { const n = Number(b.max_moves); if (!Number.isInteger(n) || n < 0 || n > 10) throw fail(400, 'max_moves is 0 to 10'); s.max_moves = n; }
      if (b.intent !== undefined) s.intent = String(b.intent).slice(0, 4000);
      if (b.job !== undefined) { if (!JOBS.includes(b.job)) throw fail(400, `job is one of ${JOBS.join(', ')}`); s.job = b.job; }
      if (b.allow !== undefined) {
        if (!Array.isArray(b.allow) || b.allow.some((k) => !ALLOW_KEYS.includes(k))) throw fail(400, `allow is a list of ${ALLOW_KEYS.join(', ')}`);
        run(d, 'INSERT INTO auto_life_architect_allow (world_id, allow) VALUES (?, ?) ON CONFLICT(world_id) DO UPDATE SET allow = excluded.allow', w, JSON.stringify([...new Set(b.allow)]));
      }
      save(d, s);
      return { ...settings(d, w), allow: allowOf(d, w) };
    }));
    r.post('/architect/look', handler(async (req, res) => {
      needGM(res);
      const row = needLink(d, res);
      if (!d.ai?.json) throw fail(409, 'This Alexandria has no model calls for code mods (update Alexandria)');
      const s = settings(d, worldOf(res));
      const st = await sidecar(d, 'GET', `/w/${row.life_id}/status`);
      return look(d, worldOf(res), row, Number.isInteger(req.body?.since_day) ? req.body.since_day : Math.max(0, st.day - (s.every || 7)));
    }));
    r.post('/architect/moves/:id/:what', handler(async (req, res) => {
      needGM(res);
      const row = needLink(d, res);
      const m = one(d, 'SELECT * FROM auto_life_moves WHERE id = ? AND world_id = ?', Number(req.params.id), worldOf(res));
      if (!m) throw fail(404, 'No such move');
      if (req.params.what === 'undo') {
        // Take back a move the Architect made, with the GM's reason: the opposite happens now, as news with that reason,
        // and the next look is told (it adapts, and doesn't make the move again).
        if (m.state !== 'done') throw fail(409, `Only a move that happened can be taken back (this one is ${m.state})`);
        const lg = one(d, 'SELECT log_id FROM auto_life_move_log WHERE move_id = ?', m.id);
        if (!lg) throw fail(409, m.op === 'front' ? 'A portent that came true can only be answered by a new move, not taken back' : 'This move was made before undo existed');
        const reason = String(req.body?.reason ?? '').trim().slice(0, 300);
        const out = await sidecar(d, 'POST', `/w/${row.life_id}/director/undo`, { id: lg.log_id, why: reason });
        run(d, "UPDATE auto_life_moves SET state = 'undone', note = ? WHERE id = ?", `undone: ${reason || 'the GM took it back'}`, m.id);
        gmNote(d, worldOf(res), `Auto-Life: you took back the Architect's ${moveKey({ op: m.op, body: JSON.parse(m.body) })}${reason ? ` (${reason})` : ''}`);
        return { ...outMove({ ...m, state: 'undone', note: `undone: ${reason}` }), result: out };
      }
      if (m.state !== 'waiting') throw fail(409, `That move is already ${m.state}`);
      if (req.params.what === 'preview') {
        // A dry run: what the move would do, with the world put back after. Nothing changes.
        try { return await sidecar(d, 'POST', `/w/${row.life_id}/preview/${m.op}`, JSON.parse(m.body)); } catch (e) { return { ok: false, note: String(e.message), happens: [], changes: [], dry_run: true }; }
      }
      if (req.params.what === 'deny') {
        // The GM's reason goes into the Architect's next look, so it learns what this table won't have.
        const reason = String(req.body?.reason ?? '').trim().slice(0, 200);
        run(d, "UPDATE auto_life_moves SET state = 'denied', note = ? WHERE id = ?", reason ? `denied: ${reason}` : '', m.id);
        return outMove({ ...m, state: 'denied', note: reason ? `denied: ${reason}` : '' });
      }
      if (req.params.what !== 'approve') throw fail(404, 'approve, deny, preview or undo');
      const body = req.body?.body && typeof req.body.body === 'object' ? req.body.body : JSON.parse(m.body); // the GM may edit it first
      const r2 = await apply(d, row, { op: m.op, body });
      run(d, 'UPDATE auto_life_moves SET state = ?, note = ?, body = ? WHERE id = ?', r2.ok ? 'done' : 'failed', r2.note.slice(0, 300), JSON.stringify(body), m.id);
      if (r2.log_id) run(d, 'INSERT OR REPLACE INTO auto_life_move_log (move_id, log_id) VALUES (?, ?)', m.id, r2.log_id);
      return outMove({ ...m, body: JSON.stringify(body), state: r2.ok ? 'done' : 'failed', note: r2.note });
    }));
  }
  const outMove = (m) => ({ ...m, body: JSON.parse(m.body) });

  return { settings, active, look, live, mount, apply };
}
