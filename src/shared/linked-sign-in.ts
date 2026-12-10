/**
 * «حسابٌ واحد» — الدخول بحساب Apple أو Google المربوط بحساب تبيان.
 *
 * أسماء المزوّدَين ونتائج الربط والدخول ورسائلها بالعربية. الخادم (functions/identityLinks.js)
 * يرجع رمز النتيجة وحده، وهنا تُحوَّل إلى جملة لا تقول شيئاً عن حسابٍ آخر.
 *
 * القاعدة: حساب تبيان يُنشأ بالبريد وكلمة المرور (أو تنشئه الإدارة) كما هو اليوم.
 * حساب Apple أو Google لا يُنشئ حساباً أبداً ولا يُطابَق بالبريد: يربطه صاحب الحساب بعد
 * إعادة كتابة كلمة مروره، ثم يصير باباً آخر إلى الحساب نفسه.
 */
export type IdentityProvider = 'google' | 'apple';
export const IDENTITY_PROVIDERS: IdentityProvider[] = ['apple', 'google'];
export const PROVIDER_NAME: Record<IdentityProvider, string> = { apple: 'Apple', google: 'Google' };
export const isIdentityProvider = (value: unknown): value is IdentityProvider => value === 'google' || value === 'apple';

export type IdentityOutcome =
  | 'continue'
  | 'signed-in'
  | 'linked'
  | 'unlinked'
  | 'already-linked'
  | 'not-linked'
  | 'linked-elsewhere'
  | 'provider-taken'
  | 'inactive'
  | 'password-required'
  | 'password-wrong'
  | 'session-ended'
  | 'cancelled'
  | 'expired'
  | 'failed'
  | 'unavailable'
  | 'too-many';

export const IDENTITY_OUTCOMES: IdentityOutcome[] = [
  'continue',
  'signed-in',
  'linked',
  'unlinked',
  'already-linked',
  'not-linked',
  'linked-elsewhere',
  'provider-taken',
  'inactive',
  'password-required',
  'password-wrong',
  'session-ended',
  'cancelled',
  'expired',
  'failed',
  'unavailable',
  'too-many',
];
export const isIdentityOutcome = (value: unknown): value is IdentityOutcome =>
  IDENTITY_OUTCOMES.includes(value as IdentityOutcome);

export const IDENTITY_SUCCESS: IdentityOutcome[] = ['signed-in', 'linked', 'unlinked', 'already-linked'];

/** ما يقرؤه صاحب الحساب. لا يقول إن كان حسابٌ آخر موجوداً ولا لمن هو. */
export function identityMessage(outcome: IdentityOutcome, provider?: IdentityProvider | null): string {
  const name = provider ? PROVIDER_NAME[provider] : 'Apple أو Google';
  switch (outcome) {
    case 'continue':
      return 'جارٍ إكمال الدخول…';
    case 'signed-in':
      return `دخلتَ بحساب ${name}.`;
    case 'linked':
      return `رُبط حساب ${name} بحسابك. يمكنك الدخول به من شاشة الدخول.`;
    case 'unlinked':
      return `أُلغي ربط حساب ${name}. لن يُدخَل به إلى حسابك بعد الآن.`;
    case 'already-linked':
      return `حساب ${name} هذا مربوطٌ بحسابك من قبل.`;
    case 'not-linked':
      return `حساب ${name} هذا غير مربوط بأي حساب في تبيان. ادخل ببريدك وكلمة المرور، ثم اربطه من «حسابي».`;
    case 'linked-elsewhere':
      return `حساب ${name} هذا مربوطٌ بحسابٍ آخر في تبيان، فلا يُربط بحسابين.`;
    case 'provider-taken':
      return `في حسابك حسابُ ${name} آخرُ مربوط. ألغِ ربطه أولاً لتربط غيره.`;
    case 'inactive':
      return 'هذا الحساب موقوف. تواصل مع إدارة تبيان.';
    case 'password-required':
      return `أكّد كلمة المرور لتربط حساب ${name}.`;
    case 'password-wrong':
      return 'كلمة المرور غير صحيحة.';
    case 'session-ended':
      return 'انتهت جلستك قبل إتمام الربط. ادخل من جديد ثم أعد الربط.';
    case 'cancelled':
      return `أُلغي الدخول إلى ${name} قبل إتمامه. لم يتغيّر شيء.`;
    case 'expired':
      return 'انتهت مهلة الطلب. أعد المحاولة.';
    case 'unavailable':
      return `الدخول بحساب ${name} غير متاح هنا الآن.`;
    case 'too-many':
      return 'محاولات كثيرة. حاول بعد قليل.';
    case 'failed':
    default:
      return `تعذّر التحقق من حسابك لدى ${name}. أعد المحاولة، أو ادخل بكلمة المرور.`;
  }
}

/** رمز لمرةٍ واحدة وتحدّي PKCE: 43 حرفاً base64url. */
export const IDENTITY_TOKEN_PATTERN = /^[A-Za-z0-9_-]{43}$/;

/** مفاتيح sessionStorage بين الصفحة وصفحة الرجوع في التبويب نفسه (مطابقة لـfunctions/identityLinks.js). */
export const IDENTITY_BIND_STORAGE_KEY = 'tebyan_idp_bind';
export const IDENTITY_TICKET_STORAGE_KEY = 'tebyan_idp_ticket';
