import React, { useEffect, useState } from "react";
import {
  Home,
  Grid3X3,
  MessageCircleQuestion,
  LibraryBig,
  MoreHorizontal,
  Moon,
  Sun,
  MonitorSmartphone,
  RotateCcw,
  LogOut,
  Search,
  UserCircle,
  LayoutDashboard,
  LogIn,
  X,
} from "lucide-react";
import { IS_DEMO_MODE, exitDemoMode, resetDemoMode } from "../lib/demoMode";
import { publishNativeNav } from "../native/nativeNav";

/* ---- Theme: light / dark / system (default follows prefers-color-scheme) ---- */
export type ThemePref = "system" | "light" | "dark";
const KEY = "tebyan_theme_pref_v1";

function readPref(): ThemePref {
  try {
    const v = localStorage.getItem(KEY);
    if (v === "light" || v === "dark" || v === "system") return v;
  } catch { /* storage unavailable */ }
  return "system";
}

function applyTheme(pref: ThemePref) {
  const mq = window.matchMedia?.("(prefers-color-scheme: dark)");
  const dark = pref === "dark" || (pref === "system" && !!mq?.matches);
  const root = document.documentElement;
  root.classList.toggle("theme-dark", dark);
  root.style.colorScheme = dark ? "dark" : "light";
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) meta.setAttribute("content", dark ? "#0f1630" : "#f5f6f9");
}

export function useThemePref(): [ThemePref, (p: ThemePref) => void] {
  const [pref, setPref] = useState<ThemePref>(() => (typeof window === "undefined" ? "system" : readPref()));
  useEffect(() => {
    applyTheme(pref);
    const mq = window.matchMedia?.("(prefers-color-scheme: dark)");
    const on = () => applyTheme(pref);
    mq?.addEventListener?.("change", on);
    return () => mq?.removeEventListener?.("change", on);
  }, [pref]);
  return [
    pref,
    (p) => {
      try { localStorage.setItem(KEY, p); } catch { /* ignore */ }
      setPref(p);
    },
  ];
}

type Props = {
  language: "ar" | "en";
  activeTab: string;
  onNavigate: (id: string) => void;
  onSearch: () => void;
  themePref: ThemePref;
  setThemePref: (p: ThemePref) => void;
  extra?: React.ReactNode;
  /** «الحساب» في ورقة المزيد (تطبيق Apple لا يعرض ترويسة الحساب في الغلاف الأصلي). الصلاحيات تبقى عند المستدعي. */
  account?: { signedIn: boolean; admin?: boolean; onLogin: () => void; onProfile: () => void; onAdmin?: () => void };
};

