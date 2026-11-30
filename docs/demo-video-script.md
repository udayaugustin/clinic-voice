# Demo video — 3 minutes, shot by shot

**Before recording**
- Run `cd server && npm run db:reset && npm start` for a clean visit list.
- Open the app on the iPhone simulator (`flutter run -d "iPhone 17 Pro"`) or in Chrome at phone width.
- Check that the login screen shows **LIVE · Speech · Drafting: Claude**.
- Use two people for the voices: one speaks Tamil (patient), one speaks English (doctor and relative).

| Time | Screen | Do | Say (voice-over) |
|---|---|---|---|
| 0:00–0:15 | Login | Show the hero screen | "In Indian clinics the visit ends, but the details stay on a paper note. Clinic Voice lets the clinic *speak* the visit, in Tamil or English. The doctor signs once, and the front desk gets the tasks." |
| 0:15–0:35 | Assistant → patient search | Tap Priya and search "Lakshmi". Two patients appear. Pick Lakshmi Sundaram and tick **Name + DOB** | "There are two Lakshmis, so the assistant confirms two identifiers before anything is recorded." |
| 0:35–0:50 | Consent | Choose Tamil + English and switch on Patient, Doctor and Family member consent. Tap **Enable microphone & start** | "The mic only turns on after everyone agrees. If anyone declines, there's a manual note instead." |
| 0:50–1:35 | Record | Tap a speaker chip, then the mic, for each turn. **Relative:** "I get a rash with penicillin." **Patient (Tamil):** "ரெண்டு வாரமா ரொம்ப சோர்வா இருக்கு", then "எனக்கு ஏதாவது அலர்ஜி இருக்கான்னு தெரியல". **Doctor:** "We changed the dressing today. Please get a blood count and come back in two weeks." | "Every turn keeps who said it, the original Tamil, and the English translation side by side." *(If the room is noisy, use **Demo script** instead.)* |
| 1:35–1:50 | Finish | Tap Stop, then **Finish** and let the drafting animation run | "Claude drafts the note under strict rules: every item cites its source, and nothing is invented." |
| 1:50–2:25 | Doctor review | Switch to Dr. Meena and open the visit. Two flagged items sit at the top. Tap the **source** icon on the penicillin row to show the original turn. **Accept** both | "The penicillin allergy belongs to the *relative*, not the patient, so it's flagged. The patient's own allergy status is *unknown*, not 'no allergies'. The doctor must decide every flagged item before signing." |
| 2:25–2:40 | Sign | Tap **Review & sign**. Switch on *simulate billing failure* and tap **Sign & approve**. Billing shows Failed, then tap **Retry** | "Approval is idempotent. Even if billing fails and we retry, or sign twice, there's exactly one note, one task and one invoice." |
| 2:40–2:58 | Staff queue | Switch to Ravi. **Follow-ups:** "two weeks → 15 Dec"; tap 10:00 (taken, alternatives appear) and pick 10:20. **Billing:** one dressing change for ₹350 and no charge for the blood test. Confirm, then **Issue invoice** to get UNPAID | "Two weeks from 1 December becomes 15 December. Only the completed dressing is billed. The requested test creates no charge." |
| 2:58–3:00 | End card | — | "Clinic Voice — the visit note that writes itself." |

**Fallbacks:** if speech-to-text is slow on camera, use **Demo script**, which loads the same six turns instantly. Real-mic recording can be shown separately as one turn.
