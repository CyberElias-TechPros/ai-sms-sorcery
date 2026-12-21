import test from 'node:test';
import assert from 'node:assert/strict';
import { smsSegments } from '../worker/src/lib/smsSegments.ts';

const estimate = (text, encoding, units, segments) =>
  assert.deepEqual(smsSegments(text), { encoding, units, segments });

test('empty and GSM basic single and multipart boundaries', () => {
  estimate('', 'GSM-7', 0, 0);
  estimate('A'.repeat(160), 'GSM-7', 160, 1);
  estimate('A'.repeat(161), 'GSM-7', 161, 2);
  estimate('A'.repeat(306), 'GSM-7', 306, 2);
  estimate('A'.repeat(307), 'GSM-7', 307, 3);
});

test('GSM extension characters use two septets', () => {
  estimate('^{}\\[~]|€\f', 'GSM-7', 20, 1);
  estimate('€'.repeat(80), 'GSM-7', 160, 1);
  estimate('€'.repeat(81), 'GSM-7', 162, 2);
  // Escape pairs must not be split over a multipart boundary.
  estimate('€'.repeat(153), 'GSM-7', 306, 3);
});

test('Unicode uses UTF-16 units and does not split surrogate pairs', () => {
  estimate('中'.repeat(70), 'UCS-2', 70, 1);
  estimate('中'.repeat(71), 'UCS-2', 71, 2);
  estimate('😀'.repeat(35), 'UCS-2', 70, 1);
  estimate('😀'.repeat(36), 'UCS-2', 72, 2);
  estimate('😀'.repeat(67), 'UCS-2', 134, 3);
  estimate('á', 'UCS-2', 2, 1);
});

test('detect mixed GSM and Unicode text', () => {
  estimate('Price €10', 'GSM-7', 10, 1);
  estimate('Hello 😀', 'UCS-2', 8, 1);
});
