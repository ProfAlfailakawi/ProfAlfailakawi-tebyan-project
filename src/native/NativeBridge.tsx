import { useEffect, useRef, useState } from 'react';
import { useAuth } from '../components/AuthProvider';
import { useUser } from '../contexts/UserContext';
import { AI_CONSENT_TEXT, PRIVACY_POLICY_URL } from '../components/AiConsentDialog';
import { IS_DEMO_MODE } from '../lib/demoMode';
import { isAdminIdentity } from '../lib/adminAccess';
import { isAppleNativeShell } from '../lib/appleNativeShell';
import { declineAiConsent, grantAiConsent, hasAiConsent, AI_CONSENT_CHANGED_EVENT } from '../lib/aiConsent';
import { runOracle } from '../lib/oracleRun';
import { proxyGenerateAudio } from '../lib/aiProxy';
import { buildQuickAnswerSpeechText } from '../lib/qawlSpeech';
import { buildShadowPrompt } from '../lib/qawlShadow';
import { qawlFaslService } from '../services/qawlFaslService';
import { getGenderWord } from '../utils/genderHelper';
import { localizeDemoLibrary } from '../data/demoFixtures';
import { SERVICE_CATEGORIES, TEBYAN_SERVICES } from '../constants/serviceRegistry';
import { getServiceIdentity } from '../constants/serviceIdentity';
import { buildNativeData, clearNativeData, json, publishNativeData, registerNativeRequest, registerShareToken, type NativeRequestInput, type NativeRequestResult } from './nativeData';
import { loadQawlLibrary } from './qawlLibrary';
import { plain } from './qawlMerge';

/** الشخصيات الست التي يعرضها «المستشار» (OracleTab.personas). */
export const ORACLE_PERSONAS = ['parent', 'expert', 'child', 'student', 'senior', 'government'] as const;

type Ctx = {
  language: 'ar' | 'en';
  savedLibrary: any[];
  canWrite: boolean;
  userGender: 'male' | 'female' | 'neutral';
  handleTabChange: (tab: any, context?: string) => void;
  addToLibrary: (item: any, tabId?: string) => void;
  removeFromLibrary: (item: any) => void;
  questions: any[];
};

const FEEDBACK = new Set(['positive', 'partial', 'negative']);
const clip = (v: unknown, n: number) => String(v ?? '').slice(0, n);

/** الخدمات كما تعرضها «كل الخدمات» على الويب، بلغة الصفحة، بلا أيقونات React (الأصلي يختار رموزه). */
export function servicesPayload(language: 'ar' | 'en') {
  const ar = language === 'ar';
  return {
    categories: SERVICE_CATEGORIES.filter((c) => TEBYAN_SERVICES.some((s) => s.category === c.id)).map((c) => ({
      id: c.id,
      title: ar ? c.titleAr : c.titleEn,
      description: ar ? c.descriptionAr : c.descriptionEn,
    })),
    services: TEBYAN_SERVICES.map((s) => ({
      id: s.id,
      category: s.category,
      title: ar ? s.titleAr : s.titleEn,
      brand: ar ? s.brandAr : s.brandEn,
      description: ar ? s.descriptionAr : s.descriptionEn,
      // المطابقة على الويب تستعمل اللغتين معًا، فتُرسل الاثنتان.
      names: [s.titleAr, s.titleEn, s.brandAr, s.brandEn],
      keywords: [...s.keywordsAr, ...s.keywordsEn],
      body: [s.descriptionAr, s.descriptionEn],
      featured: !!s.featured,
      accent: getServiceIdentity(s.id).accent,
      accentDark: getServiceIdentity(s.id).accentDark,
    })),
  };
}

const KNOWN_TABS = new Set<string>(['home', 'discover', 'ask', 'mylibrary', ...TEBYAN_SERVICES.map((s) => s.id)]);

