// Keyless fallback extractor: deterministic rules over the English translation.
const SYMPTOMS = ['fatigue', 'tired', 'fever', 'cough', 'pain', 'hurt', 'ache', 'headache', 'dizz', 'vomit', 'swelling', 'breathless', 'rash', 'wound'];
const SERVICES = [
  { re: /\b(changed|did|done|cleaned)\b.*\bdressing\b|\bdressing\b.*\b(changed|done)\b/, service: 'dressing change', text: 'Wound dressing changed today' },
  { re: /\b(gave|given|administered)\b.*\binjection\b/, service: 'injection', text: 'Injection administered today' },
  { re: /\b(removed)\b.*\b(sutures?|stitch(es)?)\b/, service: 'suture removal', text: 'Sutures removed today' },
  { re: /\bnebuli[sz]/, service: 'nebulisation', text: 'Nebulisation given today' },
  { re: /\b(did|done|took|recorded)\b.*\b(ecg|ekg)\b.*\btoday\b/, service: 'ecg', text: 'ECG done in clinic today' },
];
const TESTS = [
  { re: /blood count|\bcbc\b/, name: 'Complete blood count (CBC)' },
  { re: /blood sugar|glucose|hba1c/, name: 'Blood sugar' },
  { re: /x-?ray/, name: 'X-ray' },
  { re: /urine (test|routine)/, name: 'Urine routine' },
];

const sentences = (s) => s.split(/(?<=[.!?])\s+/).filter(Boolean);

export function extractWithRules(turns) {
  const items = [];
  const base = (t, phrase) => ({
    source_turn_id: t.id,
    original_phrase: t.original_text,
    translation_phrase: phrase,
  });

  for (const t of turns) {
    if (t.status !== 'ok') continue;
    const en = (t.translation_edited || t.translation_en || '').trim();
    for (const s of sentences(en)) {
      const low = s.toLowerCase();
      const isRelative = t.speaker_role === 'relative';
      const subject = isRelative ? 'relative' : 'patient';
      const subjectLabel = isRelative ? 'Relative' : 'Patient';

      if (t.speaker_role !== 'doctor') {
        const allergyMatch = low.match(/(?:rash|allerg\w*|reaction|itching|swelling)\b.*\b(?:with|to|from)\s+([a-z]+)/)
          || low.match(/([a-z]+)\s+(?:gives me|causes)\s+(?:a\s+)?(rash|itching|swelling)/);
        if (/\b(don'?t|do not|not sure|no idea)\b.*\ballerg/.test(low) || /\ballerg\w*.*\b(don'?t know|not sure)\b/.test(low)) {
          items.push({ category: 'allergy', subject, subject_label: subjectLabel, text: 'Allergy status unknown — patient does not know', details: { allergy_status: 'unknown' }, flagged: true, flag_reason: 'Patient does not know their allergies — confirm status', ...base(t, s) });
          continue;
        }
        if (/\bno (known )?allerg|\bnot allergic\b/.test(low)) {
          items.push({ category: 'allergy', subject, subject_label: subjectLabel, text: 'No known allergies (explicitly denied)', details: { allergy_status: 'denied' }, flagged: false, ...base(t, s) });
          continue;
        }
        if (allergyMatch && /\b(i|me|my)\b/.test(low)) {
          const allergen = allergyMatch[1];
          items.push({
            category: 'allergy', subject, subject_label: subjectLabel,
            text: `${allergen[0].toUpperCase()}${allergen.slice(1)} — rash${isRelative ? ' (relative reported their own allergy)' : ''}`,
            details: { allergen, allergy_status: 'present', reaction: 'rash' },
            flagged: isRelative,
            flag_reason: isRelative ? 'Allergy stated by a relative about themselves — confirm it is not the patient\'s' : null,
            ...base(t, s),
          });
          continue;
        }
        const sym = SYMPTOMS.find((k) => low.includes(k));
        if (sym && !isRelative) {
          items.push({ category: 'symptom', subject: 'patient', subject_label: 'Patient', text: s.replace(/^i\b/i, 'Reports'), details: {}, flagged: false, ...base(t, s) });
        }
        continue;
      }

      for (const svc of SERVICES) {
        if (svc.re.test(low)) items.push({ category: 'treatment_given', subject: 'patient', subject_label: 'Patient', text: svc.text, details: { service: svc.service }, flagged: false, ...base(t, s) });
      }
      for (const test of TESTS) {
        if (test.re.test(low) && /\b(get|do|check|order|need)\b/.test(low)) {
          const conditional = /\bif\b/.test(low);
          items.push({ category: 'test', subject: 'patient', subject_label: 'Patient', text: test.name, details: conditional ? { condition: s } : {}, flagged: conditional, flag_reason: conditional ? 'Conditional test — confirm whether to order now' : null, ...base(t, s) });
        }
      }
      const fu = low.match(/come back (?:in|after) ([a-z0-9]+ (?:days?|weeks?|months?))/);
      if (fu) {
        items.push({ category: 'follow_up', subject: 'patient', subject_label: 'Patient', text: `Review in ${fu[1]}`, details: { interval_text: fu[1] }, flagged: false, ...base(t, s) });
      } else if (/come back (if|when|sometime)|follow ?up (if|later)/.test(low)) {
        items.push({ category: 'follow_up', subject: 'patient', subject_label: 'Patient', text: 'Follow-up timing unclear', details: { interval_text: s }, flagged: true, flag_reason: 'Vague or conditional follow-up — clarify the interval', ...base(t, s) });
      }
    }
  }

  const symptoms = items.filter((i) => i.category === 'symptom').map((i) => i.translation_phrase);
  const first = turns.find((t) => t.status === 'ok' && t.speaker_role !== 'doctor');
  if (first) {
    items.unshift({
      category: 'summary', subject: 'patient', subject_label: 'Patient',
      text: symptoms.length ? `Outpatient visit. Presenting: ${symptoms.join(' ')}` : 'Outpatient visit.',
      details: {}, flagged: false, source_turn_id: first.id, original_phrase: first.original_text, translation_phrase: first.translation_en,
    });
  }
  return items;
}
