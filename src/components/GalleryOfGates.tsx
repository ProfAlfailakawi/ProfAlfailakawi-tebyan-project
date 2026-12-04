import React, { useCallback, useRef, useState } from "react";
import {
  SERVICE_CATEGORIES,
  TEBYAN_SERVICES,
  getServiceBrand,
  getServiceLabel,
} from "../constants/serviceRegistry";
import { getServiceIdentity, type GateMotif } from "../constants/serviceIdentity";

/* «رواق الأبواب»: the home arcade. Each service is an arch (the brand's mihrab shape)
   with its own colour and pattern; tapping it plays a short walk-through, then opens it.
   Reduced motion: opens immediately. Presentation only — navigation goes through the
   same handleTabChange the rest of the app uses. */

const ARCH = "M6 118 V52 C6 24 26 6 50 4 C74 6 94 24 94 52 V118 Z";

function Motif({ kind, id }: { kind: GateMotif; id: string }) {
  const pid = `gm-${id}`;
  const pattern = (() => {
    switch (kind) {
      case "star8":
        return <path d="M10 2 L12.4 7.6 L18 10 L12.4 12.4 L10 18 L7.6 12.4 L2 10 L7.6 7.6 Z" fill="currentColor" opacity=".55" />;
      case "lattice":
        return <path d="M0 10 L10 0 L20 10 L10 20 Z" fill="none" stroke="currentColor" strokeWidth="1" opacity=".6" />;
      case "waves":
        return <path d="M0 12 Q5 6 10 12 T20 12" fill="none" stroke="currentColor" strokeWidth="1.2" opacity=".6" />;
      case "rays":
        return <path d="M10 10 L10 0 M10 10 L20 10 M10 10 L3 3 M10 10 L17 3" stroke="currentColor" strokeWidth=".9" opacity=".5" />;
      case "dots":
        return <circle cx="10" cy="10" r="2" fill="currentColor" opacity=".55" />;
      case "chevron":
        return <path d="M0 14 L10 6 L20 14" fill="none" stroke="currentColor" strokeWidth="1.3" opacity=".55" />;
      case "rings":
        return <circle cx="10" cy="10" r="6" fill="none" stroke="currentColor" strokeWidth="1" opacity=".55" />;
      case "grid":
        return <path d="M0 0 H20 M0 0 V20" stroke="currentColor" strokeWidth=".9" opacity=".5" />;
      case "arches":
        return <path d="M3 20 V11 A7 7 0 0 1 17 11 V20" fill="none" stroke="currentColor" strokeWidth="1" opacity=".55" />;
      case "leaf":
        return <path d="M4 16 C4 8 10 4 16 4 C16 10 12 16 4 16 Z" fill="currentColor" opacity=".4" />;
    }
  })();
  return (
    <svg className="tg-gate__art" viewBox="0 0 100 120" aria-hidden="true" focusable="false">
      <defs>
        <pattern id={pid} width="20" height="20" patternUnits="userSpaceOnUse">{pattern}</pattern>
        <clipPath id={`${pid}-c`}><path d={ARCH} /></clipPath>
      </defs>
      <path d={ARCH} className="tg-gate__fill" />
      <rect width="100" height="120" fill={`url(#${pid})`} clipPath={`url(#${pid}-c)`} className="tg-gate__pattern" />
      <path d="M22 118 V60 C22 42 34 30 50 28 C66 30 78 42 78 60 V118" className="tg-gate__inner" />
      <path d={ARCH} className="tg-gate__frame" />
    </svg>
  );
}

type Props = {
  language: "ar" | "en";
  handleTabChange: (id: any, context?: string) => void;
};

export const GalleryOfGates: React.FC<Props> = ({ language, handleTabChange }) => {
  const isAr = language === "ar";
  const [entering, setEntering] = useState<string | null>(null);
  const busy = useRef(false);

  const open = useCallback(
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
      window.setTimeout(() => {
        handleTabChange(id);
        busy.current = false;
        setEntering(null);
      }, 420);
    },
    [handleTabChange],
  );

  const groups = SERVICE_CATEGORIES.map((c) => ({
    ...c,
    items: TEBYAN_SERVICES.filter((s) => s.category === c.id),
  })).filter((g) => g.items.length);

  return (
    <section
      className="tg-gallery"
      dir={isAr ? "rtl" : "ltr"}
      aria-labelledby="tg-gallery-title"
      data-entering={entering ? "" : undefined}
    >
      <div className="tg-gallery__head">
        <h2 id="tg-gallery-title" className="tg-gallery__title">
          {isAr ? "رواق الأبواب" : "Gallery of gates"}
        </h2>
        <p className="tg-gallery__sub">
          {isAr ? "لكل خدمة باب. اختر بابك وادخل." : "Every service has a gate. Pick one and walk in."}
        </p>
      </div>

      {groups.map((g) => (
        <div key={g.id} className="tg-group" role="group" aria-labelledby={`tg-g-${g.id}`}>
          <h3 id={`tg-g-${g.id}`} className="tg-group__title">
            {isAr ? g.titleAr : g.titleEn}
            <span className="tg-group__count">{g.items.length.toLocaleString(isAr ? "ar-u-nu-latn" : "en")}</span>
          </h3>
          <ul className="tg-row">
            {g.items.map((s) => {
              const idn = getServiceIdentity(s.id);
              const Icon = s.icon;
              return (
                <li key={s.id} className="tg-row__item">
                  <button
                    type="button"
                    className="tg-gate"
                    data-entering={entering === s.id ? "" : undefined}
                    style={{ ["--gate" as any]: idn.accent, ["--gate-dark" as any]: idn.accentDark }}
                    onClick={() => open(s.id)}
                    aria-label={`${getServiceLabel(s, language)} — ${getServiceBrand(s, language)}`}
                  >
                    <span className="tg-gate__arch">
                      <Motif kind={idn.motif} id={s.id} />
                      <span className="tg-gate__icon" aria-hidden="true">
                        <Icon strokeWidth={1.7} />
                      </span>
                    </span>
                    <span className="tg-gate__name">{getServiceLabel(s, language)}</span>
                    <span className="tg-gate__brand">{getServiceBrand(s, language)}</span>
                  </button>
                </li>
              );
            })}
          </ul>
        </div>
      ))}
    </section>
  );
};

export default GalleryOfGates;
