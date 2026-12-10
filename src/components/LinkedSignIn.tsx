/**
 * «حسابٌ واحد»: أزرار الدخول بحساب Apple أو Google المربوط، وإكمال العودة، وقسم الربط في «حسابي».
 *
 * - لا يُنشئ أي شيء هنا حساباً: الدخول بهويةٍ غير مربوطة يُرفض برسالة «غير مربوط».
 * - الربط يطلب كلمة المرور دائماً: نعيد التحقق بها لدى Firebase ثم يبدأ الخادم الربط برمزٍ طازج.
 * - الأزرار مخفية على Android وفي تطبيق Mac، وفي تطبيق iPhone لا تظهر إلا مع ورقة الدخول الآمنة (iOS 17.4+).
 * التصميم: docs/LINKED-SIGN-IN.md. الخادم: functions/identityLinks.js.
 */
import React, { useEffect, useState } from 'react';
import { Link2, Unlink, Lock } from 'lucide-react';
import {
  IDENTITY_SUCCESS,
  PROVIDER_NAME,
  identityMessage,
  type IdentityOutcome,
  type IdentityProvider,
} from '../shared/linked-sign-in';
import {
  confirmIdentityLink,
  currentIdentityEnv,
  fetchIdentityLinks,
  fetchIdentityProviders,
  identitySurface,
  outcomeOf,
  parseIdentityReturn,
  redeemIdentityTicket,
  startIdentityFlow,
  stripIdentityReturn,
  takeStoredTicket,
  unlinkIdentity,
  visibleProviders,
} from '../lib/linkedSignIn';
import { notify } from '../lib/notify';
import { IS_DEMO_MODE } from '../lib/demoMode';

const toastType = (outcome: IdentityOutcome) => (IDENTITY_SUCCESS.includes(outcome) ? 'success' : 'error');

async function firebaseAuth() {
  const [{ auth }, authApi] = await Promise.all([import('../lib/firebase'), import('firebase/auth')]);
  return { auth, authApi };
}

async function bearer(forceRefresh = false): Promise<Record<string, string>> {
  const { auth } = await firebaseAuth();
  await auth.authStateReady();
  const token = await auth.currentUser?.getIdToken(forceRefresh);
  return token ? { Authorization: `Bearer ${token}` } : {};
}

/** Firebase sign-in with the one-time custom token the server minted for a linked identity. */
async function signInWithTicket(ticket: string, verifier?: string): Promise<IdentityOutcome> {
  const result = await redeemIdentityTicket(ticket, verifier);
  const token = String(result.data?.customToken || '');
  if (!result.ok || !token) return outcomeOf(result);
  try {
    const { auth, authApi } = await firebaseAuth();
    await authApi.signInWithCustomToken(auth, token);
    return 'signed-in';
  } catch {
    return 'failed';
  }
}

async function confirmLink(ticket: string, verifier?: string): Promise<IdentityOutcome> {
  const result = await confirmIdentityLink(ticket, await bearer(), verifier);
  return outcomeOf(result);
}

/** يُكمل العودة من Apple أو Google (`/?idp=…`) مرةً واحدة عند تحميل الصفحة. لا يعرض شيئاً. */
export function IdentityReturnHandler() {
  useEffect(() => {
    if (IS_DEMO_MODE || typeof window === 'undefined') return;
    const back = parseIdentityReturn(window.location.search);
    if (!back) return;
    stripIdentityReturn(window.location, window.history);
    const say = (outcome: IdentityOutcome) =>
      window.setTimeout(() => notify(identityMessage(outcome, back.provider), toastType(outcome)), 600);
    if (back.outcome !== 'continue') {
      say(back.outcome);
      return;
    }
    const stored = takeStoredTicket(window.sessionStorage);
    if (!stored) {
      say('expired');
      return;
    }
    void (async () => {
      const outcome = stored.kind === 'link' ? await confirmLink(stored.ticket) : await signInWithTicket(stored.ticket);
      say(outcome);
      if (stored.kind === 'link' && IDENTITY_SUCCESS.includes(outcome)) window.dispatchEvent(new Event('tebyan_open_profile'));
    })();
  }, []);
  return null;
}

/** Which providers this surface shows, once the server says which are switched on. */
function useVisibleProviders(): IdentityProvider[] {
  const [list, setList] = useState<IdentityProvider[]>([]);
  useEffect(() => {
    if (IS_DEMO_MODE) return;
    const surface = identitySurface(currentIdentityEnv());
    if (surface === 'none') return;
    let alive = true;
    void fetchIdentityProviders().then((result) => {
      if (alive && result.ok) setList(visibleProviders(surface, result.data || {}));
    });
    return () => {
      alive = false;
    };
  }, []);
  return list;
}

