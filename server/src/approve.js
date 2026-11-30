import { tx } from './db/index.js';
import { addInterval, parseInterval } from './dates.js';

export class HttpError extends Error {
  constructor(status, message, extra = {}) {
    super(message);
    this.status = status;
    this.extra = extra;
  }
}

const itemText = (i) => i.edited_text || i.text;
const actionId = (encounterId, kind) => `${encounterId}:${kind}`;

// Signs the note once; later calls only re-run actions that are not done.
export async function approveEncounter(encounterId, user, { simulateBillingFailure = false } = {}) {
  await tx(async (c) => {
    const { rows: [enc] } = await c.query('SELECT * FROM encounters WHERE id = $1 FOR UPDATE', [encounterId]);
    if (!enc) throw new HttpError(404, 'Encounter not found');
    if (enc.status === 'signed') return;
    if (enc.status !== 'review') throw new HttpError(409, 'Visit is not ready for review');

    const { rows: pending } = await c.query(
      `SELECT id FROM draft_items WHERE encounter_id = $1 AND flagged AND review_status = 'pending'`, [encounterId]);
    if (pending.length) throw new HttpError(409, `${pending.length} flagged item(s) still need a decision`);

    await c.query(
      `UPDATE draft_items SET review_status = 'accepted' WHERE encounter_id = $1 AND review_status = 'pending'`, [encounterId]);
    const { rows: items } = await c.query(
      `SELECT * FROM draft_items WHERE encounter_id = $1 AND review_status IN ('accepted','edited') ORDER BY sort`, [encounterId]);

    const content = {
      manual_note: enc.manual_note,
      items: items.map((i) => ({
        item_id: i.id, phase: i.phase, field: i.category, subject: i.subject, subject_label: i.subject_label,
        text: itemText(i), details: i.details, source_turn_id: i.source_turn_id, clinician_added: i.clinician_added,
      })),
    };
    await c.query(
      `INSERT INTO notes (encounter_id, version, kind, content, signed_by) VALUES ($1, 1, 'signed', $2, $3)
       ON CONFLICT (encounter_id, version) DO NOTHING`, [encounterId, content, user.id]);
    await c.query(
      `UPDATE encounters SET status = 'signed', signed_at = now(), signed_by = $2 WHERE id = $1`, [encounterId, user.id]);
    for (const kind of ['note', 'followup', 'billing']) {
      await c.query(
        `INSERT INTO actions (id, encounter_id, kind, status) VALUES ($1, $2, $3, $4) ON CONFLICT (id) DO NOTHING`,
        [actionId(encounterId, kind), encounterId, kind, kind === 'note' ? 'done' : 'pending']);
    }
  });

  for (const kind of ['followup', 'billing']) {
    await runAction(actionId(encounterId, kind), { simulateBillingFailure });
  }
}

export async function runAction(id, { simulateBillingFailure = false } = {}) {
  return tx(async (c) => {
    const { rows: [action] } = await c.query('SELECT * FROM actions WHERE id = $1 FOR UPDATE', [id]);
    if (!action) throw new HttpError(404, 'Action not found');
    if (action.status === 'done') return action;

    // Savepoint keeps the transaction usable so the failure can still be recorded.
    await c.query('SAVEPOINT action_body');
    try {
      if (action.kind === 'followup') await createFollowup(c, action);
      if (action.kind === 'billing') {
        if (simulateBillingFailure) throw new Error('Billing service unavailable (simulated)');
        await createInvoice(c, action);
      }
      const { rows: [done] } = await c.query(
        `UPDATE actions SET status = 'done', error = NULL, attempts = attempts + 1, updated_at = now()
         WHERE id = $1 RETURNING *`, [id]);
      return done;
    } catch (err) {
      await c.query('ROLLBACK TO SAVEPOINT action_body');
      const { rows: [failed] } = await c.query(
        `UPDATE actions SET status = 'failed', error = $2, attempts = attempts + 1, updated_at = now()
         WHERE id = $1 RETURNING *`, [id, err.message]);
      return failed;
    }
  });
}

async function createFollowup(c, action) {
  const { rows: [item] } = await c.query(
    `SELECT * FROM draft_items WHERE encounter_id = $1 AND category = 'follow_up'
       AND review_status IN ('accepted','edited') ORDER BY sort LIMIT 1`, [action.encounter_id]);
  if (!item) return;
  let intervalText = item.details.interval_text || itemText(item);
  let proposed = item.details.proposed_date || null;
  // A doctor's edit wins over the extracted interval.
  if (item.review_status === 'edited' && item.edited_text) {
    const { rows: [enc] } = await c.query('SELECT visit_date FROM encounters WHERE id = $1', [action.encounter_id]);
    const interval = parseInterval(item.edited_text);
    intervalText = item.edited_text;
    proposed = interval ? addInterval(enc.visit_date, interval) : null;
  }
  await c.query(
    `INSERT INTO followups (action_id, encounter_id, draft_item_id, interval_text, proposed_date)
     VALUES ($1, $2, $3, $4, $5) ON CONFLICT (action_id) DO NOTHING`,
    [action.id, action.encounter_id, item.id, intervalText, proposed]);
}

async function createInvoice(c, action) {
  // Only completed services are billable; proposed tests never create a charge.
  const { rows: items } = await c.query(
    `SELECT * FROM draft_items WHERE encounter_id = $1 AND category = 'treatment_given'
       AND review_status IN ('accepted','edited') ORDER BY sort`, [action.encounter_id]);
  if (!items.length) return;
  await c.query(
    `INSERT INTO invoices (action_id, encounter_id) VALUES ($1, $2) ON CONFLICT (action_id) DO NOTHING`,
    [action.id, action.encounter_id]);
  const { rows: [invoice] } = await c.query('SELECT id FROM invoices WHERE action_id = $1', [action.id]);
  for (const item of items) {
    const { rows: [fee] } = item.details.fee_code
      ? await c.query('SELECT * FROM fee_list WHERE code = $1', [item.details.fee_code])
      : { rows: [] };
    await c.query(
      `INSERT INTO invoice_lines (invoice_id, draft_item_id, fee_code, description, amount, flag)
       VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (invoice_id, draft_item_id) DO NOTHING`,
      [invoice.id, item.id, fee?.code || null, fee?.name || itemText(item), fee?.amount ?? null,
        fee ? null : 'No matching fee in the clinic list — staff must set the amount']);
  }
}
