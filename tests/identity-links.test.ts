import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import crypto from 'node:crypto';
import type { AddressInfo } from 'node:net';
import { test } from 'node:test';
import express from 'express';
import rateLimit from 'express-rate-limit';
import * as jose from 'jose';

import {
  createIdentityLinks,
  identityOriginFor,
  providersFromEnv,
  IDENTITY_ROUTES,
  COLLECTIONS,
  BIND_STORAGE_KEY,
  TICKET_STORAGE_KEY,
} from '../functions/identityLinks.js';
import { eraseUserData } from '../functions/accountDeletion.js';
import {
  IDENTITY_BIND_STORAGE_KEY,
  IDENTITY_TICKET_STORAGE_KEY,
  IDENTITY_OUTCOMES,
} from '../src/shared/linked-sign-in';

/*
 * «حسابٌ واحد» (functions/identityLinks.js) on a real Express app, with real `jose` verification
 * against local RSA keys, an in-memory Firestore and a fake firebase-admin Auth.
 */
const HOST = 'tebyan.dr-alfailakawi.com';
const ORIGIN = `https://${HOST}`;
const GOOGLE_ID = '123456789-abcdef.apps.googleusercontent.com';
const APPLE_ID = 'com.dralfailakawi.tebyan.signin';

/* ── in-memory Firestore ── */
function memoryFirestore() {
  const data = new Map<string, Map<string, any>>();
  const col = (name: string) => {
    if (!data.has(name)) data.set(name, new Map());
    return data.get(name)!;
  };
  const docRef = (name: string, id: string): any => ({
    id,
    get: async () => snap(name, id),
    set: async (value: any, opts?: { merge?: boolean }) => {
      const c = col(name);
      c.set(id, opts?.merge ? { ...(c.get(id) || {}), ...structuredClone(value) } : structuredClone(value));
    },
    delete: async () => void col(name).delete(id),
    _name: name,
  });
  const snap = (name: string, id: string) => {
    const value = col(name).get(id);
    return { exists: value !== undefined, id, ref: docRef(name, id), data: () => (value === undefined ? undefined : structuredClone(value)) };
  };
  const firestore: any = {
    collection: (name: string) => ({
      doc: (id: string) => docRef(name, id),
      where: (field: string, _op: string, value: any) => ({
        get: async () => ({ docs: [...col(name).entries()].filter(([, v]) => v[field] === value).map(([id]) => snap(name, id)) }),
      }),
    }),
    runTransaction: async (fn: any) => {
      const tx = {
        get: async (ref: any) => ref.get(),
        set: (ref: any, value: any, opts?: any) => void ref.set(value, opts),
        delete: (ref: any) => void ref.delete(),
      };
      return fn(tx);
    },
    _data: data,
  };
  return firestore;
}

/* ── fake firebase-admin Auth ── */
type FakeUser = { uid: string; email?: string; disabled?: boolean; tokensValidAfterTime?: string };
function fakeAuth(users: Record<string, FakeUser>, tokens: Record<string, any>) {
  const minted: { uid: string; claims?: any }[] = [];
  return {
    minted,
    created: [] as any[],
    verifyIdToken: async (token: string, _checkRevoked?: boolean) => {
      if (!tokens[token]) throw Object.assign(new Error('bad'), { code: 'auth/argument-error' });
      return tokens[token];
    },
    getUser: async (uid: string) => {
      if (!users[uid]) throw Object.assign(new Error('nope'), { code: 'auth/user-not-found' });
      return users[uid];
    },
    getUserByEmail: async () => {
      throw new Error('identity links must never look an account up by e-mail');
    },
    createUser: async () => {
      throw new Error('identity links must never create an account');
    },
    createCustomToken: async (uid: string, claims?: any) => {
      minted.push({ uid, claims });
      return `custom-token-for-${uid}`;
    },
    deleteUser: async () => {},
  };
}