export const MobileTabBar: React.FC<Props> = ({ language, activeTab, onNavigate, onSearch, themePref, setThemePref, extra, account }) => {
  const ar = language === "ar";
  const [sheet, setSheet] = useState(false);
  useEffect(() => {
    if (!sheet) return;
    const k = (e: KeyboardEvent) => e.key === "Escape" && setSheet(false);
    window.addEventListener("keydown", k);
    return () => window.removeEventListener("keydown", k);
  }, [sheet]);

  const items = [
    { id: "home", icon: Home, label: ar ? "الرئيسية" : "Home" },
    { id: "discover", icon: Grid3X3, label: ar ? "الخدمات" : "Services" },
    { id: "ask", icon: MessageCircleQuestion, label: ar ? "اسأل" : "Ask" },
    { id: "mylibrary", icon: LibraryBig, label: ar ? "مكتبتي" : "Library" },
  ];
  const themes: Array<{ id: ThemePref; icon: React.ElementType; label: string }> = [
    { id: "system", icon: MonitorSmartphone, label: ar ? "تلقائي" : "System" },
    { id: "light", icon: Sun, label: ar ? "نهاري" : "Light" },
    { id: "dark", icon: Moon, label: ar ? "ليلي" : "Dark" },
  ];

  // تطبيق Apple (NativeShell.swift): التبويبات الأربعة نفسها شريطًا أصليًّا، وزرّ الحساب يفتح ورقة «المزيد» نفسها.
  const navRef = React.useRef({ onNavigate, onSearch }); navRef.current = { onNavigate, onSearch };
  const themeRef = React.useRef(setThemePref); themeRef.current = setThemePref;
  useEffect(() => {
    const sym: Record<string, string> = { home: "house", qawlfasl: "checkmark.seal", ask: "questionmark.bubble", mylibrary: "books.vertical", discover: "square.grid.3x3" };
    // الشريط الأصلي: الرئيسية، قول فصل، اسأل، مكتبتي (أربعة تبويبات)، و«كل الخدمات» تحت «المزيد».
    // «قول فصل» وجهة أصلية مستقلة هنا؛ شريط الويب نفسه (أعلاه) لم يتغيّر فلا أثر على أندرويد ولا المتصفح.
    const nativeItems: Array<{ id: string; label: string; tab: boolean }> = [
      { id: "home", label: ar ? "الرئيسية" : "Home", tab: true },
      { id: "qawlfasl", label: ar ? "قول فصل" : "Qawl Fasl", tab: true },
      { id: "ask", label: ar ? "اسأل" : "Ask", tab: true },
      { id: "mylibrary", label: ar ? "مكتبتي" : "Library", tab: true },
      { id: "discover", label: ar ? "كل الخدمات" : "All services", tab: false },
    ];
    publishNativeNav(
      { items: nativeItems.map((i) => ({ id: i.id, label: i.label, symbol: sym[i.id] ?? "circle", tab: i.tab, group: ar ? "تبيان" : "Tebyan" })), active: activeTab, themePref: themePref === "system" ? "auto" : themePref, search: true },
      { open: (id) => navRef.current.onNavigate(id), search: () => navRef.current.onSearch(), account: () => setSheet(true), theme: (p) => { if (p === "auto") themeRef.current("system"); else if (p === "light" || p === "dark") themeRef.current(p); } },
    );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeTab, themePref, ar]);
  // عند مغادرة هذه الصفحة (مثلاً إلى /admin) لا تبقى وجهاتها ودوالّها المعطّلة منشورة في الغلاف الأصلي.
  useEffect(() => () => publishNativeNav(null), []);

  return (
    <>
      <nav className="tb-tabbar" aria-label={ar ? "التنقل الرئيسي" : "Main navigation"} dir={ar ? "rtl" : "ltr"}>
        {items.map(({ id, icon: Icon, label }) => (
          <button
            key={id}
            type="button"
            className="tb-tabbar__item"
            aria-current={activeTab === id ? "page" : undefined}
            onClick={() => onNavigate(id)}
          >
            <Icon aria-hidden="true" strokeWidth={1.8} />
            <span>{label}</span>
          </button>
        ))}
        <button
          type="button"
          className="tb-tabbar__item"
          aria-haspopup="dialog"
          aria-expanded={sheet}
          onClick={() => setSheet(true)}
        >
          <MoreHorizontal aria-hidden="true" strokeWidth={1.8} />
          <span>{ar ? "المزيد" : "More"}</span>
        </button>
      </nav>

      {sheet && (
        <div className="tb-sheet" role="presentation" onClick={() => setSheet(false)}>
          <div
            className="tb-sheet__panel"
            role="dialog"
            aria-modal="true"
            aria-label={ar ? "المزيد" : "More"}
            dir={ar ? "rtl" : "ltr"}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="tb-sheet__grab" aria-hidden="true" />
            <div className="tb-sheet__head">
              <h2>{ar ? "المزيد" : "More"}</h2>
              <button type="button" className="tb-iconbtn" onClick={() => setSheet(false)} aria-label={ar ? "إغلاق" : "Close"}>
                <X aria-hidden="true" />
              </button>
            </div>

            <button type="button" className="tb-sheet__row" onClick={() => { setSheet(false); onSearch(); }}>
              <Search aria-hidden="true" /> {ar ? "البحث السريع" : "Quick search"}
            </button>

            {account && (
              <>
                <p className="tb-sheet__label">{ar ? "الحساب" : "Account"}</p>
                {account.signedIn ? (
                  <button type="button" className="tb-sheet__row" onClick={() => { setSheet(false); account.onProfile(); }}>
                    <UserCircle aria-hidden="true" /> {ar ? "حسابي" : "My account"}
                  </button>
                ) : (
                  <button type="button" className="tb-sheet__row" onClick={() => { setSheet(false); account.onLogin(); }}>
                    <LogIn aria-hidden="true" /> {ar ? "تسجيل الدخول" : "Sign in"}
                  </button>
                )}
                {account.signedIn && account.admin && account.onAdmin && (
                  <button type="button" className="tb-sheet__row" onClick={() => { setSheet(false); account.onAdmin!(); }}>
                    <LayoutDashboard aria-hidden="true" /> {ar ? "لوحة التحكم" : "Dashboard"}
                  </button>
                )}
              </>
            )}

            <p className="tb-sheet__label">{ar ? "المظهر" : "Appearance"}</p>
            <div className="tb-seg" role="radiogroup" aria-label={ar ? "المظهر" : "Appearance"}>
              {themes.map(({ id, icon: Icon, label }) => (
                <button key={id} type="button" role="radio" aria-checked={themePref === id} onClick={() => setThemePref(id)}>
                  <Icon aria-hidden="true" /> {label}
                </button>
              ))}
            </div>

            {extra && <div className="tb-sheet__extra">{extra}</div>}

            {IS_DEMO_MODE && (
              <>
                <p className="tb-sheet__label">{ar ? "بيئة تجريبية" : "Demo environment"}</p>
                <button type="button" className="tb-sheet__row" onClick={() => resetDemoMode()}>
                  <RotateCcw aria-hidden="true" /> {ar ? "إعادة تعيين العرض" : "Reset demo"}
                </button>
                <button type="button" className="tb-sheet__row" onClick={() => exitDemoMode()}>
                  <LogOut aria-hidden="true" /> {ar ? "الخروج من العرض" : "Leave demo"}
                </button>
              </>
            )}
          </div>
        </div>
      )}
    </>
  );
};

/** Desktop/tablet header: a compact theme toggle (cycles light → dark → system). */
export const ThemeToggleButton: React.FC<{ language: "ar" | "en"; pref: ThemePref; setPref: (p: ThemePref) => void }> = ({ language, pref, setPref }) => {
  const ar = language === "ar";
  const next: ThemePref = pref === "light" ? "dark" : pref === "dark" ? "system" : "light";
  const Icon = pref === "dark" ? Moon : pref === "light" ? Sun : MonitorSmartphone;
  const label = ar
    ? `المظهر: ${pref === "dark" ? "ليلي" : pref === "light" ? "نهاري" : "تلقائي"}`
    : `Theme: ${pref}`;
  return (
    <button type="button" className="tb-iconbtn tb-theme-toggle" onClick={() => setPref(next)} aria-label={label} title={label}>
      <Icon aria-hidden="true" />
    </button>
  );
};

export default MobileTabBar;
