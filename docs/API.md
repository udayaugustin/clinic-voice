# Clinic Voice API — v2 (two-stage visit)

Base URL `http://localhost:4000`. Every request except `/health` and `/users` sends `x-user-id`.
Errors: `{ "error": "message" }`. Dates `YYYY-MM-DD`; timestamps ISO with `+05:30`.

Users: `u_assistant` (Priya, front desk attendant, role `assistant`), `u_doctor` (Dr. Meena, role `doctor`), `u_staff` (Ravi, billing and appointments, role `staff`).

## Visit lifecycle
```
intake ──stop──► intake_review ──save──► waiting ──doctor start──► consulting ──stop──► review ──sign──► signed
(attendant records)  (attendant checks form)  (in doctor queue)   (doctor records)    (doctor checks form)
```

## Objects
**Encounter**
```json
{ "id", "status", "visit_date", "language",
  "patient": null | { "id","name","age","gender","dob","phone","mrn" },
  "consent": { "patient": true, "relative": null, "doctor": true },
  "turns": [Turn], "items": [Item], "actions": [Action], "notes": [Note],
  "signed_at", "signed_by" }
```
**Turn**: one utterance. Each 10-second chunk produces 0..n turns.
```json
{ "id", "phase": "intake"|"consult", "chunk": 3, "seq": 302,
  "speaker_role": "attendant"|"doctor"|"patient"|"relative"|"unknown",
  "original_text", "original_lang", "translation_en", "translation_edited",
  "status": "ok"|"failed", "error" }
```
**Item**: one filled form field. A field can have several items, for example two medicines.
```json
{ "id", "phase": "intake"|"consult", "field": "<field key>", "category": "<same as field>",
  "subject": "patient"|"relative", "subject_label",
  "text": "display value",
  "details": { ...field-specific },
  "source_turn_id", "original_phrase", "translation_phrase",
  "flagged", "flag_reason",
  "review_status": "pending"|"accepted"|"edited"|"omitted",   // UI: pending / Agree / Edited / Disagree
  "edited_text", "clinician_added" }
```

