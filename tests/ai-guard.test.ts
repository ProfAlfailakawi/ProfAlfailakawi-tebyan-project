import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { bearerUid, clientIp, createDailyQuota, createRateLimiter, guestKey } from '../functions/aiGuard.js';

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

test('guestKey: two people behind one shared egress get different keys; a lone hop stays itself', () => {
  // If the last hop were Hosting's shared egress, the first entry still tells people apart.
  assert.notEqual(guestKey(req('203.0.113.9, 35.1.1.1')), guestKey(req('198.51.100.7, 35.1.1.1')));
  assert.equal(guestKey(req('203.0.113.9, 35.1.1.1')), '35.1.1.1|203.0.113.9');
  assert.equal(guestKey(req('203.0.113.9')), '203.0.113.9');
  assert.equal(guestKey(req(undefined, { ip: '192.0.2.4' })), '192.0.2.4');
  // Two callers with different real addresses never share a key, whatever they put first.
  assert.notEqual(guestKey(req('1.2.3.4, 203.0.113.9')), guestKey(req('1.2.3.4, 198.51.100.7')));
});

test('every limiter in functions/index.js uses the guest key and /api/_xff returns a count only', () => {
  const fn = readFileSync(new URL('../functions/index.js', import.meta.url), 'utf8');
  assert.match(fn, /const callerIp = \(req\) => guestKey\(req, TRUSTED_PROXY_HOPS\);/);
  // 3 AI/contact limiters + the linked sign-in module (functions/identityLinks.js).
  assert.equal((fn.match(/keyGenerator: \(req\) => callerIp\(req\)/g) || []).length, 4);
  assert.equal((fn.match(/keyGenerator:/g) || []).length, 4);
  assert.match(fn, /res\.json\(\{ count: xffCount\(req\), hops: TRUSTED_PROXY_HOPS \}\)/);
});
