// Streams a PCM file to /live in real time and reports latency per utterance.
// Usage: node test/live-stream.js [pcm file]   (server must be running)
import { readFileSync } from 'node:fs';
import WebSocket from 'ws';

const BASE = process.env.API_URL || 'http://localhost:4000';
const pcm = readFileSync(process.argv[2] || new URL('../../fixtures/audio/stream_test.pcm', import.meta.url));
const post = async (user, path, body) => (await fetch(BASE + path, {
  method: 'POST', headers: { 'x-user-id': user, 'content-type': 'application/json' }, body: JSON.stringify(body || {}),
})).json();

const enc = await post('u_assistant', '/encounters', { patient_id: null, consent: { patient: true, doctor: true, relative: null } });
const ws = new WebSocket(`${BASE.replace('http', 'ws')}/live?encounter=${enc.id}&user=u_assistant`);
const t0 = Date.now();
const at = () => `${((Date.now() - t0) / 1000).toFixed(1)}s`;
const cutAt = new Map();

ws.on('message', (raw) => {
  const m = JSON.parse(raw.toString());
  if (m.type === 'segment') cutAt.set(m.id, Date.now());
  if (m.type === 'segment') console.log(`${at()} segment ${m.id} cut (${m.seconds}s of audio)`);
  if (m.type === 'turns') {
    console.log(`${at()} turns for segment ${m.segment} (${((Date.now() - cutAt.get(m.segment)) / 1000).toFixed(1)}s after the pause):`);
    for (const t of m.turns) console.log(`      ${t.speaker_role}: ${t.translation_en}`);
  }
  if (m.type === 'draft') console.log(`${at()} live draft: ${m.items.map((i) => `${i.field}=${i.text}`).join(' | ')}`);
  if (m.type === 'error' || m.type === 'segment_failed') console.log(at(), JSON.stringify(m));
  if (m.type === 'stopped') { console.log(`${at()} stopped`); ws.close(); }
});

ws.on('open', async () => {
  const frame = 3200; // 100 ms
  for (let i = 0; i < pcm.length; i += frame) {
    ws.send(pcm.subarray(i, i + frame));
    await new Promise((r) => setTimeout(r, 100));
  }
  const silence = Buffer.alloc(3200);
  for (let i = 0; i < 60; i++) { ws.send(silence); await new Promise((r) => setTimeout(r, 100)); }
  console.log(`${at()} audio finished, sending stop`);
  ws.send(JSON.stringify({ type: 'stop' }));
});
ws.on('close', async () => {
  const t = Date.now();
  const done = await post('u_assistant', `/encounters/${enc.id}/intake/finish?wait=1`);
  console.log(`finish (agent: draft + verify) took ${((Date.now() - t) / 1000).toFixed(1)}s`);
  for (const i of done.items || []) {
    console.log(`  ${i.field}: ${i.text}${i.flagged ? ' [FLAG]' : ''}${i.details?.verifier_note ? ` (${i.details.verifier_note})` : ''}`);
  }
});
