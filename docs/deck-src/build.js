const pptxgen = require("pptxgenjs");
const React = require("react");
const ReactDOMServer = require("react-dom/server");
const sharp = require("sharp");
const fa = require("react-icons/fa");

const OUT = process.argv[2] || "pitch-deck.pptx";

const C = {
  teal: "0F766E", tealDark: "0B3B37", tealMid: "14958A", tealLight: "CCEDE8", tealTint: "EEF7F5",
  amber: "F59E0B", amberDark: "B45309", amberTint: "FEF3E2",
  ink: "1F2A2E", muted: "5B6B70", line: "D9E4E2", bg: "FAFBFA", white: "FFFFFF", red: "B42318",
};
const HEAD = "Georgia";
const BODY = "Arial";
const TAMIL = "Tamil Sangam MN";

async function icon(Comp, color, size = 256) {
  const svg = ReactDOMServer.renderToStaticMarkup(React.createElement(Comp, { color: "#" + color, size: String(size) }));
  const png = await sharp(Buffer.from(svg)).png().toBuffer();
  return "image/png;base64," + png.toString("base64");
}

(async () => {
  const pres = new pptxgen();
  pres.layout = "LAYOUT_16x9";
  pres.author = "Team Clinic Voice";
  pres.title = "Clinic Voice — pitch deck";
  const S = pres.shapes;
  const shadow = () => ({ type: "outer", color: "000000", blur: 8, offset: 2, angle: 90, opacity: 0.08 });

  // Icon circle motif
  async function iconCircle(slide, Comp, x, y, d, fill = C.teal, fg = C.white) {
    slide.addShape(S.OVAL, { x, y, w: d, h: d, fill: { color: fill }, line: { color: fill } });
    const pad = d * 0.27;
    slide.addImage({ data: await icon(Comp, fg), x: x + pad, y: y + pad, w: d - 2 * pad, h: d - 2 * pad });
  }
  function kicker(slide, text, y = 0.42, color = C.amberDark) {
    slide.addText(text.toUpperCase(), { x: 0.6, y, w: 8, h: 0.3, fontFace: BODY, fontSize: 11, bold: true, color, charSpacing: 3, margin: 0 });
  }
  function title(slide, text, y = 0.72, color = C.ink, size = 28) {
    slide.addText(text, { x: 0.6, y, w: 8.8, h: 0.62, fontFace: HEAD, fontSize: size, bold: true, color, margin: 0, valign: "top" });
  }
  function footer(slide, n, dark = false) {
    slide.addText([
      { text: "Clinic Voice", options: { bold: true } },
      { text: "   ·   Team Clinic Voice" },
    ], { x: 0.6, y: 5.22, w: 5, h: 0.25, fontFace: BODY, fontSize: 9, color: dark ? "9FC9C3" : C.muted, margin: 0 });
    slide.addText(String(n), { x: 8.9, y: 5.22, w: 0.5, h: 0.25, fontFace: BODY, fontSize: 9, color: dark ? "9FC9C3" : C.muted, align: "right", margin: 0 });
  }
  function waveform(slide, x, y, h, n, colors) {
    const heights = [0.25, 0.5, 0.85, 0.55, 1, 0.7, 0.4, 0.9, 0.6, 0.3, 0.75, 0.45, 0.95, 0.5, 0.25, 0.65, 0.35, 0.8, 0.5, 0.2];
    for (let i = 0; i < n; i++) {
      const bh = h * heights[i % heights.length];
      slide.addShape(S.ROUNDED_RECTANGLE, {
        x: x + i * 0.2, y: y + (h - bh) / 2, w: 0.1, h: bh, rectRadius: 0.05,
        fill: { color: colors[i % colors.length] }, line: { color: colors[i % colors.length] },
      });
    }
  }

  // ---------- 1. Title ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.tealDark };
    waveform(s, 6.0, 1.15, 2.6, 18, [C.tealMid, C.amber, C.tealMid, "2BB3A6"]);
    s.addText("VOICE-FIRST HEALTHCARE · INDIA", { x: 0.6, y: 1.0, w: 5.4, h: 0.3, fontFace: BODY, fontSize: 11, bold: true, color: C.amber, charSpacing: 3, margin: 0 });
    s.addText("Clinic Voice", { x: 0.6, y: 1.4, w: 5.4, h: 1.0, fontFace: HEAD, fontSize: 54, bold: true, color: C.white, margin: 0 });
    s.addText("The visit note that writes itself.", { x: 0.6, y: 2.45, w: 5.4, h: 0.5, fontFace: HEAD, fontSize: 22, italic: true, color: "F8D48A", margin: 0 });
    s.addText("Record the consultation in Tamil or English. The doctor reviews one source-linked draft and signs. Follow-up and billing tasks reach the front desk automatically.",
      { x: 0.6, y: 3.15, w: 5.1, h: 1.0, fontFace: BODY, fontSize: 14, color: "D5ECE8", margin: 0, valign: "top" });
    s.addText("Team Clinic Voice   ·   Hackathon: build a working voice-first prototype for India — Healthcare access",
      { x: 0.6, y: 4.85, w: 8.8, h: 0.3, fontFace: BODY, fontSize: 10, color: "9FC9C3", margin: 0 });
  }

  // ---------- 2. Problem ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "The problem");
    title(s, "Visits end. The details stay on paper.");
    const rows = [
      [fa.FaFileAlt, "Handwritten notes", "A new assistant has to decipher the doctor's note and chase the doctor when a detail is unclear."],
      [fa.FaComments, "Many voices, many languages", "The patient answers in Tamil, a relative jumps in, the doctor speaks English. Who said what gets lost."],
      [fa.FaKeyboard, "Typed again and again", "The same details are re-keyed into the register, appointment book and bill."],
      [fa.FaExclamationTriangle, "Tasks slip", "Follow-ups go unbooked, services go unbilled, and allergies can land on the wrong person."],
    ];
    let y = 1.55;
    for (const [ic, h, d] of rows) {
      await iconCircle(s, ic, 0.6, y, 0.5, C.tealTint, C.teal);
      s.addText(h, { x: 1.3, y: y - 0.02, w: 4.3, h: 0.3, fontFace: BODY, fontSize: 14, bold: true, color: C.ink, margin: 0 });
      s.addText(d, { x: 1.3, y: y + 0.28, w: 4.3, h: 0.5, fontFace: BODY, fontSize: 11, color: C.muted, margin: 0, valign: "top" });
      y += 0.88;
    }
    s.addShape(S.RECTANGLE, { x: 6.0, y: 1.55, w: 3.4, h: 3.35, fill: { color: C.teal }, line: { color: C.teal }, shadow: shadow() });
    s.addText("OUR BET", { x: 6.3, y: 1.8, w: 2.8, h: 0.3, fontFace: BODY, fontSize: 11, bold: true, color: C.amber, charSpacing: 3, margin: 0 });
    s.addText("Reviewing a short, source-linked draft takes less combined staff time — and leaves fewer missed tasks — than working from a paper note.",
      { x: 6.3, y: 2.15, w: 2.85, h: 2.0, fontFace: HEAD, fontSize: 16, color: C.white, margin: 0, valign: "top" });
    s.addText("Typical Indian OPD: high patient volume, multilingual consults, family members speaking for the patient.",
      { x: 6.3, y: 4.05, w: 2.85, h: 0.7, fontFace: BODY, fontSize: 9.5, italic: true, color: "BFE3DE", margin: 0, valign: "top" });
    footer(s, 2);
  }

  // ---------- 3. Users ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "Who it's for");
    title(s, "Three people, one shared record");
    const cols = [
      [fa.FaUserMd, "Doctor", "Reviews once, signs once", [
        "Sees flagged items first",
        "Accept, edit, omit, view source",
        "Adds corrections, then signs"]],
      [fa.FaClipboardList, "Clinic assistant", "Runs capture", [
        "Confirms patient (2 identifiers)",
        "Records consent before the mic",
        "Taps who speaks, turn by turn"]],
      [fa.FaUsers, "Patient & family", "Just talk", [
        "Speak Tamil or English",
        "Words stay with the speaker",
        "Relative's history stays theirs"]],
    ];
    const w = 2.75, gap = 0.275;
    for (let i = 0; i < 3; i++) {
      const [ic, name, tag, bullets] = cols[i];
      const x = 0.6 + i * (w + gap);
      s.addShape(S.RECTANGLE, { x, y: 1.55, w, h: 2.85, fill: { color: C.white }, line: { color: C.line, width: 0.75 }, shadow: shadow() });
      await iconCircle(s, ic, x + 0.25, 1.78, 0.6);
      s.addText(name, { x: x + 0.25, y: 2.5, w: w - 0.5, h: 0.32, fontFace: HEAD, fontSize: 17, bold: true, color: C.ink, margin: 0 });
      s.addText(tag, { x: x + 0.25, y: 2.82, w: w - 0.5, h: 0.28, fontFace: BODY, fontSize: 11, italic: true, color: C.amberDark, margin: 0 });
      s.addText(bullets.map((b, j) => ({ text: b, options: { bullet: { indent: 12 }, breakLine: j < bullets.length - 1 } })),
        { x: x + 0.2, y: 3.15, w: w - 0.4, h: 1.15, fontFace: BODY, fontSize: 11, color: C.ink, margin: 0, valign: "top", paraSpaceAfter: 4 });
    }
    s.addShape(S.RECTANGLE, { x: 0.6, y: 4.6, w: 8.8, h: 0.45, fill: { color: C.amberTint }, line: { color: C.amberTint } });
    s.addText([
      { text: "Also in the app: Front desk view  ", options: { bold: true, color: C.amberDark } },
      { text: "books follow-up slots, confirms fees, issues invoices. No copying from paper.", options: { color: C.ink } },
    ], { x: 0.8, y: 4.6, w: 8.5, h: 0.45, fontFace: BODY, fontSize: 11, valign: "middle", margin: 0 });
    footer(s, 3);
  }

  // ---------- 4. Flow ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "Voice-first flow");
    title(s, "Five steps from talk to tasks");
    const steps = [
      [fa.FaMicrophone, "Capture", "Tap the speaker, record each turn. Pause, resume, stop."],
      [fa.FaLanguage, "Translate", "Tamil / Tanglish → English, shown beside the original."],
      [fa.FaListUl, "Extract", "Draft items: symptoms, allergies, treatment, tests, follow-up."],
      [fa.FaUserCheck, "Doctor review", "Flagged first. Accept, edit or omit. Then sign."],
      [fa.FaTasks, "Approved tasks", "Signed note, follow-up task, draft invoice."],
    ];
    const w = 1.55, gap = 0.26, y0 = 1.65;
    for (let i = 0; i < steps.length; i++) {
      const [ic, h, d] = steps[i];
      const x = 0.6 + i * (w + gap);
      const last = i === steps.length - 1;
      await iconCircle(s, ic, x + (w - 0.85) / 2, y0, 0.85, last ? C.amber : C.teal);
      s.addText(String(i + 1), { x: x + (w - 0.85) / 2 + 0.62, y: y0 - 0.06, w: 0.3, h: 0.3, fontFace: BODY, fontSize: 10, bold: true, color: C.white, align: "center", valign: "middle", margin: 0, fill: { color: C.tealDark }, shape: S.OVAL });
      s.addText(h, { x, y: y0 + 1.0, w, h: 0.32, fontFace: HEAD, fontSize: 14, bold: true, color: C.ink, align: "center", margin: 0 });
      s.addText(d, { x, y: y0 + 1.34, w, h: 0.9, fontFace: BODY, fontSize: 10.5, color: C.muted, align: "center", margin: 0, valign: "top" });
      if (!last) {
        s.addShape(S.LINE, { x: x + (w + 0.85) / 2 + 0.08, y: y0 + 0.425, w: w + gap - 0.85 - 0.16, h: 0, line: { color: C.tealMid, width: 2, endArrowType: "triangle" } });
      }
    }
    s.addShape(S.RECTANGLE, { x: 0.6, y: 4.3, w: 8.8, h: 0.6, fill: { color: C.tealTint }, line: { color: C.tealTint } });
    s.addText([
      { text: "Guardrail: ", options: { bold: true, color: C.teal } },
      { text: "nothing reaches the patient record, follow-up queue or billing queue until the doctor signs.", options: { color: C.ink } },
    ], { x: 0.8, y: 4.3, w: 8.4, h: 0.6, fontFace: BODY, fontSize: 12, valign: "middle", margin: 0 });
    footer(s, 4);
  }

  // ---------- 5. Safety ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "Trust & safety");
    title(s, "Strict rules, so the draft is safe to sign");
    const cards = [
      [fa.FaUserTag, "Attribution", "A statement belongs to the person it describes. A relative's penicillin allergy stays the relative's."],
      [fa.FaAllergies, "Three allergy states", "Present, denied or unknown — never collapsed. \"I don't know\" is not \"no allergies\"."],
      [fa.FaBan, "No invented orders", "Tests only when the doctor asks. A diagnosis alone never creates an order. Proposed tests create no charge."],
      [fa.FaHistory, "Given vs planned", "Treatment done today is kept apart from the plan. \"Two weeks\" becomes a date from the local visit date."],
      [fa.FaLink, "Source-linked", "Every item keeps its speaker, original phrase and translation. One tap on View source."],
      [fa.FaFileSignature, "Doctor signs", "Flagged items need an explicit decision. Sign twice or retry: exactly one note, task and invoice."],
    ];
    const w = 2.75, h = 1.5, gx = 0.275, gy = 0.25;
    for (let i = 0; i < cards.length; i++) {
      const [ic, t, d] = cards[i];
      const x = 0.6 + (i % 3) * (w + gx), y = 1.55 + Math.floor(i / 3) * (h + gy);
      s.addShape(S.RECTANGLE, { x, y, w, h, fill: { color: C.white }, line: { color: C.line, width: 0.75 } });
      s.addShape(S.RECTANGLE, { x, y, w: 0.06, h, fill: { color: C.teal }, line: { color: C.teal } });
      await iconCircle(s, ic, x + 0.22, y + 0.2, 0.42, C.tealTint, C.teal);
      s.addText(t, { x: x + 0.75, y: y + 0.2, w: w - 0.9, h: 0.42, fontFace: BODY, fontSize: 13, bold: true, color: C.ink, valign: "middle", margin: 0 });
      s.addText(d, { x: x + 0.22, y: y + 0.72, w: w - 0.4, h: 0.72, fontFace: BODY, fontSize: 10, color: C.muted, margin: 0, valign: "top" });
    }
    footer(s, 5);
  }

  // ---------- 6. Demo ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "Demo walkthrough");
    title(s, "A fictional visit on 1 December");
    s.addText("WHAT IS SAID", { x: 0.6, y: 1.45, w: 4, h: 0.25, fontFace: BODY, fontSize: 10, bold: true, color: C.muted, charSpacing: 2, margin: 0 });
    const bubbles = [
      ["Relative", "I get a rash with penicillin.", null],
      ["Patient · Tamil", "ரெண்டு வாரமா ரொம்ப சோர்வா இருக்கு", "I've been feeling very tired for two weeks."],
      ["Patient · Tamil", "எனக்கு ஏதாவது அலர்ஜி இருக்கான்னு தெரியல", "I don't know if I have any allergies."],
      ["Doctor", "We changed the dressing today. Please get a blood count and come back in two weeks.", null],
    ];
    let y = 1.78;
    for (const [who, text, tr] of bubbles) {
      const bh = tr ? 0.78 : (text.length > 40 ? 0.78 : 0.58);
      s.addShape(S.ROUNDED_RECTANGLE, { x: 0.6, y, w: 4.3, h: bh, rectRadius: 0.08, fill: { color: C.white }, line: { color: C.line, width: 0.75 } });
      const runs = [
        { text: who, options: { bold: true, color: C.teal, fontSize: 9.5, breakLine: true } },
        { text: tr ? text : `"${text}"`, options: { color: C.ink, fontSize: 11, fontFace: tr ? TAMIL : BODY, breakLine: !!tr } },
      ];
      if (tr) runs.push({ text: tr, options: { color: C.muted, italic: true, fontSize: 9.5 } });
      s.addText(runs, { x: 0.75, y, w: 4.05, h: bh, fontFace: BODY, valign: "middle", margin: 0 });
      y += bh + 0.1;
    }
    s.addShape(S.LINE, { x: 5.0, y: 3.1, w: 0.3, h: 0, line: { color: C.amber, width: 2.5, endArrowType: "triangle" } });
    s.addText("WHAT COMES OUT", { x: 5.45, y: 1.45, w: 4, h: 0.25, fontFace: BODY, fontSize: 10, bold: true, color: C.muted, charSpacing: 2, margin: 0 });
    s.addShape(S.RECTANGLE, { x: 5.45, y: 1.78, w: 3.95, h: 3.22, fill: { color: C.white }, line: { color: C.line, width: 0.75 }, shadow: shadow() });
    const outs = [
      ["Relative's allergy", "penicillin → rash (not the patient)"],
      ["Patient allergy", "unknown — flagged, doctor confirms"],
      ["Symptom", "fatigue for two weeks"],
      ["Treatment given", "dressing change"],
      ["Test in plan", "blood count (CBC) — no charge"],
      ["Follow-up task", "15 Dec (two weeks from 1 Dec)"],
      ["Billing", "1 × dressing ₹350 → unpaid demo invoice"],
    ];
    let oy = 1.9;
    for (const [k, v] of outs) {
      s.addImage({ data: await icon(fa.FaCheckCircle, k === "Billing" ? C.amber : C.teal), x: 5.62, y: oy + 0.07, w: 0.2, h: 0.2 });
      s.addText([
        { text: k + "  ", options: { bold: true, color: C.ink } },
        { text: v, options: { color: C.muted } },
      ], { x: 5.92, y: oy, w: 3.4, h: 0.34, fontFace: BODY, fontSize: 10.5, valign: "middle", margin: 0 });
      oy += 0.43;
    }
    footer(s, 6);
  }

  // ---------- 7. Architecture ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "What we built");
    title(s, "One app, one API, one database");
    const box = async (x, y, w, h, ic, t, d, fill = C.white, tc = C.ink, dc = C.muted, border = C.line) => {
      s.addShape(S.RECTANGLE, { x, y, w, h, fill: { color: fill }, line: { color: border, width: 0.75 }, shadow: shadow() });
      await iconCircle(s, ic, x + 0.18, y + 0.18, 0.44, fill === C.white ? C.teal : C.white, fill === C.white ? C.white : C.teal);
      s.addText(t, { x: x + 0.72, y: y + 0.18, w: w - 0.85, h: 0.44, fontFace: BODY, fontSize: 13, bold: true, color: tc, valign: "middle", margin: 0 });
      s.addText(d, { x: x + 0.18, y: y + 0.7, w: w - 0.32, h: h - 0.78, fontFace: BODY, fontSize: 10, color: dc, margin: 0, valign: "top" });
    };
    // main row
    await box(0.6, 1.55, 2.6, 1.55, fa.FaMobileAlt, "Flutter app", "iPhone + web. Three role views: clinic assistant, doctor, front desk.");
    await box(3.7, 1.55, 2.6, 1.55, fa.FaServer, "Node + Express API", "Server-side role checks. Approval is idempotent with stable action IDs.", C.teal, C.white, "D5ECE8", C.teal);
    await box(6.8, 1.55, 2.6, 1.55, fa.FaDatabase, "Postgres", "Patient → Encounter → Turn → Draft item → Action.");
    for (const x of [3.22, 6.32]) s.addShape(S.LINE, { x, y: 2.32, w: 0.46, h: 0, line: { color: C.tealMid, width: 2, endArrowType: "triangle", beginArrowType: "triangle" } });
    // providers
    await box(0.6, 3.5, 4.3, 1.2, fa.FaWaveSquare, "Speech-to-text", "Sarvam AI saaras:v4 for Tamil / Tanglish. Fallback: Gemini via OpenRouter.");
    await box(5.1, 3.5, 4.3, 1.2, fa.FaBrain, "Extraction: Claude Sonnet 5.5", "Strict rules for attribution, allergy states, given vs planned, tests and dates.");
    s.addShape(S.LINE, { x: 5.0, y: 3.12, w: 0, h: 0.36, line: { color: C.tealMid, width: 2, endArrowType: "triangle" } });
    s.addShape(S.LINE, { x: 2.75, y: 3.3, w: 4.5, h: 0, line: { color: C.tealMid, width: 1.25, dashType: "dash" } });
    s.addShape(S.LINE, { x: 2.75, y: 3.3, w: 0, h: 0.18, line: { color: C.tealMid, width: 1.25, dashType: "dash" } });
    s.addShape(S.LINE, { x: 7.25, y: 3.3, w: 0, h: 0.18, line: { color: C.tealMid, width: 1.25, dashType: "dash" } });
    // demo badge
    s.addText([
      { text: "Demo mode  ", options: { bold: true, color: C.amberDark } },
      { text: "No API keys? It still runs: rule-based extractor + the scripted visit.", options: { color: C.ink } },
    ], { x: 0.6, y: 4.84, w: 8.8, h: 0.22, fontFace: BODY, fontSize: 9.5, margin: 0, valign: "middle" });
    footer(s, 7);
  }

  // ---------- 8. Dependencies ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "What it depends on");
    title(s, "Dependencies, risks, mitigations");
    const hdr = (t) => ({ text: t, options: { bold: true, color: C.white, fill: { color: C.teal }, fontSize: 10.5 } });
    const rows = [
      ["Tamil speech accuracy (Sarvam)", "Misheard names, doses; code-mixed Tanglish", "Original shown beside translation; unclear quantities flagged; Gemini fallback"],
      ["LLM extraction (Claude)", "Invented orders, wrong-person allergies", "Strict rules, every item source-linked, doctor must sign; answer-key tests"],
      ["Clinic & participant consent", "Someone declines recording", "Consent per participant before the mic opens; manual-note path"],
      ["Data handling — DPDP Act 2023", "Sensitive health data, third-party processing", "Role + clinic access, encryption, no audio/transcripts in logs; agree retention and provider terms before pilot"],
      ["Clinic fee list", "Missing or ambiguous fee", "Flagged for staff; amount confirmed before invoice"],
      ["Doctor adoption", "Review feels like extra work", "Flagged items first, one tap to accept; measure time saved"],
    ];
    const data = [[hdr("Depends on"), hdr("Risk"), hdr("Mitigation")]].concat(rows.map((r, i) => r.map((c, j) => ({
      text: c, options: { fontSize: 10, color: j === 0 ? C.ink : C.muted, bold: j === 0, fill: { color: i % 2 ? C.tealTint : C.white } },
    }))));
    s.addTable(data, { x: 0.6, y: 1.5, w: 8.8, colW: [2.4, 2.6, 3.8], fontFace: BODY, border: { type: "solid", pt: 0.5, color: C.line }, valign: "middle", margin: [4, 8, 4, 8], rowH: 0.46 });
    footer(s, 8);
  }

  // ---------- 9. Metrics ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "Success metrics");
    title(s, "How we'll know it works");
    const stats = [
      ["30%", "less combined time", "Doctor review + staff entry vs manual entry, same scripted visit"],
      ["0", "missed approved tasks", "Every approved follow-up and charge reaches the front desk"],
      ["0", "invented orders or wrong-patient allergies", "Every signed item has a source turn or a clinician addition"],
      ["5", "scripted visits vs answer key", "Clinician-reviewed; includes negation, overlap, conditional test, vague date"],
    ];
    const w = 2.0, gap = 0.27;
    for (let i = 0; i < 4; i++) {
      const [n, l, d] = stats[i];
      const x = 0.6 + i * (w + gap);
      s.addShape(S.RECTANGLE, { x, y: 1.55, w, h: 2.55, fill: { color: C.white }, line: { color: C.line, width: 0.75 }, shadow: shadow() });
      s.addText(n, { x: x + 0.2, y: 1.7, w: w - 0.4, h: 0.9, fontFace: HEAD, fontSize: 48, bold: true, color: i === 0 ? C.amberDark : C.teal, margin: 0, valign: "middle" });
      s.addText(l, { x: x + 0.2, y: 2.62, w: w - 0.4, h: 0.65, fontFace: BODY, fontSize: 11, bold: true, color: C.ink, margin: 0, valign: "top" });
      s.addText(d, { x: x + 0.2, y: 3.35, w: w - 0.4, h: 0.7, fontFace: BODY, fontSize: 9.5, color: C.muted, margin: 0, valign: "top" });
    }
    s.addShape(S.RECTANGLE, { x: 0.6, y: 4.3, w: 8.8, h: 0.65, fill: { color: C.tealTint }, line: { color: C.tealTint } });
    s.addText([
      { text: "Also tested: ", options: { bold: true, color: C.teal } },
      { text: "stop before signing → no new records. Sign twice + one failed billing write → after retry, exactly one note, one task, one invoice. A first-time assistant completes capture and checkout without coaching.", options: { color: C.ink } },
    ], { x: 0.8, y: 4.3, w: 8.4, h: 0.65, fontFace: BODY, fontSize: 10.5, valign: "middle", margin: 0 });
    footer(s, 9);
  }

  // ---------- 10. Launch ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "Launch plan");
    title(s, "Start with one clinic in Chennai, then grow");
    const phases = [
      ["PILOT", "1 clinic, 1 doctor", "Chennai GP clinic, Tamil + English. Validate with one doctor and one assistant."],
      ["EXPAND", "Tamil + English GP clinics", "Same workflow, more clinics. Specialty templates for local test names."],
      ["LANGUAGES", "More of India", "Add languages via Sarvam's 22 Indic languages, starting with high-demand states."],
      ["INTEGRATE", "Connect the ecosystem", "ABDM / ABHA health records, lab orders, UPI payments."],
    ];
    const w = 2.0, gap = 0.27, ly = 1.85;
    s.addShape(S.LINE, { x: 0.8, y: ly, w: 8.4, h: 0, line: { color: C.tealLight, width: 3 } });
    for (let i = 0; i < 4; i++) {
      const [tag, h, d] = phases[i];
      const x = 0.6 + i * (w + gap);
      s.addShape(S.OVAL, { x: x + 0.1, y: ly - 0.15, w: 0.3, h: 0.3, fill: { color: i === 0 ? C.amber : C.teal }, line: { color: C.white, width: 2 } });
      s.addText(`${i + 1} · ${tag}`, { x, y: ly + 0.3, w, h: 0.25, fontFace: BODY, fontSize: 10, bold: true, color: i === 0 ? C.amberDark : C.teal, charSpacing: 2, margin: 0 });
      s.addText(h, { x, y: ly + 0.58, w, h: 0.55, fontFace: HEAD, fontSize: 14, bold: true, color: C.ink, margin: 0, valign: "top" });
      s.addText(d, { x, y: ly + 1.15, w, h: 1.0, fontFace: BODY, fontSize: 10, color: C.muted, margin: 0, valign: "top" });
    }
    s.addShape(S.RECTANGLE, { x: 0.6, y: 4.25, w: 8.8, h: 0.7, fill: { color: C.amberTint }, line: { color: C.amberTint } });
    await iconCircle(s, fa.FaRupeeSign, 0.78, 4.37, 0.46, C.amber, C.white);
    s.addText([
      { text: "Pricing idea: ", options: { bold: true, color: C.amberDark } },
      { text: "flat subscription per clinic per month (to be tested in the pilot), priced well below the staff time it saves. Free during the pilot.", options: { color: C.ink } },
    ], { x: 1.42, y: 4.25, w: 7.8, h: 0.7, fontFace: BODY, fontSize: 11, valign: "middle", margin: 0 });
    footer(s, 10);
  }

  // ---------- 11. Closing ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.tealDark };
    waveform(s, 6.9, 0.55, 1.1, 12, [C.tealMid, C.amber, "2BB3A6"]);
    s.addText("OUR ASK", { x: 0.6, y: 0.6, w: 5, h: 0.3, fontFace: BODY, fontSize: 11, bold: true, color: C.amber, charSpacing: 3, margin: 0 });
    s.addText("Help us put it in a real clinic.", { x: 0.6, y: 0.95, w: 6.2, h: 0.7, fontFace: HEAD, fontSize: 30, bold: true, color: C.white, margin: 0 });
    const asks = [
      [fa.FaClinicMedical, "A pilot clinic", "One Chennai GP clinic and doctor willing to try it on real visits."],
      [fa.FaStethoscope, "Clinician reviewers", "To build and check the five-visit answer key."],
      [fa.FaShieldAlt, "Guidance", "On DPDP compliance and ABDM / ABHA integration."],
    ];
    for (let i = 0; i < 3; i++) {
      const [ic, h, d] = asks[i];
      const x = 0.6 + i * 2.97;
      await iconCircle(s, ic, x, 2.05, 0.55, C.teal, C.white);
      s.addText(h, { x, y: 2.75, w: 2.7, h: 0.32, fontFace: BODY, fontSize: 14, bold: true, color: C.white, margin: 0 });
      s.addText(d, { x, y: 3.08, w: 2.6, h: 0.7, fontFace: BODY, fontSize: 11, color: "BFE3DE", margin: 0, valign: "top" });
    }
    s.addShape(S.LINE, { x: 0.6, y: 4.1, w: 8.8, h: 0, line: { color: "2E5E59", width: 1 } });
    s.addText([
      { text: "Clinic Voice", options: { bold: true, color: C.white, fontFace: HEAD, fontSize: 20 } },
      { text: "   the visit note that writes itself.", options: { italic: true, color: "F8D48A", fontFace: HEAD, fontSize: 16 } },
    ], { x: 0.6, y: 4.3, w: 8.8, h: 0.45, margin: 0, valign: "middle" });
    s.addText("Team Clinic Voice   ·   Thank you", { x: 0.6, y: 4.85, w: 8.8, h: 0.3, fontFace: BODY, fontSize: 10, color: "9FC9C3", margin: 0 });
  }

  await pres.writeFile({ fileName: OUT });
  console.log("wrote", OUT);
})();
