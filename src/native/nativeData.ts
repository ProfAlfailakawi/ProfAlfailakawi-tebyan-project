/**
 * جسر بيانات الصفحة إلى الشاشات الأصلية في تطبيق Apple (apple/ios/App/App/Screens).
 *
 * تبيان يتحدث إلى Firebase من الصفحة نفسها: جلسة Firebase Auth، ورمز App Check، وIndexedDB
 * (مكتبتي)، وموافقة الذكاء الاصطناعي، كلها تعيش في الصفحة فقط. فلا يملك التطبيق الأصلي شيئًا منها:
 *   · يقرأ لقطة صغيرة للقراءة (`window.__nativeData` + الحدث `native-data`)،
 *   · وأي طلب أصلي يمرّ من `window.__nativeRequest` — دالة تنفّذ العمل داخل الصفحة نفسها
 *     (قراءة Firestore، المكتبة المحلية، نداء المستشار) فلا يخرج رمز ولا ترويسة إلى Swift.
 * في المتصفح وفي أندرويد لا يقرأ شيئًا من هذا أحد.
 *
 * قائمة مغلقة: لا يمرّ إلا ما تحتاجه الشاشات الأصلية، وما عداها يُرفض هنا قبل أن يُنفَّذ.
 * لا أسعار ولا باقات ولا اشتراكات (App Store 3.1.1).
 */
export type NativeData = {
  v: 1;
  /** معرّف الحساب (مفتاح الكاش الأصلي)؛ null = زائر. */
  account: string | null;
  authenticated: boolean;
  /** «admin» أو «user» كما تعرفه الصفحة (للعرض فقط؛ القواعد في الخادم هي الفيصل). */
  role: string | null;
  /** لغة الصفحة (الأصلي يعرض العربية والإنجليزية فقط). */
  locale: string;
  /** الوجهة المفتوحة الآن في الصفحة (activeTab): الشاشة الأصلية تظهر فقط حين تكون هي جذر وجهتها. */
  path: string;
  /** وضع العرض المعزول (بيانات نموذجية، لا كتابة ولا ذكاء حقيقي). */
  demo: boolean;
  /** هل وافق المستخدم على مشاركة النص مع خدمة الذكاء الاصطناعي. */
  aiConsent: boolean;
  /** هل تسمح قواعد Firestore لهذا الحساب بالكتابة في مكتبة قول فصل (المدير وحده). */
  canWrite: boolean;
  /** يزيد كلما تغيّرت محفوظات «مكتبتي» في الصفحة. */
  libraryRev: number;
};

