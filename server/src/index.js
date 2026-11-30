import express from 'express';
import cors from 'cors';
import multer from 'multer';
import { mkdirSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { config, hasLlm, hasStt, mode, sttProvider } from './config.js';
import { migrate, q, tx } from './db/index.js';
import { HttpError, approveEncounter, runAction } from './approve.js';
import { FIELD_ORDER, buildDraft, mergeSingles, previewDraft } from './extract/index.js';
import { extractWithRules } from './extract/rules.js';
import { attachLive, liveDrafts } from './live.js';
import { transcribeChunk } from './stt.js';
import { translateText } from './sarvam.js';
import { DEMO_SCRIPTS, DEMO_VISIT_DATE } from './demo.js';
import { slotsFor, todayLocal } from './dates.js';

const CHUNK_SECONDS = 10;
const UPLOAD_DIR = new URL('../uploads/', import.meta.url).pathname;
mkdirSync(UPLOAD_DIR, { recursive: true });
const upload = multer({ dest: UPLOAD_DIR, limits: { fileSize: 25 * 1024 * 1024 } });

const app = express();
app.use(cors());
app.use(express.json({ limit: '1mb' }));

const wrap = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

// Role check happens on the server for every call; the app's role picker is only UX.
async function auth(req, _res, next) {
  const id = req.header('x-user-id');
  const { rows: [user] } = id ? await q('SELECT * FROM users WHERE id = $1', [id]) : { rows: [] };
  if (!user) return next(new HttpError(401, 'Unknown user'));
  req.user = user;
  next();
}
const allow = (...roles) => (req, _res, next) =>
  roles.includes(req.user.role) ? next() : next(new HttpError(403, `Only ${roles.join('/')} can do this`));

// Logs who did what; never logs transcript text or audio.
const audit = (req, action, encounterId = null, ref = null) =>
  q('INSERT INTO audit_log (user_id, role, action, encounter_id, ref) VALUES ($1,$2,$3,$4,$5)',
    [req.user.id, req.user.role, action, encounterId, ref]);

// null means that participant is not present; only an explicit false is a decline.
const consentGiven = (c = {}) => c.patient === true && c.doctor !== false && !Object.values(c).includes(false);

// Timestamps leave the API in IST so slot strings compare equal on the client.
const toIst = (d) => {
  if (!d) return d;
  const ist = new Date(new Date(d).getTime() + 330 * 60000).toISOString().slice(0, 19);
  return `${ist}+05:30`;
};

// Which phase is recording, and who may record it, for each status.
const RECORDING = { intake: { phase: 'intake', role: 'assistant' }, consulting: { phase: 'consult', role: 'doctor' } };
const phaseOf = (status) => (['intake', 'intake_extracting', 'intake_review'].includes(status) ? 'intake' : 'consult');

const stripTurn = ({ audio_path, ...t }) => t;

async function loadEncounter(id, clinicId) {
  const { rows: [e] } = await q(
    `SELECT e.*, CASE WHEN p.id IS NULL THEN NULL ELSE row_to_json(p) END AS patient,
            json_build_object('id', d.id, 'name', d.name) AS doctor,
            CASE WHEN s.id IS NULL THEN NULL ELSE json_build_object('id', s.id, 'name', s.name) END AS signer
       FROM encounters e LEFT JOIN patients p ON p.id = e.patient_id JOIN users d ON d.id = e.doctor_id
       LEFT JOIN users s ON s.id = e.signed_by
      WHERE e.id = $1 AND e.clinic_id = $2`, [id, clinicId]);
  if (!e) throw new HttpError(404, 'Visit not found');
  const [turns, items, actions, notes] = await Promise.all([
    q(`SELECT *, audio_path IS NOT NULL AS has_audio FROM turns WHERE encounter_id = $1
        ORDER BY (phase = 'consult'), seq, created_at`, [id]),
    q('SELECT *, category AS field FROM draft_items WHERE encounter_id = $1 ORDER BY (phase = \'consult\'), sort', [id]),
    q('SELECT * FROM actions WHERE encounter_id = $1 ORDER BY id', [id]),
    q('SELECT * FROM notes WHERE encounter_id = $1 ORDER BY version', [id]),
  ]);
  if (e.patient) delete e.patient.clinic_id;
  return {
    id: e.id, patient: e.patient, doctor: e.doctor, visit_date: e.visit_date, language: e.language,
    consent: e.consent, manual_note: e.manual_note, status: e.status, signed_at: e.signed_at, signed_by: e.signer,
    turns: turns.rows.map(stripTurn), items: items.rows, actions: actions.rows, notes: notes.rows,
  };
}

async function encounterFor(req, statuses) {
  const { rows: [e] } = await q('SELECT * FROM encounters WHERE id = $1 AND clinic_id = $2', [req.params.id, req.user.clinic_id]);
  if (!e) throw new HttpError(404, 'Visit not found');
  if (statuses && !statuses.includes(e.status)) throw new HttpError(409, `Visit is ${e.status.replace('_', ' ')}`);
  return e;
}

// The visit must be recording, the caller must be the one who records this stage, and consent must hold.
async function recordingEncounter(req) {
  const e = await encounterFor(req);
  const rec = RECORDING[e.status];
  if (!rec) throw new HttpError(409, 'This visit is not recording right now');
  if (req.user.role !== rec.role) throw new HttpError(403, `Only the ${rec.role} records this stage`);
  if (!consentGiven(e.consent)) throw new HttpError(409, 'Recording needs consent from every participant');
  return { e, phase: rec.phase };
}

async function insertTurns(encounterId, phase, chunk, turns, audioPath = null, seqBase = null) {
  return tx(async (c) => {
    // Live segments pass a fixed base so out-of-order completions still sort by when they were spoken.
    const base = seqBase ?? (await c.query(
      'SELECT COALESCE(MAX(seq), 0) AS base FROM turns WHERE encounter_id = $1', [encounterId])).rows[0].base;
    const out = [];
    for (const [i, t] of turns.entries()) {
      const { rows: [row] } = await c.query(
        `INSERT INTO turns (encounter_id, phase, chunk, seq, speaker_role, original_text, original_lang,
           translation_en, status, error, audio_path)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) RETURNING *, audio_path IS NOT NULL AS has_audio`,
        [encounterId, phase, chunk, base + i + 1, t.speaker_role || 'unknown', t.original_text ?? null,
          t.original_lang ?? null, t.translation_en ?? null, t.status || 'ok', t.error ?? null, audioPath]);
      out.push(stripTurn(row));
    }
    return out;
  });
}

// Inserts the live draft (or a rules draft) at once so the form shows immediately; marked provisional.
async function insertProvisional(e, turns, phase) {
  const cached = liveDrafts.get(e.id);
  const items = cached?.phase === phase && cached.items.length
    ? cached.items
    : mergeSingles(extractWithRules(turns.filter((t) => t.status === 'ok' && t.phase === phase), phase));
  const order = FIELD_ORDER[phase];
  let n = 0;
  for (const it of items) {
    const field = it.field || it.category;
    if (!order.includes(field)) continue;
    await q(
      `INSERT INTO draft_items (encounter_id, phase, category, subject, subject_label, text, details, flagged, sort)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
      [e.id, phase, field, it.subject === 'relative' ? 'relative' : 'patient', it.subject === 'relative' ? 'Relative' : 'Patient',
        it.text, { ...(it.details || {}), provisional: true }, Boolean(it.flagged), order.indexOf(field) * 100 + n++]);
  }
}

async function runFinish(e, turns, phase, busy, from, to, req) {
  try {
    const engine = await tx((c) => buildDraft(c, e, turns, phase));
    await q('UPDATE encounters SET status = $2 WHERE id = $1 AND status = $3', [e.id, to, busy]);
    liveDrafts.delete(e.id);
    await audit(req, `finish_${phase}`, e.id, engine);
  } catch (err) {
    console.error(`finish ${phase} failed:`, err.message);
    await q('UPDATE encounters SET status = $2 WHERE id = $1 AND status = $3', [e.id, from, busy]);
  }
}

// Returns at once with provisional items; the verified form replaces them in the background.
// ?wait=1 keeps the old blocking behaviour (used by tests).
async function finishPhase(req, res, phase, from, to) {
  const e = await encounterFor(req);
  const { rows: turns } = await q('SELECT * FROM turns WHERE encounter_id = $1 ORDER BY seq, created_at', [e.id]);
  if (!turns.some((t) => t.status === 'ok' && t.phase === phase)) {
    throw new HttpError(400, 'Nothing was captured yet — record or use the demo script first');
  }
  const busy = phase === 'intake' ? 'intake_extracting' : 'extracting';
  // Atomic claim so parallel finishes run extraction only once.
  const { rowCount } = await q(
    'UPDATE encounters SET status = $2 WHERE id = $1 AND status = $3 AND clinic_id = $4', [e.id, busy, from, req.user.clinic_id]);
  if (!rowCount) throw new HttpError(409, 'This stage is already finishing');
  if (req.query.wait) {
    await runFinish(e, turns, phase, busy, from, to, req);
  } else {
    await insertProvisional(e, turns, phase);
    runFinish(e, turns, phase, busy, from, to, req);
  }
  res.json(await loadEncounter(e.id, req.user.clinic_id));
}

app.get('/health', (_req, res) => res.json({
  ok: true, mode: mode(), stt: hasStt(), stt_provider: sttProvider(), llm: hasLlm(),
  today: todayLocal(), chunk_seconds: CHUNK_SECONDS, live_ws: true,
}));

app.get('/users', wrap(async (_req, res) => {
  res.json((await q('SELECT id, name, role FROM users ORDER BY role')).rows);
}));

app.use(wrap(auth));

app.get('/patients', allow('assistant', 'doctor'), wrap(async (req, res) => {
  const term = `%${(req.query.q || '').trim()}%`;
  const { rows } = await q(
    `SELECT id, name, dob, age, gender, phone, mrn FROM patients
      WHERE clinic_id = $1 AND (name ILIKE $2 OR phone ILIKE $2 OR mrn ILIKE $2) ORDER BY name LIMIT 20`,
    [req.user.clinic_id, term]);
  res.json(rows);
}));

// ---- Front desk intake ----

app.post('/encounters', allow('assistant'), wrap(async (req, res) => {
  const { patient_id = null, doctor_id = 'u_doctor', language = 'ta-IN', consent = {}, visit_date, manual_note } = req.body;
  if (patient_id) {
    const { rows: [p] } = await q('SELECT id FROM patients WHERE id = $1 AND clinic_id = $2', [patient_id, req.user.clinic_id]);
    if (!p) throw new HttpError(400, 'Patient not found');
  }
  const declined = !consentGiven(consent);
  if (declined && !manual_note) throw new HttpError(400, 'Someone declined recording — add a manual note instead');
  const { rows: [e] } = await q(
    `INSERT INTO encounters (clinic_id, patient_id, doctor_id, assistant_id, visit_date, language, consent, manual_note, status)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`,
    [req.user.clinic_id, patient_id, doctor_id, req.user.id, visit_date || todayLocal(), language, consent,
      declined ? manual_note : null, declined ? 'intake_review' : 'intake']);
  await audit(req, 'create_visit', e.id);
  res.status(201).json(await loadEncounter(e.id, req.user.clinic_id));
}));

app.post('/encounters/:id/chunks', upload.single('audio'), wrap(async (req, res) => {
  const { e, phase } = await recordingEncounter(req);
  const chunk = Number.isInteger(Number(req.body.chunk)) ? Number(req.body.chunk) : null;
  if (!req.file) throw new HttpError(400, 'No audio received');
  if (!hasStt()) {
    return res.json({ turns: await insertTurns(e.id, phase, chunk, [{ status: 'failed', error: 'Speech-to-text is not configured (demo mode)' }]) });
  }
  let turns;
  try {
    const out = await transcribeChunk(req.file.path, req.body.language || e.language, phase);
    turns = await insertTurns(e.id, phase, chunk, out.turns, out.turns.length ? req.file.path : null);
  } catch (err) {
    turns = await insertTurns(e.id, phase, chunk, [{ status: 'failed', error: err.message }]);
  }
  res.json({ turns });
}));

app.post('/encounters/:id/demo-script', wrap(async (req, res) => {
  const { e, phase } = await recordingEncounter(req);
  if (e.visit_date !== DEMO_VISIT_DATE) await q('UPDATE encounters SET visit_date = $2 WHERE id = $1', [e.id, DEMO_VISIT_DATE]);
  await insertTurns(e.id, phase, null, DEMO_SCRIPTS[phase]);
  res.json(await loadEncounter(e.id, req.user.clinic_id));
}));

app.post('/encounters/:id/turns/text', wrap(async (req, res) => {
  const { e, phase } = await recordingEncounter(req);
  const { speaker_role = 'unknown', original_text, original_lang = e.language } = req.body;
  if (!original_text?.trim()) throw new HttpError(400, 'Text is required');
  let translation = req.body.translation_en;
  if (!translation) {
    if (original_lang === 'en-IN') translation = original_text;
    else if (config.sarvamKey) translation = await translateText(original_text, original_lang).catch(() => null);
  }
  const [turn] = await insertTurns(e.id, phase, null, [{ speaker_role, original_text: original_text.trim(), original_lang, translation_en: translation }]);
  res.json(turn);
}));

app.post('/encounters/:id/intake/finish', allow('assistant'), wrap((req, res) =>
  finishPhase(req, res, 'intake', 'intake', 'intake_review')));

app.post('/encounters/:id/intake/save', allow('assistant'), wrap(async (req, res) => {
  const e = await encounterFor(req, ['intake_review']);
  const { rows: items } = await q(
    `SELECT * FROM draft_items WHERE encounter_id = $1 AND phase = 'intake' AND review_status <> 'omitted'`, [e.id]);
  const val = (field) => {
    const i = items.find((x) => x.category === field);
    return i ? (i.edited_text || i.text) : null;
  };
  const ageItem = items.find((x) => x.category === 'age');
  const age = req.body.age ?? ageItem?.details?.years ?? (Number.parseInt(val('age'), 10) || null);
  const fields = {
    name: (req.body.name ?? val('name'))?.trim() || null,
    age: Number.isInteger(age) ? age : null,
    gender: req.body.gender ?? val('gender'),
    phone: req.body.phone ?? val('phone'),
  };
  await tx(async (c) => {
    let patientId = e.patient_id;
    if (!patientId) {
      if (!fields.name) throw new HttpError(409, 'The patient name is missing — add it before saving');
      const { rows: [{ n }] } = await c.query(`SELECT nextval('mrn_seq') AS n`);
      patientId = `p_${randomUUID().slice(0, 12)}`;
      await c.query(
        `INSERT INTO patients (id, clinic_id, name, age, gender, phone, mrn) VALUES ($1,$2,$3,$4,$5,$6,$7)`,
        [patientId, e.clinic_id, fields.name, fields.age, fields.gender, fields.phone, `AFC-${n}`]);
      await c.query('UPDATE encounters SET patient_id = $2 WHERE id = $1', [e.id, patientId]);
    } else {
      await c.query(
        `UPDATE patients SET age = COALESCE($2, age), gender = COALESCE($3, gender), phone = COALESCE($4, phone) WHERE id = $1`,
        [patientId, fields.age, fields.gender, fields.phone]);
    }
    await c.query(
      `UPDATE draft_items SET review_status = 'accepted' WHERE encounter_id = $1 AND phase = 'intake'
         AND review_status = 'pending' AND NOT flagged`, [e.id]);
    await c.query(`UPDATE encounters SET status = 'waiting' WHERE id = $1`, [e.id]);
  });
  await audit(req, 'save_intake', e.id);
  res.json(await loadEncounter(e.id, req.user.clinic_id));
}));

// ---- Doctor ----

app.get('/encounters', allow('assistant', 'doctor'), wrap(async (req, res) => {
  const params = [req.user.clinic_id];
  let where = 'e.clinic_id = $1';
  if (req.query.status) {
    params.push(String(req.query.status).split(','));
    where += ` AND e.status = ANY($${params.length})`;
  }
  const { rows } = await q(
    `SELECT e.id, e.visit_date, e.status, e.created_at, e.signed_at,
            CASE WHEN p.id IS NULL THEN NULL ELSE row_to_json(p) END AS patient,
            (SELECT COALESCE(i.edited_text, i.text) FROM draft_items i
              WHERE i.encounter_id = e.id AND i.category = 'reason' AND i.review_status <> 'omitted' ORDER BY i.sort LIMIT 1) AS reason,
            (SELECT i.details FROM draft_items i
              WHERE i.encounter_id = e.id AND i.category = 'vitals' AND i.review_status <> 'omitted' ORDER BY i.sort LIMIT 1) AS vitals,
            (SELECT json_agg(json_build_object('text', COALESCE(i.edited_text, i.text), 'subject', i.subject,
                     'status', i.details->>'allergy_status', 'flagged', i.flagged) ORDER BY i.sort)
               FROM draft_items i WHERE i.encounter_id = e.id AND i.category = 'allergy' AND i.review_status <> 'omitted') AS allergy_summary,
            (SELECT count(*)::int FROM draft_items i WHERE i.encounter_id = e.id AND i.flagged AND i.review_status = 'pending') AS flagged_count,
            (SELECT count(*)::int FROM draft_items i WHERE i.encounter_id = e.id) AS item_count
       FROM encounters e LEFT JOIN patients p ON p.id = e.patient_id
      WHERE ${where} ORDER BY e.created_at DESC LIMIT 100`, params);
  res.json(rows.map((r) => ({ ...r, allergy_summary: r.allergy_summary || [] })));
}));

app.get('/encounters/:id', allow('assistant', 'doctor'), wrap(async (req, res) => {
  const enc = await loadEncounter(req.params.id, req.user.clinic_id);
  await audit(req, 'view_visit', enc.id);
  res.json(enc);
}));

app.post('/encounters/:id/consult/start', allow('doctor'), wrap(async (req, res) => {
  const e = await encounterFor(req, ['waiting', 'consulting']);
  await q(`UPDATE encounters SET status = 'consulting', doctor_id = $2 WHERE id = $1`, [e.id, req.user.id]);
  await audit(req, 'start_consult', e.id);
  res.json(await loadEncounter(e.id, req.user.clinic_id));
}));

app.post('/encounters/:id/consult/finish', allow('doctor'), wrap((req, res) =>
  finishPhase(req, res, 'consult', 'consulting', 'review')));

app.patch('/turns/:id', allow('doctor', 'assistant'), wrap(async (req, res) => {
  const { rows: [t] } = await q(
    `UPDATE turns t SET translation_edited = $2 FROM encounters e
      WHERE t.id = $1 AND e.id = t.encounter_id AND e.clinic_id = $3
        AND ((e.status = 'review' AND $4 = 'doctor') OR (e.status = 'intake_review' AND $4 = 'assistant'))
      RETURNING t.*, t.audio_path IS NOT NULL AS has_audio`,
    [req.params.id, req.body.translation_edited || null, req.user.clinic_id, req.user.role]);
  if (!t) throw new HttpError(404, 'Turn not found or not editable now');
  await audit(req, 'edit_translation', t.encounter_id, t.id);
  res.json(stripTurn(t));
}));

app.get('/turns/:id/audio', allow('assistant', 'doctor'), wrap(async (req, res) => {
  const { rows: [t] } = await q(
    `SELECT t.audio_path FROM turns t JOIN encounters e ON e.id = t.encounter_id
      WHERE t.id = $1 AND e.clinic_id = $2`, [req.params.id, req.user.clinic_id]);
  if (!t?.audio_path) throw new HttpError(404, 'No audio retained for this turn');
  res.type('audio/wav').sendFile(`${t.audio_path}.16k.wav`);
}));

// Assistant edits intake items during intake review; the doctor has the final say on every item during review.
app.patch('/items/:id', allow('doctor', 'assistant'), wrap(async (req, res) => {
  const { review_status, edited_text, subject, details } = req.body;
  if (review_status && !['pending', 'accepted', 'edited', 'omitted'].includes(review_status)) {
    throw new HttpError(400, 'Invalid review status');
  }
  const { rows: [item] } = await q(
    `UPDATE draft_items i SET
        review_status = COALESCE($2, i.review_status),
        edited_text = COALESCE($3, i.edited_text),
        subject = COALESCE($4, i.subject),
        subject_label = CASE WHEN $4::text IS NULL THEN i.subject_label WHEN $4 = 'patient' THEN 'Patient' ELSE 'Relative' END,
        details = i.details || COALESCE($5::jsonb, '{}'::jsonb)
       FROM encounters e
      WHERE i.id = $1 AND e.id = i.encounter_id AND e.clinic_id = $6
        AND ((e.status = 'intake_review' AND $7 = 'assistant' AND i.phase = 'intake')
          OR (e.status = 'review' AND $7 = 'doctor'))
      RETURNING i.*, i.category AS field`,
    [req.params.id, review_status ?? null, edited_text ?? null, subject ?? null, details ?? null,
      req.user.clinic_id, req.user.role]);
  if (!item) throw new HttpError(404, 'Item not found or not editable now');
  await audit(req, `item_${item.review_status}`, item.encounter_id, item.id);
  res.json(item);
}));

app.post('/encounters/:id/items', allow('doctor', 'assistant'), wrap(async (req, res) => {
  const field = req.body.field || req.body.category;
  const { text, subject = 'patient', details = {} } = req.body;
  if (!field || !text?.trim()) throw new HttpError(400, 'Field and text are required');
  const e = await encounterFor(req, req.user.role === 'doctor' ? ['review'] : ['intake_review']);
  const phase = phaseOf(e.status);
  const { rows: [item] } = await q(
    `INSERT INTO draft_items (encounter_id, phase, category, subject, subject_label, text, details, clinician_added, review_status, sort)
     VALUES ($1,$2,$3,$4,$5,$6,$7,true,'accepted',900) RETURNING *, category AS field`,
    [e.id, phase, field, subject, subject === 'patient' ? 'Patient' : 'Relative', text.trim(), details]);
  await audit(req, 'item_added', e.id, item.id);
  res.status(201).json(item);
}));

app.post('/encounters/:id/approve', allow('doctor'), wrap(async (req, res) => {
  await loadEncounter(req.params.id, req.user.clinic_id);
  await approveEncounter(req.params.id, req.user, { simulateBillingFailure: Boolean(req.body.simulate_billing_failure) });
  await audit(req, 'approve_visit', req.params.id);
  res.json(await loadEncounter(req.params.id, req.user.clinic_id));
}));

app.post('/actions/:id/retry', allow('doctor', 'staff'), wrap(async (req, res) => {
  const { rows: [a] } = await q(
    `SELECT a.* FROM actions a JOIN encounters e ON e.id = a.encounter_id WHERE a.id = $1 AND e.clinic_id = $2`,
    [req.params.id, req.user.clinic_id]);
  if (!a) throw new HttpError(404, 'Action not found');
  const result = await runAction(a.id);
  await audit(req, 'retry_action', a.encounter_id, a.id);
  res.json(result);
}));

// ---- Billing & appointments ----

app.get('/queue', allow('staff'), wrap(async (req, res) => {
  const cid = req.user.clinic_id;
  const [followups, invoices, lines, pending] = await Promise.all([
    q(`SELECT f.*, row_to_json(p) AS patient FROM followups f
         JOIN encounters e ON e.id = f.encounter_id JOIN patients p ON p.id = e.patient_id
        WHERE e.clinic_id = $1 ORDER BY (f.status = 'open') DESC, f.proposed_date, f.slot`, [cid]),
    q(`SELECT i.*, row_to_json(p) AS patient FROM invoices i
         JOIN encounters e ON e.id = i.encounter_id JOIN patients p ON p.id = e.patient_id
        WHERE e.clinic_id = $1 ORDER BY (i.status = 'draft') DESC, i.issued_at DESC NULLS FIRST`, [cid]),
    q(`SELECT l.* FROM invoice_lines l JOIN invoices i ON i.id = l.invoice_id
         JOIN encounters e ON e.id = i.encounter_id WHERE e.clinic_id = $1 ORDER BY l.description`, [cid]),
    q(`SELECT a.*, row_to_json(p) AS patient FROM actions a
         JOIN encounters e ON e.id = a.encounter_id JOIN patients p ON p.id = e.patient_id
        WHERE e.clinic_id = $1 AND a.status <> 'done' ORDER BY a.updated_at`, [cid]),
  ]);
  res.json({
    followups: followups.rows.map((f) => ({ ...f, slot: toIst(f.slot) })),
    invoices: invoices.rows.map((inv) => {
      const own = lines.rows.filter((l) => l.invoice_id === inv.id);
      return { ...inv, lines: own, total: own.reduce((s, l) => s + (l.amount || 0), 0) };
    }),
    pending_actions: pending.rows,
  });
}));

app.get('/slots', allow('staff', 'assistant'), wrap(async (req, res) => {
  const date = req.query.date;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date || '')) throw new HttpError(400, 'date must be YYYY-MM-DD');
  const { rows: taken } = await q(
    `SELECT slot FROM followups WHERE slot IS NOT NULL UNION SELECT slot FROM blocked_slots`);
  const takenSet = new Set(taken.map((r) => new Date(r.slot).getTime()));
  res.json(slotsFor(date).map((s) => ({ start: s, available: !takenSet.has(new Date(s).getTime()) })));
}));

app.post('/followups/:id/book', allow('staff'), wrap(async (req, res) => {
  const { slot } = req.body;
  if (typeof slot !== 'string' || !/^\d{4}-\d{2}-\d{2}T/.test(slot)) throw new HttpError(400, 'Choose a slot');
  const onGrid = slotsFor(slot.slice(0, 10)).some((s) => new Date(s).getTime() === new Date(slot).getTime());
  if (!onGrid) throw new HttpError(400, 'Not a clinic appointment slot');
  const { rows: [f] } = await q(
    `SELECT f.* FROM followups f JOIN encounters e ON e.id = f.encounter_id WHERE f.id = $1 AND e.clinic_id = $2`,
    [req.params.id, req.user.clinic_id]);
  if (!f) throw new HttpError(404, 'Follow-up not found');
  const date = slot.slice(0, 10);
  const alternatives = async () => {
    const { rows: taken } = await q('SELECT slot FROM followups WHERE slot IS NOT NULL UNION SELECT slot FROM blocked_slots');
    const t = new Set(taken.map((r) => new Date(r.slot).getTime()));
    // Fall forward to the next days when the requested day is full.
    const out = [];
    for (let d = 0; d < 7 && out.length < 4; d++) {
      const day = new Date(Date.parse(`${date}T00:00:00Z`) + d * 86400000).toISOString().slice(0, 10);
      out.push(...slotsFor(day).filter((s) => !t.has(new Date(s).getTime())));
    }
    return out.slice(0, 4);
  };
  const { rows: [blocked] } = await q('SELECT 1 FROM blocked_slots WHERE slot = $1', [slot]);
  if (blocked) throw new HttpError(409, 'That slot is no longer available', { alternatives: await alternatives() });
  try {
    const { rows: [booked] } = await q(
      `UPDATE followups SET slot = $2, status = 'booked', booked_by = $3, booked_at = now() WHERE id = $1 RETURNING *`,
      [f.id, slot, req.user.id]);
    await audit(req, 'book_followup', f.encounter_id, f.id);
    res.json({ ...booked, slot: toIst(booked.slot) });
  } catch (err) {
    if (err.code === '23505') throw new HttpError(409, 'That slot is no longer available', { alternatives: await alternatives() });
    throw err;
  }
}));

app.patch('/invoice-lines/:id', allow('staff'), wrap(async (req, res) => {
  const amount = req.body.amount;
  const confirmed = req.body.confirmed;
  if (amount != null && (!Number.isInteger(amount) || amount < 0 || amount > 10_000_000)) {
    throw new HttpError(400, 'Amount must be a whole number of rupees');
  }
  if (confirmed != null && typeof confirmed !== 'boolean') throw new HttpError(400, 'confirmed must be true or false');
  const { rows: [line] } = await q(
    `UPDATE invoice_lines l SET amount = COALESCE($2, l.amount), confirmed = COALESCE($3, l.confirmed)
       FROM invoices i JOIN encounters e ON e.id = i.encounter_id
      WHERE l.id = $1 AND i.id = l.invoice_id AND e.clinic_id = $4 AND i.status = 'draft'
        AND ($3::boolean IS NOT TRUE OR COALESCE($2::int, l.amount) IS NOT NULL)
      RETURNING l.*`,
    [req.params.id, amount ?? null, confirmed ?? null, req.user.clinic_id]);
  if (!line) {
    const { rows: [exists] } = await q('SELECT amount FROM invoice_lines WHERE id = $1', [req.params.id]);
    if (exists && confirmed && exists.amount == null) throw new HttpError(400, 'Set an amount before confirming');
    throw new HttpError(404, 'Line not found or invoice already issued');
  }
  res.json(line);
}));

app.post('/invoices/:id/issue', allow('staff'), wrap(async (req, res) => {
  const inv = await tx(async (c) => {
    const { rows: [i] } = await c.query(
      `SELECT i.* FROM invoices i JOIN encounters e ON e.id = i.encounter_id WHERE i.id = $1 AND e.clinic_id = $2 FOR UPDATE OF i`,
      [req.params.id, req.user.clinic_id]);
    if (!i) throw new HttpError(404, 'Invoice not found');
    if (i.status === 'unpaid') return i;
    const { rows: [u] } = await c.query(
      'SELECT count(*)::int AS n FROM invoice_lines WHERE invoice_id = $1 AND NOT confirmed', [i.id]);
    if (u.n) throw new HttpError(409, `${u.n} line(s) still need staff confirmation`);
    const { rows: [issued] } = await c.query(
      `UPDATE invoices SET status = 'unpaid', issued_at = now(), issued_by = $2 WHERE id = $1 RETURNING *`, [i.id, req.user.id]);
    return issued;
  });
  await audit(req, 'issue_invoice', inv.encounter_id, inv.id);
  res.json(inv);
}));

app.use((err, _req, res, _next) => {
  if (err instanceof HttpError) return res.status(err.status).json({ error: err.message, ...err.extra });
  // Postgres input errors: bad uuid/date/number, check-constraint violations.
  if (['22P02', '22007', '22008', '22003', '23514'].includes(err.code)) {
    return res.status(400).json({ error: 'Invalid input' });
  }
  if (err instanceof SyntaxError || err.name === 'MulterError') return res.status(400).json({ error: 'Invalid request' });
  console.error(err.message);
  res.status(500).json({ error: 'Something went wrong on the server' });
});

// Live WebSocket sessions reuse the same role, status and consent checks as /chunks.
async function authorizeLive(encounterId, userId) {
  const { rows: [user] } = userId ? await q('SELECT * FROM users WHERE id = $1', [userId]) : { rows: [] };
  if (!user) throw new HttpError(401, 'Unknown user');
  const req = { params: { id: encounterId }, user };
  const { e, phase } = await recordingEncounter(req);
  const { rows: [{ max }] } = await q('SELECT COALESCE(MAX(seq), 0) AS max FROM turns WHERE encounter_id = $1', [e.id]);
  await q('INSERT INTO audit_log (user_id, role, action, encounter_id) VALUES ($1,$2,$3,$4)', [user.id, user.role, `live_${phase}`, e.id]);
  return { encounterId: e.id, phase, language: e.language, seqBase: (Math.floor(max / 100000) + 1) * 100000 };
}

await migrate();
const server = app.listen(config.port, () => {
  console.log(`Clinic Voice API on :${config.port} — mode=${mode()} stt=${sttProvider() || 'none'} llm=${hasLlm() ? config.claudeModel : 'rules'}`);
});

attachLive(server, {
  authorize: authorizeLive,
  transcribeSegment: (file, language, phase, context) => {
    if (!hasStt()) throw new Error('Speech-to-text is not configured (demo mode)');
    return transcribeChunk(file, language, phase, context);
  },
  saveTurns: insertTurns,
  draftPreview: async (encounterId, phase) => {
    const { rows } = await q('SELECT * FROM turns WHERE encounter_id = $1 ORDER BY seq', [encounterId]);
    return previewDraft(rows, phase);
  },
  uploadDir: UPLOAD_DIR,
});