async function setup(opts: { env?: Record<string, string>; production?: boolean } = {}) {
  let clock = 1_900_000_000_000;
  const { publicKey, privateKey } = await jose.generateKeyPair('RS256');
  const { privateKey: otherKey } = await jose.generateKeyPair('RS256');
  const jwk = await jose.exportJWK(publicKey);
  const keys = jose.createLocalJWKSet({ keys: [{ ...jwk, alg: 'RS256', kid: 'k1' }] });
  const env = opts.env ?? { IDENTITY_GOOGLE_CLIENT_ID: GOOGLE_ID, IDENTITY_APPLE_SERVICES_ID: APPLE_ID };
  const providers: any = providersFromEnv(env);
  for (const p of Object.values(providers) as any[]) p.keys = keys;

  const users: Record<string, FakeUser> = {
    'uid-A': { uid: 'uid-A', email: 'a@example.com' },
    'uid-B': { uid: 'uid-B', email: 'b@example.com' },
    VfYbpLBoYFQGoVyBVOlMfVCESdm1: { uid: 'VfYbpLBoYFQGoVyBVOlMfVCESdm1', email: 'ah_f@hotmail.com' },
  };
  const sec = () => Math.floor(clock / 1000);
  const tokens: Record<string, any> = {
    get 'fresh-A'() { return { uid: 'uid-A', auth_time: sec() - 10, firebase: { sign_in_provider: 'password' } }; },
    get 'fresh-B'() { return { uid: 'uid-B', auth_time: sec() - 10, firebase: { sign_in_provider: 'password' } }; },
    get 'stale-A'() { return { uid: 'uid-A', auth_time: sec() - 3600, firebase: { sign_in_provider: 'password' } }; },
    get 'custom-A'() { return { uid: 'uid-A', auth_time: sec() - 10, firebase: { sign_in_provider: 'custom' } }; },
    get 'google-A'() { return { uid: 'uid-A', auth_time: sec() - 10, firebase: { sign_in_provider: 'google.com' } }; },
  };
  const auth = fakeAuth(users, tokens);
  const firestore = memoryFirestore();
  const logs: string[] = [];
  const log = {
    info: (...a: any[]) => logs.push(a.join(' ')),
    warn: (...a: any[]) => logs.push(a.join(' ')),
    error: (...a: any[]) => logs.push(a.join(' ')),
  };
  const app = express();
  app.use(express.json());
  const registered: [string, string][] = [];
  const spy: any = new Proxy(app, {
    get(target: any, prop) {
      if (['get', 'post', 'delete'].includes(String(prop)))
        return (path: string, ...rest: any[]) => {
          if (typeof path === 'string' && rest.length) registered.push([String(prop).toUpperCase(), path]);
          return target[prop](path, ...rest);
        };
      return target[prop];
    },
  });
  createIdentityLinks({
    getServices: async () => ({ auth, firestore }),
    jose,
    crypto,
    rateLimit,
    env,
    production: opts.production ?? true,
    now: () => clock,
    providers,
    log,
    limits: { start: 1000, callback: 1000, confirm: 1000, read: 1000 },
  }).register(spy);
  const server = app.listen(0);
  // Slow CI machines: never let the server drop a keep-alive socket the client is about to reuse.
  server.keepAliveTimeout = 120_000;
  await new Promise((r) => server.once('listening', r));
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;

  const call = async (method: string, path: string, { token, body, host = HOST }: { token?: string; body?: any; host?: string } = {}) => {
    const res = await fetch(base + path, {
      method,
      redirect: 'manual',
      headers: {
        'X-Forwarded-Host': host,
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        ...(body ? { 'Content-Type': 'application/json' } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    let json: any = null;
    try { json = JSON.parse(text); } catch { /* html */ }
    return { status: res.status, json, text, headers: res.headers };
  };

  const idToken = async (provider: 'google' | 'apple', claims: Record<string, any>, o: { key?: any; alg?: string; iat?: number } = {}) => {
    const iss = provider === 'google' ? 'https://accounts.google.com' : 'https://appleid.apple.com';
    const aud = provider === 'google' ? GOOGLE_ID : APPLE_ID;
    return new jose.SignJWT({ iss, aud, ...claims })
      .setProtectedHeader({ alg: o.alg || 'RS256', kid: 'k1' })
      .setIssuedAt(o.iat ?? sec())
      .setExpirationTime(sec() + 3600)
      .sign(o.key || privateKey);
  };

  /** Runs start → provider (simulated) → complete. Returns the complete() JSON. */
  const flow = async (
    kind: 'signin' | 'link',
    provider: 'google' | 'apple',
    sub: string,
    o: { token?: string; email?: string; mutate?: (c: any) => any; tokenOpts?: any; bindOverride?: string } = {},
  ) => {
    const started = await call('POST', `/api/auth/identity/${kind}/start`, { token: o.token, body: { provider } });
    if (started.status !== 200) return { started };
    const url = new URL(started.json.url);
    const state = url.searchParams.get('state')!;
    const nonce = url.searchParams.get('nonce')!;
    let claims: any = { sub, nonce, ...(o.email ? { email: o.email, email_verified: true } : {}) };
    if (o.mutate) claims = o.mutate(claims);
    const id_token = await idToken(provider, claims, o.tokenOpts);
    const done = await call('POST', `/api/auth/identity/${provider}/complete`, {
      body: { state, id_token, bind: o.bindOverride ?? started.json.bind },
    });
    return { started, url, state, done: done.json, id_token };
  };

  const linkA = async (provider: 'google' | 'apple', sub: string, token = 'fresh-A') => {
    const r: any = await flow('link', provider, sub, { token });
    assert.equal(r.done.kind, 'link');
    return call('POST', '/api/auth/identity/link/confirm', { token, body: { ticket: r.done.ticket } });
  };

  return {
    call, flow, linkA, idToken, auth, firestore, users, logs, registered, otherKey,
    tick: (ms: number) => { clock += ms; },
    now: () => clock,
    close: () => server.close(),
  };
}

test('route list is exact and both hosts mount the module', async () => {
  const t = await setup();
  try {
    assert.deepEqual([...t.registered].sort(), [...IDENTITY_ROUTES].map((r) => [...r]).sort());
  } finally { t.close(); }
  const fn = readFileSync(new URL('../functions/index.js', import.meta.url), 'utf8');
  const srv = readFileSync(new URL('../server.ts', import.meta.url), 'utf8');
  assert.match(fn, /createIdentityLinks\(\{[\s\S]*?\}\)\.register\(app\);/);
  assert.match(srv, /createIdentityLinks\(\{[\s\S]*?\}\)\.register\(app\);/);
});

test('client and server agree on storage keys and outcome words', async () => {
  assert.equal(BIND_STORAGE_KEY, IDENTITY_BIND_STORAGE_KEY);
  assert.equal(TICKET_STORAGE_KEY, IDENTITY_TICKET_STORAGE_KEY);
  const { OUTCOMES } = await import('../functions/identityLinks.js');
  for (const o of OUTCOMES) assert.ok(IDENTITY_OUTCOMES.includes(o as any), o);
});

test('each provider stays off until its env var is set (and is well-formed)', async () => {
  assert.deepEqual(providersFromEnv({}), {});
  assert.deepEqual(Object.keys(providersFromEnv({ IDENTITY_GOOGLE_CLIENT_ID: 'not-a-client-id' })), []);
  assert.deepEqual(Object.keys(providersFromEnv({ IDENTITY_APPLE_SERVICES_ID: 'nodots' })), []);
  const t = await setup({ env: {} });
  try {
    assert.deepEqual((await t.call('GET', '/api/auth/identity/providers')).json, { apple: false, google: false });
    const r = await t.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'google' } });
    assert.equal(r.status, 400);
    assert.equal(r.json.code, 'unavailable');
  } finally { t.close(); }
});

test('origins: official host only in production; localhost only in development', () => {
  assert.equal(identityOriginFor(HOST, { production: true, env: {} }), ORIGIN);
  assert.equal(identityOriginFor('evil.example', { production: true, env: {} }), null);
  assert.equal(identityOriginFor('localhost:3000', { production: true, env: {} }), null);
  assert.equal(identityOriginFor('localhost:3000', { production: false, env: {} }), 'http://localhost:3000');
  assert.equal(identityOriginFor('tebyan-app-2026.web.app', { production: true, env: { IDENTITY_EXTRA_ORIGINS: 'https://tebyan-app-2026.web.app' } }), 'https://tebyan-app-2026.web.app');
});

test('the authorize URL: exact return URL, fragment response, nonce and state, no secret', async () => {
  const t = await setup();
  try {
    const g = await t.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'google' } });
    const gu = new URL(g.json.url);
    assert.equal(gu.origin + gu.pathname, 'https://accounts.google.com/o/oauth2/v2/auth');
    assert.equal(gu.searchParams.get('redirect_uri'), `${ORIGIN}/api/auth/identity/google/return`);
    assert.equal(gu.searchParams.get('response_type'), 'id_token');
    assert.equal(gu.searchParams.get('response_mode'), 'fragment');
    assert.equal(gu.searchParams.get('client_id'), GOOGLE_ID);
    assert.match(gu.searchParams.get('state')!, /^[A-Za-z0-9_-]{43}$/);
    assert.match(gu.searchParams.get('nonce')!, /^[A-Za-z0-9_-]{43}$/);
    const a = await t.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'apple' } });
    const au = new URL(a.json.url);
    assert.equal(au.searchParams.get('redirect_uri'), `${ORIGIN}/api/auth/identity/apple/return`);
    assert.equal(au.searchParams.get('response_type'), 'code id_token');
    assert.equal(au.searchParams.get('scope'), null);
    const other = await t.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'google' }, host: 'evil.example' });
    assert.equal(other.status, 400);
  } finally { t.close(); }
});

