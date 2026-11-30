import express from 'express';
import cors from 'cors';
import multer from 'multer';
import { mkdirSync } from 'node:fs';
import { config, hasLlm, hasStt, mode, sttProvider } from './config.js';
import { migrate, q, tx } from './db/index.js';
import { HttpError, approveEncounter, runAction } from './approve.js';
import { buildDraft } from './extract/index.js';
import { transcribe } from './stt.js';
import { translateText } from './sarvam.js';
import { DEMO_TURNS, DEMO_VISIT_DATE } from './demo.js';
import { slotsFor, todayLocal } from './dates.js';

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

async function loadEncounter(id, clinicId) {
  const { rows: [e] } = await q(
    `SELECT e.*, row_to_json(p) AS patient, json_build_object('id', d.id, 'name', d.name) AS doctor,
            CASE WHEN s.id IS NULL THEN NULL ELSE json_build_object('id', s.id, 'name', s.name) END AS signer
       FROM encounters e JOIN patients p ON p.id = e.patient_id JOIN users d ON d.id = e.doctor_id
       LEFT JOIN users s ON s.id = e.signed_by
      WHERE e.id = $1 AND e.clinic_id = $2`, [id, clinicId]);
  if (!e) throw new HttpError(404, 'Visit not found');
  const [turns, items, actions, notes] = await Promise.all([
    q('SELECT *, audio_path IS NOT NULL AS has_audio FROM turns WHERE encounter_id = $1 ORDER BY seq', [id]),
    q('SELECT * FROM draft_items WHERE encounter_id = $1 ORDER BY sort', [id]),
    q('SELECT * FROM actions WHERE encounter_id = $1 ORDER BY id', [id]),
    q('SELECT * FROM notes WHERE encounter_id = $1 ORDER BY version', [id]),
  ]);
  delete e.patient.clinic_id;
  return {
    id: e.id, patient: e.patient, doctor: e.doctor, visit_date: e.visit_date, language: e.language,
    consent: e.consent, manual_note: e.manual_note, status: e.status, signed_at: e.signed_at, signed_by: e.signer,
    turns: turns.rows.map(({ audio_path, ...t }) => t), items: items.rows, actions: actions.rows, notes: notes.rows,
  };
}

async function nextSeq(client, encounterId) {
  const { rows: [r] } = await client.query(
    'SELECT COALESCE(MAX(seq), 0) + 1 AS seq FROM turns WHERE encounter_id = $1', [encounterId]);
  return r.seq;
}

async function capturingEncounter(req) {
  const { rows: [e] } = await q('SELECT * FROM encounters WHERE id = $1 AND clinic_id = $2', [req.params.id, req.user.clinic_id]);
  if (!e) throw new HttpError(404, 'Visit not found');
  if (e.status !== 'capturing') throw new HttpError(409, 'Visit is no longer capturing');
  if (!consentGiven(e.consent)) throw new HttpError(409, 'Recording needs consent from every participant');
  return e;
}

// null means that participant is not present; only an explicit false is a decline.
const consentGiven = (c = {}) => c.patient === true && c.doctor !== false && !Object.values(c).includes(false);

// Timestamps leave the API in IST so slot strings compare equal on the client.
const toIst = (d) => {
  if (!d) return d;
  const ist = new Date(new Date(d).getTime() + 330 * 60000).toISOString().slice(0, 19);
  return `${ist}+05:30`;
};

app.get('/health', (_req, res) =>
  res.json({ ok: true, mode: mode(), stt: hasStt(), stt_provider: sttProvider(), llm: hasLlm(), today: todayLocal() }));

app.get('/users', wrap(async (_req, res) => {
  res.json((await q('SELECT id, name, role FROM users ORDER BY role')).rows);
}));

app.use(wrap(auth));

app.get('/patients', allow('assistant', 'doctor', 'staff'), wrap(async (req, res) => {
  const term = `%${(req.query.q || '').trim()}%`;
  const { rows } = await q(
    `SELECT id, name, dob, phone, mrn FROM patients
      WHERE clinic_id = $1 AND (name ILIKE $2 OR phone ILIKE $2 OR mrn ILIKE $2) ORDER BY name LIMIT 20`,
    [req.user.clinic_id, term]);
  res.json(rows);
}));

