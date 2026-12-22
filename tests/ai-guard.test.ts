import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { bearerUid, clientIp, createDailyQuota, createGuestGate, createRateLimiter, guestKey } from '../functions/aiGuard.js';

const req = (xff?: string, extra: Record<string, unknown> = {}) => ({ headers: xff === undefined ? {} : { 'x-forwarded-for': xff }, ...extra });

test('clientIp takes the trusted right end of X-Forwarded-For, never the client-written first value', () => {
  assert.equal(clientIp(req('6.6.6.6, 203.0.113.9')), '203.0.113.9');
  assert.equal(clientIp(req('6.6.6.6, 203.0.113.9, 10.0.0.1'), 2), '203.0.113.9');
  assert.equal(clientIp(req('203.0.113.9')), '203.0.113.9');
  // A client rotating its own first value keeps the same key.
  assert.equal(clientIp(req('1.1.1.1, 198.51.100.7')), clientIp(req('2.2.2.2, 198.51.100.7')));
  assert.equal(clientIp(req(undefined, { ip: '192.0.2.4' })), '192.0.2.4');
  assert.equal(clientIp(req('198.51.100.7'), 3), 'unknown');
});

test('bearerUid: only a verified token names a user; the token is not logged', async () => {
  const verify = async (t: string) => { if (t === 'good') return { uid: 'u1' }; throw Object.assign(new Error('bad'), { code: 'auth/argument-error' }); };
  const withAuth = (v: string) => ({ headers: {}, header: (n: string) => (n === 'Authorization' ? v : undefined) });
  assert.equal(await bearerUid(withAuth('Bearer good'), verify), 'u1');
  const logged: unknown[] = [];
  const warn = console.warn; console.warn = (...a: unknown[]) => { logged.push(...a); };
  try { assert.equal(await bearerUid(withAuth('Bearer secret-token-value'), verify), null); } finally { console.warn = warn; }
  assert.ok(!logged.some((x) => String(x).includes('secret-token-value')));
  assert.equal(await bearerUid(withAuth(''), verify), null);
  assert.equal(await bearerUid(withAuth('Basic abc'), verify), null);
});

test('rate limiter and daily quota count per key and reset', () => {
  let now = 0;
  const limited = createRateLimiter({ windowMs: 1000, max: 2, now: () => now });
  assert.deepEqual([limited('a'), limited('a'), limited('a'), limited('b')], [false, false, true, false]);
  now = 1000;
  assert.equal(limited('a'), false);

  let t = Date.parse('2026-12-09T10:00:00Z');
  const over = createDailyQuota({ max: 2, now: () => t });
  assert.deepEqual([over('u'), over('u'), over('u'), over('v')], [false, false, true, false]);
  t = Date.parse('2026-12-10T00:00:01Z');
  assert.equal(over('u'), false);
});

test('functions/index.js keys limits on the trusted address and accepts a verified ID token under enforcement', () => {
  const fn = readFileSync(new URL('../functions/index.js', import.meta.url), 'utf8');
  assert.doesNotMatch(fn, /x-forwarded-for"\] \|\| req\.ip \|\| "unknown"\)\.split\(","\)\[0\]/);
  assert.match(fn, /if \(await callerUid\(req\)\) return true;/);
  assert.match(fn, /overDailyQuota\(uid\)/);
  assert.match(fn, /APP_CHECK_ENFORCE/);
});

test('guestKey behind Hosting (2 hops): the client entry is the key, the changing Google hop is ignored', () => {
  // Same visitor reaching different Google front ends keeps one bucket (the bug: the key included that hop).
  assert.equal(guestKey(req('203.0.113.9, 35.1.1.1'), 2), guestKey(req('203.0.113.9, 35.9.9.9'), 2));
  // Different visitors never share a bucket, even through the same Google front end.
  assert.notEqual(guestKey(req('203.0.113.9, 35.1.1.1'), 2), guestKey(req('198.51.100.7, 35.1.1.1'), 2));
  // A client-written leading value cannot change its key.
  assert.equal(guestKey(req('6.6.6.6, 203.0.113.9, 35.1.1.1'), 2), '203.0.113.9');
  assert.equal(guestKey(req(undefined, { ip: '192.0.2.4' }), 2), '192.0.2.4');
});

test('every limiter in functions/index.js uses the guest key and /api/_xff returns a count only', () => {
  const fn = readFileSync(new URL('../functions/index.js', import.meta.url), 'utf8');
  assert.match(fn, /const callerIp = \(req\) => guestKey\(req, TRUSTED_PROXY_HOPS\);/);
  assert.equal((fn.match(/keyGenerator: \(req\) => callerIp\(req\)/g) || []).length, 3);
  assert.match(fn, /res\.json\(\{ count: xffCount\(req\), hops: TRUSTED_PROXY_HOPS \}\)/);
});

test('guests who forge a new address on every call still meet one total', () => {
  const gate = createGuestGate({
    keyOf: (r: any) => guestKey(r, 2),
    perCaller: [createRateLimiter({ windowMs: 1000, max: 2, now: () => 0 })],
    total: [createDailyQuota({ max: 5, now: () => 0 })],
  });
  // One visitor over their own limit does not use up everyone's total.
  const one = req('203.0.113.9, 35.1.1.1');
  assert.deepEqual(Array.from({ length: 6 }, () => gate(one, null)), [false, false, true, true, true, true]);
  const forged = Array.from({ length: 5 }, (_, i) => gate(req(`6.6.6.${i}, 198.51.100.7`), null));
  assert.deepEqual(forged, [false, false, false, true, true]);
  assert.equal(gate(one, 'signed-in-uid'), false);
});