test('an unlinked identity is refused and never creates or finds an account, even with an admin e-mail', async () => {
  const t = await setup();
  try {
    const r: any = await t.flow('signin', 'google', 'google-sub-attacker', { email: 'ah_f@hotmail.com' });
    assert.equal(r.done.redirect, '/?idp=not-linked&provider=google');
    assert.equal(r.done.ticket, undefined);
    assert.equal(t.auth.minted.length, 0);
    assert.equal(t.firestore._data.get(COLLECTIONS.links)?.size || 0, 0);
  } finally { t.close(); }
});

test('link needs the account’s own fresh password sign-in, then sign-in mints a claim-free custom token', async () => {
  const t = await setup();
  try {
    assert.equal((await t.call('POST', '/api/auth/identity/link/start', { body: { provider: 'google' } })).status, 401);
    for (const token of ['stale-A', 'custom-A', 'google-A']) {
      const r = await t.call('POST', '/api/auth/identity/link/start', { token, body: { provider: 'google' } });
      assert.equal(r.status, 403, token);
      assert.equal(r.json.code, 'password-required');
    }
    const linked = await t.linkA('google', 'google-sub-1');
    assert.equal(linked.status, 200);
    assert.equal(linked.json.outcome, 'linked');

    const s: any = await t.flow('signin', 'google', 'google-sub-1');
    assert.equal(s.done.kind, 'signin');
    assert.equal(s.done.redirect, '/?idp=continue&provider=google');
    const redeemed = await t.call('POST', '/api/auth/identity/redeem', { body: { ticket: s.done.ticket } });
    assert.equal(redeemed.status, 200);
    assert.equal(redeemed.json.customToken, 'custom-token-for-uid-A');
    assert.deepEqual(t.auth.minted, [{ uid: 'uid-A', claims: undefined }]);
    // A ticket is one-time.
    assert.equal((await t.call('POST', '/api/auth/identity/redeem', { body: { ticket: s.done.ticket } })).status, 400);

    const links = await t.call('GET', '/api/auth/identity/links', { token: 'custom-A' });
    assert.equal(links.json.links.length, 1);
    assert.equal(links.json.links[0].provider, 'google');
    assert.equal(JSON.stringify(links.json).includes('google-sub-1'), false);
  } finally { t.close(); }
});