export async function routeNativeRequest(input: NativeRequestInput, ctx: Ctx): Promise<NativeRequestResult> {
  const url = new URL(input.path, 'http://native.invalid');
  const path = url.pathname;
  const method = input.method.toUpperCase();
  let body: any = {};
  if (input.body) {
    try { body = JSON.parse(input.body); } catch { return json(400, { error: 'BAD_JSON', code: 'BAD_JSON' }); }
  }

  if (method === 'GET') {
    if (path === '/native/qawl/library') {
      const lib = await loadQawlLibrary();
      ctx.questions = lib.questions;
      return json(200, lib);
    }
    if (path === '/native/qawl/trends') {
      try {
        const t = await qawlFaslService.getSearchTrends();
        return json(200, { trends: plain(t).map((x: any) => ({ query: clip(x.query, 200), count: Number(x.count) || 0 })).filter((x: any) => x.query) });
      } catch {
        return json(200, { trends: [] });
      }
    }
    if (path.startsWith('/native/qawl/related/')) {
      const id = decodeURIComponent(path.slice('/native/qawl/related/'.length));
      try { return json(200, { questions: plain(await qawlFaslService.getRelatedQuestions(id)) }); } catch { return json(200, { questions: [] }); }
    }
    if (path === '/native/qawl/search') {
      const term = clip(url.searchParams.get('q'), 200);
      if (term.trim().length < 3) return json(200, { questions: [] });
      try { return json(200, { questions: plain((await qawlFaslService.searchQuestions(term)).slice(0, 5)) }); } catch { return json(200, { questions: [] }); }
    }
    if (path === '/native/services') return json(200, servicesPayload(ctx.language));
    if (path === '/native/library') {
      const saved = Array.isArray(ctx.savedLibrary) ? ctx.savedLibrary : [];
      return json(200, { items: plain(IS_DEMO_MODE ? localizeDemoLibrary(saved, ctx.language) : saved) });
    }
    if (path === '/native/ai-consent') {
      return json(200, { granted: IS_DEMO_MODE || hasAiConsent(), text: AI_CONSENT_TEXT[ctx.language === 'en' ? 'en' : 'ar'], policyPath: PRIVACY_POLICY_URL });
    }
  }

  if (method === 'POST') {
    if (path === '/native/open') {
      const tab = clip(body.tab, 40);
      if (!KNOWN_TABS.has(tab)) return json(400, { error: 'UNKNOWN_TAB', code: 'UNKNOWN_TAB' });
      ctx.handleTabChange(tab, clip(body.context, 400));
      return json(200, { ok: true });
    }
    if (path === '/native/ai-consent') {
      if (body.granted === true) grantAiConsent(); else declineAiConsent();
      return json(200, { granted: hasAiConsent() });
    }
    if (path === '/native/oracle') {
      const text = clip(body.input, 2000).trim();
      const persona = String(body.persona || '');
      if (!text || !(ORACLE_PERSONAS as readonly string[]).includes(persona)) return json(400, { error: 'BAD_ORACLE_REQUEST', code: 'BAD_ORACLE_REQUEST' });
      if (!IS_DEMO_MODE && !hasAiConsent()) return json(403, { error: AI_CONSENT_TEXT[ctx.language === 'en' ? 'en' : 'ar'].declinedNote, code: 'AI_CONSENT_REQUIRED' });
      try {
        return json(200, { text: await runOracle(text, persona, ctx.language) });
      } catch (e: any) {
        if (e?.code === 'AI_CONSENT_REQUIRED') return json(403, { error: e.message, code: 'AI_CONSENT_REQUIRED' });
        // نفس رسالة OracleTab عند الإخفاق.
        const message = ctx.language === 'ar'
          ? getGenderWord(ctx.userGender, 'المستشار يتأمل بعمق في سؤالك.. عاود الضغط ليصيغ لك حكمة.', 'المستشارة تتأمل بعمق في سؤالكِ.. عاودي الضغط لتصيغ لكِ حكمة.', 'المستشار يتأمل بعمق في سؤالك.. عاود الضغط ليصيغ لك حكمة.')
          : 'The counselor is deeply reflecting.. please click again for wisdom.';
        return json(502, { error: message, code: 'ORACLE_FAILED' });
      }
    }
    if (path === '/native/qawl/audio' || path === '/native/qawl/shadow') {
      // «استمع للجواب» و«اسمع الرأي المخالف»: زر يضغطه المستخدم، بالموافقة نفسها وبنفس منطق الويب، ولا شيء يُشغَّل من تلقاء نفسه.
      const id = clip(body.id, 128);
      if (!/^[A-Za-z0-9_-]{1,128}$/.test(id)) return json(400, { error: 'BAD_ID', code: 'BAD_ID' });
      let q = ctx.questions.find((x) => x.id === id);
      if (!q) { ctx.questions = (await loadQawlLibrary()).questions; q = ctx.questions.find((x) => x.id === id); }
      if (!q) return json(404, { error: 'NOT_FOUND', code: 'NOT_FOUND' });
      if (!IS_DEMO_MODE && !hasAiConsent()) return json(403, { error: AI_CONSENT_TEXT[ctx.language === 'en' ? 'en' : 'ar'].declinedNote, code: 'AI_CONSENT_REQUIRED' });
      const isAudio = path === '/native/qawl/audio';
      try {
        if (isAudio) {
          const text = buildQuickAnswerSpeechText(q);
          if (!text) return json(422, { error: ctx.language === 'ar' ? 'لا يوجد نص لقراءته في هذا الجواب.' : 'This answer has no text to read.', code: 'NOTHING_TO_READ' });
          const audio: any = await proxyGenerateAudio({ text, style: 'quick-answer' });
          if (!audio?.audioData) return json(502, { error: 'AUDIO_FAILED', code: 'AUDIO_FAILED' });
          return json(200, { audioData: String(audio.audioData), mimeType: clip(audio.mimeType || 'audio/wav', 60) });
        }
        const { universalOracle } = await import('../services/gemini');
        const text = await universalOracle(buildShadowPrompt(q.question, q.quickSummary), 'Philosophical Shadow', 'ar');
        if (!String(text || '').trim()) return json(502, { error: 'SHADOW_FAILED', code: 'SHADOW_FAILED' });
        return json(200, { text: String(text) });
      } catch (e: any) {
        if (e?.code === 'AI_CONSENT_REQUIRED' || e?.name === 'AiConsentRequiredError') return json(403, { error: AI_CONSENT_TEXT[ctx.language === 'en' ? 'en' : 'ar'].declinedNote, code: 'AI_CONSENT_REQUIRED' });
        return json(502, { error: isAudio ? 'AUDIO_FAILED' : 'SHADOW_FAILED', code: isAudio ? 'AUDIO_FAILED' : 'SHADOW_FAILED' });
      }
    }
    if (path === '/native/library/add-qawl') {
      const id = clip(body.id, 128);
      let q = ctx.questions.find((x) => x.id === id);
      if (!q) { ctx.questions = (await loadQawlLibrary()).questions; q = ctx.questions.find((x) => x.id === id); }
      if (!q) return json(404, { error: 'NOT_FOUND', code: 'NOT_FOUND' });
      ctx.addToLibrary({ ...q, type: 'qawlfasl' }, 'qawlfasl');
      return json(200, { ok: true });
    }
    if (path === '/native/library/add-oracle') {
      const question = clip(body.question, 2000);
      const content = clip(body.content, 20000);
      if (!question || !content) return json(400, { error: 'BAD_ITEM', code: 'BAD_ITEM' });
      if (!ctx.savedLibrary.some((s: any) => s && s.content === content)) {
        ctx.addToLibrary({ id: `oracle-${Date.now()}`, type: 'oracle', question, content, persona: clip(body.persona, 20) }, 'oracle');
      }
      return json(200, { ok: true });
    }
    if (path === '/native/library/remove') {
      const list = Array.isArray(ctx.savedLibrary) ? ctx.savedLibrary : [];
      const index = Number(body.index);
      const id = body.id ? clip(body.id, 200) : '';
      let item = Number.isInteger(index) ? list[index] : undefined;
      // الفهرس قد يتحرّك لو تغيّرت المحفوظات من الصفحة بين العرض والضغط: المعرّف يحسم.
      if (id && (!item || item.id !== id)) item = list.find((s: any) => s && s.id === id);
      if (!item) return json(404, { error: 'NOT_FOUND', code: 'NOT_FOUND' });
      ctx.removeFromLibrary(item);
      return json(200, { ok: true });
    }
    if (path === '/native/qawl/report') {
      if (IS_DEMO_MODE) return json(403, { error: ctx.language === 'ar' ? 'وضع العرض لا يرسل شيئًا.' : 'Demo mode sends nothing.', code: 'DEMO_READ_ONLY' });
      const questionId = clip(body.questionId, 128);
      if (!/^[A-Za-z0-9_-]{1,128}$/.test(questionId)) return json(400, { error: 'BAD_ID', code: 'BAD_ID' });
      await qawlFaslService.submitAnswerReport({ questionId, questionTitle: clip(body.questionTitle, 300), note: clip(body.note, 1000), contact: clip(body.contact, 200) });
      return json(200, { ok: true });
    }
    if (path === '/native/qawl/feedback') {
      // قواعد Firestore تقصر الكتابة على سؤال المكتبة على المدير: لا نعرض شكرًا على شيء رُفض.
      if (!ctx.canWrite) return json(403, { error: 'FORBIDDEN', code: 'FORBIDDEN' });
      const id = clip(body.id, 128);
      if (!/^[A-Za-z0-9_-]{1,128}$/.test(id) || !FEEDBACK.has(body.type)) return json(400, { error: 'BAD_FEEDBACK', code: 'BAD_FEEDBACK' });
      await qawlFaslService.submitFeedback(id, body.type);
      return json(200, { ok: true });
    }
    if (path === '/native/qawl/view') {
      // QuestionDetailView.incrementViewCount: the library's rules accept it from the admin only, so only that view is counted.
      const id = clip(body.id, 128);
      if (!/^[A-Za-z0-9_-]{1,128}$/.test(id)) return json(400, { error: 'BAD_ID', code: 'BAD_ID' });
      if (ctx.canWrite && !IS_DEMO_MODE) await qawlFaslService.incrementViewCount(id);
      return json(200, { ok: true });
    }
    if (path === '/native/qawl/log-search') {
      const term = clip(body.query, 200).trim();
      if (term.length < 3 || IS_DEMO_MODE) return json(200, { ok: true });
      await qawlFaslService.logSearch(term, !!body.found);
      return json(200, { ok: true });
    }
  }
  return json(404, { error: 'NOT_FOUND', code: 'NOT_FOUND' });
}

