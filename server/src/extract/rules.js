// Keyless fallback extractor: deterministic rules over English translations.
const SERVICES = [
  { re: /\b(changed|did|done|cleaned)\b.*\bdressing\b/, service: 'dressing change', text: 'Wound dressing changed today' },
  { re: /\b(gave|given|administered)\b.*\binjection\b.*\btoday\b|\binjection\b.*\btoday\b/, service: 'injection', text: 'Injection given today' },
  { re: /\bremoved\b.*\b(sutures?|stitch(es)?)\b/, service: 'suture removal', text: 'Sutures removed today' },
  { re: /\b(did|done|took|recorded)\b.*\b(ecg|ekg)\b.*\btoday\b/, service: 'ecg', text: 'ECG done in clinic today' },
];
const TESTS = [
  { re: /blood count|\bcbc\b/, name: 'Complete blood count (CBC)' },
  { re: /blood sugar|glucose|hba1c/, name: 'Blood sugar' },
  { re: /x-?ray/, name: 'X-ray' },
];
const SYMPTOMS = ['tired', 'fatigue', 'fever', 'cough', 'pain', 'hurt', 'ache', 'dizz', 'vomit', 'wound', 'swelling', 'breathless'];
const WORDS = { one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10,
  twenty: 20, thirty: 30, forty: 40, fifty: 50, sixty: 60, seventy: 70, eighty: 80, ninety: 90 };

const sentences = (s) => s.split(/(?<=[.!?])\s+/).filter(Boolean);
const wordsToNumber = (s) => s.split(/[\s-]+/).reduce((n, w) => n + (WORDS[w] || 0), 0);

function item(field, t, phrase, extra = {}) {
  return {
    field, category: field, subject: 'patient', text: phrase, details: {}, flagged: false,
    source_turn_id: t.id, original_phrase: t.original_text, translation_phrase: phrase, ...extra,
  };
}

function allergyItems(t, low, s) {
  const isRelative = t.speaker_role === 'relative';
  const subject = isRelative ? 'relative' : 'patient';
  const m = low.match(/(?:rash|allerg\w*|reaction|itching)\b.*\b(?:with|to|from)\s+([a-z]+)/);
  if (m && /\b(i|me|my)\b/.test(low)) {
    return [item('allergy', t, `${m[1][0].toUpperCase()}${m[1].slice(1)} — rash${isRelative ? ' (relative, about themselves)' : ''}`, {
      subject, subject_label: isRelative ? 'Relative' : 'Patient',
      details: { allergen: m[1], allergy_status: 'present', reaction: 'rash' },
      flagged: isRelative, flag_reason: isRelative ? "Stated by a relative about themselves — confirm it is not the patient's" : null,
    })];
  }
  if (/\bnot allergic\b|\bno (known )?allerg/.test(low)) {
    return [item('allergy', t, 'No known allergies (denied)', { details: { allergy_status: 'denied' } })];
  }
  return [];
}