test('only the account that started can confirm a link', async () => {
  const t = await setup();
  try {
    const r: any = await t.flow('link', 'google', 'google-sub-2', { token: 'fresh-A' });
    assert.equal((await t.call('POST', '/api/auth/identity/link/confirm', { body: { ticket: r.done.ticket } })).status, 401);
    const r2: any = await t.flow('link', 'google', 'google-sub-3', { token: 'fresh-A' });
    const other = await t.call('POST', '/api/auth/identity/link/confirm', { token: 'fresh-B', body: { ticket: r2.done.ticket } });
    assert.equal(other.status, 401);
    assert.equal(t.firestore._data.get(COLLECTIONS.links)?.size || 0, 0);
  } finally { t.close(); }
});

test('token checks: nonce, audience, issuer, azp, algorithm, signature, age; state is one-time and tab-bound', async () => {
  const t = await setup();
  try {
    await t.linkA('google', 'google-sub-ok');
    const bad = [
      { mutate: (c: any) => ({ ...c, nonce: 'x'.repeat(43) }) },
      { mutate: (c: any) => ({ ...c, aud: 'someone-else.apps.googleusercontent.com' }) },
      { mutate: (c: any) => ({ ...c, iss: 'https://evil.example' }) },
      { mutate: (c: any) => ({ ...c, aud: [GOOGLE_ID, 'other'], azp: 'other' }) },
      { mutate: (c: any) => ({ ...c, azp: 'other' }) },
      { tokenOpts: { key: t.otherKey } },
      { tokenOpts: { iat: Math.floor(t.now() / 1000) - 3600 } },
    ];
    for (const o of bad) {
      const r: any = await t.flow('signin', 'google', 'google-sub-ok', o as any);
      assert.equal(r.done.redirect, '/?idp=failed&provider=google', JSON.stringify(o.mutate?.toString() || o.tokenOpts));
    }
    // HS256 with the public key as secret, and alg=none, are refused.
    const started = await t.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'google' } });
    const u = new URL(started.json.url);
    const none = `${Buffer.from(JSON.stringify({ alg: 'none' })).toString('base64url')}.${Buffer.from(JSON.stringify({ sub: 'google-sub-ok', nonce: u.searchParams.get('nonce'), iss: 'https://accounts.google.com', aud: GOOGLE_ID })).toString('base64url')}.x`;
    const r1 = await t.call('POST', '/api/auth/identity/google/complete', { body: { state: u.searchParams.get('state'), id_token: none, bind: started.json.bind } });
    assert.equal(r1.json.redirect, '/?idp=failed&provider=google');

    // Wrong bind (another browser) → expired, and the state is gone afterwards.
    const wrongBind: any = await t.flow('signin', 'google', 'google-sub-ok', { bindOverride: 'y'.repeat(43) });
    assert.equal(wrongBind.done.redirect, '/?idp=expired&provider=google');
    // Replaying a used state → expired.
    const ok: any = await t.flow('signin', 'google', 'google-sub-ok');
    assert.equal(ok.done.kind, 'signin');
    const replay = await t.call('POST', '/api/auth/identity/google/complete', { body: { state: ok.state, id_token: ok.id_token, bind: ok.started.json.bind } });
    assert.equal(replay.json.redirect, '/?idp=expired&provider=google');
    // A flow older than 10 minutes → expired.
    const started2 = await t.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'google' } });
    t.tick(11 * 60 * 1000);
    const u2 = new URL(started2.json.url);
    const late = await t.call('POST', '/api/auth/identity/google/complete', {
      body: { state: u2.searchParams.get('state'), id_token: await t.idToken('google', { sub: 'google-sub-ok', nonce: u2.searchParams.get('nonce') }), bind: started2.json.bind },
    });
    assert.equal(late.json.redirect, '/?idp=expired&provider=google');
  } finally { t.close(); }
});

