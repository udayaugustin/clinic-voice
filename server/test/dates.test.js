import { test } from 'node:test';
import assert from 'node:assert/strict';
import { addInterval, parseInterval } from '../src/dates.js';

test('follow-up interval to local date', () => {
  assert.equal(addInterval('2026-12-01', parseInterval('two weeks')), '2026-12-15');
  assert.equal(addInterval('2026-12-01', parseInterval('come back in 10 days')), '2026-12-11');
  assert.equal(addInterval('2026-01-31', parseInterval('1 month')), '2026-02-28');
  assert.equal(addInterval('2026-12-20', parseInterval('a fortnight')), '2027-01-03');
  assert.equal(parseInterval('sometime next month'), null);
});
