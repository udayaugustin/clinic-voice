# Clinic Voice — the visit note that writes itself

A voice-first assistant for one outpatient visit in an Indian clinic. With everyone's consent it records the consultation turn by turn in **Tamil or English**, translates it, and drafts a source-linked note. The doctor reviews flagged items once and signs. Signing creates the patient record, a follow-up task and a draft bill, so the front desk never re-keys a paper note.

Built for the *voice-first prototype for India* hackathon — theme: **Healthcare access**.

## What it does

| Role | Screen | What happens |
|---|---|---|
| Clinic assistant | **Visit capture** | Find the patient and confirm two identifiers, record consent, tap who is speaking (Doctor / Patient / Relative) and record each turn. Every turn shows the original wording beside its English translation. |
| Doctor | **Review & sign** | The draft is grouped into Summary, Allergies, Treatment, Tests and Follow-up, with flagged items first. Each row has Accept / Edit / Omit / View source. Signing is blocked until every flagged item has a decision. |
| Front desk | **Staff queue** | Book the follow-up slot (a taken slot shows alternatives). Confirm the bill against the clinic fee list, issue an unpaid demo invoice, and retry any failed action. |

### Safety rules enforced
- **Attribution:** a relative's allergy stays with the relative, never the patient.
- **Allergies** are *present*, *denied* or *unknown*. If the patient's allergies never come up, no allergy item is created.
- **Treatment given today is billable; planned care is not.** A requested test never creates a charge.
- **Tests come only from an explicit doctor request,** never from a diagnosis. Conditional requests are flagged.
- **Follow-up:** "come back in two weeks" becomes a date counted from the local visit date (1 Dec → 15 Dec). Vague timing is flagged.
- **Every draft item cites its source turn.** Items without a real source are dropped.
- **Approval is idempotent.** Signing twice or retrying a failed billing write still produces exactly one note, one task and one invoice.
- **Role checks run on the server.** An audit log records who viewed, edited or approved a visit, and never stores transcript text.

## Architecture

```
Flutter app (iPhone + web)  ──►  Node/Express API  ──►  Postgres
  Assistant · Doctor · Staff        │
                                    ├─ Speech-to-text: Sarvam saaras:v4 (Tamil/Tanglish)
                                    │                  or Gemini 4 Hydrogen via OpenRouter
                                    └─ Extraction:     Claude Sonnet 5.5 (structured output)
                                                       or the built-in rules engine (no key)
```

## Run it — no keys needed

Without API keys the server runs in **demo mode**. It loads the scripted visit with the **Load demo script** button, and a rules engine produces the draft.

### Option A: Docker
```bash
docker compose up --build        # Postgres + API on http://localhost:4000
```

### Option B: local Postgres
```bash
createdb clinic_voice
cd server && cp .env.example .env && npm install
npm run db:reset                 # schema + fictional clinic, staff, patients, fee list
npm start                        # http://localhost:4000
```

### The app
```bash
cd app
flutter pub get
flutter run -d chrome            # web
flutter run -d "iPhone 17 Pro"   # iOS simulator (uses the Mac microphone)
```
Choose a role on the login screen. The server URL can be changed there. It defaults to `http://localhost:4000`.

### Live mode (optional keys)
Add keys to `server/.env`:
```
ANTHROPIC_API_KEY=...            # Claude extraction
SARVAM_API_KEY=...               # preferred Tamil speech-to-text
OPENROUTER_API_KEY=...           # fallback speech-to-text (Gemini)
```

## Demo script (3 minutes)
Fictional visit on **1 December**:
1. A relative says: *"I get a rash with penicillin."*
2. The patient says in Tamil: *"ரெண்டு வாரமா ரொம்ப சோர்வா இருக்கு"* ("very tired for two weeks"), then *"எனக்கு ஏதாவது அலர்ஜி இருக்கான்னு தெரியல"* ("I don't know if I have any allergies").
3. The doctor says: *"We changed the dressing today. Please get a blood count and come back in two weeks."*

**Expected result:** the penicillin allergy is attributed to the relative and flagged, and the patient's allergy status is *unknown* and flagged. Treatment shows one dressing change, tests show a CBC with no charge, and follow-up is set for **15 Dec**. Staff book a slot (10:00 is taken, so alternatives appear), confirm the ₹350 dressing charge and issue the **unpaid** demo invoice.

## Tests and evaluation
```bash
cd server
npm test              # end-to-end acceptance: demo visit, sign-before-approval check,
                      # sign twice + simulated billing failure + retry -> exactly one of each
node test/eval.js     # clinical fidelity: 5 scripted visits vs answer key (fixtures/visits.json)
```
Current results: **5/5 visits** match the answer key with both Claude and the keyless rules engine. The five visits cover a negation, overlapping speakers, a conditional test, an uncertain date, and treatment done elsewhere versus today. The acceptance test passes in live and demo mode.

`fixtures/audio/` holds synthetic Tamil and English clips for testing speech-to-text.

## Data and privacy
All patients, staff and recordings are **fictional**. Audio and transcript text are kept out of logs. Before a real pilot we would agree consent, retention, deletion and speech-provider data handling with the clinic, aligned with India's DPDP Act 2023, and add TLS plus encryption at rest.

## Repository
```
app/        Flutter app (iOS + web)
server/     Node API, Postgres schema/seed, extraction, tests
fixtures/   scripted visits + answer key, synthetic audio
docs/       API contract, pitch deck (PDF + PPTX)
```
