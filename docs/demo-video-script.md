# Demo video — 3 minutes, shot by shot

**Before recording**
- Run `cd server && npm run db:reset && npm start` for a clean clinic.
- Run the app on the iPhone simulator (`cd app && flutter run -d "iPhone 17 Pro"`). The login screen should show **LIVE · Speech · Drafting: Claude**.
- Have two people for the voices: one speaks Tamil (patient), one speaks English/Tamil (attendant, then doctor), plus a relative line.
- If the room is noisy, use **Demo script** on the recording screen. It loads the same conversation instantly.

| Time | Screen | Do | Say (voice-over) |
|---|---|---|---|
| 0:00–0:12 | Login | Show the hero screen | "In Indian clinics the visit is spoken, but the record is written by hand, twice. Clinic Voice turns the conversation itself into the record, in Tamil or English." |
| 0:12–0:25 | Front desk → New patient → Consent | Tap Priya, then **New patient**. Switch on all consents and tap **Start** | "A new patient arrives. The attendant just talks. Nothing is typed." |
| 0:25–1:00 | Live intake | Speak: name, age, phone, *"any medicine allergy?"* "I don't know". Relative: "I get a rash with penicillin." Current medicine, reason, BP | "Every 10 seconds the live transcript updates, with who spoke, the Tamil original and the English translation." |
| 1:00–1:20 | Intake form | Tap **Stop**. The form fills itself: name, age 68, phone, allergies, amlodipine, reason, vitals. Tap **Save & send to doctor** | "On Stop, the intake form fills itself. The penicillin allergy is the *daughter's*, so it's flagged, not put on the patient." |
| 1:20–1:35 | Doctor → Waiting | Switch to Dr. Meena. The patient card shows the reason, the allergy chips and BP. Tap **Start consultation** | "The doctor sees the intake before saying a word." |
| 1:35–2:05 | Live consult | Doctor speaks the exam, "we changed the dressing today", ferrous sulphate 200 mg twice a day for 30 days, blood count, back in two weeks. Patient: worried about sugar | "The doctor talks to the patient, not the keyboard." |
| 2:05–2:35 | Consultation note | Tap **Stop**. Fields fill themselves: complaint, exam, diagnosis, treatment, medicine with dose, test, concern, follow-up on **15 Dec**. Tap a source icon, **Agree** the flags, **Agree to all remaining**, **Sign** | "Every field links to the exact words it came from. The diabetes worry is recorded as a concern, not invented into a test. One review, one signature." |
| 2:35–2:55 | Staff queue | Switch to Ravi. Follow-up for 15 Dec: 10:00 is taken, so pick 10:20. Billing: one dressing charge of ₹350, then **Issue invoice** to get UNPAID | "Signing creates the follow-up and the bill. Only the completed dressing is charged; the test and the medicine aren't." |
| 2:55–3:00 | End card | — | "Clinic Voice — the visit note that writes itself." |
