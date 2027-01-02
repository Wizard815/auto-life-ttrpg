// The Alexandria code mod against a real sidecar (Godot), with Alexandria's parts it uses stood in: its SQLite tables
// (mods, clock_worlds), its event hub and Express's Router. Run by test.sh (needs GODOT and LIFE_RUN_DIR, a copy of
// the repo with the engine fetched). node --test alexandria/test/*.test.mjs
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { readFileSync, mkdtempSync, mkdirSync, writeFileSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { tmpdir } from 'node:os';
import path from 'node:path';
import mod, { sync, lifeId } from '../index.mjs';

const RUN = process.env.LIFE_RUN_DIR;
const GODOT = process.env.GODOT;
const PORT = 20000 + Math.floor(Math.random() * 20000);
const TOKEN = 'test-token';
let server;

function fakeRouter() {
  const stack = [];
  const r = {
    use(fn) { stack.push({ fn }); },
    get(p, fn) { stack.push({ m: 'GET', p, fn }); },
    post(p, fn) { stack.push({ m: 'POST', p, fn }); },
    put(p, fn) { stack.push({ m: 'PUT', p, fn }); },
    call(method, p, { body = {}, query = {}, role = 'gm', accountId = 'acc1', world = 'w1' } = {}) {
      return new Promise((resolve, reject) => {
        const res = {
          locals: { w: { viewer: { role, accountId }, world: { id: world } } }, statusCode: 200, headersSent: false,
          status(c) { this.statusCode = c; return this; },
          json(o) { this.body = o; this.headersSent = true; resolve(this); },
        };
        const req = { body, query, params: {} };
        const match = (l) => {
          if (l.p === p) return true;
          if (!l.p.includes(':')) return false;
          const names = [];
          const re = new RegExp('^' + l.p.replace(/:(\w+)/g, (_, n) => { names.push(n); return '([^/]+)'; }) + '$');
          const m = re.exec(p);
          if (m) names.forEach((n, k) => { req.params[n] = m[k + 1]; });
          return !!m;
        };
        const layers = stack.filter((l) => !l.m || (l.m === method && match(l)));
        let i = 0;
        const next = () => { const l = layers[i++]; if (!l) return reject(new Error('no route ' + p)); l.fn(req, res, next); };
        next();
        setTimeout(() => reject(new Error('timeout ' + p)), 120000).unref();
      });
    },
  };
  return r;
}

function deps(url = `http://127.0.0.1:${PORT}`) {
  const db = new DatabaseSync(':memory:');
  db.exec(`CREATE TABLE mods (world_id TEXT, id TEXT, enabled INTEGER, PRIMARY KEY (world_id, id));
           CREATE TABLE clock_worlds (world_id TEXT PRIMARY KEY, minutes INTEGER NOT NULL DEFAULT 0);
           CREATE TABLE codemod_plugins (world_id TEXT, mod TEXT, plugin TEXT, enabled INTEGER, PRIMARY KEY (world_id, mod, plugin));
           CREATE TABLE shop_towns (id TEXT PRIMARY KEY, world_id TEXT, name TEXT);
           CREATE TABLE shop_here (world_id TEXT PRIMARY KEY, town_id TEXT);`);
  db.exec(mod.schema);
  const taps = [];
  const notes = [];
  const hub = { tap(fn) { taps.push(fn); return () => taps.splice(taps.indexOf(fn), 1); }, emit(w, type, data) { notes.push({ w, type, data }); } };
  const d = { db, hub, env: { ALX_AUTO_LIFE_URL: url, ALX_AUTO_LIFE_TOKEN: TOKEN }, fetch, Router: fakeRouter, taps, notes };
  return d;
}
const setClock = (d, w, minutes) => d.db.prepare('INSERT INTO clock_worlds (world_id, minutes) VALUES (?, ?) ON CONFLICT(world_id) DO UPDATE SET minutes = excluded.minutes').run(w, minutes);
const ruleOnFor = (d, w) => d.db.prepare('INSERT OR REPLACE INTO mods (world_id, id, enabled) VALUES (?, ?, 1)').run(w, 'auto-life');

before(async () => {
  assert.ok(RUN && GODOT, 'needs LIFE_RUN_DIR and GODOT (bash test.sh sets them)');
  const data = mkdtempSync(path.join(tmpdir(), 'life-bridge-'));
  server = spawn(GODOT, ['--headless', '--path', RUN, '-s', 'server/life_server.gd'], { env: { ...process.env, LIFE_PORT: String(PORT), LIFE_TOKEN: TOKEN, LIFE_BIND: '127.0.0.1', LIFE_DATA: data }, stdio: 'ignore' });
  for (let i = 0; i < 120; i++) {
    try { if ((await fetch(`http://127.0.0.1:${PORT}/health`)).ok) return; } catch { /* not up yet */ }
    await new Promise((r) => setTimeout(r, 500));
  }
  throw new Error('the sidecar did not start');
});
after(() => server?.kill());

test("the house rule fits Alexandria's limits (24 words, 12 tools that exist), or Alexandria refuses it", () => {
  const a = mod.houseRules[0].assistant;
  assert.ok(a.words.length <= 24, `${a.words.length} words`);
  assert.ok(a.words.every((w) => w.trim().length >= 3 && w.length <= 40), 'each word 3 to 40 letters');
  assert.ok(a.tools.length <= 12 && a.tools.every((t) => /^[a-z][a-z0-9_]{1,60}$/.test(t)));
  const names = new Set(mod.mcpTools.map((t) => t.name));
  assert.deepEqual(a.tools.filter((t) => !names.has(t)), [], 'every tool it offers is one of the mod\'s');
  assert.ok(a.gm.length <= 1200 && a.player.length <= 1200);
});

test('the house rule gates everything; the GM links a world', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  assert.equal((await r.call('GET', '/status')).statusCode, 409, 'off until the rule is on');
  ruleOnFor(d, 'w1');
  assert.deepEqual((await r.call('GET', '/status')).body, { linked: false });
  assert.equal((await r.call('POST', '/link', { role: 'player', body: { world: 'vale' } })).statusCode, 403, 'players cannot link');
  setClock(d, 'w1', 500);
  const res = await r.call('POST', '/link', { body: { world: 'vale', seed: 2 } });
  assert.equal(res.statusCode, 200, JSON.stringify(res.body));
  assert.equal(res.body.lifeId, lifeId('w1'));
  assert.equal(d.db.prepare('SELECT synced_minutes FROM auto_life_worlds WHERE world_id = ?').get('w1').synced_minutes, 500, 'synced from the clock as it is now');
});

test('the clock moving moves the living world: whole days, once', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'w2');
  await r.call('POST', '/link', { world: 'w2', body: { world: 'vale', seed: 3 } });
  const stop = mod.start(d);
  setClock(d, 'w2', 3 * 1440 + 100);
  for (const t of d.taps) t('w2', 'clock', {});
  for (const t of d.taps) t('w2', 'clock', {});
  await sync(d, 'w2');
  const st = (await r.call('GET', '/status', { world: 'w2' })).body;
  assert.equal(st.day, 3, 'three whole days lived, not six');
  assert.ok(d.notes.some((n) => n.type === 'mods-note' && /lived 3 days/.test(n.data.text)), 'the GM gets a note');
  const player = (await r.call('GET', '/status', { world: 'w2', role: 'player' })).body;
  assert.deepEqual(Object.keys(player).sort(), ['date', 'day', 'linked'], 'players get the date only');
  setClock(d, 'w2', 1440);
  await sync(d, 'w2');
  assert.equal((await r.call('GET', '/status', { world: 'w2' })).body.day, 3, 'a clock going back does not undo the world');
  assert.ok(d.notes.some((n) => /went back/.test(n.data.text)));
  stop();
});

test('news: the GM sees a secret plot, players do not until they learn of it', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'w3');
  const vale = JSON.parse(readFileSync(path.join(RUN, 'tests/data/fantasy_vale.json'), 'utf8'));
  vale.arcs = [{ id: 'cult', secret: true, beats: [{ id: 'b', day: 2, text: 'the cult meets', place: 'kingsreach' }, { id: 'c', day: 200, text: 'the summoning' }] }];
  assert.equal((await r.call('POST', '/link', { world: 'w3', body: { data: vale } })).statusCode, 200);
  assert.equal((await r.call('POST', '/advance', { world: 'w3', body: { days: 5 } })).statusCode, 200);
  const gm = (await r.call('GET', '/news', { world: 'w3', query: { limit: 200 } })).body.events;
  const pl = (await r.call('GET', '/news', { world: 'w3', role: 'player', query: { limit: 200 } })).body.events;
  assert.ok(gm.some((e) => e.arc === 'cult'), 'the GM sees it');
  assert.ok(!pl.some((e) => e.arc === 'cult'), 'players do not');
  assert.equal((await r.call('GET', '/arcs', { world: 'w3', role: 'player' })).statusCode, 403);
  assert.equal((await r.call('GET', '/arcs', { world: 'w3' })).body.arcs[0].id, 'cult');
  assert.equal((await r.call('POST', '/learn', { world: 'w3', body: { arc: 'cult', who: 'main' } })).statusCode, 200);
  const push = await r.call('POST', '/push', { world: 'w3', body: { arc: 'cult', beat: 'c', deed: 1.5, relevance: 'beat', by: 'main' } });
  assert.ok(push.body.hold < 1, 'a deed bends the beat');
  const digest = await r.call('GET', '/digest', { world: 'w3', role: 'player', query: { place: 'kingsreach' } });
  assert.equal(digest.statusCode, 200);
  assert.ok(Array.isArray(digest.body.digest));
});

