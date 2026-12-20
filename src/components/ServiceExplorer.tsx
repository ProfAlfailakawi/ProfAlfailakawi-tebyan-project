import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  BookOpenText,
  Grid3X3,
  LibraryBig,
  Lightbulb,
  Route,
  Scale,
  Search,
  Wrench,
} from "lucide-react";
import { cn } from "../lib/utils";
import {
  SERVICE_CATEGORIES,
  TEBYAN_SERVICES,
  getServiceBrand,
  getServiceDescription,
  getServiceLabel,
  type ServiceCategory,
} from "../constants/serviceRegistry";
import { getServiceIdentity } from "../constants/serviceIdentity";
import { GateArch } from "./GateArch";

type Props = {
  language: "ar" | "en";
  handleTabChange: (id: any, context?: string) => void;
};

const CATEGORY_ICONS: Record<ServiceCategory, React.ElementType> = {
  understand: BookOpenText,
  decide: Scale,
  solve: Wrench,
  create: Lightbulb,
  plan: Route,
  personal: LibraryBig,
};

/* Doors that are only another entrance to something already listed here (a mode inside a bigger door).
   They stay fully routable (?tab=… and every old link still open them); the directory just stops
   showing the same place twice. */
const ABSORBED = new Set([
  "lab", // = المختبر الإبداعي
  "oracle", // = وضع «مستشار» داخل اسأل
  "council", // = داخل غرفة القرار
  "quizzes", "analytics", "roadmap", // = مراحل «خطتي وتقدمي» وداخل مركز المعرفة
  "mylibrary", "loyalty", "contact", // = داخل «ركني»
]);

const DIRECTORY = TEBYAN_SERVICES.filter((service) => !ABSORBED.has(service.id));

/* Plain-language names for the doors whose own names are poetic, so the card says what it does. */
const PLAIN_AR: Record<string, string> = {
  truthmanuscript: "اكتب ما يصعب قوله",
  timemachine: "الماضي والمستقبل",
  strategicarena: "خطة المواجهة",
  ripple: "أفكار المجتمع",
  ar: "المعرفة بالواقع المعزّز",
  mindmap: "خريطة ذهنية",
  knowledgegraph: "شبكة أفكاري",
  rukni: "ركني: مكتبتي ومكافآتي",
  creativelab: "ورشة الأفكار",
};
const PLAIN_EN: Record<string, string> = {
  truthmanuscript: "Write what is hard to say",
  timemachine: "Past and future",
  strategicarena: "Plan the confrontation",
  ripple: "Community ideas",
  ar: "Knowledge in AR",
  rukni: "My corner: library & rewards",
  creativelab: "Idea workshop",
};