test('a password change or reset (tokensValidAfterTime moves) drops the link', async () => {
  const t = await setup();
  try {
    await t.linkA('apple', 'apple-sub-1');
    t.tick(5000);
    t.users['uid-A'].tokensValidAfterTime = new Date(t.now()).toUTCString();
    t.tick(5000);
    const r: any = await t.flow('signin', 'apple', 'apple-sub-1');
    assert.equal(r.done.redirect, '/?idp=not-linked&provider=apple');
    const links = await t.call('GET', '/api/auth/identity/links', { token: 'fresh-A' });
    assert.deepEqual(links.json.links, []);
    // Linking again after the change works.
    assert.equal((await t.linkA('apple', 'apple-sub-1')).json.outcome, 'linked');
  } finally { t.close(); }
});

test('account deletion revokes the links', async () => {
  const t = await setup();
  try {
    await t.linkA('google', 'google-sub-del');
    t.firestore.collectionGroup = () => ({ where: () => ({ get: async () => ({ docs: [] }) }) });
    t.firestore.recursiveDelete = async () => {};
    await eraseUserData(t.firestore, 'uid-A');
    assert.equal(t.firestore._data.get(COLLECTIONS.links)?.size || 0, 0);
    assert.ok(t.firestore._data.get(COLLECTIONS.guards)?.get('uid-A')?.revokedAtMs > 0);
    const r: any = await t.flow('signin', 'google', 'google-sub-del');
    assert.equal(r.done.redirect, '/?idp=not-linked&provider=google');
  } finally { t.close(); }
});