test('news you approve: players hear only what the GM showed; off, they hear it at once', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'w9');
  assert.equal((await r.call('POST', '/link', { world: 'w9', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  await r.call('POST', '/advance', { world: 'w9', body: { days: 30 } });
  d.db.prepare("INSERT INTO shop_towns (id, world_id, name) VALUES ('t9', 'w9', 'Kingsreach')").run();
  d.db.prepare("INSERT OR REPLACE INTO shop_here (world_id, town_id) VALUES ('w9', 't9')").run();
  const heard = (await r.call('GET', '/news', { world: 'w9', role: 'player', query: { limit: 200 } })).body.events;
  assert.ok(heard.length > 0, 'off: players hear what reached them');
  plugin(d, 'w9', 'review', true);
  assert.equal((await r.call('GET', '/news', { world: 'w9', role: 'player' })).body.events.length, 0, 'on: nothing until the GM shows it');
  assert.equal((await r.call('GET', '/news/review', { world: 'w9', role: 'player' })).statusCode, 403);
  const v = (await r.call('GET', '/news/review', { world: 'w9' })).body;
  assert.ok(v.on && v.waiting.length > 0 && v.shown.length === 0);
  const [a, b] = v.waiting;
  assert.equal((await r.call('POST', '/news/review', { world: 'w9', body: { state: 'shown', ids: [a.id] } })).body.count, 1);
  await r.call('POST', '/news/review', { world: 'w9', body: { state: 'hidden', ids: [b.id] } });
  const now = (await r.call('GET', '/news', { world: 'w9', role: 'player', query: { limit: 200 } })).body.events.map((e) => e.id);
  assert.ok(!now.includes(b.id), 'a hidden one stays away');
  assert.ok(now.every((id) => id === a.id), JSON.stringify(now));
  const after = (await r.call('GET', '/news/review', { world: 'w9' })).body;
  assert.ok(after.shown.some((e) => e.id === a.id) && after.hidden.some((e) => e.id === b.id));
  await r.call('POST', '/news/review', { world: 'w9', body: { state: 'shown', all: true } });
  assert.equal((await r.call('GET', '/news/review', { world: 'w9' })).body.waiting.length, 0, 'show all');
  assert.equal((await r.call('POST', '/news/review', { world: 'w9', body: { state: 'shown' } })).statusCode, 400);
});

test('a sidecar that is down is a clear 502, not a crash', async () => {
  const d = deps('http://127.0.0.1:1');
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'w4');
  const res = await r.call('POST', '/link', { world: 'w4', body: { world: 'vale' } });
  assert.equal(res.statusCode, 502);
  assert.match(res.body.error, /not reachable/);
});

test('the MCP tools call the mod routes', () => {
  const names = mod.mcpTools.map((t) => t.name);
  assert.deepEqual(names, ['auto_life_news', 'auto_life_digest', 'auto_life_jobs', 'auto_life_builder', 'auto_life_here', 'auto_life_dungeons', 'auto_life_weather', 'auto_life_record', 'auto_life_director', 'auto_life_mind', 'auto_life_sway', 'auto_life_architect', 'auto_life_news_review', 'auto_life_realms', 'auto_life_standing', 'auto_life_since', 'auto_life_clocks', 'auto_life_prep', 'auto_life_meanwhile', 'auto_life_rumours', 'auto_life_rewind', 'auto_life_fronts', 'auto_life_pacts', 'auto_life_dooms', 'auto_life_lock', 'auto_life_played', 'auto_life_magic', 'auto_life_hooks', 'auto_life_town_history', 'auto_life_feel', 'auto_life_causes', 'auto_life_plots', 'auto_life_status', 'auto_life_arcs', 'auto_life_push',
    'auto_life_5e_npc', 'auto_life_5e_encounters', 'auto_life_5e_travel', 'auto_life_5e_shop', 'auto_life_5e_downtime', 'auto_life_5e_standing', 'auto_life_5e_dungeon', 'auto_life_5e_link', 'auto_life_5e_fight', 'auto_life_5e_recap']);
  assert.ok(mod.mcpTools.filter((t) => t.name.startsWith('auto_life_5e')).every((t) => t.gmOnly), '5e tools are GM only');
  const b = mod.mcpTools.find((t) => t.name === 'auto_life_builder');
  assert.ok(b.write && b.gmOnly);
  assert.deepEqual(b.call({ op: 'view' }), { method: 'GET', path: '/codemods/auto-life/builder' });
  assert.deepEqual(b.call({ op: 'road', args: { a: 'x', b: 'y' } }), { method: 'POST', path: '/codemods/auto-life/builder/road', body: { a: 'x', b: 'y' } });
  assert.equal(mod.mcpTools[0].call({ limit: 5 }).path, '/codemods/auto-life/news?limit=5&since_day=0&min=0.3');
  assert.ok(mod.mcpTools.find((t) => t.name === 'auto_life_push').write);
});

const plugin = (d, w, p, on) => d.db.prepare('INSERT OR REPLACE INTO codemod_plugins (world_id, mod, plugin, enabled) VALUES (?, ?, ?, ?)').run(w, 'auto-life', p, on ? 1 : 0);

test('towns match places; the party arriving tells the GM what changed; prices and jobs follow the sim', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'w5');
  assert.equal((await r.call('POST', '/link', { world: 'w5', body: { world: 'vale', seed: 5 } })).statusCode, 200);
  d.db.prepare("INSERT INTO shop_towns (id, world_id, name) VALUES ('t1', 'w5', 'Millbrook'), ('t2', 'w5', 'Somewhere Else')").run();
  const pl = (await r.call('GET', '/places', { world: 'w5' })).body;
  assert.ok(pl.places.some((p) => p.id === 'millbrook' && p.market), JSON.stringify(pl.places.slice(0, 3)));
  assert.deepEqual(pl.towns.map((t) => [t.name, t.place, t.matched]), [['Millbrook', 'millbrook', false], ['Somewhere Else', null, false]], 'matched by name');
  assert.equal((await r.call('GET', '/places', { world: 'w5', role: 'player' })).statusCode, 403);
  assert.equal((await r.call('POST', '/places/map', { world: 'w5', body: { town: 't2', place: 'nowhere' } })).statusCode, 400);
  assert.equal((await r.call('POST', '/places/map', { world: 'w5', body: { town: 't2', place: 'kingsreach' } })).body.place, 'kingsreach');
  const hooks = mod.hooks(d, { chat() {}, gmNote() {} });
  // A GM names places as they read: a place or town name in any case works, a wrong one lists the places.
  assert.equal((await r.call('GET', '/here', { world: 'w5', query: { place: 'Millbrook' } })).body.place, 'millbrook');
  assert.equal((await r.call('GET', '/market', { world: 'w5', query: { place: 'MILLBROOK' } })).body.place, 'millbrook');
  const bad = await r.call('GET', '/digest', { world: 'w5', query: { place: 'Nowhere' } });
  assert.equal(bad.statusCode, 400);
  assert.match(bad.body.error, /places: .*millbrook/i);
  // First visit: what happened there before the party came; then the world lives a while; the second visit gets
  // what happened since.
  const first = await mod.__arrived(d, 'w5', { id: 't1', name: 'Millbrook' });
  assert.equal(first.first, true);
  assert.ok(d.notes.some((n) => /before the party's first visit/.test(n.data.text)), JSON.stringify(d.notes.map((n) => n.data.text)));
  await r.call('POST', '/advance', { world: 'w5', body: { days: 40 } });
  const again = await mod.__arrived(d, 'w5', { id: 't1', name: 'Millbrook' });
  assert.equal(again.place, 'millbrook');
  assert.ok(d.notes.some((n) => /since the party was last in Millbrook|nothing worth telling/.test(n.data.text)));
  // Prices: the first ask fills the cache (null now), then the sim's level comes through.
  hooks.townPrices('w5', { id: 't1', name: 'Millbrook' });
  await r.call('GET', '/market', { world: 'w5', query: { place: 'millbrook' } });
  const pct = hooks.townPrices('w5', { id: 't1', name: 'Millbrook' });
  assert.equal(typeof pct, 'number');
  assert.ok(pct >= -50 && pct <= 200);
  plugin(d, 'w5', 'market', false);
  assert.equal(hooks.townPrices('w5', { id: 't1', name: 'Millbrook' }), null, 'living markets off: no change to prices');
  // Jobs: where the party is (shop_here), for players too; off: a clear 409.
  d.db.prepare("INSERT OR REPLACE INTO shop_here (world_id, town_id) VALUES ('w5', 't1')").run();
  const jobs = await r.call('GET', '/jobs', { world: 'w5', role: 'player' });
  assert.equal(jobs.statusCode, 200, JSON.stringify(jobs.body));
  assert.equal(jobs.body.place, 'millbrook');
  assert.ok(Array.isArray(jobs.body.jobs));
  plugin(d, 'w5', 'jobs', false);
  assert.equal((await r.call('GET', '/jobs', { world: 'w5' })).statusCode, 409);
  plugin(d, 'w5', 'news', false);
  assert.equal((await r.call('GET', '/news', { world: 'w5', role: 'player' })).statusCode, 409, 'news off: players hear nothing');
  assert.equal((await r.call('GET', '/news', { world: 'w5' })).statusCode, 200, 'the GM still sees it');
});

test('clockPassed syncs at once; health reports the sidecar', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'w6');
  await r.call('POST', '/link', { world: 'w6', body: { world: 'vale', seed: 6 } });
  setClock(d, 'w6', 2 * 1440 + 10);
  mod.hooks(d, {}).clockPassed('w6', 0, 2 * 1440 + 10);
  await sync(d, 'w6');
  assert.equal((await r.call('GET', '/status', { world: 'w6' })).body.day, 2);
  const h = await mod.health(d);
  assert.equal(h.ok, true, h.detail);
  assert.match(h.detail, /worlds in memory/);
  assert.equal((await mod.health(deps('http://127.0.0.1:1'))).ok, false);
});

test('the world builder: GM only, reads an export Alexandria kept, refuses to build an empty draft', async () => {
  const d = deps();
  d.dataDir = mkdtempSync(path.join(tmpdir(), 'alx-data-'));
  d.db.exec("CREATE TABLE sources (id TEXT PRIMARY KEY, world_id TEXT, kind TEXT, name TEXT)");
  d.db.prepare("INSERT INTO sources VALUES ('src_1', 'wb', 'legendkeeper-mcp', 'My world')").run();
  const exp = { resources: [{ id: 'r', name: 'Atlas', documents: [{ id: 'd', type: 'map', map: { min_x: 0, max_x: 100, min_y: -100, max_y: 0, max_zoom: 0 },
    content: { pins: [{ id: 'p1', type: 'pin', name: 'Townville', pos: [-20, 30] }, { id: 'p2', type: 'pin', name: 'Hamlet', pos: [-60, 70] }] } }] }] };
  mkdirSync(path.join(d.dataDir, 'lk-exports'), { recursive: true });
  writeFileSync(path.join(d.dataDir, 'lk-exports', 'src_1.json.gz'), gzipSync(JSON.stringify(exp)));
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wb');
  assert.equal((await r.call('GET', '/builder', { role: 'player', world: 'wb' })).statusCode, 403, 'players cannot see the draft');
  assert.deepEqual((await r.call('GET', '/builder/exports', { world: 'wb' })).body, { exports: [{ source: 'src_1', name: 'My world' }] });
  const lk = await r.call('POST', '/builder/lk', { world: 'wb', body: { source: 'src_1' } });
  assert.equal(lk.statusCode, 200, JSON.stringify(lk.body));
  assert.equal(lk.body.map, 'Atlas');
  assert.equal(lk.body.pins, 2);
  assert.equal((await r.call('POST', '/builder/lk', { world: 'wb', body: { source: 'src_nope' } })).statusCode, 404, 'only this world\'s sources');
  assert.equal((await r.call('POST', '/builder/build', { world: 'wb' })).statusCode, 409, 'no picture yet: nothing to build');
  assert.equal((await r.call('POST', '/builder/explode', { world: 'wb' })).statusCode, 404, 'unknown steps are refused');
  const view = await r.call('GET', '/builder', { world: 'wb' });
  assert.equal(view.body.map.name, 'Atlas');
});