export const ServiceExplorer: React.FC<Props> = ({
  language,
  handleTabChange,
}) => {
  const [query, setQuery] = useState("");
  const [selectedCategory, setSelectedCategory] =
    useState<ServiceCategory | null>(null);
  const isArabic = language === "ar";

  const filteredServices = useMemo(() => {
    // Match on individual words, not the whole phrase, and treat common Arabic
    // letter variants as equal — so "ولدي بدا يدخن" still finds the right door.
    const normalize = (value: string) =>
      value
        .toLowerCase()
        .replace(/[إأآا]/g, "ا")
        .replace(/[ىي]/g, "ي")
        .replace(/ة/g, "ه")
        .replace(/[\u064B-\u0652]/g, "");
    const words = normalize(query)
      .split(/[\s،,.؟?!]+/)
      .filter((word) => word.length >= 3);
    const inCategory = DIRECTORY.filter(
      (service) => !selectedCategory || service.category === selectedCategory,
    );
    if (!words.length) return inCategory;

    // Score by how well each door matches, then rank — a partial match should
    // reorder the list, never empty it.
    // Compare whole words, not raw substrings: "بدا" must not match inside
    // "الإبداع". Tolerate Arabic possessive endings ("طفلي" ↔ "طفل").
    const tokens = (value: string) =>
      normalize(value)
        .split(/[^\u0621-\u064Aa-z0-9]+/)
        .filter(Boolean);
    const hitScore = (field: string, word: string) => {
      const list = tokens(field);
      if (list.includes(word)) return 2;
      if (
        list.some(
          (item) =>
            (item.length >= 3 && item.startsWith(word)) ||
            (item.length >= 3 && word.startsWith(item)),
        )
      )
        return 1;
      return 0;
    };
    const scored = inCategory.map((service) => {
      const name = [
        service.titleAr,
        service.titleEn,
        service.brandAr,
        service.brandEn,
      ].join(" ");
      const keywords = [...service.keywordsAr, ...service.keywordsEn].join(" ");
      const body = [service.descriptionAr, service.descriptionEn].join(" ");
      let score = 0;
      for (const word of words) {
        score += hitScore(keywords, word) * 3;
        score += hitScore(name, word) * 3;
        score += hitScore(body, word);
      }
      return { service, score };
    });
    const hits = scored.filter((item) => item.score > 0);
    if (!hits.length) return inCategory;
    return hits.sort((a, b) => b.score - a.score).map((item) => item.service);
  }, [query, selectedCategory]);

  const isSearching = Boolean(query.trim());
  const visibleCategories = SERVICE_CATEGORIES.filter(
    (category) => !selectedCategory || category.id === selectedCategory,
  ).filter((category) =>
    DIRECTORY.some((service) => service.category === category.id),
  );

  /* «رواق الأبواب»: every service is a door in one arcade. Tapping a door plays a
     short walk-through (the doorway light widens, the others dim), then opens it.
     Reduced motion opens at once. Navigation is the same handleTabChange. */
  const [entering, setEntering] = useState<string | null>(null);
  const busy = useRef(false);
  const walk = useRef<number | undefined>(undefined);
  // Leaving the page mid-walk: the pending open is dropped, never fired on an unmounted arcade.
  useEffect(() => () => window.clearTimeout(walk.current), []);
  const openDoor = useCallback(
    (id: string) => {
      if (busy.current) return;
      const reduce =
        typeof window.matchMedia === "function" &&
        window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      if (reduce) {
        handleTabChange(id);
        return;
      }
      busy.current = true;
      setEntering(id);
      walk.current = window.setTimeout(() => {
        handleTabChange(id);
        busy.current = false;
        setEntering(null);
      }, 380);
    },
    [handleTabChange],
  );

  const renderCard = (service: (typeof TEBYAN_SERVICES)[number], idx: number) => {
    const idn = getServiceIdentity(service.id);
    return (
      <li key={service.id} className="tg-arcade__bay">
        <button
          type="button"
          data-category={service.category}
          data-entering={entering === service.id ? "" : undefined}
          onClick={() => openDoor(service.id)}
          style={{ ["--i" as any]: Math.min(idx, 12), ["--gate" as any]: idn.accent, ["--gate-dark" as any]: idn.accentDark }}
          className="tg-door tbn-stagger"
        >
          <GateArch kind={idn.motif} id={service.id} icon={service.icon} />
          <span className="tg-door__body">
            <span className="tg-door__name">{(isArabic ? PLAIN_AR : PLAIN_EN)[service.id] ?? getServiceLabel(service, language)}</span>
            <span className="tg-door__brand">{getServiceBrand(service, language)}</span>
            <span className="tg-door__desc">{getServiceDescription(service, language)}</span>
          </span>
        </button>
      </li>
    );
  };

  return (
    <section
      className="tebyan-service-explorer mx-auto w-full max-w-6xl px-4 pb-28 md:px-8"
      dir={isArabic ? "rtl" : "ltr"}
    >
      {/* tebyan-service-lead: display: contents everywhere except the Duo's inner
          screen, where it holds the first page of the spread (src/index.css). */}
      <div className="tebyan-service-lead">
      <header className="tebyan-service-hero mx-auto max-w-3xl pt-2 text-center md:pt-6">
        <h1 className="tebyan-service-title font-serif text-[1.9rem] font-bold text-navy md:text-5xl">
          {isArabic ? "كل الخدمات" : "All services"}
        </h1>
        <p className="tebyan-service-intro mx-auto mt-2 max-w-2xl text-sm font-bold leading-7 text-ink-mute md:mt-4 md:text-lg md:leading-8">
          {isArabic
            ? "لكل خدمة بابٌ في هذا الرواق. اختر بابك، أو اكتب حاجتك بكلماتك."
            : "Every service is a door in this arcade. Pick yours, or type your need in your own words."}
        </p>
      </header>

      <div className="tebyan-service-search-wrap mx-auto mt-6 max-w-3xl md:mt-8">
        <label className="tebyan-service-search flex min-h-12 items-center gap-3 rounded-[18px] border border-[color:var(--tb-sky)]/18 bg-white px-4 shadow-[0_8px_24px_rgba(24,34,49,0.045)]">
          <Search className="h-5 w-5 shrink-0 text-lilac" />
          <input
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            className="tebyan-service-search-input min-w-0 flex-1 border-0 bg-transparent py-3 text-[15px] font-bold text-navy outline-none placeholder:text-ink-mute/80"
            placeholder={
              isArabic
                ? "ابحث: قرار، شرح، خطة، فكرة"
                : "Search: decision, explanation, plan, idea"
            }
            aria-label={
              isArabic ? "البحث في خدمات تبيان" : "Search Tebyan services"
            }
          />
        </label>
      </div>

      {!isSearching && (
        <div
          className="tebyan-service-filters mx-auto mt-5 flex max-w-4xl flex-wrap items-center justify-center gap-2"
          role="group"
          aria-label={isArabic ? "تصفية حسب الفئة" : "Filter by category"}
        >
          {[null, ...SERVICE_CATEGORIES.filter((c) => DIRECTORY.some((s) => s.category === c.id)).map((c) => c.id)].map((id) => {
            const meta = id ? SERVICE_CATEGORIES.find((c) => c.id === id) : null;
            const active = selectedCategory === id;
            const Icon = id ? CATEGORY_ICONS[id] : Grid3X3;
            return (
              <button
                key={id ?? "all"}
                type="button"
                aria-pressed={active}
                onClick={() => setSelectedCategory(id)}
                className={cn(
                  "inline-flex min-h-11 items-center gap-2 rounded-full border px-4 text-sm font-black transition-colors",
                  active
                    ? "border-transparent bg-[color:var(--tb-primary)] text-[color:var(--tb-primary-ink)]"
                    : "border-[color:var(--tb-line)] bg-[color:var(--tb-surface)] text-[color:var(--tb-muted)] hover:text-[color:var(--tb-primary)]",
                )}
              >
                <Icon className="h-4 w-4" aria-hidden="true" />
                {id ? (isArabic ? meta!.titleAr : meta!.titleEn) : isArabic ? "الكل" : "All"}
              </button>
            );
          })}
        </div>
      )}

      </div>

      <div className="tebyan-service-directory tg-riwaq mx-auto mt-7 max-w-5xl md:mt-9" data-entering={entering ? "" : undefined}>
        {isSearching ? (
          <>
            <h2 className="mb-4 text-lg font-black text-navy md:text-2xl">
              {isArabic ? `نتائج “${query.trim()}”` : `Results for “${query.trim()}”`}
            </h2>
            <ul className="tg-arcade" role="list">
              {filteredServices.map(renderCard)}
            </ul>
          </>
        ) : (
          visibleCategories.map((category) => {
            const CategoryIcon = CATEGORY_ICONS[category.id];
            const items = filteredServices.filter((service) => service.category === category.id);
            return (
              <section key={category.id} className="mb-9" aria-labelledby={`cat-${category.id}`}>
                <div className="tg-beam mb-3 flex items-start gap-3 text-start">
                  <span className="mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-[color:var(--tbe-lapis-mist)] text-[color:var(--tb-primary)]">
                    <CategoryIcon className="h-4 w-4" aria-hidden="true" />
                  </span>
                  <div>
                    <h2 id={`cat-${category.id}`} className="tebyan-service-group-title text-lg font-black text-navy md:text-xl">
                      {isArabic ? category.titleAr : category.titleEn}
                    </h2>
                    <p className="mt-0.5 hidden text-sm font-semibold leading-6 text-ink-mute md:block">
                      {isArabic ? category.descriptionAr : category.descriptionEn}
                    </p>
                  </div>
                </div>
                <ul className="tg-arcade" role="list">
                  {items.map(renderCard)}
                </ul>
              </section>
            );
          })
        )}
      </div>

      {isSearching && !filteredServices.length && (
        <div className="mx-auto mt-8 max-w-3xl rounded-[24px] border border-[color:var(--tb-sky)]/14 bg-white/82 p-6 text-center">
          <h2 className="text-lg font-black text-navy">
            {isArabic ? "لا توجد نتيجة بهذه العبارة" : "No matching result"}
          </h2>
          <p className="mt-2 text-sm font-bold leading-7 text-ink-mute">
            {isArabic
              ? "جرّب كلمة أبسط مثل: قرار، شرح، خطة أو فكرة."
              : "Try a simpler word such as decision, explain, plan, or idea."}
          </p>
        </div>
      )}
    </section>
  );
};

export default ServiceExplorer;