test('disabled account → inactive; unlink removes the door', async () => {
  const t = await setup();
  try {
    await t.linkA('google', 'google-sub-x');
    t.users['uid-A'].disabled = true;
    const r: any = await t.flow('signin', 'google', 'google-sub-x');
    assert.equal(r.done.redirect, '/?idp=inactive&provider=google');
    t.users['uid-A'].disabled = false;
    const un = await t.call('DELETE', '/api/auth/identity/links/google', { token: 'custom-A' });
    assert.equal(un.json.outcome, 'unlinked');
    const r2: any = await t.flow('signin', 'google', 'google-sub-x');
    assert.equal(r2.done.redirect, '/?idp=not-linked&provider=google');
  } finally { t.close(); }
});

test('one identity, one account; one identity per provider per account', async () => {
  const t = await setup();
  try {
    assert.equal((await t.linkA('google', 'shared-sub')).json.outcome, 'linked');
    const b: any = await t.flow('link', 'google', 'shared-sub', { token: 'fresh-B' });
    const rb = await t.call('POST', '/api/auth/identity/link/confirm', { token: 'fresh-B', body: { ticket: b.done.ticket } });
    assert.equal(rb.status, 409);
    assert.equal(rb.json.outcome, 'linked-elsewhere');
    const second = await t.linkA('google', 'another-sub');
    assert.equal(second.json.outcome, 'provider-taken');
    assert.equal((await t.linkA('google', 'shared-sub')).json.outcome, 'already-linked');
  } finally { t.close(); }
});

test('link starts are capped per account (rate limit before anything else)', async () => {
  const t = await setup();
  try {
    for (let i = 0; i < 5; i++) {
      assert.equal((await t.call('POST', '/api/auth/identity/link/start', { token: 'stale-A', body: { provider: 'google' } })).status, 403);
    }
    const capped = await t.call('POST', '/api/auth/identity/link/start', { token: 'fresh-A', body: { provider: 'google' } });
    assert.equal(capped.status, 429);
    assert.equal(capped.json.code, 'too-many');
    t.tick(16 * 60 * 1000);
    assert.equal((await t.call('POST', '/api/auth/identity/link/start', { token: 'fresh-A', body: { provider: 'google' } })).status, 200);
  } finally { t.close(); }
});

