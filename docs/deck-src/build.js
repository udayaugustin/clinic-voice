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
    s.addText("Record the front-desk intake and the consultation in Tamil or English. Claude fills the forms; the doctor reviews and signs. Follow-up and billing reach the front desk automatically.",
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
      [fa.FaUserMd, "Doctor", "Records the consult, signs once", [
        "Waiting list with vitals, allergies",
        "Agree, edit, disagree, source",
        "Flagged items first, then signs"]],
      [fa.FaClipboardList, "Front desk", "Attendant records the intake", [
        "New or existing (2 identifiers)",
        "Consent, then records the talk",
        "Checks form, sends to doctor"]],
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
      { text: "After signing: staff queue  ", options: { bold: true, color: C.amberDark } },
      { text: "books follow-up slots, bills completed services only, issues invoices. No copying from paper.", options: { color: C.ink } },
    ], { x: 0.8, y: 4.6, w: 8.5, h: 0.45, fontFace: BODY, fontSize: 11, valign: "middle", margin: 0 });
    footer(s, 3);
  }

  // ---------- 4. Flow ----------
  {
    const s = pres.addSlide();
    s.background = { color: C.bg };
    kicker(s, "Voice-first flow");
    title(s, "Two stages, one signed note");
    const lanes = [
      ["Stage 1 · Front desk intake", C.tealMid, [
        [fa.FaUserPlus, "Patient + consent", "New or existing (2 IDs). Consent, then Start."],
        [fa.FaMicrophone, "Record the talk", "Streamed live; text ~2\u00A0s after each pause."],
        [fa.FaListUl, "Claude fills intake", "Name, age, phone, allergies, medicines, reason, vitals."],
        [fa.FaPaperPlane, "Check & send", "Agree / Edit / Disagree. Save & send to doctor."],
      ]],
      ["Stage 2 · Doctor consultation", C.teal, [
        [fa.FaClipboardList, "Waiting list", "Reason, allergies and vitals at a glance."],
        [fa.FaMicrophone, "Record consult", "Live text ~2\u00A0s after each pause. Stop: form appears instantly."],
        [fa.FaNotesMedical, "Claude fills note", "Complaint, exam, diagnosis, treatment, meds, advice, tests, concerns, follow-up."],
        [fa.FaFileSignature, "Verify & sign", "AI verifier + safety rules. Flagged first, then sign."],
      ]],
    ];
    const lh = 1.3;
    for (let l = 0; l < lanes.length; l++) {
      const [label, col, steps] = lanes[l];
      const ly = 1.45 + l * (lh + 0.14);
      s.addShape(S.RECTANGLE, { x: 0.6, y: ly, w: 8.8, h: lh, fill: { color: C.white }, line: { color: C.line, width: 0.75 }, shadow: shadow() });
      s.addShape(S.RECTANGLE, { x: 0.6, y: ly, w: 0.06, h: lh, fill: { color: col }, line: { color: col } });
      s.addText(label.toUpperCase(), { x: 0.8, y: ly + 0.1, w: 6, h: 0.25, fontFace: BODY, fontSize: 10, bold: true, color: l ? C.teal : C.amberDark, charSpacing: 2, margin: 0 });
      for (let i = 0; i < steps.length; i++) {
        const [ic, h, d] = steps[i];
        const x = 0.8 + i * 2.15;
        const last = l === 1 && i === steps.length - 1;
        await iconCircle(s, ic, x, ly + 0.48, 0.5, last ? C.amber : col);
        s.addText(h, { x: x + 0.58, y: ly + 0.42, w: 1.38, h: 0.26, fontFace: BODY, fontSize: 11, bold: true, color: C.ink, margin: 0, valign: "top" });
        s.addText(d, { x: x + 0.58, y: ly + 0.68, w: 1.38, h: 0.58, fontFace: BODY, fontSize: 8.5, color: C.muted, margin: 0, valign: "top" });
        if (i < steps.length - 1) {
          s.addShape(S.LINE, { x: x + 1.98, y: ly + 0.73, w: 0.13, h: 0, line: { color: C.tealMid, width: 1.5, endArrowType: "triangle" } });
        }
      }
    }
    s.addShape(S.RECTANGLE, { x: 0.6, y: 4.3, w: 8.8, h: 0.8, fill: { color: C.tealTint }, line: { color: C.tealTint } });
    s.addText([
      { text: "Verified draft: ", options: { bold: true, color: C.teal } },
      { text: "a second AI agent checks every item against the transcript (fix / flag / drop), then deterministic rules check the source turn, date maths and fee match. It can remove orders, never add them. A missing follow-up prompts the doctor. Nothing reaches the record or queues until the doctor signs.", options: { color: C.ink } },
    ], { x: 0.8, y: 4.3, w: 8.4, h: 0.8, fontFace: BODY, fontSize: 10, valign: "middle", margin: 0 });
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
      [fa.FaBan, "No invented orders", "Tests only when the doctor asks. The verifier can drop an order but never add one. Proposed tests create no charge."],
      [fa.FaHistory, "Given vs planned", "Treatment done today is kept apart from the plan. \"Two weeks\" becomes a date from the local visit date."],
      [fa.FaLink, "Source-linked", "Every item keeps its speaker, phrase and translation; a rule checks its source turn. One tap on View source."],
      [fa.FaFileSignature, "Doctor signs", "Flagged items need a decision; a missing follow-up prompts the doctor. Retries: exactly one note, task, invoice."],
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
      ["Intake · Patient, 68 · Tamil", "எனக்கு தெரியல.", "Asked about allergies: \"I don't know.\""],
      ["Intake · Daughter", "I get a rash with penicillin.", null],
      ["Consult · Doctor", "You look pale, may be anaemia. Dressing changed today. Get a blood count, come back in two weeks.", null],
      ["Consult · Patient · Tamil", "சுகர் இருக்குமோன்னு பயமா இருக்கு டாக்டர்.", "\"I'm afraid I might have diabetes, doctor.\""],
    ];
    let y = 1.78;
    for (const [who, text, tr] of bubbles) {
      const bh = tr ? 0.74 : (text.length > 40 ? 0.74 : 0.5);
      s.addShape(S.ROUNDED_RECTANGLE, { x: 0.6, y, w: 4.2, h: bh, rectRadius: 0.08, fill: { color: C.white }, line: { color: C.line, width: 0.75 } });
      const runs = [
        { text: who, options: { bold: true, color: who.startsWith("Intake") ? C.amberDark : C.teal, fontSize: 9, breakLine: true } },
        { text: tr ? text : `"${text}"`, options: { color: C.ink, fontSize: 10.5, fontFace: tr ? TAMIL : BODY, breakLine: !!tr } },
      ];
      if (tr) runs.push({ text: tr, options: { color: C.muted, italic: true, fontSize: 9 } });
      s.addText(runs, { x: 0.75, y, w: 3.95, h: bh, fontFace: BODY, valign: "middle", margin: 0 });
      y += bh + 0.1;
    }
    s.addShape(S.LINE, { x: 4.88, y: 3.1, w: 0.25, h: 0, line: { color: C.amber, width: 2.5, endArrowType: "triangle" } });
    s.addText("WHAT COMES OUT", { x: 5.2, y: 1.45, w: 4, h: 0.25, fontFace: BODY, fontSize: 10, bold: true, color: C.muted, charSpacing: 2, margin: 0 });
    s.addShape(S.RECTANGLE, { x: 5.2, y: 1.78, w: 4.2, h: 3.3, fill: { color: C.white }, line: { color: C.line, width: 0.75 }, shadow: shadow() });
    const outs = [
      ["Intake", "Lakshmi Sundaram, 68 · amlodipine 5 mg · BP 130/85"],
      ["Allergy", "patient unknown; penicillin rash is daughter's (flagged)"],
      ["Diagnosis", "possible anaemia; wound clean"],
      ["Treatment today", "dressing change"],
      ["Medicine", "ferrous sulphate 200 mg twice daily × 30 days"],
      ["Test ordered", "blood count, no charge"],
      ["Concern", "worried about diabetes; no test created"],
      ["Follow-up", "two weeks → 15 Dec, slot booked"],
      ["Billing", "dressing ₹350 → unpaid demo invoice"],
    ];
    let oy = 1.86;
    for (const [k, v] of outs) {
      const ic = k === "Billing" || k === "Follow-up" ? C.amber : k === "Intake" || k === "Allergy" ? C.tealMid : C.teal;
      s.addImage({ data: await icon(fa.FaCheckCircle, ic), x: 5.33, y: oy + 0.08, w: 0.17, h: 0.17 });
      s.addText([
        { text: k + "  ", options: { bold: true, color: C.ink } },
        { text: v, options: { color: C.muted } },
      ], { x: 5.6, y: oy, w: 3.72, h: 0.34, fontFace: BODY, fontSize: 9, valign: "middle", margin: 0 });
      oy += 0.355;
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
    await box(0.6, 1.55, 2.6, 1.55, fa.FaMobileAlt, "Flutter app", "One app for mobile and web: front desk, doctor and staff. Live transcript as you talk.");
    await box(3.7, 1.55, 2.6, 1.55, fa.FaServer, "Node + Express API", "Audio streams in over a WebSocket. Role checks; approval is idempotent.", C.teal, C.white, "D5ECE8", C.teal);
    await box(6.8, 1.55, 2.6, 1.55, fa.FaDatabase, "Postgres", "Patient → Encounter (intake, consult) → Turn → Form item → Action.");
    for (const x of [3.22, 6.32]) s.addShape(S.LINE, { x, y: 2.32, w: 0.46, h: 0, line: { color: C.tealMid, width: 2, endArrowType: "triangle", beginArrowType: "triangle" } });
    // providers
    await box(0.6, 3.5, 4.3, 1.2, fa.FaWaveSquare, "Live speech-to-text", "Gemini 3.1 Flash-Lite via OpenRouter. ~$0.0004 per utterance, about ₹4 per 10-minute visit.");
    await box(5.1, 3.5, 4.3, 1.2, fa.FaBrain, "Claude Sonnet + Haiku", "Sonnet drafts the form and a verifier agent checks it; Haiku runs the live preview.");
    s.addShape(S.LINE, { x: 5.0, y: 3.12, w: 0, h: 0.36, line: { color: C.tealMid, width: 2, endArrowType: "triangle" } });
    s.addShape(S.LINE, { x: 2.75, y: 3.3, w: 4.5, h: 0, line: { color: C.tealMid, width: 1.25, dashType: "dash" } });
    s.addShape(S.LINE, { x: 2.75, y: 3.3, w: 0, h: 0.18, line: { color: C.tealMid, width: 1.25, dashType: "dash" } });
    s.addShape(S.LINE, { x: 7.25, y: 3.3, w: 0, h: 0.18, line: { color: C.tealMid, width: 1.25, dashType: "dash" } });
    // demo badge
    s.addText([
      { text: "Demo mode  ", options: { bold: true, color: C.amberDark } },
      { text: "No API keys? It still runs: scripted two-stage visit + rules engine.", options: { color: C.ink } },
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
      ["Speech-to-text: Gemini 3.1 Flash-Lite (OpenRouter)", "Misheard names, doses; code-mixed Tanglish", "Original beside translation; unclear quantities flagged. ~₹4 per 10-min visit"],
      ["Claude Sonnet (draft + verifier), Haiku (preview)", "Invented orders, wrong-person allergies", "Verifier drops, never adds; source-turn, date and fee rules; doctor signs"],
      ["Clinic & participant consent", "Someone declines recording", "Consent per participant before the mic opens; manual-note path"],
      ["Data handling — DPDP Act 2023", "Sensitive health data, third-party processing", "Role + clinic access, encryption, no audio/transcripts in logs; agree retention and provider terms before pilot"],
      ["Node/Express + Postgres; one Flutter app", "No keys or provider outage", "Keyless demo mode: scripted visit + rules engine; fees matched to clinic list"],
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
    kicker(s, "Success metrics & evidence");
    title(s, "How we'll know it works");
    const stats = [
      ["30%", "less combined time", "Doctor review + staff entry vs manual entry, same scripted visit"],
      ["0", "missed approved tasks", "Every approved follow-up and charge reaches the front desk"],
      ["0", "invented orders or wrong-patient allergies", "Every signed item has a source turn or a clinician addition"],
      ["5/5", "scripted visits match the clinical answer key", "Negation, relative's allergy, conditional tests, vague follow-up"],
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
      { text: "Evidence: ", options: { bold: true, color: C.teal } },
      { text: "end-to-end tests pass in live and keyless mode. Stop before signing → no new records. Sign twice + one failed billing write → after retry, exactly one note, one task, one invoice.", options: { color: C.ink } },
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
      ["LANGUAGES", "More of India", "Add more Indic languages, starting with high-demand states."],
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
    s.addText([
      { text: "github.com/udayaugustin/clinic-voice", options: { bold: true, color: "F8D48A", hyperlink: { url: "https://github.com/udayaugustin/clinic-voice" } } },
      { text: "   ·   Team Clinic Voice   ·   Thank you" },
    ], { x: 0.6, y: 4.85, w: 8.8, h: 0.3, fontFace: BODY, fontSize: 10, color: "9FC9C3", margin: 0 });
  }

  await pres.writeFile({ fileName: OUT });
  console.log("wrote", OUT);
})();
