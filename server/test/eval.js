// Clinical-fidelity eval: runs the five scripted visits against the answer key.
// Usage: node test/eval.js   (server must be running; API_URL to override)
import { readFile } from 'node:fs/promises';

const BASE = process.env.API_URL || 'http://localhost:4000';
const visits = JSON.parse(await readFile(new URL('../../fixtures/visits.json', import.meta.url), 'utf8'));

async function call(method, path, body, user = 'u_assistant') {
  const res = await fetch(BASE + path, {
    method,
    headers: { 'x-user-id': user, 'content-type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = await res.json();
  if (res.status >= 300) throw new Error(`${method} ${path} -> ${res.status} ${json.error}`);
  return json;
}

function matches(item, rule) {
  if (rule.field && item.field !== rule.field) return false;
  if (rule.subject && item.subject !== rule.subject) return false;
  if (rule.status && item.details?.allergy_status !== rule.status) return false;
  if (rule.fee_code && item.details?.fee_code !== rule.fee_code) return false;
  if (rule.proposed_date && item.details?.proposed_date !== rule.proposed_date) return false;
  if (rule.has_date !== undefined && Boolean(item.details?.proposed_date) !== rule.has_date) return false;
  if (rule.flagged !== undefined && item.flagged !== rule.flagged) return false;
  if (rule.text) {
    const hay = `${item.text} ${item.details?.allergen || ''}`.toLowerCase();
    if (!new RegExp(rule.text, 'i').test(hay)) return false;
  }
  return true;
}

const health = await (await fetch(`${BASE}/health`)).json();
console.log(`Engine: ${health.llm ? 'Claude' : 'rules (demo mode)'}\n`);
let passed = 0;
const as = { attendant: 'u_assistant', doctor: 'u_doctor' };
for (const v of visits) {
  const enc = await call('POST', '/encounters', {
    patient_id: 'p_arjun', visit_date: v.visit_date, language: 'ta-IN',
    consent: { patient: true, relative: true, doctor: true },
  }, as.attendant);
  const add = async (who, phase) => {
    for (const [speaker_role, original_lang, original_text, translation_en] of v[phase]) {
      await call('POST', `/encounters/${enc.id}/turns/text`, { speaker_role, original_lang, original_text, translation_en }, who);
    }
  };
  await add(as.attendant, 'intake');
  await call('POST', `/encounters/${enc.id}/intake/finish?wait=1`, null, as.attendant);
  await call('POST', `/encounters/${enc.id}/intake/save`, null, as.attendant);
  await call('POST', `/encounters/${enc.id}/consult/start`, null, as.doctor);
  await add(as.doctor, 'consult');
  const { items } = await call('POST', `/encounters/${enc.id}/consult/finish?wait=1`, null, as.doctor);
  const failures = [];
  for (const rule of v.expect.must) if (!items.some((i) => matches(i, rule))) failures.push(`missing ${JSON.stringify(rule)}`);
  for (const rule of v.expect.must_not) {
    const bad = items.find((i) => matches(i, rule));
    if (bad) failures.push(`unexpected ${bad.field}/${bad.subject}: "${bad.text}"`);
  }
  for (const [f, n] of Object.entries(v.expect.counts || {})) {
    const got = items.filter((i) => i.field === f).length;
    if (got !== n) failures.push(`${f}: expected ${n}, got ${got}`);
  }
  if (items.some((i) => !i.source_turn_id)) failures.push('item without a source turn');
  console.log(`${failures.length ? 'FAIL' : 'PASS'}  ${v.name}`);
  for (const f of failures) console.log(`      - ${f}`);
  if (!failures.length) passed++;
}
console.log(`\n${passed}/${visits.length} visits match the answer key`);
process.exitCode = passed === visits.length ? 0 : 1;
