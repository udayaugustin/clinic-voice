const WORD_NUMBERS = {
  one: 1, a: 1, an: 1, two: 2, three: 3, four: 4, five: 5, six: 6,
  seven: 7, eight: 8, nine: 9, ten: 10, twelve: 12,
};
const UNIT_DAYS = { day: 1, week: 7, fortnight: 14 };

// Parses "two weeks", "10 days", "1 month", "a fortnight"; returns null when vague.
export function parseInterval(text) {
  if (!text) return null;
  const m = String(text).toLowerCase().match(/\b(\d+|[a-z]+)\s+(day|week|fortnight|month)s?\b/);
  if (!m) return null;
  const n = /^\d+$/.test(m[1]) ? Number(m[1]) : WORD_NUMBERS[m[1]];
  if (!n) return null;
  return { n, unit: m[2] };
}

// Adds the interval to the local visit date (YYYY-MM-DD, no timezone shift).
export function addInterval(visitDate, interval) {
  if (!interval) return null;
  const [y, mo, d] = visitDate.split('-').map(Number);
  const date = new Date(Date.UTC(y, mo - 1, d));
  if (interval.unit === 'month') {
    // Clamp to month end so 31 Jan + 1 month is 28 Feb, not 3 Mar.
    const lastDay = new Date(Date.UTC(y, mo - 1 + interval.n + 1, 0)).getUTCDate();
    return new Date(Date.UTC(y, mo - 1 + interval.n, Math.min(d, lastDay))).toISOString().slice(0, 10);
  }
  date.setUTCDate(date.getUTCDate() + interval.n * UNIT_DAYS[interval.unit]);
  return date.toISOString().slice(0, 10);
}

export function todayLocal() {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date());
}

// 20-minute slots 10:00–13:00 IST for the given date.
export function slotsFor(date) {
  const out = [];
  for (let mins = 10 * 60; mins < 13 * 60; mins += 20) {
    const hh = String(Math.floor(mins / 60)).padStart(2, '0');
    const mm = String(mins % 60).padStart(2, '0');
    out.push(`${date}T${hh}:${mm}:00+05:30`);
  }
  return out;
}
