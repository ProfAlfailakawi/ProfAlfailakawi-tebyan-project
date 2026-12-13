import { test, type TestContext } from 'node:test';
import assert from 'node:assert/strict';
import { bindAndroidAudioCommands, publishAndroidAudioCard } from '../src/lib/native-audio-card';

function installBridge(t: TestContext) {
  const globals = globalThis as unknown as { window: Window; document: Document };
  const previousWindow = globals.window;
  const previousDocument = globals.document;
  const messages: Record<string, unknown>[] = [];
  globals.window = {
    NativeAudioAndroid: {
      publish: (raw: string) => messages.push(JSON.parse(raw)),
      notificationsEnabled: () => true,
      shouldAskNotificationPermission: () => false,
      requestNotifications: () => {},
    },
  } as unknown as Window;
  globals.document = { documentElement: { lang: 'ar' } } as Document;
  t.after(() => {
    globals.window = previousWindow;
    globals.document = previousDocument;
  });
  return messages;
}

test('Android audio card emits only generic state and never question or answer content', (t) => {
  const messages = installBridge(t);
  const audio = { duration: 91, currentTime: 23, paused: false, ended: false } as HTMLAudioElement;
  publishAndroidAudioCard(audio, 'state', true);

  assert.deepEqual(messages[0], {
    v: 1,
    op: 'state',
    source: 'article',
    id: 'quick-answer-audio',
    duration: 91,
    position: 23,
    playing: true,
    supportsNext: false,
    english: false,
  });
  const serialized = JSON.stringify(messages[0]);
  assert.equal(serialized.includes('question'), false);
  assert.equal(serialized.includes('answer text'), false);
});

test('Android media actions control only the active clip and allow no next action', (t) => {
  installBridge(t);
  const calls: string[] = [];
  const audio = {
    duration: 60,
    currentTime: 20,
    paused: true,
    ended: false,
    play: async () => { calls.push('play'); },
    pause: () => { calls.push('pause'); },
  } as unknown as HTMLAudioElement;
  bindAndroidAudioCommands(audio);
  const command = (window as unknown as { __nativeAudio: { command: (name: string) => void } }).__nativeAudio.command;

  command('back');
  assert.equal(audio.currentTime, 5);
  command('forward');
  assert.equal(audio.currentTime, 20);
  command('toggle');
  command('next');
  command('delete');
  assert.deepEqual(calls, ['play']);
});