export function buildNativeData(input: {
  accountId?: string | null;
  role?: string | null;
  authenticated: boolean;
  locale?: string | null;
  path?: string | null;
  demo?: boolean;
  aiConsent?: boolean;
  canWrite?: boolean;
  libraryRev?: number;
}): NativeData {
  const key = input.accountId ? String(input.accountId).slice(0, 80) : null;
  const authed = input.authenticated && !!key;
  return {
    v: 1,
    account: authed ? key : null,
    authenticated: authed,
    role: authed && input.role ? String(input.role).slice(0, 40) : null,
    locale: String(input.locale || 'ar').slice(0, 8),
    path: String(input.path || '').split(/[?#]/)[0].slice(0, 80),
    demo: !!input.demo,
    aiConsent: !!input.aiConsent,
    canWrite: authed && !!input.canWrite,
    libraryRev: Math.max(0, Math.floor(input.libraryRev || 0)),
  };
}

export function publishNativeData(data: NativeData) {
  if (typeof window === 'undefined') return;
  (window as any).__nativeData = data;
  try { window.dispatchEvent(new Event('native-data')); } catch { /* */ }
}

/** الخروج من الصفحة أو مغادرة التخطيط: لا يبقى شيء من صاحبه عند الغلاف. */
export function clearNativeData() {
  if (typeof window === 'undefined') return;
  (window as any).__nativeData = null;
  try { window.dispatchEvent(new Event('native-data')); } catch { /* */ }
}

/**
 * نفس صيغ المعرّفات التي يقبلها الويب: معرّف سؤال قول فصل `[A-Za-z0-9_-]{1,128}`
 * (الأسئلة المدمجة q1…q14، وروابط الصفحات الثابتة q-5، وما يُنشأ في Firestore بعشرين حرفًا).
 */
const ID = '[A-Za-z0-9_-]{1,128}';
const ALLOWED: Record<string, RegExp[]> = {
  GET: [
    /^\/native\/qawl\/library$/,
    /^\/native\/qawl\/trends$/,
    new RegExp(`^/native/qawl/related/${ID}$`),
    /^\/native\/qawl\/search$/,
    /^\/native\/services$/,
    /^\/native\/library$/,
    /^\/native\/ai-consent$/,
  ],
  POST: [
    /^\/native\/qawl\/report$/,
    /^\/native\/qawl\/feedback$/,
    /^\/native\/qawl\/log-search$/,
    /^\/native\/qawl\/view$/,
    /^\/native\/library\/add-qawl$/,
    /^\/native\/library\/add-oracle$/,
    /^\/native\/library\/remove$/,
    /^\/native\/oracle$/,
    /^\/native\/qawl\/audio$/,
    /^\/native\/qawl\/shadow$/,
    /^\/native\/ai-consent$/,
    /^\/native\/open$/,
  ],
};

/** هل يحقّ لشاشة أصلية أن تطلب هذا؟ (مسار نسبي إلى /native فقط، بلا مضيف ولا مسارات التفافية.) */
export function isNativeRequest(method: string, path: string): boolean {
  if (typeof path !== 'string' || !path.startsWith('/native/')) return false;
  // الفحص على المسار وحده: نص البحث (الاستعلام) قد يحوي «..» أو «//» كما يكتبه المستخدم على الويب، وهو لا يغيّر المسار.
  const bare = path.split('?')[0];
  if (bare.includes('..') || bare.includes('//')) return false;
  const rules = ALLOWED[String(method || '').toUpperCase()];
  return !!rules && rules.some((r) => r.test(bare));
}

export type NativeRequestInput = {
  method: string;
  path: string;
  body?: string | null;
  headers?: Record<string, string>;
  timeoutMs?: number;
};
export type NativeRequestResult = { status: number; type: string; text: string };

export const json = (status: number, value: unknown): NativeRequestResult => ({
  status,
  type: 'application/json',
  text: JSON.stringify(value),
});

/** يسجّل منفّذ الطلبات الأصلية: `perform` تنفّذ العمل داخل الصفحة بجلستها وحالتها. */
export function registerNativeRequest(perform: (input: NativeRequestInput) => Promise<NativeRequestResult>) {
  if (typeof window === 'undefined') return () => {};
  const fn = async (input: NativeRequestInput): Promise<NativeRequestResult> => {
    if (!input || !isNativeRequest(input.method, input.path)) {
      return json(403, { error: 'NATIVE_REQUEST_NOT_ALLOWED', code: 'NATIVE_REQUEST_NOT_ALLOWED' });
    }
    try {
      return await perform(input);
    } catch (e: any) {
      return json(500, { error: String(e?.message || 'NATIVE_REQUEST_FAILED').slice(0, 300), code: e?.code ? String(e.code) : 'NATIVE_REQUEST_FAILED' });
    }
  };
  (window as any).__nativeRequest = fn;
  return () => {
    if ((window as any).__nativeRequest === fn) delete (window as any).__nativeRequest;
  };
}

export type ShareToken = { idToken: string; exp: number };

/**
 * «اشرح لي في تبيان» (Share extension): the app asks the page, while it is in front, for the signed-in person's
 * Firebase ID token and its expiry (seconds since 1970), and leaves them in the app's shared keychain group for the
 * extension's `Authorization: Bearer`. `force` (the app's copy is near its end) mints a new one. `get` returns null when nobody is signed in (or in the demo). The token is
 * handed to native only, never logged or stored by the page.
 */
export function registerShareToken(get: (force: boolean) => Promise<ShareToken | null>) {
  if (typeof window === 'undefined') return () => {};
  const fn = async (force?: unknown): Promise<ShareToken | null> => {
    try {
      const t = await get(force === true);
      return t && typeof t.idToken === 'string' && t.idToken && Number.isFinite(t.exp) ? t : null;
    } catch {
      return null;
    }
  };
  (window as any).__tebyanShareToken = fn;
  return () => {
    if ((window as any).__tebyanShareToken === fn) delete (window as any).__tebyanShareToken;
  };
}
