/*
 * Firestore rules for telemetry collections and ripple likes (npm run test:rules, offline demo project).
 */
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import { assertFails, assertSucceeds, initializeTestEnvironment, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, setDoc, addDoc, collection, updateDoc, serverTimestamp, increment } from 'firebase/firestore';

let env: RulesTestEnvironment;
before(async () => {
  const [host, port] = String(process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080').split(':');
  env = await initializeTestEnvironment({
    projectId: 'demo-tebyan-rules',
    firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'), host, port: Number(port) },
  });
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'ripples/r1'), { text: 'x', type: 'seed', likes: 3, timestamp: 't', authorId: 'author', parentId: null, rootId: null, isTimeCapsule: null, unlockDate: null, unlockBranchCount: null });
  });
});
const guest = () => env.unauthenticatedContext().firestore();

test('search_logs: only the exact short shape', async () => {
  await assertSucceeds(addDoc(collection(guest(), 'search_logs'), { query: 'طفلي', resultsFound: true, timestamp: serverTimestamp() }));
  await assertFails(addDoc(collection(guest(), 'search_logs'), { query: 'x'.repeat(201), resultsFound: true, timestamp: serverTimestamp() }));
  await assertFails(addDoc(collection(guest(), 'search_logs'), { query: 'a', resultsFound: true, timestamp: serverTimestamp(), extra: 1 }));
  await assertFails(addDoc(collection(guest(), 'search_logs'), { query: 'a', resultsFound: true, timestamp: new Date(0) }));
});

test('ai_logs: no prompt text, exact fields only', async () => {
  await assertSucceeds(addDoc(collection(guest(), 'ai_logs'), { timestamp: serverTimestamp(), model: 'gemini-2.5-flash', source: 'ai', durationMs: 12, promptLength: 40 }));
  await assertFails(addDoc(collection(guest(), 'ai_logs'), { timestamp: serverTimestamp(), model: 'm', source: 'ai', promptSnippet: 'سؤال أسري' }));
});

test('analytics: allowed event shape only', async () => {
  await assertSucceeds(addDoc(collection(guest(), 'analytics'), { type: 'search', query: 'q', metadata: { a: 1 }, language: 'ar', timestamp: serverTimestamp(), platform: 'mobile' }));
  await assertFails(addDoc(collection(guest(), 'analytics'), { type: 'weird', timestamp: serverTimestamp() }));
  await assertFails(addDoc(collection(guest(), 'analytics'), { type: 'search', timestamp: serverTimestamp(), blob: 'x' }));
});

test('ripples: the author cannot set likes through the edit path', async () => {
  const db = env.authenticatedContext('author').firestore();
  await assertFails(updateDoc(doc(db, 'ripples/r1'), { likes: 999 }));
  await assertSucceeds(updateDoc(doc(db, 'ripples/r1'), { text: 'edited' }));
});
