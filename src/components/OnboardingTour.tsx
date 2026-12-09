import React, { useState, useEffect } from "react";
import { motion, AnimatePresence } from "motion/react";
import { ArrowLeft, X } from "lucide-react";
import { useAuth } from "./AuthProvider";
import { cn } from "../lib/utils";
import { IS_DEMO_MODE } from "../lib/demoMode";
import { DnaStepper } from "./dna/DnaKit";

export const OnboardingTour = ({ language }: { language: "ar" | "en" }) => {
  const { user } = useAuth();
  const [isOpen, setIsOpen] = useState(false);
  const [step, setStep] = useState(0);

  const tourKey = user
    ? `tebyan_onboarding_seen_v3_${user.uid}`
    : "tebyan_onboarding_seen_v3_guest";

  const openTour = () => {
    setStep(0);
    setIsOpen(true);
  };

  const markSeen = () => {
    try {
      localStorage.setItem(tourKey, "true");
      localStorage.setItem("tebyan_onboarding_seen_v3", "true");
    } catch {
      /* storage unavailable — ignore */
    }
  };

  const closeTour = () => {
    markSeen();
    setIsOpen(false);
  };

  // Auto-open the guide once for first-time visitors. It fires only when the
  // "seen" key for the current identity (uid or guest) is absent, and never
  // stacks on top of the splash: if the splash is still on screen it waits for
  // the `tebyan_gate_to_search` handover, then lets the interface settle for a
  // beat before the modal arrives. The menu item replays it on demand via the
  // `tebyan_open_onboarding` event.
  useEffect(() => {
    // العرض: كل تبويب جديد بذاكرة نظيفة، فلا يُفتح الدليل تلقائيًا فوق العرض.
    // (يبقى متاحًا يدويًا من القائمة عبر حدث tebyan_open_onboarding.)
    if (IS_DEMO_MODE) return;
    let seen = false;
    try {
      seen = localStorage.getItem(tourKey) === "true";
    } catch {
      seen = true; // if storage is blocked, don't nag on every visit
    }
    if (seen) return;

    let timer: number | undefined;
    const schedule = () => {
      if (timer !== undefined) return;
      timer = window.setTimeout(() => openTour(), 900);
    };

    let splashDone = true;
    try {
      splashDone = sessionStorage.getItem("tebyan_splash_seen") === "true";
    } catch {
      /* storage unavailable — assume the splash is not blocking */
    }

    if (splashDone) {
      schedule();
      return () => {
        if (timer !== undefined) window.clearTimeout(timer);
      };
    }

    window.addEventListener("tebyan_gate_to_search", schedule);
    return () => {
      window.removeEventListener("tebyan_gate_to_search", schedule);
      if (timer !== undefined) window.clearTimeout(timer);
    };
  }, [tourKey]);

  useEffect(() => {
    const handler = () => openTour();
    window.addEventListener("tebyan_open_onboarding", handler);
    return () => window.removeEventListener("tebyan_open_onboarding", handler);
  }, []);

  useEffect(() => {
    if (!isOpen) return;
    const handleEscape = (event: KeyboardEvent) => {
      if (event.key === "Escape") closeTour();
    };
    window.addEventListener("keydown", handleEscape);
    return () => window.removeEventListener("keydown", handleEscape);
  }, [isOpen, tourKey]);

  const steps =
    language === "ar"
      ? [
          {
            title: "مكانٌ واحد لكل ما يشغل بالك",
            body: "اكتب موقفك بكلماتك — سؤال، حيرة، هدف — وتبيان يفتح لك الباب الأنسب. لا تحتاج أن تعرف أسماء الأدوات؛ كلماتك تكفي.",
            hint: "مكان واحد يتسع لكل أسئلتك",
            action: "التالي",
          },
          {
            title: "الجواب يصعد إليك أولاً",
            body: "قبل أي تفاصيل، تصلك خلاصة واضحة وخطوة عملية واحدة. وبعدها — إن أردت — تتعمق في التحليل أو الخطة على راحتك.",
            hint: "الجواب المختصر يأتيك أولاً",
            action: "التالي",
          },
          {
            title: "وكل فهمٍ يبقى نوراً محفوظاً",
            body: "ما تفهمه لا يضيع: يُحفظ في مكتبتك، يترابط مع أفكارك، وتعود إليه متى شئت. تبيان ذاكرة تفكير، لا إجابة عابرة.",
            hint: "كل ما تفهمه يبقى محفوظاً لك",
            action: "ابدأ الآن",
          },
        ]
      : [
          {
            title: "One place for whatever is on your mind",
            body: "Write your situation in your own words — a question, a dilemma, a goal — and Tebyan opens the right door. You never need to know tool names.",
            hint: "The arch: a niche wide enough for every question",
            action: "Next",
          },
          {
            title: "The answer rises to you first",
            body: "Before any detail, you get a clear takeaway and one practical step. Then — only if you want — you go deeper.",
            hint: "The alif: the rising thread of the answer",
            action: "Next",
          },
          {
            title: "And every understanding stays as light",
            body: "What you understand is never lost: it is saved to your library, linked to your ideas, waiting for your return.",
            hint: "The light: the mark is complete — and your journey begins",
            action: "Start now",
          },
        ];

  const current = steps[step];

  const isAr = language === "ar";
  // Illustrative previews of real Tebyan doors (examples, not user data).
  const preview = isAr
    ? {
        planTag: "مثال · باب «خطّط لهدف»",
        planTitle: "بحث التخرج في 4 أسابيع",
        planSteps: ["اختيار السؤال البحثي", "جمع المصادر", "كتابة الإطار النظري", "التحليل والمناقشة"],
        mapTag: "مثال · باب «افهم موضوعاً»",
        mapTitle: "الذكاء الاصطناعي التوليدي",
        mapCenter: "النموذج اللغوي",
        mapNodes: ["البيانات", "التدريب", "الأخلاقيات", "التطبيقات"],
        reviewTag: "مثال · باب «راجع ما كتبت»",
        reviewQuote: "«الفقرة الثانية قوية، لكن الحجة تحتاج مثالاً واحداً من الواقع.»",
        stepsTitle: "جولة من ثلاث خطوات",
        stepsSub: "تتخطاها متى شئت",
        ask: "كيف أخطط لبحث تخرجي خلال شهر؟",
        tagline: "نظامك لفهم العالم",
        skipTop: "تخطَّ التعريف",
      }
    : {
        planTag: "Example · Plan a goal",
        planTitle: "Graduation thesis in 4 weeks",
        planSteps: ["Pick the research question", "Gather sources", "Write the framework", "Analysis & discussion"],
        mapTag: "Example · Understand a topic",
        mapTitle: "Generative AI",
        mapCenter: "Language model",
        mapNodes: ["Data", "Training", "Ethics", "Applications"],
        reviewTag: "Example · Review my writing",
        reviewQuote: "“The second paragraph is strong, but the argument needs one real-world example.”",
        stepsTitle: "A three-step tour",
        stepsSub: "Skip it any time",
        ask: "How do I plan my thesis in a month?",
        tagline: "Your system for understanding the world",
        skipTop: "Skip intro",
      };
  const floatCard =
    "tebyan-tour-float absolute hidden rounded-[26px] border border-white/75 bg-white/60 p-5 text-start text-sm text-[#1c2333] backdrop-blur-xl shadow-[inset_0_1px_0_rgba(255,255,255,.9),0_24px_60px_-28px_rgba(20,30,50,.35)]";
  const tag = "text-xs font-medium text-[#9a7a3a]";

  return (
    <AnimatePresence>
      {isOpen && (
        <motion.div
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          className="tebyan-book-overlay tebyan-tour fixed inset-0 z-[100000] flex items-center justify-center overflow-hidden bg-[#f3eee6] p-4"
          dir={isAr ? "rtl" : "ltr"}
        >
          {/* Soft colour blobs — clipped by overflow:hidden on the overlay */}
          <div aria-hidden className="pointer-events-none absolute inset-0 overflow-hidden">
            <div className="absolute -right-[120px] -top-[140px] h-[520px] w-[520px] rounded-full bg-[#c9d6f2] blur-[60px]" />
            <div className="absolute -left-[120px] -bottom-[160px] h-[480px] w-[480px] rounded-full bg-[#f2dcb5] blur-[60px]" />
            <div className="absolute left-[40%] -top-[120px] h-[300px] w-[300px] rounded-full bg-[#e9d2e6] opacity-60 blur-[60px]" />
            <div className="absolute inset-0 opacity-50 [background-image:radial-gradient(circle_at_50%_46%,transparent_300px,rgba(51,80,143,.07)_301px,transparent_302px),radial-gradient(circle_at_50%_46%,transparent_420px,rgba(51,80,143,.06)_421px,transparent_422px),radial-gradient(circle_at_50%_46%,transparent_540px,rgba(51,80,143,.05)_541px,transparent_542px)]" />
          </div>

          {/* Top bar */}
          <div className="tebyan-tour-top absolute inset-x-4 top-4 md:inset-x-[60px] md:top-7 z-10 flex items-center gap-3 text-[15px] text-[#5a6276]">
            <img src="/icon.svg" alt="" className="h-10 w-10 md:h-11 md:w-11 rounded-xl bg-white/70" />
            <b className="font-serif text-2xl md:text-[30px] text-[#1c2333]">{isAr ? "تبيان" : "Tebyan"}</b>
            <span className="hidden sm:inline">{preview.tagline}</span>
            <button
              type="button"
              onClick={closeTour}
              className="ms-auto inline-flex items-center gap-2 rounded-[14px] bg-white/60 px-4 py-2 text-sm text-[#5a6276] transition hover:bg-white hover:text-[#1c2333] focus:outline-none focus:ring-2 focus:ring-[#33508f]/30"
              aria-label={isAr ? "إغلاق الدليل" : "Close guide"}
            >
              <span>{preview.skipTop}</span>
              <X className="h-4 w-4" />
            </button>
          </div>

          {/* Floating previews (wide screens only) */}
          <div aria-hidden className="pointer-events-none absolute inset-0">
            <div className={cn(floatCard, "right-[70px] top-[190px] w-[290px] rotate-2")}>
              <div className={tag}>{preview.planTag}</div>
              <b className="mt-1 block text-base">{preview.planTitle}</b>
              <div className="mt-3 grid gap-2">
                {preview.planSteps.map((label, i) => (
                  <div key={label} className="flex items-center gap-2.5 text-[13px]">
                    <i className={cn("grid h-[22px] w-[22px] flex-none place-items-center rounded-lg text-[11px] not-italic", i < 2 ? "bg-[#33508f] text-white" : "bg-[#e5ebf6] text-[#33508f]")}>
                      {i < 2 ? "✓" : i + 1}
                    </i>
                    {label}
                  </div>
                ))}
              </div>
            </div>
            <div className={cn(floatCard, "left-[70px] top-[170px] w-[290px] -rotate-2")}>
              <div className={tag}>{preview.mapTag}</div>
              <b className="mt-1 block text-base">{preview.mapTitle}</b>
              <div className="relative mt-2 h-[150px]">
                <svg viewBox="0 0 250 150" className="absolute inset-0 h-full w-full">
                  <g stroke="#c8cfdf" strokeWidth="1.2">
                    <line x1="125" y1="75" x2="40" y2="22" />
                    <line x1="125" y1="75" x2="210" y2="25" />
                    <line x1="125" y1="75" x2="45" y2="128" />
                    <line x1="125" y1="75" x2="205" y2="125" />
                  </g>
                </svg>
                <span className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 whitespace-nowrap rounded-xl bg-[#33508f] px-3.5 py-2 text-[13px] text-white">{preview.mapCenter}</span>
                {preview.mapNodes.map((n, i) => (
                  <span
                    key={n}
                    className={cn(
                      "absolute whitespace-nowrap rounded-xl border border-[#e6e0d4] bg-white px-2.5 py-1.5 text-xs",
                      ["left-0 top-2", "right-0 top-2.5", "left-1 bottom-1.5", "right-1.5 bottom-2"][i],
                    )}
                  >
                    {n}
                  </span>
                ))}
              </div>
            </div>
            <div className={cn(floatCard, "right-[120px] bottom-[70px] w-[260px] -rotate-[1.5deg] tebyan-tour-float--row items-center gap-3.5")}>
              <div className="font-serif text-[54px] leading-none text-[#33508f]">{isAr ? "٣" : "3"}</div>
              <div>
                <b className="block text-base">{preview.stepsTitle}</b>
                <span className="text-[13px] text-[#6a7184]">{preview.stepsSub}</span>
              </div>
            </div>
            <div className={cn(floatCard, "left-[96px] bottom-[64px] w-[290px] rotate-[1.5deg]")}>
              <div className={tag}>{preview.reviewTag}</div>
              <div className="mt-2.5 rounded-[14px] bg-[#f6f2ea] px-3 py-2.5 text-[13px] leading-7 text-[#4a5164]">{preview.reviewQuote}</div>
            </div>
          </div>

          <motion.div
            initial={{ y: 24, opacity: 0 }}
            animate={{ y: 0, opacity: 1 }}
            exit={{ y: 24, opacity: 0 }}
            transition={{ duration: 0.4, ease: "easeOut" }}
            className="tebyan-tour-card relative z-[5] w-full max-w-[640px] max-h-[calc(100%-4.5rem)] mt-16 md:mt-0 overflow-x-hidden overflow-y-auto overscroll-contain rounded-[32px] md:rounded-[38px] bg-white/[.88] backdrop-blur-[20px] shadow-[0_60px_120px_-50px_rgba(28,35,51,.5),inset_0_0_0_1px_rgba(255,255,255,.9)]"
          >
            <div className="tebyan-tour-body px-6 pt-8 pb-6 md:px-11 md:pt-10 md:pb-8 text-center">
              <img
                src="/icon.svg"
                alt={isAr ? "شعار تبيان" : "Tebyan logo"}
                className="tebyan-tour-logo mx-auto block h-[88px] w-[88px] md:h-[110px] md:w-[110px] rounded-[28px]"
              />
              <p className="tebyan-tour-hint mt-5 text-sm text-[#9a7a3a]">{current.hint}</p>

              <h2 className="tebyan-tour-title font-serif mt-1 font-bold leading-snug text-[#1c2333]">
                {current.title}
              </h2>
              <p className="tebyan-tour-text mx-auto mt-1 max-w-md text-[15px] md:text-base leading-8 text-[#6a7184]">
                {current.body}
              </p>

              {step === 0 && (
                <div aria-hidden className="tebyan-tour-ask mt-5 flex h-[60px] md:h-[68px] items-center rounded-[22px] border-[1.5px] border-[#e4ddd0] bg-white pe-2.5 ps-5 text-start text-[15px] md:text-[17px] shadow-[0_14px_30px_-20px_rgba(51,80,143,.5)]">
                  <span className="truncate text-[#a0a6b5]">{preview.ask}</span>
                  <b className="ms-auto grid h-11 w-11 md:h-[50px] md:w-[50px] flex-none place-items-center rounded-2xl bg-[#33508f] text-white">
                    <ArrowLeft className={cn("h-5 w-5", !isAr && "rotate-180")} />
                  </b>
                </div>
              )}

              <div className="tebyan-tour-footer mt-6 flex items-center justify-between gap-3">
                <button
                  onClick={closeTour}
                  className="rounded-2xl px-3 py-3 text-sm text-[#6a7184] transition hover:bg-[#f3eee6] hover:text-[#1c2333]"
                >
                  {isAr ? "تخطي" : "Skip"}
                </button>
                <div className="flex items-center">
                  <DnaStepper
                    size="xs"
                    journey
                    ariaLabel={isAr ? "خطوات الجولة" : "Tour steps"}
                    steps={steps.map((_, i) => ({
                      key: String(i),
                      label: String(i + 1),
                      state: i < step ? "done" : i === step ? "current" : "pending",
                    }))}
                  />
                </div>
                <button
                  onClick={() =>
                    step < steps.length - 1 ? setStep(step + 1) : closeTour()
                  }
                  className="inline-flex items-center justify-center gap-2 rounded-[14px] bg-[#1c2333] px-6 py-3 text-sm font-bold text-white shadow-[0_14px_30px_-12px_rgba(28,35,51,.45)] transition hover:bg-[#33508f] active:scale-[0.98]"
                >
                  {current.action}
                  <ArrowLeft className={cn("h-4 w-4", !isAr && "rotate-180")} />
                </button>
              </div>
            </div>
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>
  );
};