function intake(turns) {
  const items = [];
  let lastQ = '';
  const symptoms = [];
  for (const t of turns) {
    const en = (t.translation_edited || t.translation_en || '').trim();
    const low = en.toLowerCase();
    if (t.speaker_role === 'attendant') {
      lastQ = low;
      const vit = {};
      const bp = low.match(/(\d{2,3})\s*(?:over|\/)\s*(\d{2,3})/); if (bp) vit.bp = `${bp[1]}/${bp[2]}`;
      const temp = low.match(/temperature\s*(?:is\s*)?(\d{2,3}(?:\.\d)?)/); if (temp) vit.temperature = `${temp[1]} F`;
      const wt = low.match(/weight\s*(?:is\s*)?(\d{2,3})/); if (wt) vit.weight = `${wt[1]} kg`;
      const pulse = low.match(/pulse\s*(?:is\s*)?(\d{2,3})/); if (pulse) vit.pulse = pulse[1];
      if (Object.keys(vit).length) {
        items.push(item('vitals', t, Object.entries(vit).map(([k, v]) => `${k.toUpperCase()} ${v}`).join(' · '), { details: vit }));
      }
      continue;
    }
    const name = en.match(/my name is ([A-Za-z .]+?)[.!]?$/i);
    if (name) { items.push(item('name', t, name[1].trim())); continue; }
    if (/how old|age/.test(lastQ)) {
      const n = Number((low.match(/\d+/) || [])[0]) || wordsToNumber(low.replace(/years?|old/g, ''));
      if (n) { items.push(item('age', t, `${n} years`, { details: { years: n } })); continue; }
    }
    if (/phone|mobile|number/.test(lastQ)) {
      const ph = en.match(/[\d ]{8,}/);
      if (ph) { items.push(item('phone', t, ph[0].trim())); continue; }
    }
    if (/allerg/.test(lastQ) && t.speaker_role === 'patient' && /don'?t know|not sure/.test(low)) {
      items.push(item('allergy', t, 'Allergy status unknown — patient does not know', {
        details: { allergy_status: 'unknown' }, flagged: true, flag_reason: 'Allergy status unknown — doctor to confirm' }));
      continue;
    }
    const al = allergyItems(t, low, en);
    if (al.length) { items.push(...al); continue; }
    if (/medicine|tablet|taking/.test(lastQ)) {
      const med = en.match(/([A-Z][a-z]+)\s+(\d+\s*mg)/);
      if (med) {
        items.push(item('current_medication', t, en.replace(/\.$/, ''), {
          details: { name: med[1], dose: med[2], frequency: /morning/.test(low) ? 'once daily (morning)' : '' } }));
        continue;
      }
    }
    if (SYMPTOMS.some((k) => low.includes(k))) symptoms.push({ t, en });
  }
  if (symptoms.length) {
    items.push(item('reason', symptoms[0].t, symptoms.map((x) => x.en).join(' ')));
  }
  return items;
}

function consult(turns) {
  const items = [];
  for (const t of turns) {
    const en = (t.translation_edited || t.translation_en || '').trim();
    for (const s of sentences(en)) {
      const low = s.toLowerCase();
      if (t.speaker_role !== 'doctor') {
        if (/afraid|worried|scared|fear/.test(low)) items.push(item('concern', t, s));
        else if (SYMPTOMS.some((k) => low.includes(k))) {
          items.push(item('chief_complaint', t, s));
        }
        items.push(...allergyItems(t, low, s));
        continue;
      }
      if (/\b(clean|no signs|swollen|tender|looks?|pale|chest is clear)\b/.test(low) && !/\bmay be|might be|possibly\b/.test(low)) {
        items.push(item('examination', t, s));
      }
      const dx = low.match(/(?:it )?(?:may|might|could) be ([a-z ]+)/);
      if (dx) items.push(item('diagnosis', t, `Possible ${dx[1].trim()}`));
      for (const svc of SERVICES) {
        if (svc.re.test(low)) items.push(item('treatment_given', t, svc.text, { details: { service: svc.service } }));
      }
      const med = s.match(/take ([a-z ]+?)\s+(\d+\s*mg),?\s*(.*?)(?:,\s*for\s+([0-9a-z ]+days?))?\.?$/i);
      if (med) {
        items.push(item('medication', t, `${med[1]} ${med[2]}`, {
          details: { name: med[1], dose: med[2], frequency: med[3].replace(/,?\s*for .*/, ''), duration: med[4] || '' } }));
      }
      for (const test of TESTS) {
        if (test.re.test(low) && /\b(get|do|check|order)\b/.test(low) && !/report|result/.test(low)) {
          const conditional = /\bif\b/.test(low);
          items.push(item('test', t, test.name, conditional
            ? { details: { condition: s }, flagged: true, flag_reason: 'Conditional test — confirm whether to order now' } : {}));
        }
      }
      const fu = low.match(/come back (?:in|after) ([a-z0-9]+ (?:days?|weeks?|months?))/);
      if (fu) items.push(item('follow_up', t, `Review in ${fu[1]}`, { details: { interval_text: fu[1] } }));
      else if (/come back (if|when|sometime)/.test(low)) {
        items.push(item('follow_up', t, 'Follow-up timing unclear', {
          details: { interval_text: s }, flagged: true, flag_reason: 'Vague follow-up — clarify the interval' }));
      }
    }
  }
  return items;
}

export function extractWithRules(turns, phase) {
  return phase === 'intake' ? intake(turns) : consult(turns);
}
