// The Alexandria code mod against a real sidecar (Godot), with Alexandria's parts it uses stood in: its SQLite tables
// (mods, clock_worlds), its event hub and Express's Router. Run by test.sh (needs GODOT and LIFE_RUN_DIR, a copy of
// the repo with the engine fetched). node --test alexandria/test/*.test.mjs
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { readFileSync, mkdtempSync } from 'node:fs';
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
    call(method, p, { body = {}, query = {}, role = 'gm', accountId = 'acc1', world = 'w1' } = {}) {
      return new Promise((resolve, reject) => {
        const res = {
          locals: { w: { viewer: { role, accountId }, world: { id: world } } }, statusCode: 200, headersSent: false,
          status(c) { this.statusCode = c; return this; },
          json(o) { this.body = o; this.headersSent = true; resolve(this); },
        };
        const req = { body, query };
        const layers = stack.filter((l) => !l.m || (l.m === method && l.p === p));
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
           CREATE TABLE clock_worlds (world_id TEXT PRIMARY KEY, minutes INTEGER NOT NULL DEFAULT 0);`);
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
  assert.deepEqual(names, ['auto_life_news', 'auto_life_digest', 'auto_life_status', 'auto_life_arcs', 'auto_life_push']);
  assert.equal(mod.mcpTools[0].call({ limit: 5 }).path, 'codemods/auto-life/news?limit=5&since_day=0');
  assert.ok(mod.mcpTools.find((t) => t.name === 'auto_life_push').write);
});
