import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildQuickAnswerSpeechText, cleanTextForSpeech } from '../src/lib/qawlSpeech';
import { buildShadowPrompt } from '../src/lib/qawlShadow';

test('نص القراءة يجمع السؤال والملخص وقل بهدوء والخطوة الآن والومضة، ويحذف المكرر', () => {
  const text = buildQuickAnswerSpeechText({
    question: 'لماذا السماء زرقاء؟',
    quickSummary: 'بسبب تشتت الضوء.',
    quickAnswer: { sayThis: 'الضوء الأزرق يتشتت أكثر.', doThisNow: 'انظر معه إلى السماء.' },
    closingThought: 'الفضول بداية العلم.',
  });
  assert.match(text, /^لماذا السماء زرقاء؟\. بسبب تشتت الضوء\./);
  assert.ok(text.includes('قل بهدوء: الضوء الأزرق يتشتت أكثر.'));
  assert.ok(text.includes('والخطوة الآن: انظر معه إلى السماء.'));
  assert.ok(text.endsWith('الفضول بداية العلم.'));
  assert.equal(cleanTextForSpeech('مرحبا. مرحبا. ✨ مرحبا.'), 'مرحبا.');
});

test('سؤال بلا جواب سريع لا ينتج نصًا فارغًا مكسورًا', () => {
  assert.equal(buildQuickAnswerSpeechText({ question: '', title: '' }), '');
  assert.equal(buildQuickAnswerSpeechText({ title: 'عنوان' }), 'عنوان');
});

test('القرين يحمل السؤال والملخص ولا يطلب مقدمات', () => {
  const p = buildShadowPrompt('س؟', 'ملخص');
  assert.ok(p.includes('"س؟"') && p.includes('"ملخص"') && p.includes('لا تستخدم مقدمات'));
});