test('the engine\'s newer parts: a place card, dungeons, weather, the GM\'s levers', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wv');
  assert.equal((await r.call('POST', '/link', { world: 'wv', body: { world: 'continent', seed: 2 } })).statusCode, 200);
  assert.equal((await r.call('POST', '/advance', { world: 'wv', body: { days: 20 } })).statusCode, 200);
  assert.equal((await r.call('GET', '/here', { world: 'wv' })).statusCode, 409, 'no party place yet and no ?place');
  const places = (await r.call('GET', '/places', { world: 'wv' })).body.places;
  const town = places.find((p) => p.market).id;
  const card = await r.call('GET', '/here', { world: 'wv', query: { place: town } });
  assert.equal(card.statusCode, 200, JSON.stringify(card.body));
  assert.ok(card.body.weather && Array.isArray(card.body.dungeons));
  assert.equal((await r.call('GET', '/here', { world: 'wv', role: 'player', query: { place: town } })).statusCode, 403, 'players only see where the party is');
  const dl = await r.call('GET', '/dungeons', { world: 'wv', role: 'player' });
  assert.ok(dl.body.dungeons.length > 0 && !('holder' in dl.body.dungeons[0]));
  assert.ok((await r.call('GET', '/weather', { world: 'wv' })).body.on);
  assert.equal((await r.call('POST', '/state', { world: 'wv', role: 'player', body: { target: town, state: 'boom' } })).statusCode, 403);
  const st = await r.call('POST', '/state', { world: 'wv', body: { target: town, state: 'boom', why: 'a fair' } });
  assert.equal(st.statusCode, 200, JSON.stringify(st.body));
  assert.ok(d.notes.some((n) => n.type === 'mods-note' && /started boom/.test(n.data.text)));
  assert.equal((await r.call('POST', '/reveal', { world: 'wv', body: { place: town } })).statusCode, 404, 'a town is not hidden');
});

