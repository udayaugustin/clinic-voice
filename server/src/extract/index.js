import { hasLlm } from '../config.js';
import { addInterval, parseInterval } from '../dates.js';
import { extractWithClaude } from './claude.js';
import { extractWithRules } from './rules.js';

const ORDER = ['summary', 'symptom', 'assessment', 'allergy', 'treatment_given', 'test', 'follow_up'];

export function matchFee(fees, text) {
  const low = (text || '').toLowerCase();
  return fees.find((f) => f.keywords.some((k) => low.includes(k.toLowerCase()))) || null;
}

// Validates raw items, resolves dates and fees, and replaces the encounter's draft.
export async function buildDraft(client, encounter, turns) {
  const okTurns = turns.filter((t) => t.status === 'ok');
  let raw = [];
  let engine = 'rules';
  if (hasLlm()) {
    try {
      raw = await extractWithClaude(okTurns);
      engine = 'claude';
    } catch (err) {
      console.error('Claude extraction failed, using rules:', err.message);
      raw = extractWithRules(okTurns);
    }
  } else {
    raw = extractWithRules(okTurns);
  }

  const turnIds = new Set(okTurns.map((t) => t.id));
  const { rows: fees } = await client.query('SELECT * FROM fee_list WHERE clinic_id = $1', [encounter.clinic_id]);

  await client.query('DELETE FROM draft_items WHERE encounter_id = $1 AND clinician_added = false', [encounter.id]);
  let sort = 0;
  for (const it of raw) {
    // Items without a real source turn would be invented content; drop them.
    if (!ORDER.includes(it.category) || !turnIds.has(it.source_turn_id)) continue;
    const details = { ...(it.details || {}) };
    let flagged = Boolean(it.flagged);
    let flagReason = it.flag_reason || null;

    if (it.category === 'follow_up') {
      const interval = parseInterval(details.interval_text);
      details.proposed_date = addInterval(encounter.visit_date, interval);
      if (!details.proposed_date) {
        flagged = true;
        flagReason = flagReason || 'Follow-up timing is vague — confirm the interval';
      }
    }
    if (it.category === 'treatment_given') {
      const fee = matchFee(fees, `${details.service || ''} ${it.text}`);
      details.fee_code = fee?.code || null;
    }
    if (it.category === 'allergy' && it.subject !== 'patient' && !flagged) {
      flagged = true;
      flagReason = 'Allergy belongs to someone other than the patient — confirm attribution';
    }
    if (it.category === 'allergy' && details.allergy_status === 'unknown' && !flagged) {
      flagged = true;
      flagReason = 'Allergy status unknown — confirm before signing';
    }

    await client.query(
      `INSERT INTO draft_items (encounter_id, category, subject, subject_label, text, details,
         source_turn_id, original_phrase, translation_phrase, flagged, flag_reason, sort)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
      [encounter.id, it.category, it.subject === 'relative' ? 'relative' : 'patient',
        it.subject_label || (it.subject === 'relative' ? 'Relative' : 'Patient'), it.text, details,
        it.source_turn_id, it.original_phrase || null, it.translation_phrase || null,
        flagged, flagReason, ORDER.indexOf(it.category) * 100 + sort++],
    );
  }
  return engine;
}
