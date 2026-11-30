import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { config } from './config.js';

const STT_URL = 'https://api.sarvam.ai/speech-to-text';
const TRANSLATE_URL = 'https://api.sarvam.ai/translate';

async function stt(filePath, mimetype, mode, languageCode) {
  const form = new FormData();
  const bytes = await readFile(filePath);
  form.append('file', new Blob([bytes], { type: mimetype || 'audio/wav' }), path.basename(filePath));
  form.append('model', 'saaras:v4');
  form.append('mode', mode);
  form.append('language_code', languageCode || 'unknown');
  const res = await fetch(STT_URL, {
    method: 'POST',
    headers: { 'api-subscription-key': config.sarvamKey },
    body: form,
  });
  if (!res.ok) throw new Error(`Sarvam STT ${mode} failed (${res.status})`);
  return res.json();
}

// Returns the original-language transcript and its English translation.
export async function transcribeTurn(filePath, mimetype, languageCode) {
  const isEnglish = languageCode === 'en-IN';
  const [orig, en] = await Promise.all([
    stt(filePath, mimetype, isEnglish ? 'transcribe' : 'codemix', languageCode),
    isEnglish ? null : stt(filePath, mimetype, 'translate', languageCode),
  ]);
  const original = (orig.transcript || '').trim();
  return {
    original_text: original,
    original_lang: orig.language_code || languageCode || 'unknown',
    translation_en: isEnglish ? original : (en?.transcript || '').trim(),
  };
}

export async function translateText(text, sourceLang) {
  const res = await fetch(TRANSLATE_URL, {
    method: 'POST',
    headers: { 'api-subscription-key': config.sarvamKey, 'content-type': 'application/json' },
    body: JSON.stringify({
      input: text,
      source_language_code: sourceLang || 'auto',
      target_language_code: 'en-IN',
      model: 'mayura:v1',
    }),
  });
  if (!res.ok) throw new Error(`Sarvam translate failed (${res.status})`);
  return (await res.json()).translated_text;
}