test('the GM\'s hand: GM only; acts, goals and beats reach the sim; the GM gets a note', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wd');
  assert.equal((await r.call('POST', '/link', { world: 'wd', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  assert.equal((await r.call('GET', '/director', { world: 'wd', role: 'player' })).statusCode, 403);
  const v = await r.call('GET', '/director', { world: 'wd' });
  assert.ok(v.body.people.some((p) => p.id === 'king'));
  const t = await r.call('POST', '/director/act', { world: 'wd', body: { kind: 'thought', args: { of: 'jarl', about: 'king', value: -50, why: 'an old insult' } } });
  assert.equal(t.statusCode, 200, JSON.stringify(t.body));
  assert.equal((await r.call('POST', '/director/act', { world: 'wd', body: { kind: 'nope', args: {} } })).statusCode, 400);
  assert.equal((await r.call('POST', '/director/goal', { world: 'wd', body: { agent: 'young_hero', kind: 'go', target: 'southport' } })).statusCode, 200);
  assert.equal((await r.call('POST', '/director/beat', { world: 'wd', body: { text: 'a storm of war', in_days: 5, do: { do: 'aggression', faction: 'crown', value: 0.8 } } })).statusCode, 200);
  assert.equal((await r.call('POST', '/director/explode', { world: 'wd' })).statusCode, 404);
  assert.ok(d.notes.some((n) => /Director: thought/.test(n.data.text)));
});

test('the Architect looks every few days, nudges at once, and big moves wait for the GM', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wa');
  await r.call('POST', '/link', { world: 'wa', body: { world: 'vale', seed: 3 } });
  const asked = [];
  // A stand-in model: it reads the brief and answers with a nudge, a big move and a move it may not make.
  d.ai = {
    json: async (job, messages) => {
      asked.push({ job, user: messages[1].content });
      const seen = (messages[1].content.match(/"id":"(e\d+)"/) ?? [])[1] ?? 'e1';
      return { summary: 'The vale is restless.', hooks: ['The reeve wants help'],
        moves: [
          { op: 'act', kind: 'thought', args: { of: 'reeve', about: 'king', value: -40, why: 'taxes' }, why: 'stir the reeve', because: [seen] },
          { op: 'act', kind: 'death', args: { agent: 'trader_2', force: true }, why: 'a shock', secret: true, because: [seen] },
          { op: 'act', kind: 'explode', args: {}, why: 'nope', because: [seen] },
          { op: 'act', kind: 'death', args: { agent: 'reeve' }, why: 'made up', because: ['e999999'] },
        ] };
    },
  };
  assert.equal((await r.call('PUT', '/architect', { world: 'wa', body: { intent: 'Build toward the reeve rising against the king.', every: 7 } })).statusCode, 200);
  assert.equal((await r.call('PUT', '/architect', { world: 'wa', body: { mode: 'sometimes' } })).statusCode, 400, 'unknown modes are refused');
  setClock(d, 'wa', 14 * 1440);
  const out = await sync(d, 'wa');
  assert.equal(out.looks, 2, 'two looks in fourteen days, one every seven');
  assert.equal(asked[0].job, 'gm', "the GM's model by default");
  assert.match(asked[0].user, /reeve rising against the king/, "the GM's story notes go with every look");
  assert.match(asked[0].user, /reeve \(/, 'with the ids it may use');
  assert.match(asked[0].user, /"plots":\[/, 'it reads the plots and groups the world runs');
  assert.ok(d.notes.some((n) => /1 dropped: they answered nothing that happened/.test(n.data?.text ?? '')), 'a move citing nothing real is dropped');
  const v = (await r.call('GET', '/architect', { world: 'wa' })).body;
  assert.equal(v.runs.length, 2);
  assert.equal(v.runs[0].summary, 'The vale is restless.');
  assert.deepEqual(v.runs[0].hooks, ['The reeve wants help']);
  assert.ok(v.moves.some((m) => m.body.kind === 'thought' && m.state === 'done'), 'the nudge happened at once (half mode)');
  assert.equal(v.waiting.filter((m) => m.body.kind === 'death').length, 1, 'the death waits for the GM, once (the second look asked again)');
  assert.ok(d.notes.some((n) => /1 already waiting for you/.test(n.data?.text ?? '')), 'and the GM is told it was a repeat');
  assert.ok(!v.waiting.concat(v.moves).some((m) => m.body.kind === 'explode'), 'a move it may not make is dropped');
  assert.ok(v.waiting.every((m) => m.body.args.force === undefined), 'the Architect can never force past protections');
  assert.ok(v.moves.every((m) => /\[e\d+\]/.test(m.why)), 'each move keeps what it answers');
  // The GM says yes to one and no to the other.
  const [a] = v.waiting;
  const b = { id: Number(d.db.prepare("INSERT INTO auto_life_moves (world_id, day, op, body, why, size, state, at) VALUES ('wa', 0, 'act', ?, 'x', 'big', 'waiting', '')").run(JSON.stringify({ kind: 'death', args: { agent: 'reeve' }, why: 'x', secret: false })).lastInsertRowid) };
  const dry = (await r.call('POST', `/architect/moves/${a.id}/preview`, { world: 'wa' })).body;
  assert.ok(dry.dry_run && dry.changes.some((c) => /dies$/.test(c)), `a dry run says what would happen: ${JSON.stringify(dry)}`);
  assert.equal((await r.call('GET', '/architect', { world: 'wa' })).body.waiting.length, 2, 'and the move still waits');
  const ok = await r.call('POST', `/architect/moves/${a.id}/approve`, { world: 'wa' });
  assert.equal(ok.body.state, 'done', JSON.stringify(ok.body));
  assert.equal((await r.call('POST', `/architect/moves/${b.id}/deny`, { world: 'wa', body: { reason: 'the reeve must live to the finale' } })).body.state, 'denied');
  await r.call('POST', '/architect/look', { world: 'wa' });
  assert.match(asked.at(-1).user, /said no to these, and why[^]*reeve must live to the finale/, "the GM's reason goes into the next look");
  assert.equal((await r.call('POST', `/architect/moves/${a.id}/approve`, { world: 'wa' })).statusCode, 409, 'a move is done once');
  // Cards the world moved past expire: one left too long, and a copy of a card already waiting.
  const put = (day, who) => Number(d.db.prepare("INSERT INTO auto_life_moves (world_id, day, op, body, why, size, state, at) VALUES ('wa', ?, 'act', ?, 'x', 'big', 'waiting', '')").run(day, JSON.stringify({ kind: 'death', args: { agent: who }, why: 'x', secret: false })).lastInsertRowid);
  const old = put(-40, 'king'); const first = put(10, 'smith'); const copy = put(11, 'smith');
  const v2 = (await r.call('GET', '/architect', { world: 'wa' })).body;
  assert.deepEqual(v2.waiting.map((m) => m.id).filter((id) => [old, first, copy].includes(id)), [first], 'only the fresh card still waits');
  assert.match(v2.moves.find((m) => m.id === old).note, /waited more than 28 days/);
  assert.match(v2.moves.find((m) => m.id === copy).note, /already waiting/);
  assert.ok(d.notes.some((n) => /Architect/.test(n.data?.text ?? '') && /restless/.test(n.data.text)), 'the GM gets the summary as a note');
  assert.equal((await r.call('GET', '/architect', { world: 'wa', role: 'player' })).statusCode, 403, 'players never see it');
  // Off: one advance, no looks.
  await r.call('PUT', '/architect', { world: 'wa', body: { mode: 'off' } });
  setClock(d, 'wa', 28 * 1440);
  assert.equal((await sync(d, 'wa')).looks, 0);
  assert.equal(asked.length, 3);
});

test('the Architect never moves to kill someone the GM locked', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wal');
  await r.call('POST', '/link', { world: 'wal', body: { world: 'vale', seed: 3 } });
  const asked = [];
  d.ai = { json: async (_job, messages) => {
    asked.push(messages[1].content);
    const seen = (messages[1].content.match(/"id":"(e\d+)"/) ?? [])[1] ?? 'e1';
    return { summary: 'Quiet.', hooks: [], moves: [{ op: 'act', kind: 'death', args: { agent: 'trader_2' }, why: 'a shock', because: [seen] }, { op: 'goal', agent: 'captain', kind: 'kill', target: 'trader_2', why: 'a feud', because: [seen] }] };
  } };
  assert.equal((await r.call('POST', '/lock', { world: 'wal', body: { who: 'trader_2' } })).statusCode, 200);
  await r.call('PUT', '/architect', { world: 'wal', body: { mode: 'off' } });
  setClock(d, 'wal', 7 * 1440);
  await sync(d, 'wal');
  await r.call('PUT', '/architect', { world: 'wal', body: { mode: 'suggest' } });
  await r.call('POST', '/architect/look', { world: 'wal' });
  assert.match(asked[0], /Locked by the Game Master[^\n]*trader_2/, 'the model is told who is locked');
  const v = (await r.call('GET', '/architect', { world: 'wal' })).body;
  assert.equal(v.waiting.length, 0, JSON.stringify(v.waiting));
  assert.ok(d.notes.some((n) => /2 dropped: they'd kill someone you locked/.test(n.data?.text ?? '')), JSON.stringify(d.notes.map((n) => n.data?.text)));
});

test('the Architect sends a few cards at a time', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wcap');
  await r.call('POST', '/link', { world: 'wcap', body: { world: 'vale', seed: 3 } });
  const asked = [];
  d.ai = { json: async (_job, messages) => {
    asked.push(messages[1].content);
    const seen = (messages[1].content.match(/"id":"(e\d+)"/) ?? [])[1] ?? 'e1';
    return { summary: 'Busy.', hooks: [], moves: [{ op: 'act', kind: 'death', args: { agent: 'trader_1' }, why: 'a shock', because: [seen] }] };
  } };
  await r.call('PUT', '/architect', { world: 'wcap', body: { mode: 'off' } });
  setClock(d, 'wcap', 7 * 1440);
  await sync(d, 'wcap');
  for (let i = 0; i < 5; i++) d.db.prepare("INSERT INTO auto_life_moves (world_id, day, op, body, why, size, state, at) VALUES ('wcap', 6, 'act', ?, 'x', 'big', 'waiting', '')").run(JSON.stringify({ kind: 'marry', args: { a: 'trader_0', b: `x${i}` }, why: 'x', secret: false }));
  await r.call('PUT', '/architect', { world: 'wcap', body: { mode: 'suggest' } });
  await r.call('POST', '/architect/look', { world: 'wcap' });
  assert.match(asked[0], /5 cards already wait for the Game Master: make only small moves now/);
  assert.equal((await r.call('GET', '/architect', { world: 'wcap' })).body.waiting.length, 5, 'no sixth card');
  assert.ok(d.notes.some((n) => /1 left out: 5 cards already wait for you/.test(n.data?.text ?? '')));
});

test('the Architect never brings about a doom that waits for the GM', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wdx');
  await r.call('POST', '/link', { world: 'wdx', body: { world: 'vale', seed: 3 } });
  const asked = [];
  d.ai = { json: async (_job, messages) => {
    asked.push(messages[1].content);
    const seen = (messages[1].content.match(/"id":"(e\d+)"/) ?? [])[1] ?? 'e1';
    const pid = (messages[1].content.match(/\[(plot:plot_\d+)\]/) ?? [])[1] ?? 'plot:x';
    return { summary: 'The plot is ready.', hooks: [], moves: [
      { op: 'goal', agent: 'reeve', kind: 'kill', target: 'king', why: `strike now [${pid}]`, because: [seen] },
      { op: 'act', kind: 'death', args: { agent: 'king' }, why: 'the king falls', because: [seen] },
      { op: 'act', kind: 'thought', args: { of: 'captain', about: 'king', value: -10, why: 'taxes' }, why: 'unrelated', because: [seen] }] };
  } };
  await r.call('PUT', '/architect', { world: 'wdx', body: { mode: 'off' } });
  await r.call('POST', '/dooms', { world: 'wdx', body: { hold: true } });
  await r.call('POST', '/plots/add', { world: 'wdx', body: { leader: 'Reeve', goal: { kind: 'kill', target: 'King' }, days: 8 } });
  setClock(d, 'wdx', 15 * 1440);
  await sync(d, 'wdx');
  await r.call('PUT', '/architect', { world: 'wdx', body: { mode: 'suggest' } });
  await r.call('POST', '/architect/look', { world: 'wdx' });
  assert.match(asked[0], /Waiting for the Game Master's word[^\n]*plot:plot_/, 'the model is told what waits');
  const v = (await r.call('GET', '/architect', { world: 'wdx' })).body;
  assert.deepEqual(v.waiting.map((m) => m.body.kind), ['thought'], 'only the unrelated nudge is kept');
  assert.ok(d.notes.some((n) => /2 dropped: a doom already waits for your word/.test(n.data?.text ?? '')), JSON.stringify(d.notes.map((n) => n.data?.text)));
});

test('custom mode: the Architect does what the GM ticked, the GM undoes one with a reason, and the next look knows', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wcu');
  await r.call('POST', '/link', { world: 'wcu', body: { world: 'vale', seed: 3 } });
  const asked = [];
  d.ai = { json: async (_job, messages) => {
    asked.push(messages[1].content);
    const seen = (messages[1].content.match(/"id":"(e\d+)"/) ?? [])[1] ?? 'e1';
    return { summary: 'Moving.', hooks: [], moves: [
      { op: 'act', kind: 'thought', args: { of: 'reeve', about: 'king', value: -30, why: 'taxes' }, why: 'stir', because: [seen] },
      { op: 'act', kind: 'join', args: { agent: 'captain', faction: 'rebels' }, why: 'a turncoat', because: [seen] },
      { op: 'act', kind: 'death', args: { agent: 'trader_0' }, why: 'a shock', because: [seen] }] };
  } };
  await r.call('PUT', '/architect', { world: 'wcu', body: { mode: 'off' } });
  setClock(d, 'wcu', 7 * 1440);
  await sync(d, 'wcu');
  assert.equal((await r.call('PUT', '/architect', { world: 'wcu', body: { allow: ['explode'] } })).statusCode, 400, 'only known kinds');
  const put = await r.call('PUT', '/architect', { world: 'wcu', body: { mode: 'custom', allow: ['thought', 'join'] } });
  assert.deepEqual(put.body.allow, ['thought', 'join']);
  // The GM's own edit, with a reason, before the look.
  const g = await r.call('POST', '/director/act', { world: 'wcu', body: { kind: 'death', args: { agent: 'trader_1' }, why: 'a heart attack' } });
  assert.equal(g.statusCode, 200, JSON.stringify(g.body));
  await r.call('POST', '/architect/look', { world: 'wcu' });
  assert.match(asked[0], /changed the world by hand[^]*death[^]*a heart attack/, "the GM's edit and its reason go to the Architect");
  const v = (await r.call('GET', '/architect', { world: 'wcu' })).body;
  const done = v.moves.filter((m) => m.state === 'done').map((m) => m.body.kind).sort();
  assert.deepEqual(done, ['join', 'thought'], 'the ticked kinds happened on their own');
  assert.deepEqual(v.waiting.map((m) => m.body.kind), ['death'], 'the rest waits');
  const join = v.moves.find((m) => m.body.kind === 'join');
  const u = await r.call('POST', `/architect/moves/${join.id}/undo`, { world: 'wcu', body: { reason: 'the captain would never betray the crown' } });
  assert.equal(u.statusCode, 200, JSON.stringify(u.body));
  assert.equal(u.body.state, 'undone');
  assert.equal((await r.call('POST', `/architect/moves/${join.id}/undo`, { world: 'wcu' })).statusCode, 409, 'once');
  const log = (await r.call('GET', '/director', { world: 'wcu' })).body.log;
  assert.ok(log.some((l) => l.kind === 'join' && l.by === 'architect' && l.undone), 'the log shows who did it and that it was taken back');
  assert.ok(log.some((l) => l.kind === 'death' && l.by === 'gm'), "the GM's own edit is the GM's");
  // The GM takes back their own edit from the Director log.
  const gu = await r.call('POST', '/director/undo', { world: 'wcu', body: { id: g.body.log_id, why: 'the healer came in time' } });
  assert.equal(gu.statusCode, 200, JSON.stringify(gu.body));
  await r.call('POST', '/architect/look', { world: 'wcu' });
  assert.match(asked[1], /took back these moves of yours[^]*never betray the crown/, 'the next look knows what was taken back, and why');
});

test("minds: Minerva reads an NPC and records the party swaying them", async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wm');
  await r.call('POST', '/link', { world: 'wm', body: { world: 'vale', seed: 3 } });
  const m = await r.call('GET', '/mind', { world: 'wm', query: { person: 'reeve' } });
  assert.equal(m.statusCode, 200, JSON.stringify(m.body));
  assert.ok(m.body.traits && m.body.toward_party.feeling === 'neutral');
  assert.equal((await r.call('GET', '/mind', { world: 'wm', role: 'player', query: { person: 'reeve' } })).statusCode, 403, "an NPC's mind is the GM's");
  const s = await r.call('POST', '/sway', { world: 'wm', body: { person: 'reeve', approach: 'persuade', roll_total: 19, dc: 12, why: 'promised to fix the bridge' } });
  assert.equal(s.statusCode, 200, JSON.stringify(s.body));
  assert.ok(s.body.delta > 10 && s.body.feeling !== 'hateful');
  assert.equal((await r.call('POST', '/sway', { world: 'wm', body: { person: 'reeve', approach: 'persuade' } })).statusCode, 400, 'a roll is needed');
  assert.equal((await r.call('POST', '/sway', { world: 'wm', role: 'player', body: { person: 'reeve', approach: 'persuade', roll_total: 20, dc: 5 } })).statusCode, 403, 'players cannot sway by hand');
  const b = await r.call('POST', '/sway', { world: 'wm', body: { person: 'reeve', approach: 'bribe', coins: 40 } });
  assert.equal(b.statusCode, 200, 'a bribe needs only coins');
  d.db.prepare('INSERT INTO codemod_plugins (world_id, mod, plugin, enabled) VALUES (?, ?, ?, 0)').run('wm', 'auto-life', 'minds');
  assert.equal((await r.call('GET', '/mind', { world: 'wm', query: { person: 'reeve' } })).statusCode, 409, 'off with its plugin');
});

test('conspiracies: the GM starts a plot by names, the party finds leads, players see only their ledger', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wp');
  assert.equal((await r.call('POST', '/link', { world: 'wp', body: { world: 'vale', seed: 4 } })).statusCode, 200);
  assert.equal((await r.call('POST', '/plots/add', { world: 'wp', role: 'player', body: {} })).statusCode, 403, 'players cannot start plots');
  const add = await r.call('POST', '/plots/add', { world: 'wp', body: { name: 'The Mill Oath', leader: 'Reeve', members: ['captain'], goal: { kind: 'take', target: 'MILLBROOK' }, days: 90, secret: 'for his son' } });
  assert.equal(add.statusCode, 200, JSON.stringify(add.body));
  const plot = add.body.plot;
  assert.equal((await r.call('POST', '/plots/add', { world: 'wp', body: { leader: 'reeve', goal: { kind: 'take', target: 'Atlantis' } } })).statusCode, 400, 'an unknown town is refused');
  const gm = (await r.call('GET', '/plots', { world: 'wp' })).body.plots;
  assert.equal(gm[0].goal.target_id, 'millbrook');
  assert.equal(gm[0].secret, 'for his son');
  const lead = await r.call('POST', '/plots/lead', { world: 'wp', body: { plot, text: 'A sealed letter in the mill', place: 'Millbrook', how: 'document', points_to: 'reeve' } });
  assert.equal(lead.statusCode, 200, JSON.stringify(lead.body));
  assert.equal((await r.call('GET', '/plots', { world: 'wp', role: 'player' })).body.plots.length, 0, 'players see nothing before a lead is found');
  // The party arrives in Millbrook: the GM hears which leads wait there.
  plugin(d, 'wp', 'arrivals', true);
  d.db.prepare("INSERT INTO shop_towns (id, world_id, name) VALUES ('tp', 'wp', 'Millbrook')").run();
  d.db.prepare("INSERT OR REPLACE INTO shop_here (world_id, town_id) VALUES ('wp', 'tp')").run();
  const arr = await mod.__arrived(d, 'wp', { id: 'tp', name: 'Millbrook' });
  assert.ok(arr.leads.some((l) => l.lead === lead.body.lead.id), JSON.stringify(arr.leads));
  assert.ok(d.notes.some((n) => /leads in Millbrook/.test(n.data.text)));
  const here = (await r.call('GET', '/plots/here', { world: 'wp' })).body;
  assert.equal(here.place, 'millbrook');
  const found = await r.call('POST', '/plots/find', { world: 'wp', body: { plot, lead: lead.body.lead.id } });
  assert.equal(found.statusCode, 200, JSON.stringify(found.body));
  assert.ok(found.body.exposure > 0.4);
  const led = (await r.call('GET', '/plots', { world: 'wp', role: 'player' })).body.plots;
  assert.equal(led.length, 1);
  assert.equal(led[0].leads.length, 1);
  assert.ok(!('secret' in led[0]) && !('members' in led[0]) && !('points_to' in led[0].leads[0]), 'players never see who is behind it');
  plugin(d, 'wp', 'plots', false);
  assert.equal((await r.call('GET', '/plots', { world: 'wp', role: 'player' })).statusCode, 409, 'off: players get no ledger');
  assert.equal((await r.call('POST', '/plots/expose', { world: 'wp', body: { plot } })).statusCode, 200, 'the GM still can');
  assert.equal((await r.call('POST', '/plots/nope', { world: 'wp' })).statusCode, 404);
  const t = mod.mcpTools.find((x) => x.name === 'auto_life_plots');
  assert.ok(t.write && t.gmOnly);
  assert.deepEqual(t.call({ op: 'add', leader: 'reeve', kind: 'kill', target: 'king' }).body.goal, { kind: 'kill', target: 'king' });
});

test('causes: the GM sets a cause by names and lights it; players are kept out', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wc');
  assert.equal((await r.call('POST', '/link', { world: 'wc', body: { world: 'vale', seed: 4 } })).statusCode, 200);
  assert.equal((await r.call('GET', '/causes', { world: 'wc', role: 'player' })).statusCode, 403);
  const add = await r.call('POST', '/causes/add', { world: 'wc', body: { want: 'defend', against: 'Goblins', fed_by: { raid: 3 }, draws: { roles: ['merchant'] } } });
  assert.equal(add.statusCode, 200, JSON.stringify(add.body));
  const add2 = await r.call('POST', '/causes/add', { world: 'wc', body: { want: 'revenge', against: 'Jarl' } });
  assert.equal(add2.statusCode, 200, JSON.stringify(add2.body));
  assert.equal((await r.call('POST', '/causes/spark', { world: 'wc', body: { cause: add.body.cause, place: 'MILLBROOK', heat: 9 } })).statusCode, 200);
  assert.equal((await r.call('POST', '/causes/spark', { world: 'wc', body: { cause: add.body.cause, place: 'Atlantis' } })).statusCode, 400);
  const v = (await r.call('GET', '/causes', { world: 'wc' })).body;
  const c = v.causes.find((x) => x.id === add.body.cause);
  assert.equal(c.against_id, 'goblins');
  assert.equal(c.hot[0].place_id, 'millbrook');
  assert.equal(v.causes.find((x) => x.id === add2.body.cause).against_id, 'jarl');
  plugin(d, 'wc', 'causes', false);
  assert.equal((await r.call('GET', '/causes', { world: 'wc' })).statusCode, 409, 'off with its plugin');
});