export const AppleMark = () => (
  <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" className="w-5 h-5 shrink-0" fill="currentColor">
    <path d="M16.37 12.6c-.02-2.2 1.8-3.26 1.88-3.31-1.03-1.5-2.62-1.7-3.18-1.73-1.35-.14-2.64.8-3.33.8-.69 0-1.74-.78-2.87-.76-1.47.02-2.83.86-3.59 2.18-1.53 2.66-.39 6.6 1.1 8.75.73 1.05 1.6 2.24 2.73 2.2 1.1-.05 1.51-.71 2.84-.71 1.32 0 1.7.71 2.86.69 1.18-.02 1.93-1.07 2.65-2.13.84-1.22 1.18-2.4 1.2-2.46-.03-.01-2.3-.88-2.33-3.52zM14.2 6.13c.6-.73 1.01-1.75.9-2.76-.87.04-1.92.58-2.54 1.31-.56.65-1.05 1.68-.92 2.67.97.08 1.96-.49 2.56-1.22z" />
  </svg>
);

export const GoogleMark = () => (
  <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" className="w-5 h-5 shrink-0">
    <path d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z" fill="#4285F4" />
    <path d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" fill="#34A853" />
    <path d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z" fill="#FBBC05" />
    <path d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z" fill="#EA4335" />
  </svg>
);

const Mark = ({ provider }: { provider: IdentityProvider }) => (provider === 'apple' ? <AppleMark /> : <GoogleMark />);

/** Neutral provider button: same recipe as the existing Google button on the login card. */
const providerButton =
  'w-full min-h-[44px] px-3 py-3 bg-white/85 border border-[color:var(--tb-sky)]/20 hover:bg-white text-navy rounded-[16px] font-bold shadow-[0_2px_8px_rgba(0,0,0,0.03)] transition-all flex items-center justify-center gap-2 text-sm whitespace-nowrap disabled:opacity-60';

/**
 * أزرار شاشة الدخول. `onShown` يخبر الشاشة بما ظهر، لتُخفي زرّ Google القديم حين يحلّ محلّه الدخول المربوط.
 * جنباً إلى جنب في صفّ واحد، فلا تزيد ارتفاع البطاقة على شاشة Duo المغلقة (466×678).
 */
export function LinkedSignInButtons({ onShown }: { onShown?: (providers: IdentityProvider[]) => void }) {
  const providers = useVisibleProviders();
  const [busy, setBusy] = useState<IdentityProvider | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  useEffect(() => {
    onShown?.(providers);
  }, [providers, onShown]);

  if (!providers.length) return null;

  const start = async (provider: IdentityProvider) => {
    setMessage(null);
    setBusy(provider);
    const surface = identitySurface(currentIdentityEnv());
    const result = await startIdentityFlow('signin', provider, {}, surface);
    if (result.kind === 'navigating') return;
    const outcome = result.kind === 'native-ticket' ? await signInWithTicket(result.ticket, result.verifier) : result.outcome;
    setBusy(null);
    if (outcome !== 'signed-in' && outcome !== 'cancelled') setMessage(identityMessage(outcome, provider));
  };

  return (
    <div className="tebyan-linked-signin space-y-2">
      <div className={providers.length > 1 ? 'grid grid-cols-2 gap-2' : 'grid grid-cols-1'}>
        {providers.map((provider) => (
          <button
            key={provider}
            type="button"
            onClick={() => void start(provider)}
            disabled={busy !== null}
            aria-label={`الدخول بحساب ${PROVIDER_NAME[provider]} المربوط`}
            className={providerButton}
          >
            <Mark provider={provider} />
            <span>الدخول بـ{PROVIDER_NAME[provider]}</span>
          </button>
        ))}
      </div>
      {message && (
        <p role="status" className="text-xs font-bold text-rose-700 text-center leading-relaxed">
          {message}
        </p>
      )}
    </div>
  );
}

type LinkRow = { provider: IdentityProvider; label: string; linkedAt: string; lastUsedAt: string | null };

