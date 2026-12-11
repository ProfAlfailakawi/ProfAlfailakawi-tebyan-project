import React, { useState, useEffect, useRef } from 'react';
import { Search, AlertCircle, Library, ShieldAlert, ArrowRight, PlayCircle, Heart } from 'lucide-react';
import { cn } from '../../../lib/utils';
import { CATEGORIES, MAIN_CATEGORIES, QawlFaslQuestion } from './types';
import { qawlFaslService } from '../../../services/qawlFaslService';
import { GeminiKeyMissingError } from '../../../services/qawlFaslAiService';
import { useSmartSearch } from '../../../hooks/useSmartSearch';
import { findLocalQawlMatch } from '../../../lib/qawlSearch';
import { TebyanLoader } from '../../ui/TebyanLoader';
import { DnaIconTile, DnaCount } from '../../dna/DnaKit';
import type { DnaTone } from '../../dna/DnaKit';
import { Sparkles, Compass, HeartHandshake, GraduationCap, Smartphone, ShieldCheck, Rocket, UserRound, Wallet, BookOpenCheck, Clock3 } from 'lucide-react';

const QAWL_CATEGORY_TILES: Record<string, { icon: React.ComponentType<any>; tone: DnaTone }> = {
  'faith-religious-questions': { icon: Sparkles, tone: 'lilac' },
  behavior: { icon: Compass, tone: 'sky' },
  emotions: { icon: HeartHandshake, tone: 'coral' },
  education: { icon: GraduationCap, tone: 'indigo' },
  digital: { icon: Smartphone, tone: 'slate' },
  prevention: { icon: ShieldCheck, tone: 'mint' },
  future: { icon: Rocket, tone: 'amber' },
  personality: { icon: UserRound, tone: 'sand' },
  money: { icon: Wallet, tone: 'mint' },
};


const normalizeQawlSearchText = (value: string) => {
  let text = (value || '').trim().replace(/\s+/g, ' ');
  const prefixes = [
    'أريد فهماً واضحاً لهذا الموضوع:',
    'أريد فهمًا واضحًا لهذا الموضوع:',
    'اريد فهماً واضحاً لهذا الموضوع:',
    'اريد فهمًا واضحًا لهذا الموضوع:',
    'اشرح لي ببساطة:'
  ];
  let changed = true;
  while (changed) {
    changed = false;
    for (const prefix of prefixes) {
      if (text.toLowerCase().startsWith(prefix.toLowerCase())) {
        text = text.slice(prefix.length).trim();
        changed = true;
      }
    }
  }
  for (const prefix of prefixes) {
    const escaped = prefix.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    text = text.replace(new RegExp(`(?:${escaped}\\s*)+`, 'gi'), '').trim();
  }

  const parts = text
    .split(/(?<=[؟?!.])\s+|[:：]/)
    .map(part => part.trim())
    .filter(Boolean);
  if (parts.length > 1) {
    const unique: string[] = [];
    const seen = new Set<string>();
    for (const part of parts) {
      const key = part
        .replace(/[\u064B-\u065F]/g, '')
        .replace(/\s+/g, ' ')
        .trim()
        .toLowerCase();
      if (!seen.has(key)) {
        seen.add(key);
        unique.push(part);
      }
    }
    text = unique.join(' ');
  }

  const words = text.split(' ').filter(Boolean);
  if (words.length >= 4 && words.length % 2 === 0) {
    const half = words.length / 2;
    if (words.slice(0, half).join(' ') === words.slice(half).join(' ')) {
      text = words.slice(0, half).join(' ');
    }
  }
  return text.trim();
};

interface Props {
  onEmergency: () => void;
  onQuestion: (question: any) => void;
  onCategory: (id: string) => void;
  lastViewedId?: string | null;
  questions: QawlFaslQuestion[];
  initialValue?: string;
  onValueUsed?: () => void;
  /** Only an admin can save a generated answer to the library (firestore.rules). */
  canPublish?: boolean;
  /** Hand a question with no ready answer to the main «اسأل تبيان» flow. */
  onAskTebyan?: (query: string) => void;
}

