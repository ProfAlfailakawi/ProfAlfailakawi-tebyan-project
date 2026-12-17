import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { visibleQawlLibrary } from '../src/native/qawlMerge';
import { mockQuestions } from '../src/components/tabs/QawlFasl/mockData';
import { adaptDemoQuestion } from '../src/data/demoLibrary';

const file = readFileSync(new URL('../qawl_fasl_full_v1.json', import.meta.url), 'utf8');
const publicLibrary = JSON.parse(file).map(adaptDemoQuestion);

test('empty database: built-in answers plus the public ones, with the ids of the /qawl pages', () => {
  const list = visibleQawlLibrary([], publicLibrary);
  assert.equal(list.length, mockQuestions.length + publicLibrary.length);
  assert.equal(new Set(list.map((q) => q.id)).size, list.length);
  assert.equal(new Set(list.map((q) => q.question)).size, list.length);
  for (const raw of JSON.parse(file)) {
    const q = list.find((x) => x.id === raw.id);
    assert.equal(q?.question, raw.title, raw.id);
    assert.equal(q?.suggestedAnswer, raw.suggestedAnswer || '', raw.id);
  }
  // The file the app fetches is the one the static pages are generated from.
  assert.equal(readFileSync(new URL('../public/qawl_fasl_full_v1.json', import.meta.url), 'utf8'), file);
});

test('a database with published answers is shown as before, without the public file', () => {
  const published = { ...mockQuestions[0], id: 'fromDb', question: 'سؤال من القاعدة' };
  const list = visibleQawlLibrary([published], publicLibrary);
  assert.equal(list.length, mockQuestions.length + 1);
  assert.ok(!list.some((q) => q.id === 'q-1'));
});

test('a failed load of the public file leaves the built-in answers', () => {
  assert.equal(visibleQawlLibrary([], []).length, mockQuestions.length);
});
