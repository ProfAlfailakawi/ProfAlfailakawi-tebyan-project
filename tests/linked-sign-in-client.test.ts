import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import {
  identitySurface,
  parseIdentityReturn,
  takeStoredTicket,
  visibleProviders,
  IDENTITY_HANDLER_NAME,
  IDENTITY_NATIVE_EVENT,
} from '../src/lib/linkedSignIn';
import { IDENTITY_TICKET_STORAGE_KEY, identityMessage, IDENTITY_OUTCOMES } from '../src/shared/linked-sign-in';

test('surface: web in a browser; none on Android and in the Mac app; the sheet only where the iPhone bridge exists', () => {
  assert.equal(identitySurface({ macShell: false, capacitorNative: false, iosSheetBridge: false }), 'web');
  assert.equal(identitySurface({ macShell: false, capacitorNative: true, iosSheetBridge: false }), 'none'); // Android, or iPhone < 17.4
  assert.equal(identitySurface({ macShell: false, capacitorNative: true, iosSheetBridge: true }), 'ios-sheet');
  assert.equal(identitySurface({ macShell: true, capacitorNative: true, iosSheetBridge: true }), 'none');
});

test('visible providers: off stays hidden; in the iPhone app Google never shows without Apple (4.8)', () => {
  assert.deepEqual(visibleProviders('web', {}), []);
  assert.deepEqual(visibleProviders('web', { google: true }), ['google']);
  assert.deepEqual(visibleProviders('web', { google: true, apple: true }), ['apple', 'google']);
  assert.deepEqual(visibleProviders('ios-sheet', { google: true }), []);
  assert.deepEqual(visibleProviders('ios-sheet', { google: true, apple: true }), ['apple', 'google']);
  assert.deepEqual(visibleProviders('none', { google: true, apple: true }), []);
});

test('return parameters are parsed strictly', () => {
  assert.deepEqual(parseIdentityReturn('?idp=continue&provider=google'), { outcome: 'continue', provider: 'google', kind: 'signin' });
  assert.deepEqual(parseIdentityReturn('?idp=linked&provider=apple&kind=link'), { outcome: 'linked', provider: 'apple', kind: 'link' });
  assert.equal(parseIdentityReturn('?idp=<script>'), null);
  assert.equal(parseIdentityReturn('?tab=home'), null);
  assert.equal(parseIdentityReturn('?idp=failed&provider=evil')!.provider, null);
});

test('the stored ticket is read once and validated', () => {
  const store = new Map<string, string>();
  const storage = {
    getItem: (k: string) => store.get(k) ?? null,
    setItem: (k: string, v: string) => void store.set(k, v),
    removeItem: (k: string) => void store.delete(k),
  } as unknown as Storage;
  const ticket = 'a'.repeat(43);
  storage.setItem(IDENTITY_TICKET_STORAGE_KEY, JSON.stringify({ ticket, kind: 'link', provider: 'google' }));
  assert.deepEqual(takeStoredTicket(storage), { ticket, kind: 'link', provider: 'google' });
  assert.equal(takeStoredTicket(storage), null);
  storage.setItem(IDENTITY_TICKET_STORAGE_KEY, JSON.stringify({ ticket: 'short', kind: 'signin', provider: 'google' }));
  assert.equal(takeStoredTicket(storage), null);
});

test('every outcome has an Arabic message that never names another account', () => {
  for (const o of IDENTITY_OUTCOMES) {
    const text = identityMessage(o, 'google');
    assert.ok(text.length > 0);
    assert.doesNotMatch(text, /@/);
  }
});

test('the iPhone bridge names match the Swift sheet', () => {
  const swift = readFileSync(new URL('../apple/ios/App/App/Screens/Logic/IdentitySheetLogic.swift', import.meta.url), 'utf8');
  assert.match(swift, new RegExp(`static let handlerName = "${IDENTITY_HANDLER_NAME}"`));
  assert.match(swift, new RegExp(`static let eventName = "${IDENTITY_NATIVE_EVENT}"`));
  assert.match(swift, /static let callbackPath = "\/api\/auth\/identity\/app\/done"/);
  const vc = readFileSync(new URL('../apple/ios/App/App/MainViewController.swift', import.meta.url), 'utf8');
  assert.match(vc, /if #available\(iOS 17\.4, \*\) \{ IdentitySheetHandler\.install\(on: webView\) \}/);
});

test('the login screen hides the old account-creating Google button once linked Google is on', () => {
  const login = readFileSync(new URL('../src/components/Login.tsx', import.meta.url), 'utf8');
  assert.match(login, /const showFirebaseGoogle = !hideThirdPartySignIn && !linkedProviders\.includes\('google'\);/);
  assert.match(login, /<LinkedSignInButtons onShown=\{onLinkedShown\} \/>/);
});
