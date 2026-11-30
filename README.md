# Clinic Voice — the visit note that writes itself

A voice-first assistant for an outpatient visit in an Indian clinic, in **Tamil or English**. The visit is spoken, not typed, in two stages:

1. **Front desk intake.** The attendant asks the patient's name, age, phone, allergies, current medicines and reason for visit. The conversation is recorded continuously, a live transcript appears every ~10 seconds, and on **Stop** the **intake form fills itself**. The attendant checks it and sends the patient to the doctor.
2. **Doctor consultation.** The doctor sees the intake summary (allergies, reason, vitals) and taps **Start**. On **Stop** the **consultation note fills itself**: chief complaint, symptoms and history, examination, diagnosis, treatment given today, medicines (dose, frequency, duration), tests, the patient's other concerns and the follow-up date. The doctor marks each field **Agree / Edit / Disagree** and signs.

Signing creates the patient record, a follow-up task and a draft bill, so nobody re-keys a paper note.

Built for the *voice-first prototype for India* hackathon — theme: **Healthcare access**.

## What it does

| Role | Screens | What happens |
|---|---|---|
| Front desk (attendant) | **New / Existing patient → Consent → Live intake → Intake form** | Existing patients are confirmed with two identifiers. Speakers (Attendant, Patient, Relative) are detected automatically, and each line shows the Tamil original beside its English translation. New patients get a record when the form is saved. |
| Doctor | **Waiting list → Start consultation → Live transcript → Consultation note → Sign** | Flagged fields come first. Every field links to the exact words it came from. *Agree to all remaining* plus Sign keeps review to a minute. |
| Billing & appointments | **Staff queue** | Book the follow-up slot (a taken slot offers the next free times). Confirm the bill against the clinic fee list, issue an unpaid demo invoice, and retry any failed action. |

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
Flutter app (iPhone + web)  ──10 s audio chunks──►  Node/Express API  ──►  Postgres
  Front desk · Doctor · Staff                           │
                                                        ├─ Speech-to-text + speaker detection:
                                                        │    Gemini 3.1 Flash-Lite via OpenRouter (or Sarvam saaras:v4)
                                    └─ Extraction:     Claude Sonnet 5.5 (structured output)
                                                       or the built-in rules engine (no key)
```

## Low-latency capture and the checking agent
- **Streaming, not uploads.** The app streams raw 16 kHz audio over a WebSocket (`/live`). The server detects **natural pauses** (voice activity detection) and transcribes each utterance as soon as the speaker stops, several in parallel. Text appears about **3–5 s after each pause**, and words are never cut mid-sentence. If the socket can't connect, the app falls back to 10-second chunk uploads automatically.
- **Live draft.** While people talk, a fast model (Claude Haiku) keeps re-filling the form in the background, so the doctor watches the note take shape.
- **Agent on Stop.** The final form is built in three steps:
  1. **Draft:** Claude Sonnet fills the form, citing a source turn for every item.
  2. **Verify:** a second Claude pass checks each item against the transcript (attribution, negation, numbers, right field). It can remove an unsupported order but never invent one; anything doubtful is flagged for the human.
  3. **Rules:** source turns must exist, dates are computed from the local visit date, and charges come only from completed services on the clinic fee list.
- `node test/live-stream.js` streams a sample recording in real time and prints the per-utterance latency.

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
This is a fictional visit on **1 December**. See `docs/demo-video-script.md` for the shot list. The **Demo script** button loads the same lines instantly.

- **Intake:** the attendant asks in Tamil for name, age, phone and allergies. The patient (Lakshmi Sundaram, 68) *doesn't know* her allergies. Her daughter says *"I get a rash with penicillin"*, which stays the **relative's** allergy and is flagged. She takes amlodipine 5 mg. She has been tired for two weeks and has a leg wound. BP is 130/85.
- **Consultation:** the wound is clean and she looks pale (possible anaemia). The **dressing is changed today**. Ferrous sulphate 200 mg is prescribed twice a day after food for 30 days. A **blood count** is ordered, with follow-up **in two weeks (15 Dec)**. She worries about diabetes; that is recorded as a *concern*, not turned into a test order.
- **After signing:** staff see one ₹350 dressing charge and no charge for the test or medicine. They book 15 Dec (10:00 is taken, so alternatives appear) and issue the **unpaid** invoice.

## Tests and evaluation
```bash
cd server
npm test              # end-to-end: intake -> consult -> sign -> queues; sign blocked while flagged;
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
