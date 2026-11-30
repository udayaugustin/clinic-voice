import 'dotenv/config';

export const config = {
  port: Number(process.env.PORT || 4000),
  databaseUrl: process.env.DATABASE_URL || 'postgres://localhost:5432/clinic_voice',
  sarvamKey: process.env.SARVAM_API_KEY || '',
  openrouterKey: process.env.OPENROUTER_API_KEY || '',
  openrouterSttModel: process.env.OPENROUTER_STT_MODEL || 'google/gemini-3.1-flash-lite',
  anthropicKey: process.env.ANTHROPIC_API_KEY || '',
  claudeModel: process.env.CLAUDE_MODEL || 'claude-sonnet-5-5',
  claudeFastModel: process.env.CLAUDE_FAST_MODEL || 'claude-haiku-5-5',
  timezone: 'Asia/Kolkata',
};

export const hasStt = () => Boolean(config.sarvamKey || config.openrouterKey);
export const sttProvider = () => (config.sarvamKey ? 'sarvam' : config.openrouterKey ? 'openrouter' : null);
export const hasLlm = () => Boolean(config.anthropicKey);
export const mode = () => (hasStt() && hasLlm() ? 'live' : 'demo');
