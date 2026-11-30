// End-to-end acceptance test against a running server (npm start first).
import { test } from 'node:test';
import assert from 'node:assert/strict';

const BASE = process.env.API_URL || 'http://localhost:4000';

async function call(user, method, path, body) {
  const res = await fetch(BASE + path, {
    method,
    headers: { 'x-user-id': user, 'content-type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  return { status: res.status, body: await res.json() };
}
const ok = async (...args) => {
  const r = await call(...args);
  assert.ok(r.status < 300, `${args[1]} ${args[2]} -> ${r.status} ${JSON.stringify(r.body)}`);
  return r.body;
};
const field = (items, f, phase) => items.filter((i) => i.field === f && (!phase || i.phase === phase));

test('two-stage visit: intake -> consult -> sign -> queues, idempotent retry', { timeout: 300_000 }, async () => {
  // Stage 1: new patient at the front desk.
  const enc = await ok('u_assistant', 'POST', '/encounters', {
    patient_id: null, language: 'ta-IN', consent: { patient: true, relative: true, doctor: true },
  });
  assert.equal(enc.status, 'intake');
  assert.equal((await call('u_doctor', 'POST', `/encounters/${enc.id}/demo-script`)).status, 403, 'doctor cannot record intake');
  await ok('u_assistant', 'POST', `/encounters/${enc.id}/demo-script`);
  const intake = await ok('u_assistant', 'POST', `/encounters/${enc.id}/intake/finish?wait=1`);
  assert.equal(intake.status, 'intake_review');
  const ii = intake.items;
  for (const i of ii) assert.ok(i.source_turn_id, `intake item without source: ${i.text}`);
  assert.match(field(ii, 'name')[0]?.text || '', /lakshmi sundaram/i);
  assert.equal(field(ii, 'age')[0]?.details.years, 68);
  const allergies = field(ii, 'allergy');
  assert.ok(allergies.some((a) => a.subject === 'relative' && /penicillin/i.test(JSON.stringify(a)) && a.flagged), 'relative allergy flagged');
  assert.ok(!allergies.some((a) => a.subject === 'patient' && a.details.allergy_status === 'present'), 'no allergy on patient');
  assert.ok(allergies.some((a) => a.subject === 'patient' && a.details.allergy_status === 'unknown'), 'patient allergy unknown');
  assert.ok(field(ii, 'current_medication').some((m) => /amlodipine/i.test(JSON.stringify(m))));
  assert.ok(field(ii, 'reason').length === 1);
  assert.match(JSON.stringify(field(ii, 'vitals')[0]?.details || {}), /130\/85/);

  const saved = await ok('u_assistant', 'POST', `/encounters/${enc.id}/intake/save`);
  assert.equal(saved.status, 'waiting');
  assert.match(saved.patient.name, /lakshmi sundaram/i);
  assert.equal(saved.patient.age, 68);

  const waiting = await ok('u_doctor', 'GET', '/encounters?status=waiting');
  const w = waiting.find((x) => x.id === enc.id);
  assert.ok(w && w.reason && w.allergy_summary.length >= 2, 'doctor queue shows reason and allergies');

  // Stage 2: consultation.
  assert.equal((await call('u_assistant', 'POST', `/encounters/${enc.id}/consult/start`)).status, 403);
  await ok('u_doctor', 'POST', `/encounters/${enc.id}/consult/start`);
  await ok('u_doctor', 'POST', `/encounters/${enc.id}/demo-script`);
  const draft = await ok('u_doctor', 'POST', `/encounters/${enc.id}/consult/finish?wait=1`);
  assert.equal(draft.status, 'review');
  const ci = draft.items.filter((i) => i.phase === 'consult');
  for (const i of ci) assert.ok(i.source_turn_id, `consult item without source: ${i.text}`);
  assert.ok(field(ci, 'chief_complaint').length >= 1);
  assert.equal(field(ci, 'treatment_given').length, 1, 'one completed treatment (dressing)');
  assert.equal(field(ci, 'treatment_given')[0].details.fee_code, 'DRESS');
  assert.ok(field(ci, 'medication').some((m) => /ferrous/i.test(JSON.stringify(m))));
  const tests = field(ci, 'test');
  assert.equal(tests.length, 1, `only the blood count is ordered, got ${tests.map((t) => t.text)}`);
  assert.match(tests[0].text, /blood count|cbc/i);
  assert.ok(field(ci, 'concern').some((c) => /sugar|diabet/i.test(c.text)), 'diabetes worry captured as concern');
  const fu = field(ci, 'follow_up');
  assert.equal(fu.length, 1);
  assert.equal(fu[0].details.proposed_date, '2026-12-15');

  // Flagged intake allergies still need the doctor's decision.
  assert.equal((await call('u_doctor', 'POST', `/encounters/${enc.id}/approve`)).status, 409);
  const before = await ok('u_staff', 'GET', '/queue');
  assert.ok(!before.followups.some((f) => f.encounter_id === enc.id));
  for (const i of draft.items.filter((x) => x.flagged)) {
    await ok('u_doctor', 'PATCH', `/items/${i.id}`, { review_status: 'accepted' });
  }

  const signed = await ok('u_doctor', 'POST', `/encounters/${enc.id}/approve`, { simulate_billing_failure: true });
  assert.equal(signed.status, 'signed');
  const billing = signed.actions.find((a) => a.kind === 'billing');
  assert.equal(billing.status, 'failed');
  await ok('u_doctor', 'POST', `/encounters/${enc.id}/approve`);
  await ok('u_staff', 'POST', `/actions/${encodeURIComponent(billing.id)}/retry`);
  await ok('u_staff', 'POST', `/actions/${encodeURIComponent(billing.id)}/retry`);

  const after = await ok('u_doctor', 'GET', `/encounters/${enc.id}`);
  assert.equal(after.notes.length, 1, 'exactly one signed note');
  assert.ok(after.actions.every((a) => a.status === 'done'));
  assert.equal((await call('u_staff', 'GET', `/encounters/${enc.id}`)).status, 403);

  const queue = await ok('u_staff', 'GET', '/queue');
  const tasks = queue.followups.filter((f) => f.encounter_id === enc.id);
  const invs = queue.invoices.filter((i) => i.encounter_id === enc.id);
  assert.equal(tasks.length, 1, 'exactly one follow-up task');
  assert.equal(tasks[0].proposed_date, '2026-12-15');
  assert.equal(invs.length, 1, 'exactly one invoice');
  assert.equal(invs[0].lines.length, 1, 'one dressing charge, nothing for the test or medicine');
  assert.equal(invs[0].lines[0].fee_code, 'DRESS');

  const taken = await call('u_staff', 'POST', `/followups/${tasks[0].id}/book`, { slot: '2026-12-15T10:00:00+05:30' });
  assert.equal(taken.status, 409);
  const booked = await ok('u_staff', 'POST', `/followups/${tasks[0].id}/book`, { slot: taken.body.alternatives[0] });
  assert.equal(booked.status, 'booked');
  assert.equal((await call('u_staff', 'POST', `/invoices/${invs[0].id}/issue`)).status, 409);
  await ok('u_staff', 'PATCH', `/invoice-lines/${invs[0].lines[0].id}`, { confirmed: true });
  assert.equal((await ok('u_staff', 'POST', `/invoices/${invs[0].id}/issue`)).status, 'unpaid');
});

test('existing patient keeps their record; chunk upload is role-checked', { timeout: 60_000 }, async () => {
  const enc = await ok('u_assistant', 'POST', '/encounters', {
    patient_id: 'p_arjun', consent: { patient: true, doctor: true, relative: null },
  });
  assert.equal(enc.patient.name, 'Arjun Kumar');
  const fd = new FormData();
  fd.append('audio', new Blob([new Uint8Array(10)], { type: 'audio/wav' }), 'c.wav');
  fd.append('chunk', '0');
  const res = await fetch(`${BASE}/encounters/${enc.id}/chunks`, { method: 'POST', headers: { 'x-user-id': 'u_doctor' }, body: fd });
  assert.equal(res.status, 403, 'doctor cannot upload intake audio');
});
