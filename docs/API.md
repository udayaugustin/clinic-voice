# Clinic Visit Assistant — API contract

Base URL: `http://localhost:4000` (iOS simulator and web both reach the Mac's localhost).
All requests except `GET /health` and `GET /users` send header `x-user-id: <user id>`.
The server enforces roles; a wrong role returns `403 {"error": "..."}`.
Errors are always `{ "error": "message" }` with a 4xx/5xx status.
Dates are `YYYY-MM-DD`; timestamps are ISO 8601.

## Roles and seeded users
| id | name | role |
|---|---|---|
| `u_assistant` | Priya (Clinic assistant) | assistant |
| `u_doctor` | Dr. Meena Raman | doctor |
| `u_staff` | Ravi (Front desk) | staff |

## Health / session
- `GET /health` → `{ ok: true, mode: "live" | "demo", stt: bool, llm: bool }`
  `demo` means no Sarvam/Anthropic keys: audio turns are rejected, scripted turns and rule-based extraction are used.
- `GET /users` → `[{ id, name, role }]`

## Patients (assistant)
- `GET /patients?q=<text>` → `[{ id, name, dob, phone, mrn }]`
- Patient identity is confirmed in the app by matching **two identifiers** (name + DOB or phone).

## Encounters
Encounter object:
```json
{
  "id": "uuid", "patient": {Patient}, "doctor": {id,name}, "visit_date": "2026-12-01",
  "language": "ta-IN" | "en-IN",
  "consent": { "patient": true, "relative": true, "doctor": true },
  "manual_note": null | "text",
  "status": "capturing" | "extracting" | "review" | "signed",
  "signed_at": null | ts, "signed_by": null | {id,name},
  "turns": [Turn], "items": [DraftItem], "actions": [Action], "notes": [Note]
}
```
Turn:
```json
{ "id": "uuid", "seq": 1, "speaker_role": "doctor"|"patient"|"relative"|"unknown",
  "original_text": "எனக்கு ...", "original_lang": "ta-IN",
  "translation_en": "I get a rash...", "translation_edited": null | "corrected text",
  "status": "ok" | "failed", "error": null, "created_at": ts, "has_audio": bool }
```
DraftItem:
```json
{ "id": "uuid", "category": "summary"|"symptom"|"assessment"|"allergy"|"treatment_given"|"test"|"follow_up",
  "subject": "patient" | "relative", "subject_label": "Patient" | "Relative (daughter)",
  "text": "Penicillin — rash (reported by relative about themselves)",
  "details": { "allergen": "penicillin", "allergy_status": "present"|"denied"|"unknown",
               "reaction": "rash", "interval_text": "two weeks", "proposed_date": "2026-12-15",
               "fee_code": "DRESS" },
  "source_turn_id": "uuid" | null, "original_phrase": "...", "translation_phrase": "...",
  "flagged": true, "flag_reason": "Allergy reported by relative — confirm who it applies to",
  "review_status": "pending"|"accepted"|"edited"|"omitted",
  "edited_text": null | "text", "clinician_added": false }
```
Action (one per approved output, stable id):
```json
{ "id": "<encounterId>:note" | "<encounterId>:followup" | "<encounterId>:billing",
  "kind": "note"|"followup"|"billing", "status": "pending"|"done"|"failed",
  "error": null | "text", "attempts": 1 }
```

### Endpoints
- `POST /encounters` (assistant) body `{ patient_id, doctor_id, language, consent, visit_date? }` → Encounter.
  If any consent is false, body may include `manual_note`; status goes straight to `review` with no capture.
- `GET /encounters?status=review` (doctor/assistant) → `[EncounterSummary {id, patient, visit_date, status, flagged_count, item_count}]`
- `GET /encounters/:id` → Encounter (full)
- `POST /encounters/:id/turns` (assistant) **multipart**: `audio` file (wav/m4a/webm), `speaker_role`, `language` (`ta-IN`|`en-IN`|`unknown`) → Turn.
  On STT failure the turn is saved with `status: "failed"` (the gap stays visible), HTTP 200.
- `POST /encounters/:id/turns/text` (assistant) JSON `{ speaker_role, original_text, original_lang, translation_en? }` → Turn
  (used by the scripted demo and typed notes; server translates if `translation_en` missing and keys exist).
- `POST /encounters/:id/demo-script` (assistant) → loads the fictional 1-December script turns → Encounter
- `PATCH /turns/:id` (doctor) `{ translation_edited }` → Turn (original kept)
- `POST /encounters/:id/finish` (assistant) → runs extraction, status → `review` → Encounter
- `PATCH /items/:id` (doctor) `{ review_status, edited_text? , subject?, details? }` → DraftItem
- `POST /encounters/:id/items` (doctor) `{ category, text, subject }` → DraftItem (`clinician_added: true`)
- `POST /encounters/:id/approve` (doctor) `{ simulate_billing_failure?: bool }` → Encounter
  409 if any flagged item is still `pending`. Idempotent: a second call creates nothing new; it only re-runs actions not `done`.
- `POST /actions/:id/retry` (doctor/staff) → Action

## Staff queue
- `GET /queue` (staff) →
```json
{ "followups": [ { "id", "encounter_id", "patient", "interval_text", "proposed_date",
                    "status": "open"|"booked", "slot": null | "2026-12-15T10:20:00+05:30" } ],
  "invoices": [ { "id", "encounter_id", "patient", "status": "draft"|"unpaid", "total": 350,
                  "lines": [ { "id", "description", "fee_code", "amount": 350 | null,
                               "confirmed": false, "flag": null | "No matching fee" } ] } ],
  "pending_actions": [Action] }
```
- `GET /slots?date=2026-12-15` → `[ { "start": ts, "available": bool } ]` (20-min slots 10:00–13:00 IST)
- `POST /followups/:id/book` `{ slot }` → Followup; `409 { error, alternatives: [ts] }` if taken
- `PATCH /invoice-lines/:id` `{ amount, confirmed: true }` → line
- `POST /invoices/:id/issue` → Invoice (`status: "unpaid"`); 409 if any line unconfirmed