/** قسم «حساب Apple أو Google» في «حسابي»: يعرض الربط القائم، ويربط بكلمة المرور، ويلغي الربط. */
export function LinkedAccountsSection() {
  const providers = useVisibleProviders();
  const [links, setLinks] = useState<LinkRow[]>([]);
  const [hasPassword, setHasPassword] = useState(false);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ text: string; ok: boolean } | null>(null);

  const refresh = async () => {
    const { auth } = await firebaseAuth();
    await auth.authStateReady();
    const user = auth.currentUser;
    setHasPassword(!!user?.providerData.some((p) => p.providerId === 'password') && !!user?.email);
    setEmail(user?.email || '');
    const result = await fetchIdentityLinks(await bearer());
    if (result.ok && Array.isArray(result.data?.links)) setLinks(result.data.links);
  };

  useEffect(() => {
    if (IS_DEMO_MODE || !providers.length) return;
    void refresh();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [providers.length]);

  if (IS_DEMO_MODE || !providers.length) return null;

  const show = (outcome: IdentityOutcome, provider: IdentityProvider) =>
    setMessage({ text: identityMessage(outcome, provider), ok: IDENTITY_SUCCESS.includes(outcome) });

  const link = async (provider: IdentityProvider) => {
    setMessage(null);
    if (!password) return show('password-required', provider);
    setBusy(true);
    try {
      // Password re-entry: Firebase checks it (and throttles wrong tries); the server then accepts
      // only a token that says "password, just now".
      const { auth, authApi } = await firebaseAuth();
      const user = auth.currentUser;
      if (!user || !user.email) {
        show('session-ended', provider);
        return;
      }
      try {
        await authApi.reauthenticateWithCredential(user, authApi.EmailAuthProvider.credential(user.email, password));
      } catch (err: any) {
        const code = String(err?.code || '');
        show(code.includes('too-many') ? 'too-many' : 'password-wrong', provider);
        return;
      }
      setPassword('');
      const surface = identitySurface(currentIdentityEnv());
      const result = await startIdentityFlow('link', provider, await bearer(true), surface);
      if (result.kind === 'navigating') return;
      const outcome = result.kind === 'native-ticket' ? await confirmLink(result.ticket, result.verifier) : result.outcome;
      show(outcome, provider);
      await refresh();
    } finally {
      setBusy(false);
    }
  };

  const unlink = async (provider: IdentityProvider) => {
    setMessage(null);
    setBusy(true);
    try {
      const result = await unlinkIdentity(provider, await bearer());
      show(result.ok ? 'unlinked' : outcomeOf(result), provider);
      await refresh();
    } finally {
      setBusy(false);
    }
  };

  const linked = (provider: IdentityProvider) => links.find((row) => row.provider === provider);
  const unlinkedProviders = providers.filter((provider) => !linked(provider));

  return (
    <section className="border-t border-[color:var(--tb-sky)]/15 pt-6 space-y-3" aria-labelledby="tebyan-linked-title">
      <h3 id="tebyan-linked-title" className="text-sm font-bold text-navy flex items-center gap-2">
        <Link2 className="w-4 h-4 text-lilac shrink-0" />
        حساب Apple أو Google
      </h3>
      <p className="text-xs text-ink-mute leading-relaxed">
        اربط حسابك لتدخل بلمسة. الربط لا يُنشئ حساباً جديداً، ويُلغى تلقائياً إذا غيّرت كلمة المرور.
      </p>

      {links.map((row) => (
        <div key={row.provider} className="flex items-center gap-3 rounded-[16px] bg-[color:var(--tb-surface-2)] px-3 py-2 min-h-[52px]">
          <Mark provider={row.provider} />
          <span className="flex-1 min-w-0 text-sm font-bold text-navy truncate" dir="auto">
            {row.label}
          </span>
          <button
            type="button"
            disabled={busy}
            onClick={() => void unlink(row.provider)}
            className="min-h-[44px] px-3 rounded-[12px] text-sm font-bold text-ink-soft hover:text-rose-700 flex items-center gap-1.5 disabled:opacity-60"
          >
            <Unlink className="w-4 h-4 shrink-0" />
            إلغاء الربط
          </button>
        </div>
      ))}

      {unlinkedProviders.length > 0 &&
        (hasPassword ? (
          <div className="space-y-2">
            <label className="block text-xs font-bold text-ink-soft" htmlFor="tebyan-link-password">
              كلمة المرور لتأكيد الربط
            </label>
            <div className="relative">
              <Lock className="absolute right-3 top-1/2 -translate-y-1/2 text-ink-mute w-4 h-4 pointer-events-none" />
              <input
                id="tebyan-link-password"
                type="password"
                dir="ltr"
                autoComplete="current-password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                className="w-full pr-10 pl-3 py-3 bg-white/70 border border-[color:var(--tb-sky)]/20 rounded-2xl outline-none font-semibold text-sm text-left"
                placeholder="••••••••"
              />
              <input type="email" value={email} readOnly hidden autoComplete="username" />
            </div>
            <div className={unlinkedProviders.length > 1 ? 'grid grid-cols-2 gap-2' : 'grid grid-cols-1'}>
              {unlinkedProviders.map((provider) => (
                <button key={provider} type="button" disabled={busy} onClick={() => void link(provider)} className={providerButton}>
                  <Mark provider={provider} />
                  <span>ربط {PROVIDER_NAME[provider]}</span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <p className="text-xs text-ink-mute leading-relaxed">
            الربط يحتاج حساباً بالبريد وكلمة المرور. ادخل بكلمة المرور أولاً ثم عد إلى هنا.
          </p>
        ))}

      {message && (
        <p role="status" className={`text-xs font-bold leading-relaxed ${message.ok ? 'text-emerald-700' : 'text-rose-700'}`}>
          {message.text}
        </p>
      )}
    </section>
  );
}
