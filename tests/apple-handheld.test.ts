import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { isAppleHandheld } from '../src/lib/appleHandheld.ts';

const ios = { getPlatform: () => 'ios' };

test('iPhone UA and the iOS app count as handheld', () => {
  assert.equal(isAppleHandheld({ navigator: { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 27_0)' } }), true);
  assert.equal(isAppleHandheld({ navigator: { userAgent: 'Mozilla/5.0 (Macintosh)' }, Capacitor: ios }), true);
});

test('the Mac app (window.__tebyanMac) is never handheld, so never data-device="duo"', () => {
  assert.equal(isAppleHandheld({ navigator: { userAgent: 'Mozilla/5.0 (Macintosh)' }, Capacitor: ios, __tebyanMac: true }), false);
});

test('desktop browser and Android are not handheld Apple', () => {
  assert.equal(isAppleHandheld({ navigator: { userAgent: 'Mozilla/5.0 (Macintosh)' } }), false);
  assert.equal(isAppleHandheld({ navigator: { userAgent: 'Mozilla/5.0 (Linux; Android 15)' }, Capacitor: { getPlatform: () => 'android' } }), false);
});

test('duo-markers gates the Duo on the shared helper, and the Mac shell sets the marker', () => {
  const markers = readFileSync(new URL('../src/lib/duo-markers.ts', import.meta.url), 'utf8');
  assert.match(markers, /import \{ isAppleHandheld \} from '\.\/appleHandheld'/);
  assert.match(markers, /const duo = isAppleHandheld\(\) &&/);
  const mac = readFileSync(new URL('../apple/macos/MacShell.swift', import.meta.url), 'utf8');
  assert.match(mac, /window\.__tebyanMac = true;/);
});
