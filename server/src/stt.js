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
      // Gemini 4 counts its reasoning against max_tokens; keep reasoning short and leave room for the JSON.
      max_tokens: 4000,
      reasoning: { effort: 'low' },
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

const CHUNK_PROMPT = (phase) => `This is a ${phase === 'intake'
  ? 'front-desk patient registration at an Indian clinic: a clinic attendant asks questions; the patient and maybe a family member answer'
  : 'doctor consultation at an Indian clinic: the doctor talks with the patient and maybe a family member'}.
The clip is a 10-second slice of a live conversation in Tamil, English or both (it may start or end mid-sentence).
Split it into utterances in order. For each give the speaker role: ${phase === 'intake' ? '"attendant"' : '"doctor"'} for the clinic staff member asking/explaining,
"patient", "relative" (a family member speaking about themselves or the patient), or "unknown".
Return ONLY JSON: {"turns":[{"speaker": "...", "original": "<verbatim, Tamil in Tamil script, English in English>",
"language": "ta-IN" | "en-IN", "english": "<faithful English translation; preserve negation, numbers, units, and I/me as spoken>"}]}.
Return {"turns":[]} for silence or noise. Never invent words.`;

const ROLES = new Set(['attendant', 'doctor', 'patient', 'relative', 'unknown']);

async function openrouterChunk(wavPath, phase, context = '', attempt = 1) {
  const data = (await readFile(wavPath)).toString('base64');
  const res = await fetch('https://openrouter.ai/api/v1/chat/completions', {
    method: 'POST',
    headers: { Authorization: `Bearer ${config.openrouterKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      model: config.openrouterSttModel,
      temperature: 0,
      // Gemini 4 counts its reasoning against max_tokens; keep reasoning short and leave room for the JSON.
      max_tokens: 4000,
      reasoning: { effort: 'low' },
      response_format: { type: 'json_object' },
      messages: [{ role: 'user', content: [
        { type: 'text', text: CHUNK_PROMPT(phase) + (context
          ? `\nFor context only (already transcribed, do NOT repeat it): ${context}\nShort replies like "yes", "35", "male" are real speech — transcribe them.`
          : '') },
        { type: 'input_audio', input_audio: { data, format: 'wav' } },
      ] }],
    }),
  });
  if (!res.ok) throw new Error(`Speech-to-text failed (${res.status})`);
  const raw = (await res.json()).choices?.[0]?.message?.content || '{}';
  let json;
  try {
    json = JSON.parse(raw.replace(/^```(?:json)?\s*|\s*```$/g, ''));
  } catch (err) {
    if (attempt < 2) return openrouterChunk(wavPath, phase, context, attempt + 1);
    throw new Error('Transcription came back incomplete — please repeat that part');
  }
  return (json.turns || [])
    .filter((x) => (x.original || '').trim())
    .map((x) => ({
      speaker_role: ROLES.has(x.speaker) ? x.speaker : 'unknown',
      original_text: x.original.trim(),
      original_lang: x.language || 'unknown',
      translation_en: (x.english || '').trim(),
    }));
}

// Transcribes one live chunk into speaker-tagged turns.
export async function transcribeChunk(filePath, languageCode, phase, context = '') {
  const wav = await toWav(filePath);
  if (config.openrouterKey) return { wav, turns: await openrouterChunk(wav, phase, context) };
  const one = await sarvamTranscribe(wav, 'audio/wav', languageCode);
  return { wav, turns: one.original_text ? [{ speaker_role: 'unknown', ...one }] : [] };
}