app.post('/encounters', allow('assistant'), wrap(async (req, res) => {
  const { patient_id, doctor_id = 'u_doctor', language = 'ta-IN', consent = {}, visit_date, manual_note } = req.body;
  const { rows: [p] } = await q('SELECT id FROM patients WHERE id = $1 AND clinic_id = $2', [patient_id, req.user.clinic_id]);
  if (!p) throw new HttpError(400, 'Select a patient first');
  const declined = !consentGiven(consent);
  if (declined && !manual_note) throw new HttpError(400, 'Someone declined recording — add a manual note instead');
  const { rows: [e] } = await q(
    `INSERT INTO encounters (clinic_id, patient_id, doctor_id, assistant_id, visit_date, language, consent, manual_note, status)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`,
    [req.user.clinic_id, patient_id, doctor_id, req.user.id, visit_date || todayLocal(), language, consent,
      declined ? manual_note : null, declined ? 'review' : 'capturing']);
  await audit(req, 'create_visit', e.id);
  res.status(201).json(await loadEncounter(e.id, req.user.clinic_id));
}));

app.get('/encounters', allow('assistant', 'doctor'), wrap(async (req, res) => {
  const params = [req.user.clinic_id];
  let where = 'e.clinic_id = $1';
  if (req.query.status) { params.push(req.query.status); where += ` AND e.status = $${params.length}`; }
  const { rows } = await q(
    `SELECT e.id, e.visit_date, e.status, e.created_at, row_to_json(p) AS patient,
            (SELECT count(*)::int FROM draft_items i WHERE i.encounter_id = e.id AND i.flagged AND i.review_status = 'pending') AS flagged_count,
            (SELECT count(*)::int FROM draft_items i WHERE i.encounter_id = e.id) AS item_count
       FROM encounters e JOIN patients p ON p.id = e.patient_id
      WHERE ${where} ORDER BY e.created_at DESC LIMIT 50`, params);
  res.json(rows);
}));

app.get('/encounters/:id', allow('assistant', 'doctor'), wrap(async (req, res) => {
  const enc = await loadEncounter(req.params.id, req.user.clinic_id);
  await audit(req, 'view_visit', enc.id);
  res.json(enc);
}));

app.post('/encounters/:id/turns', allow('assistant'), upload.single('audio'), wrap(async (req, res) => {
  const e = await capturingEncounter(req);
  const speaker = req.body.speaker_role || 'unknown';
  const language = req.body.language || e.language;
  let result = null;
  let error = null;
  if (!req.file) error = 'No audio received';
  else if (!hasStt()) error = 'Speech-to-text is not configured (demo mode)';
  else {
    try { result = await transcribe(req.file.path, language); } catch (err) { error = err.message; }
  }
  const turn = await tx(async (c) => {
    const seq = await nextSeq(c, e.id);
    const { rows: [t] } = await c.query(
      `INSERT INTO turns (encounter_id, seq, speaker_role, original_text, original_lang, translation_en, status, error, audio_path)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING *, audio_path IS NOT NULL AS has_audio`,
      [e.id, seq, speaker, result?.original_text ?? null, result?.original_lang ?? language,
        result?.translation_en ?? null, error ? 'failed' : 'ok', error, req.file?.path ?? null]);
    return t;
  });
  delete turn.audio_path;
  res.json(turn);
}));

app.post('/encounters/:id/turns/text', allow('assistant'), wrap(async (req, res) => {
  const e = await capturingEncounter(req);
  const { speaker_role = 'unknown', original_text, original_lang = e.language } = req.body;
  if (!original_text?.trim()) throw new HttpError(400, 'Text is required');
  let translation = req.body.translation_en;
  if (!translation) {
    if (original_lang === 'en-IN') translation = original_text;
    else if (config.sarvamKey) translation = await translateText(original_text, original_lang).catch(() => null);
  }
  const turn = await tx(async (c) => {
    const seq = await nextSeq(c, e.id);
    const { rows: [t] } = await c.query(
      `INSERT INTO turns (encounter_id, seq, speaker_role, original_text, original_lang, translation_en)
       VALUES ($1,$2,$3,$4,$5,$6) RETURNING *, false AS has_audio`,
      [e.id, seq, speaker_role, original_text.trim(), original_lang, translation]);
    return t;
  });
  delete turn.audio_path;
  res.json(turn);
}));

app.post('/encounters/:id/demo-script', allow('assistant'), wrap(async (req, res) => {
  const e = await capturingEncounter(req);
  await tx(async (c) => {
    await c.query('UPDATE encounters SET visit_date = $2 WHERE id = $1', [e.id, DEMO_VISIT_DATE]);
    for (const t of DEMO_TURNS) {
      const seq = await nextSeq(c, e.id);
      await c.query(
        `INSERT INTO turns (encounter_id, seq, speaker_role, original_text, original_lang, translation_en)
         VALUES ($1,$2,$3,$4,$5,$6)`,
        [e.id, seq, t.speaker_role, t.original_text, t.original_lang, t.translation_en]);
    }
  });
  res.json(await loadEncounter(e.id, req.user.clinic_id));
}));