test('feel sliders: the GM moves one; players are kept out', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wf');
  assert.equal((await r.call('POST', '/link', { world: 'wf', body: { world: 'vale', seed: 4 } })).statusCode, 200);
  assert.equal((await r.call('GET', '/macros', { world: 'wf', role: 'player' })).statusCode, 403);
  const v = (await r.call('GET', '/macros', { world: 'wf' })).body.sliders;
  assert.ok(v.some((x) => x.id === 'war' && x.value === 1), JSON.stringify(v));
  const set = await r.call('PUT', '/macros', { world: 'wf', body: { values: { war: 1.5 } } });
  assert.equal(set.statusCode, 200, JSON.stringify(set.body));
  assert.equal(set.body.sliders.find((x) => x.id === 'war').value, 1.5);
  assert.equal((await r.call('PUT', '/macros', { world: 'wf', body: {} })).statusCode, 400);
  assert.ok(d.notes.some((n) => /feel: war 1.5/.test(n.data.text)));
  assert.deepEqual(mod.mcpTools.find((t) => t.name === 'auto_life_feel').call({ op: 'set', values: { war: 2 } }), { method: 'PUT', path: '/codemods/auto-life/macros', body: { values: { war: 2 } } });
});

test('the world at a glance: sides, the chronicle and stories, GM only', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wr');
  assert.equal((await r.call('POST', '/link', { world: 'wr', body: { world: 'vale', seed: 4 } })).statusCode, 200);
  await r.call('POST', '/advance', { world: 'wr', body: { days: 20 } });
  assert.equal((await r.call('GET', '/realms', { world: 'wr', role: 'player' })).statusCode, 403);
  const v = (await r.call('GET', '/realms', { world: 'wr' })).body;
  assert.ok(v.sides.some((s) => s.id === 'crown' && s.towns.length > 0), JSON.stringify(v.sides.slice(0, 2)));
  assert.ok(Array.isArray(v.chronicle) && Array.isArray(v.stories));
});