/**
 * يُركَّب مرة واحدة داخل AppContent: ينشر لقطة القراءة ويسجّل منفّذ الطلبات الأصلية.
 * خارج غلاف Apple لا يفعل شيئًا إطلاقًا.
 */
export function NativeBridge({ language, activeTab, handleTabChange }: { language: 'ar' | 'en'; activeTab: string; handleTabChange: (tab: any, context?: string) => void }) {
  const { user, profile, userGender } = useAuth();
  const { preferences, addToLibrary, removeFromLibrary } = useUser();
  const enabled = isAppleNativeShell();
  const [consent, setConsent] = useState(() => (enabled ? hasAiConsent() : false));
  const [rev, setRev] = useState(0);
  const questions = useRef<any[]>([]);
  const ctx = useRef<Ctx>({} as Ctx);
  const canWrite = !IS_DEMO_MODE && (isAdminIdentity(user) || profile?.role === 'admin');
  ctx.current = {
    language,
    savedLibrary: preferences.savedLibrary,
    canWrite,
    userGender,
    handleTabChange,
    addToLibrary,
    removeFromLibrary,
    get questions() { return questions.current; },
    set questions(v: any[]) { questions.current = v; },
  };

  useEffect(() => {
    if (!enabled) return;
    return registerNativeRequest((input) => routeNativeRequest(input, ctx.current));
  }, [enabled]);

  // The Share extension's pass: a fresh ID token for the signed-in person (Firebase refreshes it when near expiry).
  useEffect(() => {
    if (!enabled) return;
    return registerShareToken(async (force) => {
      if (IS_DEMO_MODE) return null;
      const { auth } = await import('../lib/firebase');
      const current = auth.currentUser;
      if (!current) return null;
      const r = await current.getIdTokenResult(force);
      return { idToken: r.token, exp: Math.floor(Date.parse(r.expirationTime) / 1000) };
    });
  }, [enabled]);

  useEffect(() => {
    if (!enabled) return;
    const on = () => setConsent(hasAiConsent());
    window.addEventListener(AI_CONSENT_CHANGED_EVENT, on);
    return () => window.removeEventListener(AI_CONSENT_CHANGED_EVENT, on);
  }, [enabled]);

  useEffect(() => { setRev((n) => n + 1); }, [preferences.savedLibrary]);

  useEffect(() => {
    if (!enabled) return;
    publishNativeData(buildNativeData({
      accountId: user?.uid,
      role: user ? (profile?.role === 'admin' || isAdminIdentity(user) ? 'admin' : 'user') : null,
      authenticated: Boolean(user),
      locale: language,
      path: activeTab,
      demo: IS_DEMO_MODE,
      aiConsent: IS_DEMO_MODE || consent,
      canWrite,
      libraryRev: rev,
    }));
  }, [enabled, user?.uid, profile?.role, language, activeTab, consent, canWrite, rev]);

  useEffect(() => () => { if (enabled) clearNativeData(); }, [enabled]);
  return null;
}
