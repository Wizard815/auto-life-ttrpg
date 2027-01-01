#!/usr/bin/env node
// A model judge for the feel sliders (research report "Auto Life for the Game Master", item 18): two runs of the
// continent (A: as is; B: with the sliders in VALUES) are told as chronicles, and a model is asked which reads more
// like a living world a Game Master could run a campaign in. It is asked twice with the order swapped, because judges
// favour whichever comes first; only an answer that holds both ways counts. Not a test: a second opinion per release.
//   MODEL_BASE_URL=https://openrouter.ai/api/v1 MODEL_NAME=<model> MODEL_API_KEY=<key> \
//   VALUES='{"war":2}' DAYS=60 SEED=7 node tools/judge.mjs
import { execFileSync } from 'node:child_process';

const env = process.env;
const godot = env.GODOT || 'godot';
const base = (env.MODEL_BASE_URL || 'https://openrouter.ai/api/v1').replace(/\/$/, '');
const model = env.MODEL_NAME;
if (!model) { console.error('set MODEL_NAME (and MODEL_BASE_URL, MODEL_API_KEY)'); process.exit(2); }

function chronicle(values) {
  const out = execFileSync(godot, ['--headless', '--path', '.', '-s', 'tools/chronicle.gd'], {
    env: { ...env, VALUES: JSON.stringify(values), DAYS: env.DAYS || '60', SEED: env.SEED || '7' }, encoding: 'utf8', maxBuffer: 1 << 24, stdio: ['ignore', 'pipe', 'ignore'],
  });
  return out.split('\n').filter((l) => l.startsWith('CHRONICLE ')).map((l) => JSON.parse(l.slice(10))).map((e) => `${e.date}: ${e.text}`).join('\n');
}

async function ask(first, second) {
  const prompt = `Two chronicles of the same fantasy world over the same days, made by a simulation with different settings.\n\nCHRONICLE 1:\n${first}\n\nCHRONICLE 2:\n${second}\n\nWhich one reads more like a living world a Game Master could run a campaign in: things that follow from each other, variety, stakes for the people in it, and no runaway (one side winning everything, everyone dying, nothing happening)? Answer with JSON only: {"better": 1 or 2, "why": "one sentence"}`;
  const r = await fetch(`${base}/chat/completions`, {
    method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${env.MODEL_API_KEY || 'none'}` },
    body: JSON.stringify({ model, messages: [{ role: 'user', content: prompt }], temperature: 0, max_tokens: 4000 }),
  });
  const j = await r.json();
  if (j.error) return { better: 0, why: `model error: ${j.error.message ?? JSON.stringify(j.error)}`.slice(0, 200) };
  // Some models put the answer after their reasoning, or only in the reasoning field.
  const msg = j.choices?.[0]?.message ?? {};
  const text = String(msg.content || msg.reasoning || '');
  const m = [...text.matchAll(/\{[^{}]*"better"[^{}]*\}/g)].pop();
  try { return JSON.parse(m?.[0] ?? '{}'); } catch { return { better: 0, why: text.slice(0, 200) }; }
}

const values = JSON.parse(env.VALUES || '{}');
const a = chronicle({});
const b = chronicle(values);
const one = await ask(a, b);   // A first
const two = await ask(b, a);   // B first
const pickOne = one.better === 1 ? 'A' : one.better === 2 ? 'B' : '?';
const pickTwo = two.better === 1 ? 'B' : two.better === 2 ? 'A' : '?';
const verdict = pickOne === pickTwo && pickOne !== '?' ? pickOne : 'no clear answer (the order changed it)';
console.log(JSON.stringify({ values, model, a_lines: a.split('\n').length, b_lines: b.split('\n').length, first: { pick: pickOne, why: one.why }, swapped: { pick: pickTwo, why: two.why }, verdict }, null, 2));