test('5e table tools: stat blocks, encounters, travel, shops, downtime, standing, dungeons, recap (GM only)', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'w5');
  assert.equal((await r.call('POST', '/link', { world: 'w5', body: { world: 'continent', seed: 7 } })).statusCode, 200);
  await r.call('POST', '/advance', { world: 'w5', body: { days: 60 } });
  const call = (m, p, o = {}) => r.call(m, p, { world: 'w5', ...o });
  assert.equal((await call('GET', '/5e/encounters', { role: 'player', query: { region: '' } })).statusCode, 403, 'players are kept out');
  plugin(d, 'w5', 'srd5e', false);
  assert.equal((await call('GET', '/5e/settings')).statusCode, 409, 'off when the part is off');
  plugin(d, 'w5', 'srd5e', true);
  assert.equal((await call('POST', '/5e/settings', { body: { party: [3, 3, 4, 4] } })).body.settings.party.length, 4);
  assert.equal((await call('POST', '/5e/settings', { body: { party: [30] } })).statusCode, 400);
  assert.equal((await call('POST', '/5e/settings', { body: { wizardry: 1 } })).statusCode, 400);

  const enc = (await call('GET', '/5e/encounters', { query: { region: '*' } })).body;
  assert.ok(enc.rows.length > 0, 'the continent has someone out there');
  assert.equal(enc.rows.at(-1).d100[1], 100);
  const gob = enc.rows.find((x) => x.side === 'Goblins' || /goblin/i.test(x.side));
  if (gob) assert.equal(gob.stat.stat_block, 'Goblin', 'goblins are the SRD goblin by name');
  const rolled = (await call('GET', '/5e/encounters', { query: { region: '*', roll: '1' } })).body;
  const near = (await call('GET', '/5e/encounters', { query: { place: enc.rows[0].where || '', days: '0.1' } }));
  assert.ok(near.statusCode === 200 || near.statusCode === 400, 'around a place with a small reach answers');
  assert.ok(rolled.roll >= 1 && rolled.roll <= 100 && rolled.result);

  const unknown = enc.rows.find((x) => x.hostile && !x.stat);
  if (unknown) {
    const side = (await call('GET', '/5e/encounters', { query: { region: '' } })).body.rows.find((x) => x.what === unknown.what);
    assert.equal(side.fight.difficulty, 'no stat block: the GM links one');
  }
  assert.equal((await call('POST', '/5e/links', { body: { key: 'side:barrow_dead', monster: 'Zombie' } })).body.compendium, 'monster-zombie');
  assert.equal((await call('POST', '/5e/links', { body: { key: 'side:x', monster: 'Not A Monster' } })).statusCode, 400);
  assert.equal((await call('POST', '/5e/links', { body: { key: 'bad key', monster: 'Zombie' } })).statusCode, 400);
  assert.ok((await call('GET', '/5e/links')).body.links.some((l) => l.key === 'side:barrow_dead' && l.stat_block === 'Zombie'));

  const places = (await call('GET', '/places')).body.places;
  const towns = places.filter((p) => p.market);
  const a = towns[0];
  let tr = null;
  for (const b of towns.slice(1)) { tr = await call('GET', '/5e/travel', { query: { from: a.name ?? a.id, to: b.id, pace: 'fast' } }); if (tr.statusCode === 200) break; }
  assert.equal(tr.statusCode, 200, JSON.stringify(tr.body));
  assert.equal(tr.body.pace, 'fast');
  assert.ok(tr.body.legs.length >= 1 && tr.body.miles > 0 && tr.body.chance_of_a_hostile_meeting >= 0);
  assert.equal((await call('GET', '/5e/travel', { query: { from: a.id, to: towns[1].id, pace: 'gallop' } })).statusCode, 400);

  const shop = (await call('GET', '/5e/shop', { query: { place: a.id, category: 'Weapon' } })).body;
  assert.ok(shop.items.length > 0 && shop.items.every((i) => i.category === 'Weapon' && i.gp > 0));
  const craft = (await call('GET', '/5e/downtime', { query: { activity: 'crafting', item: 'Longsword', place: a.id } })).body;
  assert.ok(craft.days >= 1 && craft.materials_gp > 0, JSON.stringify(craft));
  assert.equal((await call('GET', '/5e/downtime', { query: { activity: 'juggling', place: a.id } })).statusCode, 400);

  const npcs = (await call('GET', '/5e/npc', { query: { place: a.id } })).body;
  assert.ok(Array.isArray(npcs.npcs));
  const lords = (await call('GET', '/director')).body.people.filter((p) => p.role === 'lord');
  const one = (await call('GET', '/5e/npc', { query: { agent: lords[0].name } })).body.npc;
  assert.ok(one.compendium.startsWith('monster-') && one.cr >= 0, JSON.stringify(one));

  await call('POST', '/sway', { body: { of: lords[0].id, approach: 'gift', coins: 50 } });
  const st = (await call('GET', '/5e/standing')).body.sides;
  assert.ok(st.length > 0 && st.every((x) => x.standing >= -3 && x.standing <= 3));

  await call('POST', '/standing/deeds', { body: { deeds: [1, 2, 3].map((i) => ({ target: st[0].side, size: 'huge', good: false, why: `raid ${i}` })) } });
  const rec = (await call('GET', '/5e/standing')).body.sides.find((x) => x.side === st[0].side);
  assert.equal(rec.standing, -2, `recorded deeds count: ${JSON.stringify(rec)}`);

  const dl = (await call('GET', '/5e/dungeon')).body.dungeons;
  assert.ok(Array.isArray(dl));
  if (dl.length) assert.ok((await call('GET', '/5e/dungeon', { query: { id: dl[0].id } })).body.band);

  assert.equal((await call('POST', '/5e/fight', { body: { what: 'goblin ambush', monster: 'Goblin', heads: 6 } })).body.xp, 300);
  const rc = (await call('GET', '/5e/recap')).body;
  assert.equal(rc.xp_total, 300);
  assert.equal(rc.xp_each, 75);
  assert.ok(Array.isArray(rc.headlines));
  const closed = (await call('POST', '/5e/recap/close')).body.session_day;
  await call('POST', '/advance', { body: { days: 1 } });
  const rc2 = (await call('GET', '/5e/recap')).body;
  assert.equal(rc2.since_day, closed);
  assert.equal(rc2.xp_total, 0, 'a new session starts with no fights');
  assert.ok((await call('GET', '/5e/credits')).body.credits.some((c) => c.includes('SRD 5.1')));
});

test('ready hooks and town history: GM only, names not ids', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wh');
  assert.equal((await r.call('POST', '/link', { world: 'wh', body: { world: 'continent', seed: 7 } })).statusCode, 200);
  assert.equal((await r.call('GET', '/hooks', { world: 'wh', role: 'player' })).statusCode, 403);
  const v = (await r.call('GET', '/hooks', { world: 'wh' })).body;
  assert.ok(v.hooks.some((h) => h.kind === 'relic' && h.who_names.length >= 1 && !/relic_/.test(h.text)), JSON.stringify(v.hooks.slice(0, 2)));
  const only = (await r.call('GET', '/hooks', { world: 'wh', query: { kind: 'relic' } })).body;
  assert.ok(only.hooks.every((h) => h.kind === 'relic'));
  const places = (await r.call('GET', '/places', { world: 'wh' })).body.places;
  const town = places.find((p) => p.kind === 'town') ?? places[0];
  const hs = await r.call('GET', '/history', { world: 'wh', query: { place: town.name } });
  assert.equal(hs.statusCode, 200, JSON.stringify(hs.body));
  assert.ok(Array.isArray(hs.body.lore) && Array.isArray(hs.body.changes_of_hands) && hs.body.place_name === town.name, JSON.stringify(hs.body).slice(0, 300));
  assert.equal((await r.call('GET', '/history', { world: 'wh', role: 'player', query: { place: town.name } })).statusCode, 403);
  assert.deepEqual(mod.mcpTools.find((t) => t.name === 'auto_life_hooks').call({ kind: 'lost' }), { method: 'GET', path: '/codemods/auto-life/hooks?kind=lost' });
});

test('clocks and since last session: players see open clocks only; the GM marks a session', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wk');
  assert.equal((await r.call('POST', '/link', { world: 'wk', body: { world: 'vale', seed: 4 } })).statusCode, 200);
  await r.call('POST', '/plots/add', { world: 'wk', body: { leader: 'Reeve', goal: { kind: 'kill', target: 'King' }, days: 30 } });
  const gm = (await r.call('GET', '/clocks', { world: 'wk' })).body.clocks;
  assert.ok(gm.some((c) => c.kind === 'plot' && c.secret), JSON.stringify(gm));
  const pl = (await r.call('GET', '/clocks', { world: 'wk', role: 'player' })).body.clocks;
  assert.ok(pl.every((c) => !c.secret));
  assert.equal((await r.call('POST', '/session', { world: 'wk', role: 'player', body: {} })).statusCode, 403);
  const mk = await r.call('POST', '/session', { world: 'wk', body: { note: 'session 1' } });
  assert.equal(mk.statusCode, 200, JSON.stringify(mk.body));
  assert.ok(d.notes.some((n) => /session marked/.test(n.data.text)));
  await r.call('POST', '/advance', { world: 'wk', body: { days: 10 } });
  const sn = (await r.call('GET', '/since', { world: 'wk' })).body;
  assert.ok(sn.marked && sn.note === 'session 1' && Array.isArray(sn.news) && sn.news.length <= 7, JSON.stringify(sn).slice(0, 300));
  assert.ok(sn.moved.some((m) => m.id.startsWith('plot:')), JSON.stringify(sn.moved));
  assert.equal((await r.call('GET', '/since', { world: 'wk', role: 'player' })).statusCode, 403);
  assert.deepEqual(mod.mcpTools.find((t) => t.name === 'auto_life_since').call({ op: 'mark', note: 'x' }), { method: 'POST', path: '/codemods/auto-life/session', body: { note: 'x' } });
});

test('the party standing: the GM records deeds by names; players see bands only', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'ws');
  assert.equal((await r.call('POST', '/link', { world: 'ws', body: { world: 'vale', seed: 4 } })).statusCode, 200);
  assert.equal((await r.call('POST', '/standing/deeds', { world: 'ws', role: 'player', body: { deeds: [{ target: 'Goblins' }] } })).statusCode, 403);
  const out = await r.call('POST', '/standing/deeds', { world: 'ws', body: { deeds: [{ target: 'Goblins', size: 'huge', good: false, why: 'burned the warren' }, { target: 'Reeve', size: 'major', good: true, why: 'saved the reeve' }] } });
  assert.equal(out.statusCode, 200, JSON.stringify(out.body));
  assert.ok(d.notes.some((n) => /standing: .*Goblins -5/.test(n.data.text)), JSON.stringify(d.notes.map((n) => n.data.text)));
  const gm = (await r.call('GET', '/standing', { world: 'ws' })).body;
  assert.ok(gm.sides.some((x) => x.side === 'goblins' && x.band === 'disliked' && x.log.length), JSON.stringify(gm.sides));
  const pl = (await r.call('GET', '/standing', { world: 'ws', role: 'player' })).body;
  assert.ok(pl.sides.length && pl.sides.every((x) => !('log' in x) && !('points' in x)), JSON.stringify(pl));
  assert.equal((await r.call('POST', '/standing/deeds', { world: 'ws', body: { deeds: [{ target: 'Nobody At All' }] } })).statusCode >= 400, true);
  // Crimes: three big ones against the crown is Wanted, and players see it once notices are up.
  const cr = await r.call('POST', '/standing/deeds', { world: 'ws', body: { deeds: [1, 2, 3].map((i) => ({ target: 'Crown', size: 'huge', good: false, why: `crime ${i}`, crime: true })) } });
  assert.equal(cr.body.moved[2].heat.wanted, 1, JSON.stringify(cr.body.moved.map((m) => m.heat)));
  const seen = (await r.call('GET', '/standing', { world: 'ws', role: 'player' })).body.sides.find((x) => x.side_name === 'Crown');
  assert.equal(seen.wanted, 'on notice');
  assert.ok((await r.call('GET', '/standing', { world: 'ws', role: 'player' })).body.renown.tier >= 1, 'players know how famous they are');
});

