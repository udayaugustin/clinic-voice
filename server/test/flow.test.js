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
  const json = await res.json();
  return { status: res.status, body: json };
}
const ok = async (...args) => {
  const r = await call(...args);
  assert.ok(r.status < 300, `${args[1]} ${args[2]} -> ${r.status} ${JSON.stringify(r.body)}`);
  return r.body;
};

test('PRD demo visit: draft, sign, queues, idempotent retry', { timeout: 180_000 }, async () => {
  const [patient] = await ok('u_assistant', 'GET', '/patients?q=Lakshmi%20Sundaram');
  const enc = await ok('u_assistant', 'POST', '/encounters', {
    patient_id: patient.id, language: 'ta-IN', consent: { patient: true, relative: true, doctor: true },
  });
  await ok('u_assistant', 'POST', `/encounters/${enc.id}/demo-script`);

  // Role checks are enforced on the server.
  assert.equal((await call('u_staff', 'POST', `/encounters/${enc.id}/finish`)).status, 403);

  const draft = await ok('u_assistant', 'POST', `/encounters/${enc.id}/finish`);
  const items = draft.items;
  const by = (cat) => items.filter((i) => i.category === cat);

  for (const i of items) assert.ok(i.source_turn_id, `item without source: ${i.text}`);

  const allergies = by('allergy');
  const rel = allergies.find((a) => a.subject === 'relative');
  assert.ok(rel, 'relative penicillin allergy attributed to relative');
  assert.match(JSON.stringify(rel).toLowerCase(), /penicillin/);
  assert.ok(rel.flagged);
  const pat = allergies.filter((a) => a.subject === 'patient');
  assert.ok(pat.every((a) => a.details.allergy_status !== 'present'), 'no penicillin allergy on the patient');
  assert.ok(pat.some((a) => a.details.allergy_status === 'unknown'), 'patient allergy status unknown');

  assert.equal(by('treatment_given').length, 1, 'one completed treatment (dressing)');
  assert.ok(by('test').some((t) => /blood count|cbc/i.test(t.text)), 'blood count requested');
  const fu = by('follow_up');
  assert.equal(fu.length, 1);
  assert.equal(fu[0].details.proposed_date, '2026-12-15');

  // Signing is blocked while flagged items are pending.
  assert.equal((await call('u_doctor', 'POST', `/encounters/${enc.id}/approve`)).status, 409);

  // Stop before signing: nothing in the queues for this visit.
  const before = await ok('u_staff', 'GET', '/queue');
  assert.ok(!before.followups.some((f) => f.encounter_id === enc.id));
  assert.ok(!before.invoices.some((i) => i.encounter_id === enc.id));

  for (const i of items.filter((x) => x.flagged)) {
    await ok('u_doctor', 'PATCH', `/items/${i.id}`, { review_status: 'accepted' });
  }

  const signed = await ok('u_doctor', 'POST', `/encounters/${enc.id}/approve`, { simulate_billing_failure: true });
  assert.equal(signed.status, 'signed');
  const billing = signed.actions.find((a) => a.kind === 'billing');
  assert.equal(billing.status, 'failed');

  // Sign again, then retry billing.
  await ok('u_doctor', 'POST', `/encounters/${enc.id}/approve`);
  await ok('u_staff', 'POST', `/actions/${encodeURIComponent(billing.id)}/retry`);
  await ok('u_staff', 'POST', `/actions/${encodeURIComponent(billing.id)}/retry`);

  const after = await ok('u_doctor', 'GET', `/encounters/${enc.id}`);
  assert.equal(after.notes.length, 1, 'exactly one signed note');
  assert.ok(after.actions.every((a) => a.status === 'done'));

  const queue = await ok('u_staff', 'GET', '/queue');
  const tasks = queue.followups.filter((f) => f.encounter_id === enc.id);
  const invs = queue.invoices.filter((i) => i.encounter_id === enc.id);
  assert.equal(tasks.length, 1, 'exactly one follow-up task');
  assert.equal(tasks[0].proposed_date, '2026-12-15');
  assert.equal(invs.length, 1, 'exactly one invoice');
  assert.equal(invs[0].lines.length, 1, 'one dressing charge, no charge for the test');
  assert.equal(invs[0].lines[0].fee_code, 'DRESS');

  // Blocked slot offers alternatives, then a free one books.
  const taken = await call('u_staff', 'POST', `/followups/${tasks[0].id}/book`, { slot: '2026-12-15T10:00:00+05:30' });
  assert.equal(taken.status, 409);
  assert.ok(taken.body.alternatives.length > 0);
  const booked = await ok('u_staff', 'POST', `/followups/${tasks[0].id}/book`, { slot: taken.body.alternatives[0] });
  assert.equal(booked.status, 'booked');

  // Invoice needs confirmed lines before issuing.
  assert.equal((await call('u_staff', 'POST', `/invoices/${invs[0].id}/issue`)).status, 409);
  await ok('u_staff', 'PATCH', `/invoice-lines/${invs[0].lines[0].id}`, { confirmed: true });
  const issued = await ok('u_staff', 'POST', `/invoices/${invs[0].id}/issue`);
  assert.equal(issued.status, 'unpaid');
});
