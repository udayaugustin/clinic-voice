import { WebSocketServer } from 'ws';
import { writeFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import path from 'node:path';

const RATE = 16000;
const FRAME = 320; // 20 ms of 16-bit mono samples
const MIN_SPEECH_MS = 300;
const END_SILENCE_MS = 700; // a pause this long ends an utterance
const MIN_CUT_MS = 2000; // shorter pieces wait for more speech: tiny fragments lose context
const FORCE_CUT_SILENCE_MS = 2500;
const MAX_SEGMENT_MS = 12000; // force a cut during long monologues
const PREROLL_FRAMES = 10;
const MAX_PARALLEL = 4;

function wavHeader(dataBytes) {
  const h = Buffer.alloc(44);
  h.write('RIFF', 0); h.writeUInt32LE(36 + dataBytes, 4); h.write('WAVE', 8);
  h.write('fmt ', 12); h.writeUInt32LE(16, 16); h.writeUInt16LE(1, 20); h.writeUInt16LE(1, 22);
  h.writeUInt32LE(RATE, 24); h.writeUInt32LE(RATE * 2, 28); h.writeUInt16LE(2, 32); h.writeUInt16LE(16, 34);
  h.write('data', 36); h.writeUInt32LE(dataBytes, 40);
  return h;
}

const rms = (buf) => {
  let sum = 0;
  for (let i = 0; i + 1 < buf.length; i += 2) { const s = buf.readInt16LE(i); sum += s * s; }
  return Math.sqrt(sum / Math.max(1, buf.length / 2));
};

// Energy-based voice activity detection with an adaptive noise floor; cuts at natural pauses.
class Segmenter {
  constructor(onSegment, onLevel) {
    this.onSegment = onSegment;
    this.onLevel = onLevel;
    this.pending = Buffer.alloc(0);
    this.preroll = [];
    this.frames = [];
    this.inSpeech = false;
    this.speechMs = 0;
    this.silenceMs = 0;
    this.floor = 300;
    this.speaking = false;
  }

  push(chunk) {
    this.pending = Buffer.concat([this.pending, chunk]);
    while (this.pending.length >= FRAME * 2) {
      const frame = this.pending.subarray(0, FRAME * 2);
      this.pending = this.pending.subarray(FRAME * 2);
      this.frame(Buffer.from(frame));
    }
  }

  frame(f) {
    const level = rms(f);
    const voiced = level > Math.max(this.floor * 2.5, this.floor + 250);
    if (!voiced) this.floor = this.floor * 0.98 + level * 0.02;
    // Hold "speaking" for 300 ms after the last voiced frame so the UI indicator doesn't flicker.
    this.holdMs = voiced ? 300 : Math.max(0, (this.holdMs || 0) - 20);
    const speaking = this.holdMs > 0;
    if (speaking !== this.speaking) { this.speaking = speaking; this.onLevel(speaking); }

    if (!this.inSpeech) {
      this.preroll.push(f);
      if (this.preroll.length > PREROLL_FRAMES) this.preroll.shift();
      if (voiced) { this.inSpeech = true; this.frames = [...this.preroll]; this.preroll = []; this.speechMs = 20; this.silenceMs = 0; }
      return;
    }
    this.frames.push(f);
    if (voiced) { this.speechMs += 20; this.silenceMs = 0; } else this.silenceMs += 20;
    const lengthMs = this.frames.length * 20;
    const longEnough = lengthMs >= MIN_CUT_MS;
    if ((this.silenceMs >= END_SILENCE_MS && longEnough) || this.silenceMs >= FORCE_CUT_SILENCE_MS || lengthMs >= MAX_SEGMENT_MS) {
      this.cut();
    }
  }

  cut() {
    if (this.inSpeech && this.speechMs >= MIN_SPEECH_MS) this.onSegment(Buffer.concat(this.frames));
    this.inSpeech = false;
    this.frames = [];
    this.speechMs = 0;
    this.silenceMs = 0;
  }

  flush() {
    if (this.pending.length) { this.frames.push(this.pending); this.pending = Buffer.alloc(0); }
    this.cut();
  }
}

// Latest live draft per encounter, used as the instant provisional form on Stop.
export const liveDrafts = new Map();

// deps: { authorize, transcribeSegment, saveTurns, draftPreview, uploadDir }
export function attachLive(server, deps) {
  const wss = new WebSocketServer({ noServer: true });

  server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url, 'http://x');
    if (url.pathname !== '/live') return socket.destroy();
    wss.handleUpgrade(req, socket, head, (ws) => wss.emit('connection', ws, url));
  });

  wss.on('connection', async (ws, url) => {
    const send = (msg) => { if (ws.readyState === 1) ws.send(JSON.stringify(msg)); };
    let session;
    try {
      session = await deps.authorize(url.searchParams.get('encounter'), url.searchParams.get('user'));
    } catch (err) {
      send({ type: 'error', error: err.message });
      return ws.close();
    }
    const { encounterId, phase, language, seqBase } = session;
    let segIndex = 0;
    let running = 0;
    const queue = [];
    const inflight = new Set();
    let paused = false;
    let draftTimer = null;
    let drafting = false;
    let draftAgain = false;
    const recent = []; // last few utterances, given to the transcriber as context

    const runDraft = async () => {
      if (drafting) { draftAgain = true; return; }
      drafting = true;
      try {
        const items = await deps.draftPreview(encounterId, phase);
        liveDrafts.set(encounterId, { phase, items, at: Date.now() });
        send({ type: 'draft', phase, items, at: new Date().toISOString() });
      } catch (err) {
        console.error('live draft failed:', err.message);
      } finally {
        drafting = false;
        if (draftAgain) { draftAgain = false; scheduleDraft(); }
      }
    };
    const scheduleDraft = () => {
      clearTimeout(draftTimer);
      draftTimer = setTimeout(runDraft, 2500);
    };

    const pump = () => {
      while (running < MAX_PARALLEL && queue.length) {
        const job = queue.shift();
        running++;
        // A failing segment must never crash the server or stall the queue.
        const p = job().catch((err) => console.error('live segment failed:', err.message))
          .finally(() => { running--; inflight.delete(p); pump(); });
        inflight.add(p);
      }
    };

    const onSegment = (pcm) => {
      const id = segIndex++;
      send({ type: 'segment', id, state: 'transcribing', seconds: +(pcm.length / 2 / RATE).toFixed(1) });
      queue.push(async () => {
        const file = path.join(deps.uploadDir, `live-${randomUUID()}.wav`);
        await writeFile(file, Buffer.concat([wavHeader(pcm.length), pcm]));
        try {
          const out = await deps.transcribeSegment(file, language, phase, recent.slice(-3).join(' / '));
          for (const t of out.turns) { recent.push(`${t.speaker_role}: ${t.original_text}`); if (recent.length > 6) recent.shift(); }
          const turns = await deps.saveTurns(encounterId, phase, id, out.turns, out.turns.length ? file : null, seqBase + id * 100);
          send({ type: 'turns', segment: id, turns });
          if (turns.length) scheduleDraft();
        } catch (err) {
          const [turn] = await deps.saveTurns(encounterId, phase, id,
            [{ status: 'failed', error: err.message }], null, seqBase + id * 100);
          send({ type: 'segment_failed', id, turn });
        }
      });
      pump();
    };

    const seg = new Segmenter(onSegment, (speaking) => send({ type: 'level', speaking }));
    send({ type: 'ready', phase });

    ws.on('message', async (data, isBinary) => {
      if (isBinary) { if (!paused) seg.push(data); return; }
      let msg;
      try { msg = JSON.parse(data.toString()); } catch { return; }
      if (msg.type === 'pause') { paused = true; seg.flush(); }
      if (msg.type === 'resume') paused = false;
      if (msg.type === 'stop') {
        seg.flush();
        while (queue.length || inflight.size) await Promise.allSettled([...inflight]);
        clearTimeout(draftTimer);
        send({ type: 'stopped' });
      }
    });
    ws.on('close', () => { seg.flush(); clearTimeout(draftTimer); });
  });
}
