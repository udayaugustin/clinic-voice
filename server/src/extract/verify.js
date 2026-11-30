import Anthropic from '@anthropic-ai/sdk';
import { config } from '../config.js';

const SYSTEM = `You are a clinical documentation verifier. A drafting step filled a form from a visit transcript.
Check EVERY draft item against the transcript, especially its cited source turn, and return one verdict per item.

Check:
1. Supported: the item is actually stated in the transcript (not inferred from a diagnosis, a worry or a question).
2. Attribution: subject is right — a relative speaking about themselves is "relative", never the patient.
3. Negation and uncertainty preserved ("I don't know" ≠ "no allergies"; "may be anaemia" ≠ "anaemia").
4. Numbers, doses, units, durations and names match what was said exactly.
5. Right field: e.g. a patient's worry is a concern, not a test order; a symptom duration is not a follow-up;
   treatment done elsewhere or planned is not "treatment given today".

Verdicts:
- "keep": correct as is.
- "fix": correct the item (give corrected text and/or subject and/or field) — only when the transcript clearly supports the fix.
- "flag": plausible but uncertain or needs a clinician decision — give a short reason.
- "drop": not supported by the transcript, wrong field with no right home, or a duplicate.
Also list "missing": important facts clearly stated in the transcript but absent from the draft (field, text, source_turn_id).
Be conservative: never add facts that were not said. Different fields may legitimately repeat the same fact
(e.g. chief complaint and diagnosis) — that is NOT a duplicate. "We did an ECG today" is treatment given today, not a test order.`;

// The verifier may remove unsupported orders but never create them; everything else it can only flag or reword.
const ORDER_FIELDS = new Set(['treatment_given', 'test', 'medication', 'follow_up']);

const verdictSchema = (fields) => ({
  type: 'object',
  additionalProperties: false,
  required: ['verdicts', 'missing'],
  properties: {
    verdicts: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['index', 'verdict', 'text', 'subject', 'field', 'reason'],
        properties: {
          index: { type: 'integer' },
          verdict: { type: 'string', enum: ['keep', 'fix', 'flag', 'drop'] },
          text: { type: 'string', description: 'Corrected text for fix; otherwise empty' },
          subject: { type: 'string', enum: ['patient', 'relative', ''] },
          field: { type: 'string', enum: [...fields, ''] },
          reason: { type: 'string' },
        },
      },
    },
    missing: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['field', 'text', 'source_turn_id'],
        properties: { field: { type: 'string', enum: fields }, text: { type: 'string' }, source_turn_id: { type: 'string' } },
      },
    },
  },
});

// Second agent pass: checks each drafted item against the transcript and corrects, flags or drops it.
export async function verifyItems(turns, items, phase, fields) {
  if (!items.length) return items;
  const client = new Anthropic({ apiKey: config.anthropicKey });
  const transcript = turns.map((t) => ({
    id: t.id, speaker: t.speaker_role, original: t.original_text, english: t.translation_edited || t.translation_en,
  }));
  const draft = items.map((i, index) => ({
    index, field: i.field, subject: i.subject, text: i.text, details: i.details, source_turn_id: i.source_turn_id,
  }));
  const msg = await client.messages.create({
    model: config.claudeModel,
    max_tokens: 8000,
    system: SYSTEM,
    output_config: { effort: 'low', format: { type: 'json_schema', schema: verdictSchema(fields) } },
    messages: [{
      role: 'user',
      content: `Form: ${phase}\n\nTranscript:\n${JSON.stringify(transcript, null, 1)}\n\nDraft items:\n${JSON.stringify(draft, null, 1)}`,
    }],
  });
  const block = msg.content.find((b) => b.type === 'text');
  if (!block) return items;
  const { verdicts, missing } = JSON.parse(block.text);
  const byIndex = new Map(verdicts.map((v) => [v.index, v]));

  const out = [];
  items.forEach((item, index) => {
    const v = byIndex.get(index) || { verdict: 'keep' };
    const details = { ...(item.details || {}), verified: true };
    const flag = (reason) => out.push({ ...item, details: { ...details, verifier_note: reason }, flagged: true, flag_reason: item.flag_reason || reason });
    if (v.verdict === 'drop') {
      if (ORDER_FIELDS.has(item.field)) return;
      return flag(`Verifier doubts this: ${v.reason}`);
    }
    if (v.verdict === 'fix') {
      if (v.field && v.field !== item.field) return flag(`Verifier suggests this belongs under "${v.field}": ${v.reason}`);
      out.push({
        ...item, details: { ...details, verifier_note: `Corrected by verifier: ${v.reason}` },
        text: v.text || item.text, subject: v.subject || item.subject,
      });
      return;
    }
    if (v.verdict === 'flag') return flag(v.reason);
    out.push({ ...item, details });
  });
  // Facts the drafter missed come back flagged; orders and charges are never added by the verifier.
  for (const m of missing.filter((x) => !ORDER_FIELDS.has(x.field))) {
    out.push({
      field: m.field, category: m.field, subject: 'patient', text: m.text, source_turn_id: m.source_turn_id,
      details: { verified: true, verifier_note: 'Added by verifier — please confirm' },
      flagged: true, flag_reason: 'Added by the verifier — confirm it is correct',
    });
  }
  return out;
}