export default function HomeView({ onEmergency, onQuestion, onCategory, lastViewedId, questions, initialValue, onValueUsed, canPublish = false, onAskTebyan }: Props) {
  const [searchQuery, setSearchQuery] = useState('');
  const [isFocused, setIsFocused] = useState(false);
  const inputRef = useRef<HTMLInputElement>(null);
  const { smartSuggestion, setSmartSuggestion, isSuggestionLoading } = useSmartSearch(searchQuery);

  const [trendingSearches, setTrendingSearches] = useState<any[]>([]);

  const lastViewedQuestion = lastViewedId ? questions.find(q => q.id === lastViewedId) : null;
  
  const today = new Date().toISOString().split('T')[0];
  const dailyQuestions = questions
    .filter(q => q.dailyPickDate === today || q.isDailyPick === true)
    .sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0))
    .slice(0, 10);

  // Ensure categories are correctly loaded
  const categoriesWithQuestions = React.useMemo(() => {
    const map = new Map();
    // Initialize with standard categories
    CATEGORIES.forEach(c => map.set(c.id, c));
    
    questions.forEach(q => {
      // Map mainCategory/category to standard category if possible
      const catTitle = q.mainCategory || q.category;
      const standardMatch = CATEGORIES.find(c => c.title === catTitle);
      
      const id = standardMatch?.id || q.categoryId || q.categorySlug || (q.category ? q.category.replace(/\s+/g, '-').toLowerCase() : null);
      
      if (id && !map.has(id)) {
        map.set(id, { id, title: q.category || id });
      } else if (id && map.has(id) && !map.get(id).title) {
        map.set(id, { id, title: q.category || id });
      }
    });

    // Remove duplicates based on title to be extra safe
    const uniqueByTitle = new Map();
    Array.from(map.values()).forEach((cat: any) => {
      if (!uniqueByTitle.has(cat.title)) {
        uniqueByTitle.set(cat.title, cat);
      }
    });

    return Array.from(uniqueByTitle.values());
  }, [questions]);

  // If no automatic daily items yet, fallback to deterministic random choice for variety
  const fallbackDaily = React.useMemo(() => {
    if (dailyQuestions.length > 0) return dailyQuestions;
    
    // Deterministic shuffle based on date
    const seed = (new Date().getFullYear() * 1000 + (new Date().getMonth() + 1) * 100 + new Date().getDate());
    const pseudoRandom = (s: number) => {
        const x = Math.sin(s) * 10000;
        return x - Math.floor(x);
    };
    
    return [...questions]
      .sort((a, b) => pseudoRandom(seed + a.id.length) - pseudoRandom(seed + b.id.length))
      .slice(0, 10);
  }, [questions, dailyQuestions, today]);

  const displayedDaily = dailyQuestions.length > 0 ? dailyQuestions : fallbackDaily;

  // «رائج الآن» lists raw visitor queries from search_trends: any visitor can add
  // search logs, and on a quiet day one parent's private question can top the
  // list shown to everyone. Show only terms that lead to an answer already in
  // the library (generic topics), which is also what a click on them promises.
  const visibleTrends = React.useMemo(
    () => trendingSearches.filter((t) => typeof t?.query === 'string' && findLocalQawlMatch(questions, t.query)),
    [trendingSearches, questions],
  );

  useEffect(() => {
    if (initialValue && initialValue.trim().length > 2) {
      const cleanInitialValue = normalizeQawlSearchText(initialValue);
      setSearchQuery(cleanInitialValue);
      handleSearchRecursive(cleanInitialValue);
      if (onValueUsed) onValueUsed();
    }
  }, [initialValue]);

  useEffect(() => {
    async function fetchTrends() {
      const trends = await qawlFaslService.getSearchTrends();
      // De-duplicate by query (case-insensitive)
      const uniqueTrends = Array.from(new Map(trends.map(t => [t.query.toLowerCase(), t])).values());
      setTrendingSearches(uniqueTrends);
    }
    fetchTrends();
  }, []);

  const [isSearching, setIsSearching] = useState(false);
  const [isGenerating, setIsGenerating] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // A search with no ready answer, for visitors who cannot publish one.
  const [missQuery, setMissQuery] = useState<string | null>(null);

  const handleSearchRecursive = async (query: string) => {
    if (query.trim().length > 2) {
      setIsSearching(true);
      setIsGenerating(false);
      setError(null);
      setMissQuery(null);
      const cleanQuery = normalizeQawlSearchText(query);
      try {
        if (cleanQuery !== searchQuery) setSearchQuery(cleanQuery);
        // The library on screen (built-in + published, or the demo library)
        // first, with Arabic-tolerant matching: «اين الله» finds «أين الله؟».
        const localMatch = findLocalQawlMatch(questions, cleanQuery);
        if (localMatch) {
          void qawlFaslService.logSearch(cleanQuery, true);
          onQuestion(localMatch);
          return;
        }
        const results = await qawlFaslService.searchQuestions(cleanQuery);
        void qawlFaslService.logSearch(cleanQuery, results.length > 0);
        
        if (results.length > 0) {
          onQuestion(results[0]);
        } else if (!canPublish) {
          // Generating here would spend a Gemini call whose answer the library
          // then refuses to save (writes are admin-only), and the visitor was
          // dropped into the emergency guide with no explanation. Say so
          // plainly and offer the next steps instead.
          setMissQuery(cleanQuery);
        } else {
          setIsSearching(false);
          setIsGenerating(true);
          try {
            const generatedQuestion = await qawlFaslService.handleMissingSearchPublishing(cleanQuery);
            if (generatedQuestion.status === 'published') {
              onQuestion(generatedQuestion);
            } else {
              setError('تم استلام مسألتك وسيتم مراجعتها من قبل مختصين قريباً نظراً لحساسية الموضوع. يمكنك تصفح قسم الطوارئ في هذه الأثناء.');
              onEmergency();
            }
          } catch(err: any) {
             if (err instanceof GeminiKeyMissingError || err?.name === "GeminiKeyMissingError") {
                 console.warn("AI generation skipped: GEMINI_API_KEY_NOT_CONFIGURED");
                 setError("تفرق الخبراء لمناقشة طارئة.. يرجى الضغط مرة أخرى ليجتمعوا ويصدروا إجابتهم.");
             } else {
                 console.log("Status: AI analysis logic deferred", err?.message || "");
                 const errMsg = typeof err === 'string' ? err : JSON.stringify(err);
                 if(err?.message?.includes("exceeded your current quota") || err?.code === 429 || errMsg.includes("429") || errMsg.includes("RESOURCE_EXHAUSTED")) {
                     setError("أعتذر، المحرك مزدحم حالياً بالأفكار.. جرّب مرة أخرى بعد قليل.");
                 } else {
                     setError("يبدو أن معالجة هذه الفكرة تتطلب وقتاً أطول.. جرب صياغة أبسط أو العودة لاحقاً.");
                 }
              }
             onEmergency();
          }
        }
      } catch (err) {
        console.error(err);
        if (canPublish) onEmergency();
        else setMissQuery(cleanQuery);
      } finally {
        setIsSearching(false);
        setIsGenerating(false);
      }
    }
  };

  const handleSearch = async (e: React.FormEvent) => {
    e.preventDefault();
    handleSearchRecursive(normalizeQawlSearchText(searchQuery));
  };

  return (
    <div className="font-sans pb-20 md:pb-24 overflow-x-clip">
      {/* Header */}
      <header className="pt-0 pb-4 md:pb-5 px-4 md:px-8 max-w-7xl mx-auto">
        <div className="tebyan-qf-hero flex flex-col md:flex-row md:items-end justify-between gap-4 pb-2 text-right">
          <div className="max-w-2xl">
            <h1 className="font-serif text-3xl md:text-5xl font-bold text-navy leading-[1.3]">
              جواب واضح <span className="text-lilac">لكل سؤال في تربية أبنائك</span>
            </h1>
          </div>
          <p className="hidden md:block text-base md:text-lg text-ink-soft font-medium leading-[1.8] max-w-sm">
            اكتب ما يشغلك، وسنقدّم لك جواباً هادئاً وخطوات بسيطة تبدأ بها اليوم.
          </p>
        </div>
      </header>

      <div className="px-4 md:px-8 max-w-7xl mx-auto space-y-6 md:space-y-10">
        
        {/* Search Experience */}
        <section id="search-section" className="relative scroll-mt-24">
          <div className="max-w-5xl mx-auto">
            <form onSubmit={handleSearch} className="group relative">
               <div className="relative flex flex-col sm:flex-row sm:items-center gap-2 shadow-xl rounded-[24px] md:rounded-[32px] bg-white border-2 border-lilac-soft/20 focus-within:border-lilac transition-all p-2 md:p-3">
                 <input 
                  ref={inputRef}
                  type="text"
                  value={searchQuery}
                  onChange={(e) => setSearchQuery(e.target.value)}
                  onFocus={() => setIsFocused(true)}
                  onBlur={() => setIsFocused(false)}
                  onKeyDown={(e) => {
                    if ((e.key === 'Tab' || e.key === 'Enter') && smartSuggestion) {
                      e.preventDefault();
                      setSearchQuery(smartSuggestion);
                      setSmartSuggestion('');
                    } else if (e.key === 'Enter') {
                      // allow submit
                    } else if ((e.key === 'ArrowRight' || e.key === 'ArrowLeft') && smartSuggestion) {
                      if (e.currentTarget.selectionStart === searchQuery.length) {
                        e.preventDefault();
                        setSearchQuery(smartSuggestion);
                        setSmartSuggestion('');
                      }
                    }
                  }}
                  placeholder="عن ماذا تود استشارتنا اليوم؟"
                  className="w-full bg-transparent py-4 px-12 md:py-6 md:px-8 text-base sm:text-xl md:text-2xl font-bold text-navy placeholder:text-ink-mute outline-none sm:pr-14 md:pr-24 relative z-10 tebyan-qf-search"
                 />
                 
                 {smartSuggestion && smartSuggestion.startsWith(searchQuery) && (
                   <div 
                     className="pointer-events-none absolute inset-0 hidden sm:flex items-center pr-14 md:pr-24 text-xl md:text-2xl font-bold z-0"
                     dir="rtl"
                   >
                     <span className="invisible whitespace-pre">{searchQuery}</span>
                     <span className="whitespace-pre text-lilac-soft/60">{smartSuggestion.slice(searchQuery.length)}</span>
                   </div>
                 )}

                 <Search className="absolute right-5 top-7 sm:top-1/2 sm:-translate-y-1/2 text-ink-mute w-5 h-5 md:w-8 md:h-8 group-focus-within:text-lilac transition-colors pointer-events-none z-10" />
                 
                 {searchQuery && (
                   <button
                     type="button"
                     onClick={() => {
                       setSearchQuery('');
                       setIsSearching(false);
                       setIsGenerating(false);
                       setError(null);
                       setMissQuery(null);
                     }}
                     className="absolute right-11 top-5 sm:top-1/2 sm:-translate-y-1/2 text-ink-mute hover:text-rose-600 w-8 h-8 flex items-center justify-center rounded-full hover:bg-rose-50 transition-colors z-10"
                   >
                     <title>إلغاء البحث</title>
                     <span className="sr-only">إلغاء البحث</span>
                     <svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg>
                   </button>
                 )}
                 
                 <button 
                  type="submit" 
                  disabled={isSearching || isGenerating} 
                  className="w-full sm:w-auto sm:absolute sm:left-3 sm:top-1/2 sm:-translate-y-1/2 bg-lilac hover:bg-lilac-deep text-white px-6 md:px-10 py-3 md:py-4 rounded-[18px] md:rounded-[24px] font-bold text-base md:text-lg transition-all disabled:opacity-50 z-10"
                 >
                   {isSearching ? 'جاري البحث...' : 'اكتشف'}
                 </button>
               </div>
               
               {/* Auto-suggest rewrite pill */}
               {smartSuggestion && !smartSuggestion.startsWith(searchQuery) && isFocused && (
                 <div className="absolute top-full mt-2 w-full px-2 z-20 flex justify-start">
                     <button
                       type="button"
                       onMouseDown={(e) => {
                         e.preventDefault();
                         setSearchQuery(smartSuggestion);
                         setSmartSuggestion('');
                       }}
                       className="flex items-center gap-2 bg-lilac text-white text-sm px-4 py-2 rounded-full shadow-lg transition-all border border-black/10"
                     >
                        <span className="opacity-80 flex-shrink-0">هل تقصد:</span> 
                        <span className="font-bold flex-1 text-right">{smartSuggestion}</span>
                        <kbd className="hidden md:inline-flex items-center justify-center gap-1 opacity-60 bg-white/20 px-1.5 py-0.5 rounded text-xs font-mono">Tab</kbd>
                     </button>
                 </div>
               )}
            </form>

            <div className="mt-4">
              
            </div>

            {isGenerating && (
              <div className="mt-8 flex justify-center">
                <div className="bg-lilac-mist/60 border border-lilac-soft/25 px-6 py-4 rounded-3xl flex items-center gap-4 shadow-sm">
                  <TebyanLoader size={32} appearDelay={0} label="جاري تحضير الجواب" />
                  <p className="text-lilac font-bold md:text-lg">نقرأ سؤالك ونرتّب لك الجواب المناسب...</p>
                </div>
              </div>
            )}

            {missQuery && !isSearching && !isGenerating && (
              <div className="mt-8 flex justify-center" role="status">
                <div className="w-full max-w-2xl bg-lilac-mist/60 border border-lilac-soft/25 px-5 md:px-7 py-5 rounded-3xl shadow-sm text-right space-y-3">
                  <p className="text-navy font-bold md:text-lg leading-relaxed">لا يوجد في المكتبة جواب جاهز لهذا السؤال بعد.</p>
                  <p className="text-ink-soft text-sm md:text-base leading-relaxed">جرّب كلمة أقصر أو تصفّح الأبواب أدناه. وإن كان الموقف عاجلاً فدليل الطوارئ يرشدك لأول خطوة.</p>
                  <div className="flex flex-wrap gap-2 pt-1">
                    {onAskTebyan && (
                      <button
                        type="button"
                        onClick={() => onAskTebyan(missQuery)}
                        className="bg-lilac hover:bg-lilac-deep text-white px-5 py-2.5 rounded-full font-bold text-sm md:text-base transition-colors"
                      >
                        اسأل تبيان عن سؤالك
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={onEmergency}
                      className="bg-white hover:bg-rose-50 text-rose-700 border border-rose-200 px-5 py-2.5 rounded-full font-bold text-sm md:text-base transition-colors"
                    >
                      دليل الطوارئ
                    </button>
                  </div>
                </div>
              </div>
            )}

            {error && (
              <div className="mt-8 flex justify-center">
                <div className="bg-rose-50 border border-rose-200 px-8 py-4 rounded-full flex items-center gap-4 shadow-sm text-rose-800 font-bold text-center">
                  {error}
                </div>
              </div>
            )}

            {visibleTrends.length > 0 && !isGenerating && (
              <div className="mt-6 md:mt-8 flex flex-wrap gap-2 md:gap-3 justify-center items-center">
                <span className="text-ink-soft text-sm font-bold pl-2 py-2">رائج الآن:</span>
                {visibleTrends.map((term, i) => (
                  <button 
                    key={i} 
                    onClick={() => {
                      setSearchQuery(term.query);
                      handleSearchRecursive(term.query);
                    }}
                    className="text-ink-soft hover:text-navy font-semibold text-sm underline underline-offset-4 decoration-lilac-soft/40 hover:decoration-lilac transition-all px-2 py-1 cursor-pointer"
                  >
                    {term.query}
                  </button>
                ))}
              </div>
            )}
          </div>
        </section>

        {/* Bento Grid Features */}
        <section className="grid grid-cols-1 lg:grid-cols-12 gap-4 md:gap-8 lg:min-h-[520px]">
          {/* Main Hero Card - Bento 1 */}
          <div className="lg:col-span-8 relative overflow-hidden bg-ivory rounded-[32px] md:rounded-[40px] p-8 md:p-12 lg:p-16 text-navy flex flex-col justify-end shadow-[0_24px_70px_rgba(24,34,49,0.10)] border border-[color:var(--tb-c-e7ded2)] group text-right">
            <div className="absolute top-0 right-0 p-6 md:p-12 transition-transform duration-700 group-hover:scale-105 opacity-70">
              <ShieldAlert className="w-16 h-16 md:w-32 md:h-32 text-[color:var(--tb-c-c68b6a)]" />
            </div>
            
            <div className="tebyan-qf-urgent-veil absolute inset-0 bg-[radial-gradient(circle_at_80%_20%,rgba(198,139,106,0.22),transparent_32%),linear-gradient(135deg,rgba(255,255,255,0.88),rgba(248,245,239,0.72))] pointer-events-none"></div>

            <div className="relative z-10 space-y-6 md:space-y-8">
              <div className="inline-flex bg-white/74 backdrop-blur-md px-4 py-2 rounded-full border border-[color:var(--tb-c-e2d6c8)] text-xs md:text-sm font-bold text-[color:var(--tb-c-9a6042)] shadow-sm">
                خدمة التدخل السريع
              </div>
              <h2 className="text-2xl md:text-4xl lg:text-5xl font-serif font-bold leading-[1.3]">
                تواجه موقفاً <br className="hidden md:block"/> 
                <span className="text-[color:var(--tb-c-9a6042)]">حرجاً وصعباً؟</span>
              </h2>
              <p className="text-ink-mute text-sm md:text-base lg:text-lg max-w-xl leading-[1.7] font-bold">
                حلول سريعة ومجرّبة للمواقف الضاغطة.
              </p>
              <button 
                onClick={onEmergency}
                className="bg-lilac text-white px-6 py-3.5 md:px-10 md:py-5 rounded-2xl md:rounded-full font-bold text-sm md:text-lg hover:bg-lilac-deep hover:scale-[1.02] active:scale-95 transition-all flex items-center justify-center md:justify-start gap-3 w-full md:w-max shadow-[0_14px_35px_rgba(24,34,49,0.18)] relative z-50 cursor-pointer pointer-events-auto"
              >
                <AlertCircle className="w-5 h-5 md:w-6 md:h-6" />
                دليل الطوارئ
              </button>
            </div>
          </div>

          <div className="lg:col-span-4 flex flex-col gap-6 lg:gap-8 h-full">
            {/* Daily Picks - Bento 2 */}
            <div className="bg-ivory rounded-[24px] md:rounded-[40px] p-5 md:p-8 flex flex-col flex-1 min-h-[300px] md:min-h-[360px] border border-transparent hover:border-lilac-soft/30 transition-all shadow-sm text-right overflow-hidden">
               <div className="flex items-center justify-between mb-4">
                  <div className="bg-white shadow-[0_2px_8px_rgba(0,0,0,0.04)] w-10 h-10 rounded-[14px] flex items-center justify-center text-lilac">
                    <Library className="w-5 h-5" />
                  </div>
                  <p className="text-lilac font-bold text-sm">مسائل اليوم (10 حالات)</p>
               </div>
               
               <div className="space-y-3 overflow-y-auto max-h-[260px] md:max-h-[300px] pr-1 flex-1 custom-scrollbar">
                  {displayedDaily.length > 0 ? displayedDaily.map((q, i) => (
                    <button 
                      key={q.id || i} 
                      data-qid={q.id}
                      onClick={() => onQuestion(q)}
                      className="w-full text-right p-3 rounded-xl hover:bg-white transition-all border border-transparent hover:border-lilac-soft/20 group flex gap-3 items-start"
                    >
                      <span className="text-lilac font-bold text-sm pt-1">{String(i + 1).padStart(2, '0')}</span>
                      <div className="flex-1 min-w-0">
                        <h3 className="text-[0.95rem] md:text-base leading-snug font-bold text-navy line-clamp-2 md:line-clamp-1 group-hover:text-lilac">{q.question || q.title}</h3>
                        <p className="text-xs text-ink-mute mt-0.5">{q.mainCategory || 'عام'}</p>
                      </div>
                      <ArrowRight className="w-3 h-3 text-lilac -scale-x-100 group-hover:text-lilac self-center" />
                    </button>
                  )) : (
                    <p className="text-ink-mute text-sm text-center py-10">جاري تحضير المسائل اليومية...</p>
                  )}
               </div>
               
               <div className="pt-4 border-t border-lilac-soft/20 mt-auto">
                 <p className="text-xs text-ink-mute font-medium">مختارات اليوم تساعدك على فهم أبنائك</p>
               </div>
            </div>

            {/* Last Viewed - Bento 3 */}
            <button
               data-qid={lastViewedQuestion?.id}
               onClick={() => lastViewedQuestion && onQuestion(lastViewedQuestion)}
               disabled={!lastViewedQuestion}
               className={cn(
                "rounded-[24px] md:rounded-[40px] p-6 md:p-8 flex flex-col justify-between transition-all group text-right flex-shrink-0",
                lastViewedQuestion ? "bg-white border border-lilac-soft/25 cursor-pointer hover:shadow-[0_8px_30px_rgba(0,0,0,0.04)]" : "bg-ivory border border-lilac-soft/15"
               )}
            >
              <div className="space-y-4">
                <div className="bg-rose-50 w-8 h-8 md:w-12 md:h-12 rounded-[14px] md:rounded-2xl flex items-center justify-center text-rose-500">
                  <PlayCircle className="w-5 h-5 md:w-6 md:h-6" />
                </div>
                <p className="text-ink-mute font-bold text-sm">آخر ما تصفحت</p>
                <h3 className="text-lg md:text-xl lg:text-2xl font-bold text-navy line-clamp-2 md:line-clamp-3 leading-snug">
                  {lastViewedQuestion?.question || lastViewedQuestion?.title || 'ابدأ استكشاف المكتبة'}
                </h3>
              </div>
              {lastViewedQuestion && (
                <div className="flex items-center gap-2 font-bold text-navy mt-6 text-sm md:text-base group-hover:gap-4 transition-all w-full">
                  استكمال القراءة <ArrowRight className="w-3.5 h-3.5 md:w-5 md:h-5 -scale-x-100 text-lilac group-hover:text-lilac transition-colors" />
                </div>
              )}
            </button>
          </div>
        </section>

        {/* Library Navigation */}
        <section className="space-y-8 md:space-y-12">
          <div className="flex flex-col md:flex-row md:items-center justify-between text-right gap-4">
            <h3 className="text-xl md:text-3xl font-serif text-navy font-bold">أقسام المكتبة</h3>
            <div className="h-px flex-1 bg-lilac-soft/25 mx-0 md:mx-8 w-full md:w-auto"></div>
          </div>
          
          <div className="tebyan-qf-categories grid grid-cols-3 sm:grid-cols-3 lg:grid-cols-3 gap-2.5 md:gap-5 lg:gap-6 relative z-10">
            {(() => {
              const countFor = (category: any) => questions.filter(q => 
                q.categoryId === category.id || 
                q.categorySlug === category.id ||
                q.category === category.title ||
                (q.category && q.category.replace(/\s+/g, '-').toLowerCase() === category.id)
              ).length;
              const maxCount = Math.max(1, ...categoriesWithQuestions.map((c: any) => countFor(c)));
              return categoriesWithQuestions.map((category: any) => {
              const count = countFor(category);
              
              if (count === 0 && !CATEGORIES.find(c => c.id === category.id)) return null;

              return (
                <button 
                  key={category.id}
                  onClick={() => onCategory(category.id)}
                  title="تصفح دراسات الحالات، القرارات الصعبة، والحلول الإستراتيجية."
                  className="dna-surface group text-right p-3 md:p-5 flex flex-col items-start gap-3 min-h-[118px] md:min-h-[160px] transition-transform hover:-translate-y-0.5 active:scale-[0.98] cursor-pointer z-50 pointer-events-auto"
                >
                  {(() => { const meta = QAWL_CATEGORY_TILES[category.id] || { icon: Library, tone: 'lilac' as const }; const Icon = meta.icon; return <DnaIconTile icon={<Icon />} tone={meta.tone} size="md" />; })()}
                  <h4 className="font-bold text-[0.82rem] sm:text-[0.95rem] md:text-lg text-navy leading-snug line-clamp-2">{category.title}</h4>
                  <span className="mt-auto">
                    <DnaCount value={count > 0 ? `${count} حالة مؤكدة` : "قيد الإعداد"} icon={count > 0 ? <BookOpenCheck className="w-3.5 h-3.5" /> : <Clock3 className="w-3.5 h-3.5" />} />
                  </span>
                  <span className="block h-1 w-full overflow-hidden rounded-full bg-[color:var(--tb-c-e9e2f1)]" aria-hidden="true">
                    <span className="block h-full rounded-full" style={{ width: `${Math.round((count / maxCount) * 100)}%`, backgroundColor: '#8E7AAE' }} />
                  </span>
                </button>
              );
              });
            })()}
          </div>
        </section>

        {/* Global Footer / Disclaimer */}
        <footer className="pt-16 md:pt-24 border-t border-lilac-soft/25 text-center space-y-6">
          <p className="text-ink-mute text-sm font-medium max-w-xl mx-auto leading-relaxed px-4">
            تبيان رفيقك في تربية الأبناء. نؤمن أن الحل الجيد يبدأ بفهم الموقف بهدوء ثم التصرف بحكمة.
            <br/>
            <span className="text-xs mt-4 block">إخلاء مسؤولية: الإرشادات عامة ولا تغني عن نصيحة المختصين في الحالات الطبية أو النفسية الخاصة.</span>
          </p>
        </footer>

      </div>
    </div>
  );
}
