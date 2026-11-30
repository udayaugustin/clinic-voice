import { hasLlm } from '../config.js';
import { addInterval, parseInterval } from '../dates.js';
import { extractWithClaude } from './claude.js';
import { extractWithRules } from './rules.js';
import { verifyItems } from './verify.js';
import { config } from '../config.js';

export const FIELD_ORDER = {
  intake: ['name', 'age', 'gender', 'phone', 'allergy', 'current_medication', 'reason', 'vitals'],
  consult: ['chief_complaint', 'examination', 'diagnosis', 'treatment_given', 'medication', 'advice', 'test', 'concern', 'follow_up'],
};

export function matchFee(fees, text) {
  const low = (text || '').toLowerCase();
  return fees.find((f) => f.keywords.some((k) => low.includes(k.toLowerCase()))) || null;
}

// Fields shown as one entry; repeated items are joined into the first.
const SINGLE = new Set(['chief_complaint', 'examination', 'diagnosis', 'advice', 'concern']);

export function mergeSingles(items) {
  const out = [];
  const first = new Map();
  for (const it of items) {
    const field = it.field || it.category;
    const prev = first.get(field);
    if (!SINGLE.has(field) || it.subject === 'relative') { out.push(it); continue; }
    if (!prev) { const c = { ...it, field }; first.set(field, c); out.push(c); continue; }
    if (!prev.text.toLowerCase().includes(it.text.toLowerCase())) prev.text = `${prev.text}; ${it.text}`;
    if (it.flagged && !prev.flagged) { prev.flagged = true; prev.flag_reason = it.flag_reason; }
  }
  return out;
}

// Fills one form (intake or consult) from that phase's turns, replacing earlier machine items.
export async function buildDraft(client, encounter, turns, phase) {
  const okTurns = turns.filter((t) => t.status === 'ok' && t.phase === phase);
  let raw;
  let engine = 'rules';
  if (hasLlm()) {
    try {
      raw = await extractWithClaude(okTurns, phase);
      engine = 'claude';
      try {
        raw = await verifyItems(okTurns, raw, phase, FIELD_ORDER[phase]);
        engine = 'claude+verify';
      } catch (err) {
        console.error('Verifier failed, keeping draft:', err.message);
      }
    } catch (err) {
      console.error('Claude extraction failed, using rules:', err.message);
      raw = extractWithRules(okTurns, phase);
    }
  } else {
    raw = extractWithRules(okTurns, phase);
  }

  raw = mergeSingles(raw);
  const order = FIELD_ORDER[phase];
  const turnIds = new Set(okTurns.map((t) => t.id));
  const { rows: fees } = await client.query('SELECT * FROM fee_list WHERE clinic_id = $1', [encounter.clinic_id]);

  await client.query(
    'DELETE FROM draft_items WHERE encounter_id = $1 AND phase = $2 AND clinician_added = false', [encounter.id, phase]);
  let n = 0;
  for (const it of raw) {
    const field = it.field || it.category;
    // An item without a real source turn would be invented content; drop it.
    if (!order.includes(field) || !turnIds.has(it.source_turn_id)) continue;
    const details = Object.fromEntries(Object.entries(it.details || {}).filter(([, v]) => v !== '' && v != null));
    let flagged = Boolean(it.flagged);
    let flagReason = it.flag_reason || null;

    if (field === 'follow_up') {
      details.proposed_date = addInterval(encounter.visit_date, parseInterval(details.interval_text));
      if (!details.proposed_date && !flagged) {
        flagged = true;
        flagReason = 'Follow-up timing is vague — confirm the interval';
      }
    }
    if (field === 'treatment_given') {
      details.fee_code = matchFee(fees, `${details.service || ''} ${it.text}`)?.code || null;
    }
    if (field === 'allergy' && it.subject === 'relative' && !flagged) {
      flagged = true;
      flagReason = 'Allergy belongs to someone other than the patient — confirm attribution';
    }
    if (field === 'allergy' && details.allergy_status === 'unknown' && !flagged) {
      flagged = true;
      flagReason = 'Allergy status unknown — confirm before signing';
    }

    await client.query(
      `INSERT INTO draft_items (encounter_id, phase, category, subject, subject_label, text, details,
         source_turn_id, original_phrase, translation_phrase, flagged, flag_reason, sort)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)`,
      [encounter.id, phase, field, it.subject === 'relative' ? 'relative' : 'patient',
        it.subject === 'relative' ? 'Relative' : 'Patient', it.text, details,
        it.source_turn_id, it.original_phrase || null, it.translation_phrase || null,
        flagged, flagReason, order.indexOf(field) * 100 + n++],
    );
  }
  return engine;
}

// Fast, unsaved preview of the form while recording; no verification pass.
export async function previewDraft(turns, phase) {
  const okTurns = turns.filter((t) => t.status === 'ok' && t.phase === phase);
  if (!okTurns.length) return [];
  const raw = hasLlm()
    ? await extractWithClaude(okTurns, phase, config.claudeFastModel).catch(() => extractWithRules(okTurns, phase))
    : extractWithRules(okTurns, phase);
  return mergeSingles(raw)
    .filter((i) => FIELD_ORDER[phase].includes(i.field || i.category))
    .map((i) => ({ field: i.field || i.category, subject: i.subject, text: i.text, details: i.details || {}, flagged: Boolean(i.flagged) }))
    .sort((a, b) => FIELD_ORDER[phase].indexOf(a.field) - FIELD_ORDER[phase].indexOf(b.field));
}
