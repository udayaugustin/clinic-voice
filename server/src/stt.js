import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { promisify } from 'node:util';
import { config } from './config.js';
import { transcribeTurn as sarvamTranscribe } from './sarvam.js';

const run = promisify(execFile);

// Normalises any upload (webm/m4a/wav) to 16 kHz mono wav, which every provider accepts.
async function toWav(filePath) {
  const out = `${filePath}.16k.wav`;
  await run('ffmpeg', ['-y', '-loglevel', 'error', '-i', filePath, '-ac', '1', '-ar', '16000', out]);
  return out;
}

const PROMPT = (lang) => `Transcribe this clinic consultation audio clip exactly. It is spoken in ${
  lang === 'ta-IN' ? 'Tamil, possibly mixed with English words' : lang === 'en-IN' ? 'Indian English' : 'Tamil or English'
}.
Return ONLY JSON: {"original": "<verbatim transcript in the original script, Tamil words in Tamil script, English words in English>",
"language": "ta-IN" | "en-IN", "english": "<faithful English translation; preserve negation, numbers, units and who is speaking (keep I/me as-is)>"}.
If the audio is silent or unintelligible return {"original": "", "language": "unknown", "english": ""}. Never invent words.`;

async function openrouterTranscribe(wavPath, languageCode) {
  const data = (await readFile(wavPath)).toString('base64');
  const res = await fetch('https://openrouter.ai/api/v1/chat/completions', {
    method: 'POST',
    headers: { Authorization: `Bearer ${config.openrouterKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      model: config.openrouterSttModel,
      temperature: 0,
      response_format: { type: 'json_object' },
      messages: [{
        role: 'user',
        content: [
          { type: 'text', text: PROMPT(languageCode) },
          { type: 'input_audio', input_audio: { data, format: 'wav' } },
        ],
      }],
    }),
  });
  if (!res.ok) throw new Error(`OpenRouter STT failed (${res.status})`);
  const body = await res.json();
  const raw = body.choices?.[0]?.message?.content || '';
  const json = JSON.parse(raw.replace(/^```(?:json)?\s*|\s*```$/g, ''));
  return {
    original_text: (json.original || '').trim(),
    original_lang: json.language || languageCode || 'unknown',
    translation_en: (json.english || '').trim(),
  };
}

export async function transcribe(filePath, languageCode) {
  const wav = await toWav(filePath);
  const result = config.sarvamKey
    ? await sarvamTranscribe(wav, 'audio/wav', languageCode)
    : await openrouterTranscribe(wav, languageCode);
  if (!result.original_text) throw new Error('No speech detected in this turn');
  return result;
}