test('deeds from the last approved recap: suggested, checked against the world, never recorded by themselves', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wr');
  await r.call('POST', '/link', { world: 'wr', body: { world: 'vale', seed: 4 } });
  const ask = (role = 'gm') => r.call('POST', '/standing/suggest', { world: 'wr', role });
  assert.equal((await ask('player')).statusCode, 403);
  assert.match((await ask()).body.error, /no model calls/, 'an older Alexandria');
  let seen = null;
  const rows = (...x) => { d.ai = { json: async (job, m) => { seen = { job, system: m[0].content, user: m[1].content }; return { deeds: x }; } }; };
  rows();
  assert.match((await ask()).body.error, /No approved session recap/, 'no Session log part at all');
  // Alexandria's Session log tables (the columns read here).
  d.db.exec(`CREATE TABLE sessionlog_entries (id TEXT, world_id TEXT, number INTEGER, title TEXT, draft_id TEXT, summary TEXT, session_at TEXT, published_at TEXT, unpublished_at TEXT);
    CREATE TABLE sessionlog_drafts (id TEXT, world_id TEXT, title TEXT, from_at TEXT, current_version INTEGER, approved_at TEXT, gm_notes TEXT);
    CREATE TABLE sessionlog_versions (draft_id TEXT, n INTEGER, markdown TEXT);
    INSERT INTO sessionlog_drafts VALUES ('d2', 'wr', 'Session 2', '2027-01-02', 2, NULL, 'the king is a lich');
    INSERT INTO sessionlog_versions VALUES ('d2', 1, 'old words'), ('d2', 2, 'The party burned the goblin warren near Millbrook and saved the Reeve.');
    INSERT INTO sessionlog_drafts VALUES ('other', 'not-mine', 'Another world', '2027-02-02', 1, '2027-02-02', '');
    INSERT INTO sessionlog_versions VALUES ('other', 1, 'Another table.');`);
  assert.equal((await ask()).statusCode, 409, 'a draft nobody approved is not read');
  d.db.exec("INSERT INTO sessionlog_entries VALUES ('e1', 'wr', 1, 'Session 1', 'd1', 'They met.', '2027-01-01', '2027-01-01', NULL)");
  assert.equal((await ask()).body.recap.title, 'Session 1', 'the published one');
  d.db.exec("UPDATE sessionlog_drafts SET approved_at = '2027-01-03' WHERE id = 'd2'");
  d.db.exec("UPDATE sessionlog_entries SET session_at = '2027-01-02'");
  assert.equal((await ask()).body.recap.title, 'Session 2', 'the same start: the one signed off last');
  const before = (await r.call('GET', '/standing', { world: 'wr' })).body;
  rows(
    { target: 'goblins', good: false, size: 'huge', why: 'Burned the warren', where: 'Nowhere Town', folk: 'kings' },
    { target: 'Reeve', good: true, size: 'enormous', why: 'Saved the reeve', crime: 'yes', where: 'millbrook' },
    { target: 'Goblins', good: false, size: 'huge', why: 'burned the warren' },
    { target: 'The Moon', good: true, size: 'minor', why: 'Sang to it' }, { target: 'Crown', size: 'minor', good: true }, null, 'x');
  const out = (await ask()).body;
  assert.equal(out.recap.title, 'Session 2');
  assert.equal(seen.job, 'gm');
  assert.ok(seen.user.includes('burned the goblin warren') && !seen.user.includes('old words') && !seen.user.includes('lich'), 'the current version, without the GM notes');
  assert.match(seen.user, /People: .*reeve/i);
  assert.equal(out.deeds.length, 2, JSON.stringify(out.deeds));
  assert.deepEqual([out.deeds[0].target, out.deeds[0].where, out.deeds[0].folk, out.deeds[0].good], ['goblins', '', '', false]);
  assert.deepEqual([out.deeds[1].kind, out.deeds[1].size, out.deeds[1].crime, out.deeds[1].where], ['person', 'minor', false, 'millbrook']);
  assert.deepEqual(out.unknown, ['The Moon']);
  assert.deepEqual((await r.call('GET', '/standing', { world: 'wr' })).body, before, 'nothing recorded');
  // The rows go straight into the form's own route, and are not offered again.
  assert.equal((await r.call('POST', '/standing/deeds', { world: 'wr', body: { deeds: out.deeds } })).statusCode, 200);
  const again = (await ask()).body;
  assert.match(seen.user, /Already recorded.*Burned the warren/);
  assert.equal(again.deeds.length, 0, JSON.stringify(again.deeds));
  d.ai = { json: async () => null };
  assert.equal((await ask()).statusCode, 503);
  d.ai = { json: async () => { throw new Error('out of credit'); } };
  assert.match((await ask()).body.error, /out of credit/);
});