### Intake form fields (`phase: "intake"`), in display order
| field | details |
|---|---|
| `name` | `{}` (text = full name) |
| `age` | `{ "years": 68 }` |
| `gender` | `{}` |
| `phone` | `{}` |
| `allergy` | `{ "allergen", "allergy_status": "present"|"denied"|"unknown", "reaction" }` (subject may be relative → flagged) |
| `current_medication` | `{ "name", "dose", "frequency" }` |
| `reason` | `{}` (reason for visit, in the patient's words) |
| `vitals` | `{ "bp": "130/85", "temperature": "98.6 F", "weight": "62 kg", "pulse": "78" }` (any subset) |

### Consult form fields (`phase: "consult"`), in display order
| field | label in UI | details |
|---|---|---|
| `chief_complaint` | Chief complaint | `{}` |
| `history` | Symptoms & history | `{}` |
| `examination` | Examination | `{}` |
| `diagnosis` | Diagnosis / assessment | `{}` |
| `treatment_given` | Treatment given today | `{ "service", "fee_code" }` (billable) |
| `medication` | Medicines prescribed | `{ "name", "dose", "frequency", "duration", "instructions" }` |
| `test` | Tests ordered | `{ "condition"? }` (conditional → flagged) |
| `concern` | Patient's other concerns | `{}` |
| `follow_up` | Follow-up | `{ "interval_text", "proposed_date" }` (vague → flagged, no date) |

## Endpoints
- `GET /health` → `{ ok, mode, stt, stt_provider, llm, today, chunk_seconds: 10 }`
- `GET /users`
- `GET /patients?q=` (assistant, doctor) → `[Patient]`

**Front desk (assistant)**
- `POST /encounters` `{ patient_id: "p_x" | null, language, consent }` → Encounter, status `intake`. `patient_id: null` means a new patient. If consent is declined, send `manual_note` and the status becomes `intake_review` with no recording.
- `POST /encounters/:id/chunks` multipart: `audio` (wav/m4a/webm), `chunk` (int, 0-based), `language`. Allowed while status is `intake` (assistant) or `consulting` (doctor). Returns `{ turns: [Turn] }`, the new turns from that chunk. On speech-to-text failure it returns one `failed` turn, so the gap stays visible. Silence returns `{ turns: [] }`.
- `POST /encounters/:id/demo-script` → appends the scripted turns for the **current phase** (intake or consult) → Encounter.
- `POST /encounters/:id/turns/text` `{ speaker_role, original_text, original_lang, translation_en? }` → Turn (typed fallback, current phase).
- `POST /encounters/:id/intake/finish` → fills intake items, status `intake_review` → Encounter.
- `PATCH /items/:id` `{ review_status, edited_text? }`. The assistant may edit intake items while in `intake_review`. The doctor may edit consult items in `review`, and may also edit intake allergy items in `review`.
- `POST /encounters/:id/items` `{ field, text, subject? }` → adds a typed item to the current form.
- `POST /encounters/:id/intake/save` `{ name?, age?, gender?, phone? }` (optional overrides) → creates the patient if new, else updates their phone, age and gender. Status becomes `waiting`. 409 if a new patient has no name.

**Doctor**
- `GET /encounters?status=waiting|review|signed` → `[{ id, status, visit_date, patient, reason, flagged_count, item_count, allergy_summary }]`
- `GET /encounters/:id` → Encounter. Staff get 403.
- `POST /encounters/:id/consult/start` → status `consulting`.
- `POST /encounters/:id/chunks`: same as above, during `consulting`.
- `POST /encounters/:id/consult/finish` → fills consult items, status `review`.
- `PATCH /turns/:id` `{ translation_edited }` (in review)
- `POST /encounters/:id/approve` `{ simulate_billing_failure? }` → 409 while flagged items are pending. Idempotent.
- `POST /actions/:id/retry`

**Staff**: unchanged. `GET /queue`, `GET /slots?date=`, `POST /followups/:id/book`, `PATCH /invoice-lines/:id`, `POST /invoices/:id/issue`.

## Live streaming (v3): `WS /live`

This is the preferred way to capture. The app streams raw audio; the server cuts it at natural pauses, transcribes each utterance in parallel and pushes results back. The chunk upload endpoint remains as a fallback.

Connect: `ws://localhost:4000/live?encounter=<id>&user=<user id>`. The server checks role and status exactly as for `/chunks`.

**Client → server**
- Binary frames: raw **PCM 16-bit little-endian, 16 kHz, mono**. Send each frame as the recorder delivers it (~20–100 ms).
- Text `{"type":"pause"}` / `{"type":"resume"}`. A pause flushes the current utterance.
- Text `{"type":"stop"}` flushes the last utterance and waits for all transcriptions, then replies `{"type":"stopped"}`. After that the client calls `.../intake/finish` or `.../consult/finish` over HTTP.

**Server → client** (JSON text frames)
- `{"type":"ready", "phase":"intake"|"consult"}`
- `{"type":"level", "speaking": true|false}`: voice-activity state, for the UI's "listening / hearing speech" indicator.
- `{"type":"segment", "id": 7, "state": "transcribing", "seconds": 3.2}`: an utterance was cut and sent for transcription. Show a placeholder.
- `{"type":"turns", "segment": 7, "turns": [Turn]}`: the transcribed turns for that utterance. Replace the placeholder. Segments may finish out of order; order by `turn.seq`.
- `{"type":"segment_failed", "id": 7, "turn": Turn}`: a gap card.
- `{"type":"draft", "phase", "items": [Item-like, unsaved], "at": iso}`: the **live draft**, re-computed in the background every few new turns while recording. Show it as a "Filling in…" preview of the form. These items have no ids and are not saved.
- `{"type":"stopped"}`
- `{"type":"error", "error": "..."}`

**Finish = agent pipeline.** `POST .../intake/finish` and `.../consult/finish` now run three steps:
1. **Draft:** Claude fills the form.
2. **Verify:** a second Claude pass checks every item against its source turn. It drops unsupported or invented items, fixes wrong attribution, negation or numbers, and flags anything uncertain.
3. **Rules:** source-turn check, date maths and fee matching.

Items carry `details.verified: true` and, when the verifier changed them, `details.verifier_note`. The response is unchanged (Encounter).