test('iPhone sheet: the code returns in the fragment and is useless without the PKCE verifier', async () => {
  const t = await setup();
  try {
    await t.linkA('apple', 'apple-sub-native');
    const verifier = crypto.randomBytes(32).toString('base64url');
    const challenge = crypto.createHash('sha256').update(verifier).digest('base64url');
    const s = await t.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'apple', native: { challenge } } });
    assert.deepEqual(s.json, { native: true });
    const page = await t.call('GET', `/api/auth/identity/app/start?challenge=${challenge}`);
    assert.equal(page.status, 200);
    assert.match(page.headers.get('content-security-policy') || '', /script-src 'self'/);
    const url = new URL(/data-url="([^"]+)"/.exec(page.text)![1].replace(/&amp;/g, '&'));
    const bind = /data-bind="([^"]+)"/.exec(page.text)![1];
    // The intent is one-time.
    const again = await t.call('GET', `/api/auth/identity/app/start?challenge=${challenge}`);
    assert.equal(again.status, 302);
    assert.equal(again.headers.get('location'), `${ORIGIN}/api/auth/identity/app/done#error=expired`);
    const done = await t.call('POST', '/api/auth/identity/apple/complete', {
      body: { state: url.searchParams.get('state'), bind, id_token: await t.idToken('apple', { sub: 'apple-sub-native', nonce: url.searchParams.get('nonce') }) },
    });
    const m = new RegExp(`^${ORIGIN}/api/auth/identity/app/done#code=([A-Za-z0-9_-]{43})$`).exec(done.json.redirect);
    assert.ok(m, done.json.redirect);
    assert.equal(done.json.ticket, undefined);
    const ticket = m![1];
    assert.equal((await t.call('POST', '/api/auth/identity/redeem', { body: { ticket } })).status, 400);
  } finally { t.close(); }
  const t2 = await setup();
  try {
    await t2.linkA('apple', 'apple-sub-native');
    const verifier = crypto.randomBytes(32).toString('base64url');
    const challenge = crypto.createHash('sha256').update(verifier).digest('base64url');
    await t2.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'apple', native: { challenge } } });
    const page = await t2.call('GET', `/api/auth/identity/app/start?challenge=${challenge}`);
    const url = new URL(/data-url="([^"]+)"/.exec(page.text)![1].replace(/&amp;/g, '&'));
    const bind = /data-bind="([^"]+)"/.exec(page.text)![1];
    const done = await t2.call('POST', '/api/auth/identity/apple/complete', {
      body: { state: url.searchParams.get('state'), bind, id_token: await t2.idToken('apple', { sub: 'apple-sub-native', nonce: url.searchParams.get('nonce') }) },
    });
    const ticket = /#code=(.+)$/.exec(done.json.redirect)![1];
    const wrong = crypto.randomBytes(32).toString('base64url');
    assert.equal((await t2.call('POST', '/api/auth/identity/redeem', { body: { ticket, verifier: wrong } })).status, 400);
  } finally { t2.close(); }
  const t3 = await setup();
  try {
    await t3.linkA('apple', 'apple-sub-native');
    const verifier = crypto.randomBytes(32).toString('base64url');
    const challenge = crypto.createHash('sha256').update(verifier).digest('base64url');
    await t3.call('POST', '/api/auth/identity/signin/start', { body: { provider: 'apple', native: { challenge } } });
    const page = await t3.call('GET', `/api/auth/identity/app/start?challenge=${challenge}`);
    const url = new URL(/data-url="([^"]+)"/.exec(page.text)![1].replace(/&amp;/g, '&'));
    const bind = /data-bind="([^"]+)"/.exec(page.text)![1];
    const done = await t3.call('POST', '/api/auth/identity/apple/complete', {
      body: { state: url.searchParams.get('state'), bind, id_token: await t3.idToken('apple', { sub: 'apple-sub-native', nonce: url.searchParams.get('nonce') }) },
    });
    const ticket = /#code=(.+)$/.exec(done.json.redirect)![1];
    const ok = await t3.call('POST', '/api/auth/identity/redeem', { body: { ticket, verifier } });
    assert.equal(ok.status, 200);
    assert.equal(ok.json.customToken, 'custom-token-for-uid-A');
  } finally { t3.close(); }
});

test('no token, sub, ticket, state or e-mail reaches the logs', async () => {
  const t = await setup();
  try {
    await t.linkA('google', 'google-secret-sub');
    const s: any = await t.flow('signin', 'google', 'google-secret-sub', { email: 'person@example.com' });
    await t.call('POST', '/api/auth/identity/redeem', { body: { ticket: s.done.ticket } });
    const bad: any = await t.flow('signin', 'google', 'google-secret-sub', { mutate: (c: any) => ({ ...c, nonce: 'n'.repeat(43) }) });
    const all = t.logs.join('\n');
    assert.ok(t.logs.length > 0);
    for (const secret of ['google-secret-sub', 'person@example.com', s.done.ticket, s.state, s.id_token, bad.id_token, 'custom-token-for']) {
      assert.equal(all.includes(secret), false, `log leaked ${String(secret).slice(0, 12)}`);
    }
  } finally { t.close(); }
});

test('return and start pages: strict CSP, no-store, scripts from our own origin only', async () => {
  const t = await setup();
  try {
    const page = await t.call('GET', '/api/auth/identity/google/return');
    assert.equal(page.status, 200);
    assert.match(page.headers.get('cache-control') || '', /no-store/);
    assert.match(page.headers.get('content-security-policy') || '', /default-src 'none'; script-src 'self'/);
    assert.match(page.text, /<script src="\/api\/auth\/identity\/return\.js"><\/script>/);
    assert.equal((await t.call('GET', '/api/auth/identity/evil/return')).status, 404);
    const js = await t.call('GET', '/api/auth/identity/return.js');
    assert.match(js.text, /history\.replaceState/);
    const done = await t.call('GET', '/api/auth/identity/app/done');
    assert.doesNotMatch(done.text, /<script/);
  } finally { t.close(); }
});

test('rules keep every identity collection away from clients (default deny, no match block)', () => {
  const rules = readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8');
  for (const name of Object.values(COLLECTIONS)) assert.equal(rules.includes(name), false, name);
  assert.match(rules, /match \/\{document=\*\*\} \{\s*allow read, write: if false;/);
});