test('groups taking land: the causes view shows a group\'s strength against its town', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wl');
  assert.equal((await r.call('POST', '/link', { world: 'wl', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  const add = await r.call('POST', '/causes/add', { world: 'wl', body: { id: 'free', want: 'rebel', against: 'Crown', min_members: 2, draws: { roles: ['merchant', 'adventurer', 'mercenary', 'smith', 'farmer'], traits: { greed: 0.5, ambition: 0.5 } } } });
  assert.equal(add.statusCode, 200, JSON.stringify(add.body));
  let groups = [];
  for (let week = 0; week < 10 && !groups.length; week++) {
    for (const town of ['kingsreach', 'ironford', 'millbrook', 'southport', 'stonegate', 'fenwick']) await r.call('POST', '/causes/spark', { world: 'wl', body: { cause: 'free', place: town, heat: 16 } }).catch(() => null);
    await r.call('POST', '/advance', { world: 'wl', body: { days: 7 } });
    groups = (await r.call('GET', '/causes', { world: 'wl' })).body.groups;
  }
  assert.ok(groups.length, 'a rebel group forms');
  const g = groups[0];
  assert.ok(g.state !== 'active' || (g.land && g.land.men > 0 && g.land.defence > 0), JSON.stringify(g));
});

test('magic: the GM reads auras and rolls a misfire; players are kept out', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wg');
  assert.equal((await r.call('POST', '/link', { world: 'wg', body: { world: 'continent', seed: 7 } })).statusCode, 200);
  assert.equal((await r.call('GET', '/magic', { world: 'wg', role: 'player' })).statusCode, 403);
  const v = (await r.call('GET', '/magic', { world: 'wg' })).body;
  assert.ok(v.auras.length >= 1 && v.auras[0].place_name, JSON.stringify(v).slice(0, 300));
  const at = (await r.call('GET', '/magic', { world: 'wg', query: { place: v.auras[0].place_name } })).body;
  assert.ok(at.level >= 1 && at.d20 >= 0, JSON.stringify(at));
  const m = await r.call('POST', '/misfire', { world: 'wg', body: { place: v.auras[0].place_name, who: 'Lyra' } });
  assert.equal(m.statusCode, 200, JSON.stringify(m.body));
  assert.equal(typeof m.body.misfired, 'boolean');
});

test('fronts: the GM reads the top threats and advances one', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wfr');
  assert.equal((await r.call('POST', '/link', { world: 'wfr', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  await r.call('POST', '/plots/add', { world: 'wfr', body: { leader: 'Reeve', goal: { kind: 'kill', target: 'King' }, days: 60 } });
  assert.equal((await r.call('GET', '/fronts', { world: 'wfr', role: 'player' })).statusCode, 403);
  const v = (await r.call('GET', '/fronts', { world: 'wfr' })).body;
  const f = v.fronts.find((x) => x.kind === 'plot');
  assert.ok(f && f.portents.length && f.stakes, JSON.stringify(v));
  const a = await r.call('POST', '/front', { world: 'wfr', body: { id: f.id } });
  assert.equal(a.statusCode, 200, JSON.stringify(a.body));
  assert.ok(d.notes.some((n) => /Auto-Life front:/.test(n.data.text)));
});

test('locks: the GM locks a person and a town by name, and lifts one', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wlk');
  assert.equal((await r.call('POST', '/link', { world: 'wlk', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  assert.equal((await r.call('POST', '/lock', { world: 'wlk', role: 'player', body: { who: 'Reeve' } })).statusCode, 403, 'players never lock');
  const a = await r.call('POST', '/lock', { world: 'wlk', body: { who: 'Reeve', text: 'the finale needs him' } });
  assert.equal(a.statusCode, 200, JSON.stringify(a.body));
  assert.ok(a.body.locks.some((l) => l.who && l.gm && l.text === 'the finale needs him'), JSON.stringify(a.body));
  const b = await r.call('POST', '/lock', { world: 'wlk', body: { place: 'Millbrook', mode: 'players_only' } });
  assert.equal(b.statusCode, 200, JSON.stringify(b.body));
  assert.equal(b.body.locks.filter((l) => l.gm).length, 2);
  const no = await r.call('POST', '/lock', { world: 'wlk', body: { who: 'Nobody Atall' } });
  assert.equal(no.statusCode, 400);
  assert.match(no.body.error, /nothing was locked/, 'a name no one has says plainly that nothing happened');
  const u = await r.call('POST', '/unlock', { world: 'wlk', body: { who: 'Reeve' } });
  assert.equal(u.statusCode, 200, JSON.stringify(u.body));
  assert.deepEqual((await r.call('GET', '/locks', { world: 'wlk' })).body.locks.filter((l) => l.gm).map((l) => l.name), ['Millbrook']);
});

test('people the GM plays: taken by name, their deeds answered, handed back; players are kept out', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wpl');
  assert.equal((await r.call('POST', '/link', { world: 'wpl', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  for (const [m, p] of [['GET', '/played'], ['POST', '/play'], ['POST', '/deed'], ['POST', '/answer'], ['POST', '/chance']]) assert.equal((await r.call(m, p, { world: 'wpl', role: 'player', body: { who: 'Reeve' } })).statusCode, 403, `${p} is the GM's`);
  const a = await r.call('POST', '/play', { world: 'wpl', body: { who: 'Reeve', note: 'the villain' } });
  assert.equal(a.statusCode, 200, JSON.stringify(a.body));
  assert.equal(a.body.played.length, 1);
  const dd = await r.call('POST', '/deed', { world: 'wpl', body: { who: 'Reeve', what: 'The Reeve burns the granary', kind: 'harm', size: 'huge', place: 'Millbrook' } });
  assert.equal(dd.statusCode, 200, JSON.stringify(dd.body));
  assert.ok(dd.body.answers.length, 'the world answers');
  assert.equal((await r.call('POST', '/play', { world: 'wpl', body: { who: 'Nobody Atall' } })).statusCode, 400);
  assert.notEqual((await r.call('POST', '/answer', { world: 'wpl', body: { id: 'x|y', yes: true } })).statusCode, 200, 'no such call');
  const c = await r.call('POST', '/chance', { world: 'wpl', body: { place: 'Millbrook', tone: 'good' } });
  assert.equal(c.statusCode, 200, JSON.stringify(c.body));
  assert.ok(c.body.tone === 'good' && c.body.text.length > 20, c.body.text);
  assert.equal((await r.call('POST', '/release', { world: 'wpl', body: { who: 'Reeve' } })).body.played.length, 0);
  const t = mod.mcpTools.find((x) => x.name === 'auto_life_played');
  assert.match(t.call({ op: 'answer', id: 'a|b', yes: false }).path, /answer$/);
  assert.match(t.call({ op: 'chance', place: 'Millbrook' }).path, /chance$/);
});

test('dooms: with hold on, a plot waits at the brink until the GM lets it go', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wdm');
  assert.equal((await r.call('POST', '/link', { world: 'wdm', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  assert.equal((await r.call('GET', '/dooms', { world: 'wdm', role: 'player' })).statusCode, 403);
  assert.equal((await r.call('POST', '/dooms', { world: 'wdm', body: { hold: true } })).body.hold, true);
  await r.call('POST', '/plots/add', { world: 'wdm', body: { leader: 'Reeve', goal: { kind: 'kill', target: 'King' }, days: 8 } });
  setClock(d, 'wdm', 15 * 1440);
  await sync(d, 'wdm');
  const v = (await r.call('GET', '/dooms', { world: 'wdm' })).body;
  assert.equal(v.waiting.length, 1, JSON.stringify(v));
  const a = await r.call('POST', '/doom', { world: 'wdm', body: { id: v.waiting[0].id, go: false } });
  assert.equal(a.statusCode, 200, JSON.stringify(a.body));
  assert.ok(d.notes.some((n) => /Auto-Life: held back/.test(n.data.text)));
  const p = (await r.call('GET', '/prep', { world: 'wdm' })).body;
  assert.ok(p.sheet.dooms && Array.isArray(p.sheet.dooms.waiting), 'the prep sheet carries what waits');
  assert.ok(Array.isArray(p.sheet.locks?.locks), 'and what is locked');
});

test('rewind: the GM takes the world back to a session mark, and the days are lived again', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wrw');
  assert.equal((await r.call('POST', '/link', { world: 'wrw', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  const at = (w) => d.db.prepare('SELECT synced_minutes FROM auto_life_worlds WHERE world_id = ?').get(w).synced_minutes;
  const base = at('wrw');
  assert.equal((await r.call('POST', '/session', { world: 'wrw', body: { note: 'one' } })).statusCode, 200);
  const day0 = (await r.call('GET', '/snapshots', { world: 'wrw' })).body.day;
  setClock(d, 'wrw', base + 10 * 1440);
  await sync(d, 'wrw');
  assert.equal(at('wrw'), base + 10 * 1440);
  assert.equal((await r.call('GET', '/snapshots', { world: 'wrw', role: 'player' })).statusCode, 403);
  const ids = (await r.call('GET', '/news', { world: 'wrw', query: { limit: '500' } })).body.events.map((e) => e.id);
  const late = Math.max(...ids);
  d.db.prepare("INSERT INTO auto_life_news_marks (world_id, event_id, state, at) VALUES ('wrw', ?, 'shown', ''), ('wrw', -1, 'shown', '')").run(late);
  const made = await r.call('POST', '/director/act', { world: 'wrw', body: { kind: 'money', args: { agent: 'king', coins: 5 } } });
  d.db.prepare("INSERT INTO auto_life_moves (id, world_id, day, op, body, size, state, at) VALUES (901, 'wrw', ?, 'act', '{}', 'small', 'done', ''), (902, 'wrw', ?, 'act', '{}', 'big', 'waiting', '')").run(day0, day0 + 3);
  d.db.prepare('INSERT INTO auto_life_move_log (move_id, log_id) VALUES (901, ?)').run(made.body.log_id);
  const back = await r.call('POST', '/rewind', { world: 'wrw', body: { day: day0 } });
  assert.equal(back.statusCode, 200, JSON.stringify(back.body));
  assert.equal(back.body.back_days, 10);
  assert.equal(at('wrw'), base, 'the catch-up will live the ten days again');
  assert.deepEqual(d.db.prepare("SELECT event_id FROM auto_life_news_marks WHERE world_id = 'wrw'").all().map((x) => x.event_id), [-1], 'a mark whose event never happened goes: its number will be something else');
  assert.deepEqual(d.db.prepare("SELECT state FROM auto_life_moves WHERE world_id = 'wrw' ORDER BY id").all().map((x) => x.state), ['rewound', 'rewound'], 'moves after the mark are marked, and can no longer be undone');
  assert.ok(d.notes.some((n) => /went back 10 days/.test(n.data.text)));
  await sync(d, 'wrw');
  assert.equal((await r.call('GET', '/snapshots', { world: 'wrw' })).body.day, day0 + 10, 'and it does');
  assert.equal((await r.call('POST', '/rewind', { world: 'wrw', body: { day: 'soon' } })).statusCode, 400);
});

test('rumours: the GM sees what is true, players only hear the talk', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wru');
  assert.equal((await r.call('POST', '/link', { world: 'wru', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  const gm = await r.call('GET', '/rumours', { world: 'wru', query: { place: 'millbrook' } });
  assert.equal(gm.statusCode, 200, JSON.stringify(gm.body));
  assert.ok(gm.body.lines.length === 6 && gm.body.lines.every((l) => l.truth && l.note), JSON.stringify(gm.body));
  const pl = await r.call('GET', '/rumours', { world: 'wru', role: 'player', query: { place: 'millbrook' } });
  assert.ok(pl.statusCode === 403 || pl.statusCode === 409, 'players only hear the party\'s town');
});

test('meanwhile: a few lines of what reached the party since the last session', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wmw');
  assert.equal((await r.call('POST', '/link', { world: 'wmw', body: { world: 'vale', seed: 3 } })).statusCode, 200);
  await r.call('POST', '/session', { world: 'wmw', body: {} });
  const base = d.db.prepare('SELECT synced_minutes FROM auto_life_worlds WHERE world_id = ?').get('wmw').synced_minutes;
  setClock(d, 'wmw', base + 30 * 1440);
  await sync(d, 'wmw');
  const gm = (await r.call('GET', '/meanwhile', { world: 'wmw', query: { place: 'millbrook' } })).body;
  assert.ok(gm.lines.length >= 1 && gm.lines.length <= 7 && gm.text.startsWith('Meanwhile...'), JSON.stringify(gm));
  const pl = (await r.call('GET', '/meanwhile', { world: 'wmw', role: 'player' })).body;
  assert.ok(pl.lines.length <= gm.lines.length);
});

test('architect: a front move must name a real front, and never a war', async () => {
  const { cleanMoves } = await import('../architect.mjs');
  const known = new Set(['plot:p1', 'war:a:b', 'e5']);
  const out = cleanMoves([
    { op: 'front', id: 'plot:p1', why: 'the plot presses', because: ['plot:p1'] },
    { op: 'front', id: 'plot:nope', why: 'made up', because: ['e5'] },
    { op: 'front', id: 'war:a:b', why: 'more war', because: ['war:a:b'] },
  ], 5, known);
  assert.equal(out.length, 1);
  assert.equal(out[0].op, 'front');
  assert.equal(out[0].size, 'big', 'a portent waits for the GM in half mode');
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'waf');
  await r.call('POST', '/link', { world: 'waf', body: { world: 'vale', seed: 3 } });
  await r.call('POST', '/plots/add', { world: 'waf', body: { leader: 'Reeve', goal: { kind: 'kill', target: 'King' }, days: 60 } });
  const f = (await r.call('GET', '/fronts', { world: 'waf' })).body.fronts.find((x) => x.kind === 'plot');
  d.db.prepare("INSERT INTO auto_life_moves (world_id, day, op, body, why, size, state, at) VALUES ('waf', 0, 'front', ?, 'x', 'big', 'waiting', '')").run(JSON.stringify({ id: f.id, why: 'x', secret: true }));
  const id = d.db.prepare("SELECT id FROM auto_life_moves WHERE world_id = 'waf'").get().id;
  const dry = (await r.call('POST', `/architect/moves/${id}/preview`, { world: 'waf' })).body;
  assert.ok(dry.ok && /plot moves a step nearer/.test(dry.note), JSON.stringify(dry));
  const ok = (await r.call('POST', `/architect/moves/${id}/approve`, { world: 'waf' })).body;
  assert.equal(ok.state, 'done', JSON.stringify(ok));
});

test('prep: one sheet with since, fronts, clocks, hooks, standing and the town talk', async () => {
  const d = deps();
  const r = mod.worldRoutes(d);
  ruleOnFor(d, 'wpp');
  await r.call('POST', '/link', { world: 'wpp', body: { world: 'vale', seed: 3 } });
  await r.call('POST', '/plots/add', { world: 'wpp', body: { leader: 'Reeve', goal: { kind: 'kill', target: 'King' }, days: 60 } });
  assert.equal((await r.call('GET', '/prep', { world: 'wpp', role: 'player' })).statusCode, 403);
  const v = (await r.call('GET', '/prep', { world: 'wpp', query: { place: 'millbrook' } })).body;
  for (const k of ['since', 'fronts', 'clocks', 'hooks', 'standing', 'rumours', 'meanwhile']) assert.ok(v.sheet[k], `${k}: ${Object.keys(v.sheet)}`);
  assert.ok(v.sheet.fronts.fronts.some((f) => f.kind === 'plot'));
  assert.equal(v.sheet.rumours.lines.length, 6);
});

test('architect: misspelt ids are mended, and a move already waiting is not queued again', async () => {
  const { fixIds, sameMove } = await import('../architect.mjs');
  const ids = new Map([['alel_rosell', 'Alel Rosell'], ['alan_rosell', 'Alan Rosell'], ['alen_rosell', 'Alen Rosell'], ['corila', 'Corila']]);
  const ms = fixIds([
    { op: 'goal', body: { agent: 'aleel_rosell', kind: 'go', target: 'Corila' } },
    { op: 'act', body: { kind: 'thought', args: { of: 'alxn_rosell', about: 'zzz', value: 5 } } },
  ], ids);
  assert.equal(ms[0].body.agent, 'alel_rosell', 'one letter off');
  assert.equal(ms[0].body.target, 'corila', 'a name becomes its id');
  assert.equal(ms[1].body.args.of, 'alxn_rosell', 'two ids just as close: left for the world to refuse');
  assert.equal(ms[1].body.args.about, 'zzz');
  assert.equal(fixIds([{ op: 'goal', body: { agent: 'alel_rosell', kind: 'go', target: 'Caeluey Caves' } }], new Map([...ids, ['caelaey_caves', 'Caelaey Caves']]))[0].body.target, 'caelaey_caves', 'a misspelt place name');
  assert.ok(sameMove({ op: 'front', body: JSON.stringify({ id: 'rising:g', why: 'a', secret: true }) }, { op: 'front', body: { id: 'rising:g', why: 'b', secret: false } }));
  assert.ok(!sameMove({ op: 'front', body: { id: 'rising:g' } }, { op: 'front', body: { id: 'plot:p' } }));
});
