import { mockQuestions as fallbackMock } from '../components/tabs/QawlFasl/mockData';
import type { QawlFaslQuestion } from '../components/tabs/QawlFasl/types';

/**
 * مكتبة «قول فصل» كما تعرضها الشاشة على الويب (QawlFaslTab): الأسئلة المدمجة + المنشورة
 * (الدمج بالمعرّف ثم إزالة المكرر بنص السؤال)، وفي وضع العرض مكتبة العرض وحدها بلا Firestore.
 * الشاشة الأصلية تقرؤها من هنا عبر `window.__nativeRequest` فلا تعرف شيئًا عن Firebase.
 */
export function mergeQawlLibrary(published: QawlFaslQuestion[], builtIn: QawlFaslQuestion[] = fallbackMock): QawlFaslQuestion[] {
  const combined = [...builtIn];
  published.forEach((dbQ) => {
    const idx = combined.findIndex((m) => m.id === dbQ.id);
    if (idx >= 0) combined[idx] = dbQ;
    else combined.push(dbQ);
  });
  return Array.from(new Map(combined.map((q) => [q.question, q])).values());
}

/**
 * ما يُعرض فعلًا: حين لا تُرجع قاعدة البيانات شيئًا تُضاف إلى المدمجة أسئلةُ المكتبة المنشورة أصلًا
 * على صفحات /qawl/q-N (بمعرّفاتها نفسها، فتفتح روابط الصفحات والودجت السؤال الصحيح).
 * ومتى نشرت القاعدة شيئًا فالسلوك كما كان: المدمجة + المنشور.
 */
export function visibleQawlLibrary(
  published: QawlFaslQuestion[],
  publicLibrary: QawlFaslQuestion[],
  builtIn: QawlFaslQuestion[] = fallbackMock,
): QawlFaslQuestion[] {
  return mergeQawlLibrary(published.length ? published : publicLibrary, builtIn);
}

/** Firestore Timestamp → ملّي ثانية؛ كل ما عداه يبقى كما هو، فيصير الكائن صالحًا لـ JSON. */
export function plain<T>(value: T): T {
  if (value === null || typeof value !== 'object') return value;
  if (Array.isArray(value)) return value.map(plain) as unknown as T;
  const o = value as any;
  if (typeof o.toMillis === 'function') return o.toMillis();
  if (typeof o.seconds === 'number' && typeof o.nanoseconds === 'number') return (o.seconds * 1000 + Math.round(o.nanoseconds / 1e6)) as unknown as T;
  return Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined).map(([k, v]) => [k, plain(v)])) as T;
}

