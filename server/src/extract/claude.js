import Anthropic from '@anthropic-ai/sdk';
import { config } from '../config.js';

const SYSTEM = `You extract a draft clinical note from an outpatient visit transcript for a doctor to review.
The transcript is a list of turns. Each turn has an id, a speaker role (doctor, patient, relative, unknown),
the original wording (Tamil, English or mixed) and an English translation.

Rules — follow exactly:
- Every item must cite the single source turn id it came from and quote the original phrase and its translation.
- Attribution: a statement is about the person it describes. If a relative says "I get a rash with penicillin",
  that allergy belongs to the RELATIVE (subject "relative"), never to the patient. Flag it so the doctor confirms.
- Allergies: allergy_status is "present" (stated allergy), "denied" (explicitly says no allergies), or
  "unknown" (says they do not know). If the patient's allergies are never discussed, emit NO patient allergy item.
  Flag every allergy item whose subject is not the patient, and any contradiction.
- Symptoms are what the patient/relative reports (category "symptom"). A clinician's judgement is "assessment".
  Keep them separate. A symptom duration (e.g. "tired for two weeks") is NOT a follow-up.
- Treatment: "treatment_given" only for something done/completed during this visit (e.g. "we changed the dressing today").
  Planned future treatment is not treatment_given. Put a short fee hint in details.service (e.g. "dressing change").
- Tests: emit a "test" only when the doctor explicitly requests it. Never infer tests from a diagnosis or specialty.
  If the request is conditional ("if the fever continues, get a CBC"), flag it with the condition.
- Follow-up: emit "follow_up" with details.interval_text exactly as spoken (e.g. "two weeks"). If timing is vague or
  conditional ("come back if needed", "sometime next month"), flag it asking for clarification.
- Translation: preserve negation, numbers, units. If a name, drug or quantity is unclear, flag it.
- Never invent anything not said. Include one short "summary" item (subject patient) describing the visit, citing
  the turn that best supports it.`;

const TOOL = {
  name: 'record_draft',
  description: 'Record the draft items extracted from the visit transcript.',
  input_schema: {
    type: 'object',
    properties: {
      items: {
        type: 'array',
        items: {
          type: 'object',
          properties: {
            category: { type: 'string', enum: ['summary', 'symptom', 'assessment', 'allergy', 'treatment_given', 'test', 'follow_up'] },
            subject: { type: 'string', enum: ['patient', 'relative'] },
            subject_label: { type: 'string', description: 'e.g. "Patient" or "Relative"' },
            text: { type: 'string', description: 'Concise clinical wording in English' },
            source_turn_id: { type: 'string' },
            original_phrase: { type: 'string' },
            translation_phrase: { type: 'string' },
            flagged: { type: 'boolean' },
            flag_reason: { type: 'string' },
            details: {
              type: 'object',
              properties: {
                allergen: { type: 'string' },
                allergy_status: { type: 'string', enum: ['present', 'denied', 'unknown'] },
                reaction: { type: 'string' },
                interval_text: { type: 'string' },
                condition: { type: 'string' },
                service: { type: 'string' },
              },
            },
          },
          required: ['category', 'subject', 'text', 'source_turn_id', 'flagged'],
        },
      },
    },
    required: ['items'],
  },
};

// Structured outputs require closed objects.
function strict(schema) {
  if (schema.type === 'object') {
    return {
      ...schema,
      additionalProperties: false,
      properties: Object.fromEntries(Object.entries(schema.properties).map(([k, v]) => [k, strict(v)])),
    };
  }
  if (schema.type === 'array') return { ...schema, items: strict(schema.items) };
  return schema;
}

export async function extractWithClaude(turns) {
  const client = new Anthropic({ apiKey: config.anthropicKey });
  const transcript = turns.map((t) => ({
    id: t.id,
    speaker: t.speaker_role,
    original: t.original_text,
    english: t.translation_edited || t.translation_en,
  }));
  const msg = await client.messages.create({
    model: config.claudeModel,
    max_tokens: 16000,
    system: SYSTEM,
    output_config: { format: { type: 'json_schema', schema: strict(TOOL.input_schema) } },
    messages: [{ role: 'user', content: `Visit transcript (JSON):\n${JSON.stringify(transcript, null, 2)}` }],
  });
  const block = msg.content.find((b) => b.type === 'text');
  if (!block) throw new Error('Claude returned no draft');
  return JSON.parse(block.text).items || [];
}
