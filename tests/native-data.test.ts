import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildNativeData, isNativeRequest, json } from '../src/native/nativeData';
import { mergeQawlLibrary, plain } from '../src/native/qawlMerge';

test('الزائر لا يحمل حسابًا ولا دورًا ولا صلاحية كتابة', () => {
  const d = buildNativeData({ accountId: 'u1', role: 'admin', authenticated: false, canWrite: true });
  assert.equal(d.account, null);
  assert.equal(d.role, null);
  assert.equal(d.canWrite, false);
});

test('الحساب الداخل يحمل معرّفه ودوره، والمسار بلا استعلام', () => {
  const d = buildNativeData({ accountId: 'abc', role: 'user', authenticated: true, path: 'qawlfasl?q=1#x', locale: 'en', aiConsent: true, libraryRev: 3.7 });
  assert.equal(d.account, 'abc');
  assert.equal(d.role, 'user');
  assert.equal(d.path, 'qawlfasl');
  assert.equal(d.locale, 'en');
  assert.equal(d.aiConsent, true);
  assert.equal(d.libraryRev, 3);
});

test('القائمة المسموحة تقبل صيغ معرّفات الأسئلة التي يقبلها الويب', () => {
  for (const id of ['q1', 'q14', 'q-5', 'AbCdEfGhIjKlMnOpQrSt', 'a_b-c']) {
    assert.equal(isNativeRequest('GET', `/native/qawl/related/${id}`), true, id);
  }
  assert.equal(isNativeRequest('GET', `/native/qawl/related/${'a'.repeat(128)}`), true);
  assert.equal(isNativeRequest('GET', `/native/qawl/related/${'a'.repeat(129)}`), false);
  assert.equal(isNativeRequest('GET', '/native/qawl/related/'), false);
  assert.equal(isNativeRequest('GET', '/native/qawl/related/a b'), false);
});

test('القائمة المسموحة مغلقة: لا مضيف ولا مسارات التفافية ولا أفعال أخرى', () => {
  assert.equal(isNativeRequest('GET', '/native/qawl/library'), true);
  assert.equal(isNativeRequest('GET', '/native/qawl/search?q=%D8%AA%D9%86%D9%85%D8%B1'), true);
  // نص البحث يُقبل كما يكتبه المستخدم على الويب، ولو حوى نقاطًا متتابعة أو شرطتين مائلتين.
  assert.equal(isNativeRequest('GET', '/native/qawl/search?q=ماذا أفعل...'), true);
  assert.equal(isNativeRequest('GET', '/native/qawl/search?q=a//b'), true);
  assert.equal(isNativeRequest('GET', '/native/qawl/search/..?q=x'), false);
  assert.equal(isNativeRequest('POST', '/native/oracle'), true);
  assert.equal(isNativeRequest('POST', '/native/library/remove'), true);
  assert.equal(isNativeRequest('DELETE', '/native/library'), false);
  assert.equal(isNativeRequest('GET', '/api/ai/generate'), false);
  assert.equal(isNativeRequest('POST', '/api/ai/generate'), false);
  assert.equal(isNativeRequest('GET', 'https://evil.example/native/services'), false);
  assert.equal(isNativeRequest('GET', '/native/../api/account'), false);
  assert.equal(isNativeRequest('GET', '/native//services'), false);
  assert.equal(isNativeRequest('GET', '/native/library/x'), false);
  assert.equal(isNativeRequest('POST', '/native/services'), false);
});

test('لا مسار أسعار ولا اشتراكات ولا فوترة', () => {
  for (const p of ['/native/billing/status', '/native/pricing', '/native/subscribe', '/native/plans']) {
    assert.equal(isNativeRequest('GET', p), false);
    assert.equal(isNativeRequest('POST', p), false);
  }
});

test('json يحمل الحالة والنوع', () => {
  const r = json(403, { code: 'X' });
  assert.equal(r.status, 403);
  assert.equal(r.type, 'application/json');
  assert.deepEqual(JSON.parse(r.text), { code: 'X' });
});

test('plain يحوّل Timestamp إلى ملّي ثانية ويُسقط undefined', () => {
  const ts = { seconds: 10, nanoseconds: 500_000_000 };
  const withMillis = { toMillis: () => 1234 };
  const out: any = plain({ a: ts, b: withMillis, c: undefined, d: [ts], e: 'x' });
  assert.equal(out.a, 10500);
  assert.equal(out.b, 1234);
  assert.equal('c' in out, false);
  assert.deepEqual(out.d, [10500]);
  assert.equal(out.e, 'x');
});

test('دمج المكتبة: المنشور يغلب المدمج بالمعرّف، والمكرر بنص السؤال يُزال', () => {
  const built: any[] = [{ id: 'q1', question: 'أ' }, { id: 'q2', question: 'ب' }];
  const published: any[] = [{ id: 'q1', question: 'أ جديد' }, { id: 'zz', question: 'ب' }, { id: 'n1', question: 'ج' }];
  const out = mergeQawlLibrary(published, built);
  assert.deepEqual(out.map((q: any) => q.question), ['أ جديد', 'ب', 'ج']);
  assert.equal(out.find((q: any) => q.question === 'ب')!.id, 'zz');
});

test('القراءة بصوت والقرين: زر بيد المستخدم، POST فقط وبمسارين مغلقين', () => {
  assert.equal(isNativeRequest('POST', '/native/qawl/audio'), true);
  assert.equal(isNativeRequest('POST', '/native/qawl/shadow'), true);
  assert.equal(isNativeRequest('GET', '/native/qawl/audio'), false);
  assert.equal(isNativeRequest('POST', '/native/qawl/audio/x'), false);
  assert.equal(isNativeRequest('POST', '/native/qawl/shadow/../audio'), false);
});

test('عدّاد المشاهدات من الشاشة الأصلية: POST بمسار مغلق واحد', () => {
  assert.equal(isNativeRequest('POST', '/native/qawl/view'), true);
  assert.equal(isNativeRequest('GET', '/native/qawl/view'), false);
  assert.equal(isNativeRequest('POST', '/native/qawl/view/x'), false);
});

test('share token: only a well-formed token reaches native; errors and sign-out give null', async () => {
  const { registerShareToken } = await import('../src/native/nativeData');
  const g = globalThis as any;
  const hadWindow = 'window' in g;
  if (!hadWindow) g.window = {};
  try {
    let forced: boolean | undefined;
    const off = registerShareToken(async (force) => { forced = force; return { idToken: 'tok', exp: 1_800_003_600 }; });
    assert.deepEqual(await g.window.__tebyanShareToken(true), { idToken: 'tok', exp: 1_800_003_600 });
    assert.equal(forced, true);
    await g.window.__tebyanShareToken('yes');
    assert.equal(forced, false);
    off();
    assert.equal(g.window.__tebyanShareToken, undefined);
    registerShareToken(async () => null);
    assert.equal(await g.window.__tebyanShareToken(false), null);
    registerShareToken(async () => { throw new Error('offline'); });
    assert.equal(await g.window.__tebyanShareToken(false), null);
    registerShareToken(async () => ({ idToken: '', exp: 1 }));
    assert.equal(await g.window.__tebyanShareToken(false), null);
  } finally {
    if (!hadWindow) delete g.window; else delete g.window.__tebyanShareToken;
  }
});
