// Fictional scripted visit (visit dated 1 December), one script per stage.
export const DEMO_VISIT_DATE = '2026-12-01';

const t = (speaker_role, original_lang, original_text, translation_en) =>
  ({ speaker_role, original_lang, original_text, translation_en: translation_en ?? original_text });

export const DEMO_SCRIPTS = {
  intake: [
    t('attendant', 'ta-IN', 'வணக்கம். உங்க பெயர் என்ன?', 'Hello. What is your name?'),
    t('patient', 'ta-IN', 'என் பெயர் லக்ஷ்மி சுந்தரம்.', 'My name is Lakshmi Sundaram.'),
    t('attendant', 'ta-IN', 'உங்க வயசு என்ன?', 'How old are you?'),
    t('patient', 'ta-IN', 'அறுபத்தி எட்டு வயசு.', 'Sixty-eight years.'),
    t('attendant', 'en-IN', 'Your phone number please?'),
    t('patient', 'en-IN', '98400 11223.'),
    t('attendant', 'ta-IN', 'ஏதாவது மருந்து அலர்ஜி இருக்கா?', 'Are you allergic to any medicine?'),
    t('patient', 'ta-IN', 'எனக்கு தெரியல.', "I don't know."),
    t('relative', 'en-IN', 'I get a rash with penicillin.'),
    t('attendant', 'en-IN', 'Are you taking any medicines now?'),
    t('patient', 'ta-IN', 'BP-க்கு அம்லோடிபின் 5 mg, காலையில ஒண்ணு.', 'Amlodipine 5 mg for BP, one in the morning.'),
    t('attendant', 'ta-IN', 'இன்னைக்கு என்ன பிரச்சனைக்கு வந்திருக்கீங்க?', 'What problem have you come for today?'),
    t('patient', 'ta-IN', 'ரெண்டு வாரமா ரொம்ப சோர்வா இருக்கு. கால்ல காயம் இருக்கு.', 'I have been very tired for two weeks. I have a wound on my leg.'),
    t('attendant', 'en-IN', 'BP is 130 over 85, temperature 98.6, weight 62 kilos.'),
  ],
  consult: [
    t('doctor', 'en-IN', 'Tell me, what is troubling you?'),
    t('patient', 'ta-IN', 'ரெண்டு வாரமா ரொம்ப சோர்வா இருக்கு டாக்டர். கால் காயம் இன்னும் ஆறல.', "I have been very tired for two weeks, doctor. The wound on my leg hasn't healed yet."),
    t('doctor', 'en-IN', 'The wound is clean, no signs of infection. You look pale, it may be anaemia.'),
    t('doctor', 'en-IN', 'We changed the dressing today. Take ferrous sulphate 200 mg, one tablet twice a day after food, for 30 days.'),
    t('doctor', 'en-IN', 'Please get a blood count and come back in two weeks.'),
    t('patient', 'ta-IN', 'சுகர் இருக்குமோன்னு பயமா இருக்கு டாக்டர்.', "I'm afraid I might have sugar (diabetes), doctor."),
    t('doctor', 'en-IN', 'We will check that with the blood test report next time.'),
  ],
};
