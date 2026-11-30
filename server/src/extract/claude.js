import Anthropic from '@anthropic-ai/sdk';
import { config } from '../config.js';

const COMMON = `The transcript is a list of turns. Each turn has an id, a speaker role (attendant, doctor, patient, relative, unknown),
the original wording (Tamil, English or mixed) and an English translation.

Universal rules — follow exactly:
- Every item cites the single source turn id it came from and quotes the original phrase and its translation.
- Never invent anything that was not said. If a field was not discussed, emit no item for it.
- Attribution: a statement is about the person it describes. If a relative says "I get a rash with penicillin", that allergy
  belongs to the RELATIVE (subject "relative"), never the patient — flag it so a human confirms.
- Allergies: allergy_status is "present" (stated allergy), "denied" (explicitly no allergies) or "unknown" (does not know).
- Preserve negation, numbers and units exactly. If a name, drug, dose or number is unclear, flag it.
- A question by itself is not an answer: only record what was answered or stated.
- Speaker labels come from automatic detection and can be wrong. Judge by content: examination findings, diagnoses,
  prescriptions and advice are the clinician's even if a turn is labelled "unknown" or "patient".
- Fill every field the conversation supports — an empty field the doctor actually covered is an error.`;

const PROMPTS = {
  intake: `You fill a clinic front-desk INTAKE FORM from a recorded registration conversation, for the attendant to check.
${COMMON}

Fields (use these field keys):
- name: patient's full name as they said it.
- age: details.years (integer).
- gender: only if stated.
- phone: digits as spoken.
- (details are key/value pairs; allergy_status value must be present, denied or unknown)
- allergy: one item per allergy statement (see rules). "I don't know" → allergy_status "unknown" (flag it for the doctor to confirm).
- current_medication: medicines the patient already takes; details name, dose, frequency.
- reason: why they came today, in plain words (combine the patient's complaints into one short sentence).
- vitals: one item; details bp ("130/85"), temperature ("98.6 F"), weight ("62 kg"), pulse — only those stated.`,

  consult: `You fill a DOCTOR'S CONSULTATION NOTE from a recorded consultation, for the doctor to review and sign.
${COMMON}

Fields (use these field keys):
- chief_complaint: ONE item: the main problem with its duration and key symptoms in one short line
  ("Fever for 2 days with body pain; no medicine taken"). A symptom duration is NOT a follow-up.
- examination: what the doctor observed/examined.
- diagnosis: the doctor's assessment or working impression, ALWAYS capture it when the doctor names or implies one
  ("looks like a viral fever", "it's just a cold", "your sugar is high", "may be anaemia" → "Possible anaemia"). Keep hedging.
- treatment_given: ONLY things done/completed during this visit (e.g. "we changed the dressing today");
  details.service is a short fee hint (e.g. "dressing change"). Planned or past treatment elsewhere is NOT treatment_given.
- medication: one item per medicine actually prescribed now; details name, dose, frequency, duration, instructions.
  Never repeat a medicine. "Antibiotics are not needed" or "take antibiotics only if the fever continues" is NOT a
  prescription — put it in advice. A medicine whose name is unclear → one item, flagged.
- advice: ONE item listing all non-drug advice and instructions, separated by "; " (rest, fluids, diet, gargle,
  avoid cold food, "antibiotics only if fever lasts beyond 2 days", "come immediately if breathing difficulty").
- test: only tests the doctor explicitly asks the patient to get. Never infer tests from a diagnosis or a worry.
  A conditional request ("if fever continues, get a CBC") → flag with details.condition.
  Saying a result will be reviewed later is not a new order.
- concern: worries or questions the patient raised that are not complaints (e.g. "afraid I might have diabetes").
- follow_up: details.interval_text exactly as spoken ("two weeks"). "Come back / see me if not better in 3 days"
  is a follow-up with interval "3 days" and details.condition. Vague timing → flag it.`,
};

const FIELDS = {
  intake: ['name', 'age', 'gender', 'phone', 'allergy', 'current_medication', 'reason', 'vitals'],
  consult: ['chief_complaint', 'examination', 'diagnosis', 'treatment_given', 'medication', 'advice', 'test', 'concern', 'follow_up'],
};

const str = { type: 'string' };
const DETAIL_KEYS = ['years', 'allergen', 'allergy_status', 'reaction', 'name', 'dose', 'frequency', 'duration',
  'instructions', 'bp', 'temperature', 'weight', 'pulse', 'service', 'condition', 'interval_text'];

// Flat key/value pairs keep the output grammar small; convert back to an object here.
function toDetails(pairs = []) {
  const out = {};
  for (const { key, value } of pairs) {
    if (key === 'years') out.years = Number.parseInt(value, 10) || undefined;
    else out[key] = value;
  }
  return out;
}
const schema = (phase) => ({
  type: 'object',
  additionalProperties: false,
  required: ['items'],
  properties: {
    items: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['field', 'subject', 'text', 'source_turn_id', 'original_phrase', 'translation_phrase', 'flagged', 'flag_reason', 'details'],
        properties: {
          field: { type: 'string', enum: FIELDS[phase] },
          subject: { type: 'string', enum: ['patient', 'relative'] },
          text: { type: 'string', description: 'Concise display value in English' },
          source_turn_id: str,
          original_phrase: str,
          translation_phrase: str,
          flagged: { type: 'boolean' },
          flag_reason: str,
          details: {
            type: 'array',
            description: 'Structured values for this field, e.g. {key:"dose", value:"200 mg"}',
            items: {
              type: 'object',
              additionalProperties: false,
              required: ['key', 'value'],
              properties: { key: { type: 'string', enum: DETAIL_KEYS }, value: str },
            },
          },
        },
      },
    },
  },
});

export async function extractWithClaude(turns, phase, model = config.claudeModel) {
  const client = new Anthropic({ apiKey: config.anthropicKey });
  const transcript = turns.map((t) => ({
    id: t.id,
    speaker: t.speaker_role,
    original: t.original_text,
    english: t.translation_edited || t.translation_en,
  }));
  const msg = await client.messages.create({
    model,
    max_tokens: 16000,
    system: PROMPTS[phase],
    output_config: { effort: 'low', format: { type: 'json_schema', schema: schema(phase) } },
    messages: [{ role: 'user', content: `Transcript (JSON):\n${JSON.stringify(transcript, null, 2)}` }],
  });
  const block = msg.content.find((b) => b.type === 'text');
  if (!block) throw new Error('Claude returned no draft');
  return JSON.parse(block.text).items.map((i) => ({ ...i, category: i.field, details: toDetails(i.details) }));
}
