/*
 * Firestore rules, run against the real rules engine (Firestore emulator):
 *   npm run test:rules
 * (needs Java 11+ and the Firebase CLI; uses the offline demo project, never production).
 *
 * The point: admin rights come only from the owner UID or the `admin` custom claim.
 * An ID token that carries an admin e-mail address — from Google, Apple, a verified
 * password account or anything else — grants nothing, and nobody can self-write an
 * /admins/{uid} marker any more.
 */
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, collection, getDocs } from 'firebase/firestore';

const OWNER_UID = 'VfYbpLBoYFQGoVyBVOlMfVCESdm1';
const ADMIN_EMAILS = [
  'alfailakawidrahmad@gmail.com',
  'alfailakawidrahmad@outlook.com',
  'dr.ahmad@gmail.com',
  'dr.ahmad.alfailakawi@gmail.com',
  'ah_f@hotmail.com',
];

let env: RulesTestEnvironment;

before(async () => {
  const [host, port] = String(process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080').split(':');
  env = await initializeTestEnvironment({
    projectId: 'demo-tebyan-rules',
    firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'), host, port: Number(port) },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'ai_logs/l1'), { timestamp: 1 });
    await setDoc(doc(db, 'users/someone'), { email: 'x@example.com', role: 'user' });
    // A marker an attacker could have self-written under the old e-mail rule.
    await setDoc(doc(db, 'admins/planted'), { email: 'dr.ahmad@gmail.com', source: 'self-registration' });
  });
});

const as = (uid: string, token: Record<string, unknown>) => env.authenticatedContext(uid, token).firestore();

test('the owner UID is admin', async () => {
  const db = as(OWNER_UID, { email: 'whatever@example.com', firebase: { sign_in_provider: 'password' } });
  await assertSucceeds(getDoc(doc(db, 'ai_logs/l1')));
  await assertSucceeds(getDocs(collection(db, 'users')));
});

test('the admin custom claim is admin', async () => {
  const db = as('claim-uid', { admin: true, firebase: { sign_in_provider: 'custom' } });
  await assertSucceeds(getDoc(doc(db, 'ai_logs/l1')));
  await assertSucceeds(getDocs(collection(db, 'users')));
});

test('an admin e-mail address grants nothing on any provider, verified or not', async () => {
  for (const email of ADMIN_EMAILS) {
    for (const provider of ['google.com', 'apple.com', 'password', 'custom']) {
      for (const verified of [true, false]) {
        const db = as(`attacker-${provider}-${verified}`, { email, email_verified: verified, firebase: { sign_in_provider: provider } });
        await assertFails(getDoc(doc(db, 'ai_logs/l1')));
        if (provider === 'google.com') await assertFails(getDocs(collection(db, 'users')));
      }
    }
  }
});

test('a non-boolean admin claim grants nothing', async () => {
  for (const admin of ['true', 1, 'yes']) {
    const db = as('stringy', { admin });
    await assertFails(getDoc(doc(db, 'ai_logs/l1')));
  }
});

test('a legacy /admins/{uid} marker grants nothing', async () => {
  const db = as('planted', { email: 'dr.ahmad@gmail.com', firebase: { sign_in_provider: 'google.com' } });
  await assertFails(getDoc(doc(db, 'ai_logs/l1')));
});

test('nobody can write an /admins marker, not even with an admin e-mail', async () => {
  const google = as('g-uid', { email: 'ah_f@hotmail.com', email_verified: true, firebase: { sign_in_provider: 'google.com' } });
  await assertFails(setDoc(doc(google, 'admins/g-uid'), { email: 'ah_f@hotmail.com' }));
  const owner = as(OWNER_UID, {});
  await assertFails(setDoc(doc(owner, `admins/${OWNER_UID}`), { source: 'x' }));
});

test('a user with an admin e-mail cannot give their own profile role admin', async () => {
  const db = as('g-uid', { email: 'alfailakawidrahmad@gmail.com', email_verified: true, firebase: { sign_in_provider: 'google.com' } });
  await assertFails(setDoc(doc(db, 'users/g-uid'), { email: 'alfailakawidrahmad@gmail.com', role: 'admin', displayName: 'x' }));
  await assertSucceeds(setDoc(doc(db, 'users/g-uid'), { email: 'alfailakawidrahmad@gmail.com', role: 'user', displayName: 'x' }));
  // The owner may still mirror role:'admin' onto his own profile (AuthProvider does this).
  const owner = as(OWNER_UID, {});
  await assertSucceeds(setDoc(doc(owner, `users/${OWNER_UID}`), { role: 'admin', displayName: 'o', email: 'o@x' }));
});
test('linked sign-in state is never readable or writable from a client', async () => {
  const owner = as(OWNER_UID, {});
  for (const path of ['identityLinks/google.abc', 'identityFlows/f', 'identityTickets/t', 'identityIntents/i', 'identityGuards/u']) {
    await assertFails(getDoc(doc(owner, path)));
    await assertFails(setDoc(doc(owner, path), { uid: OWNER_UID }));
  }
  assert.ok(true);
});