app.patch('/turns/:id', allow('doctor'), wrap(async (req, res) => {
  const { rows: [t] } = await q(
    `UPDATE turns t SET translation_edited = $2 FROM encounters e
      WHERE t.id = $1 AND e.id = t.encounter_id AND e.clinic_id = $3 AND e.status = 'review'
      RETURNING t.*, t.audio_path IS NOT NULL AS has_audio`,
    [req.params.id, req.body.translation_edited || null, req.user.clinic_id]);
  if (!t) throw new HttpError(404, 'Turn not found or visit already signed');
  await audit(req, 'edit_translation', t.encounter_id, t.id);
  delete t.audio_path;
  res.json(t);
}));

app.get('/turns/:id/audio', allow('assistant', 'doctor'), wrap(async (req, res) => {
  const { rows: [t] } = await q(
    `SELECT t.audio_path FROM turns t JOIN encounters e ON e.id = t.encounter_id
      WHERE t.id = $1 AND e.clinic_id = $2`, [req.params.id, req.user.clinic_id]);
  if (!t?.audio_path) throw new HttpError(404, 'No audio retained for this turn');
  res.type('audio/wav').sendFile(`${t.audio_path}.16k.wav`);
}));

app.post('/encounters/:id/finish', allow('assistant'), wrap(async (req, res) => {
  const { rows: [e] } = await q('SELECT * FROM encounters WHERE id = $1 AND clinic_id = $2', [req.params.id, req.user.clinic_id]);
  if (!e) throw new HttpError(404, 'Visit not found');
  if (e.status !== 'capturing') throw new HttpError(409, 'Visit already finished');
  const { rows: turns } = await q('SELECT * FROM turns WHERE encounter_id = $1 ORDER BY seq', [e.id]);
  if (!turns.some((t) => t.status === 'ok')) throw new HttpError(400, 'No transcript turns captured yet');
  // Atomic claim so parallel finishes run extraction only once.
  const { rowCount } = await q(
    `UPDATE encounters SET status = 'extracting' WHERE id = $1 AND status = 'capturing'`, [e.id]);
  if (!rowCount) throw new HttpError(409, 'Visit already finished');
  try {
    const engine = await tx((c) => buildDraft(c, e, turns));
    await q(`UPDATE encounters SET status = 'review' WHERE id = $1 AND status = 'extracting'`, [e.id]);
    await audit(req, 'finish_capture', e.id, engine);
  } catch (err) {
    await q(`UPDATE encounters SET status = 'capturing' WHERE id = $1 AND status = 'extracting'`, [e.id]);
    throw err;
  }
  res.json(await loadEncounter(e.id, req.user.clinic_id));
}));

app.patch('/items/:id', allow('doctor'), wrap(async (req, res) => {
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
      WHERE i.id = $1 AND e.id = i.encounter_id AND e.clinic_id = $6 AND e.status = 'review'
      RETURNING i.*`,
    [req.params.id, review_status ?? null, edited_text ?? null, subject ?? null, details ?? null, req.user.clinic_id]);
  if (!item) throw new HttpError(404, 'Item not found or visit already signed');
  await audit(req, `item_${item.review_status}`, item.encounter_id, item.id);
  res.json(item);
}));

app.post('/encounters/:id/items', allow('doctor'), wrap(async (req, res) => {
  const { category, text, subject = 'patient', details = {} } = req.body;
  if (!category || !text?.trim()) throw new HttpError(400, 'Category and text are required');
  const { rows: [item] } = await q(
    `INSERT INTO draft_items (encounter_id, category, subject, subject_label, text, details, clinician_added, review_status, sort)
     SELECT e.id, $2, $3, $4, $5, $6, true, 'accepted', 900 FROM encounters e
      WHERE e.id = $1 AND e.clinic_id = $7 AND e.status = 'review' RETURNING *`,
    [req.params.id, category, subject, subject === 'patient' ? 'Patient' : 'Relative', text.trim(), details, req.user.clinic_id]);
  if (!item) throw new HttpError(404, 'Visit not found or not in review');
  await audit(req, 'item_added', req.params.id, item.id);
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
    return slotsFor(date).filter((s) => !t.has(new Date(s).getTime())).slice(0, 4);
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

await migrate();
app.listen(config.port, () => {
  console.log(`Clinic Voice API on :${config.port} — mode=${mode()} stt=${sttProvider() || 'none'} llm=${hasLlm() ? config.claudeModel : 'rules'}`);
});
