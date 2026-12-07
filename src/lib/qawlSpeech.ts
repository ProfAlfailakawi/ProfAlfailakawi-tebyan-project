/**
 * نص «استمع للجواب» لسؤال قول فصل: موضع واحد تقرؤه شاشة الويب (QuestionDetailView) والشاشة الأصلية في
 * تطبيق Apple (src/native/NativeBridge.tsx)، فلا يتفرّق ما يُقرأ بين نسختين. القراءة بيد المستخدم دائماً:
 * زر يضغطه، لا تشغيل تلقائي.
 */
export const stringifyAnswerPart = (value: any): string => {
  if (!value) return '';
  if (typeof value === 'string') return value;
  if (Array.isArray(value)) return value.map(stringifyAnswerPart).filter(Boolean).join('، ');
  if (typeof value === 'object') {
    return [value.sayThis, value.dontSayThis, value.doThisNow, value.text, value.summary, value.answer]
      .map(stringifyAnswerPart)
      .filter(Boolean)
      .join('، ');
  }
  return String(value);
};

export const cleanTextForSpeech = (text: string): string => {
  if (!text) return '';
  let cleaned = text
    .replace(/ZhaDataSourceResponse[\s\S]*$/g, ' ')
    .replace(/DataSourceResponse[\s\S]*$/g, ' ')
    .replace(/with no thought process explanation[\s\S]*$/gi, ' ')
    .replace(/Follow the[\s\S]*$/gi, ' ')
    .replace(/[\uFE0E\uFE0F\u200D]/g, '')
    .replace(/[✨🎙️🎧🔊▶︎★⭐🌟💫]+/g, ' ')
    .replace(/[\u{1F300}-\u{1FAFF}]/gu, ' ')
    .replace(/[-ـ]{3,}/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();

  const sentences = cleaned.split(/(?<=[.!؟؛])\s+|\n+/).map(s => s.trim()).filter(Boolean);
  const unique: string[] = [];
  const seen = new Set<string>();
  for (const sentence of sentences) {
    const key = sentence.replace(/[\s:：،.؟!؛]+/g, '').slice(0, 120);
    if (!seen.has(key)) {
      seen.add(key);
      unique.push(sentence);
    }
  }
  return unique.join(' ').slice(0, 1400).trim();
};

export const buildQuickAnswerSpeechText = (question: any): string => {
  const parts = [
    question.question || question.title,
    question.quickSummary,
    question.quickAnswer?.sayThis ? `قل بهدوء: ${question.quickAnswer.sayThis}` : '',
    question.quickAnswer?.doThisNow ? `والخطوة الآن: ${question.quickAnswer.doThisNow}` : '',
    question.closingThought,
  ].map(stringifyAnswerPart).filter(Boolean);
  return cleanTextForSpeech(parts.join('. '));
};
