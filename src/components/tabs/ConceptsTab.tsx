import React from 'react';
import { DemoStarters } from '../../components/ui/DemoStarters';
import { motion } from 'motion/react';
import { Sparkles, Bookmark, BookmarkCheck, Box, Hammer } from 'lucide-react';
import { useUser } from '../../contexts/UserContext';
import { cn } from '../../lib/utils';
import { TabHeader } from '../TabHeader';
import { TebyanLoader, TebyanButtonLoader } from '../ui/TebyanLoader';
import { ToolEmptyHint } from '../common/ToolEmptyHint';
import { ResultCard } from '../common/ResultCard';
import { getServiceName, getServiceNameBilingual } from '../../constants/serviceRegistry';
import { hapticSuccess } from '../../lib/nativeHaptics';

interface ConceptsTabProps {
  input: string;
  setInput: (val: string) => void;
  output: string;
  isLoading: boolean;
  handleSimplify: () => void;
  language: 'ar' | 'en';
}

export const ConceptsTab = React.memo(({ language, initialValue, onValueUsed, handleTabChange, autoRun = true }: { language: 'ar' | 'en', initialValue?: string, onValueUsed?: () => void, handleTabChange: any, autoRun?: boolean }) => {
  const { preferences, addToLibrary, removeFromLibrary } = useUser();
  const [input, setInput] = React.useState('');
  const [output, setOutput] = React.useState('');
  const [isLoading, setIsLoading] = React.useState(false);
  const [error, setError] = React.useState<string | null>(null);

  const [isBrutalMode, setIsBrutalMode] = React.useState(false);

  const handleSimplify = async (overrideInput?: string, brutalMode = false) => {
    const activeInput = overrideInput || input;
    if (!activeInput.trim() || isLoading) return;
    setIsLoading(true);
    setError(null);
    setIsBrutalMode(brutalMode);
    try {
      if (brutalMode) {
        const { universalOracle } = await import('../../services/gemini');
        const prompt = language === 'ar' 
          ? `أنت الآن "المحامي الشيطاني المتوحش". قاسي، مجرد من العواطف، ومنطقي لأبعد حد. مهمتك هي: 1. إيجاد الثغرات المنطقية. 2. تدمير الخطة وإظهار نقاط ضعفها. 3. لا تجامل أبداً. حلل هذه الفكرة وحطمها: ${activeInput}`
          : `You are now "The Brutal Devil's Advocate". Harsh, emotionless, and purely logical. Your mission: 1. Find logical loopholes. 2. Destroy this plan and show its weaknesses. 3. NEVER sugarcoat. Analyze and destroy this idea: ${activeInput}`;
        
        const content = await universalOracle(prompt, 'Brutal Advocate', language);
        setOutput(content);
      } else {
        const { simplifyConcept } = await import('../../services/gemini');
        const res = await simplifyConcept(activeInput, language);
        setOutput(res);
      }
    } catch (err: any) {
      setError("أعتذر، المحرك مزدحم حالياً بالأفكار.. جرّب مرة أخرى بعد قليل.");
    } finally {
      setIsLoading(false);
    }
  };

  // A prefill fills the field once; the person's own edits are never written over.
  const prefilled = React.useRef<string | undefined>(undefined);
  React.useEffect(() => {
    if (initialValue && !output && !isLoading) {
      if (!autoRun && prefilled.current === initialValue) return;
      prefilled.current = initialValue;
      setInput(initialValue);
      // Auto-run simplify (never for a prefill: the person presses the button)
      if (autoRun) handleSimplify(initialValue, false);
      if (onValueUsed) onValueUsed();
    }
  }, [initialValue, output, isLoading, onValueUsed, autoRun]);

  React.useEffect(() => {
    if (!isLoading && output) {
       setTimeout(() => {
           document.getElementById('concepts-results')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
       }, 100);
    }
  }, [isLoading, output]);

  return (
  <motion.div initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -20 }} className="space-y-8 px-2">
    <TabHeader 
      icon={Sparkles}
      title={getServiceNameBilingual('concepts')}
      description={{ 
          ar: 'تبسيط المفاهيم المعقدة واختزالها في أفكار واضحة وممنهجة يسهل فهمها ونقلها.', 
          en: 'Simplify complex concepts and condense them into clear, structured ideas that are easy to understand and share.' 
      }}
      language={language}
      onBack={() => handleTabChange('discover', '')}
      onClose={() => handleTabChange('discover', '', true)}
    />
    <div className={cn("tebyan-tab-surface rounded-[32px] p-8 border shadow-[0_2px_8px_rgba(0,0,0,0.04)] space-y-6 transition-all duration-700", isBrutalMode ? "bg-white border-lilac/30" : "bg-white border-zinc-200/80")}>
      <div className="flex flex-wrap md:flex-nowrap items-center gap-4 mb-4">
        <h2 className={cn("text-xl font-black", isBrutalMode ? "text-lilac" : "text-black")}>{language === 'ar' ? 'المدخلات' : 'Input'}</h2>
      </div>
<DemoStarters tab="concepts" language={language} onPick={setInput} className="mb-3" />
      <textarea 
        value={input} onChange={(e) => setInput(e.target.value)}
        className={cn("w-full p-6 h-40 rounded-[16px] border focus:ring-4 outline-none font-medium transition-all resize-none", isBrutalMode ? "bg-white border-lilac/30 text-navy placeholder:text-ink-mute focus:border-lilac/30 focus:ring-red-900/50" : "bg-zinc-50 border-zinc-200/80 text-black focus:border-black focus:ring-zinc-100 placeholder:text-ink-mute")}
        placeholder={language === 'ar' ? "أدخل المفهوم المعقد هنا..." : "Enter complex concept here..."}
      />
      
      <div className="flex flex-col md:flex-row gap-4">
        <button 
          onClick={() => handleSimplify()} 
          disabled={isLoading}
          className={cn(
            "flex-1 py-4 rounded-xl font-semibold text-lg shadow-[0_2px_8px_rgba(0,0,0,0.04)] transition-all flex items-center justify-center gap-3",
            isLoading ? "bg-zinc-200 text-ink-mute cursor-not-allowed" : "bg-lilac text-white hover:bg-lilac-deep cursor-pointer"
          )}
        >
          {isLoading ? (
            <>
              <TebyanButtonLoader className="text-current" />
              <span>{language === 'ar' ? 'جاري التبسيط...' : 'Simplifying...'}</span>
            </>
          ) : (
            <span>{language === 'ar' ? 'بسط المفهوم الآن' : 'Simplify Now'}</span>
          )}
        </button>
        <button 
          onClick={() => handleSimplify(undefined, true)} 
          disabled={isLoading}
          className={cn(
            "flex-1 py-4 rounded-xl font-black text-lg transition-all flex items-center justify-center gap-3",
            isLoading ? "bg-white text-ink-mute border border-navy/10 cursor-not-allowed" : "bg-white text-lilac border border-lilac/30 hover:bg-lilac-mist cursor-pointer"
          )}
        >
          {isLoading && isBrutalMode ? (
             <TebyanButtonLoader className="text-current" />
          ) : null}
          <Hammer className="w-5 h-5" aria-hidden="true" /><span>{language === 'ar' ? 'حطّم فكرتي' : 'Destroy My Idea'}</span>
        </button>
      </div>
      {error && <div role="alert" className="rounded-2xl border border-rose-200 bg-rose-50 px-4 py-3 text-rose-700 font-semibold">{error}</div>}
      <div className="relative min-h-[100px]">
        {!isLoading && !output && (
          <ToolEmptyHint icon={Sparkles} text={language === 'ar' ? 'اكتب مفهوماً أو فكرة، وسنشرحها لك بكلمات بسيطة.' : 'Type a concept or idea and we will explain it in simple words.'} />
        )}
        {isLoading ? (
          <motion.div 
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            className="w-full bg-lilac-mist/40 rounded-[16px] flex flex-col items-center justify-center space-y-6 py-20 border border-lilac-soft/25"
          >
            <TebyanLoader
              size={48}
              label={language === 'ar' ? 'جاري التبسيط' : 'Simplifying'}
              statusText={language === 'ar' ? 'جاري اختزال المفهوم وتبسيطه…' : 'Simplifying the concept…'}
            />
          </motion.div>
        ) : output && (
          <div id="concepts-results" className="space-y-4">
            <ResultCard text={output} label={isBrutalMode ? (language === 'ar' ? 'النقد الصريح' : 'Honest critique') : (language === 'ar' ? 'المفهوم مبسّطاً' : 'The concept, simplified')} />
            <button 
              onClick={() => {
                const isSaved = preferences.savedLibrary.some((s: any) => s.type === 'concept' && s.content === output);
                if (isSaved) {
                  const itemToRemove = preferences.savedLibrary.find((s: any) => s.type === 'concept' && s.content === output);
                  if (itemToRemove) removeFromLibrary(itemToRemove);
                } else {
                  hapticSuccess();
                  addToLibrary({
                    id: `concept-${Date.now()}`,
                    type: 'concept',
                    question: input,
                    content: output,
                    timestamp: new Date().toISOString()
                  }, 'concept');
                }
              }}
              className={cn(
                "w-full py-4 rounded-xl font-bold flex items-center justify-center gap-2 transition-all",
                preferences.savedLibrary.some((s: any) => s.type === 'concept' && s.content === output)
                  ? "bg-lilac text-white"
                  : "bg-zinc-100 text-ink-mute hover:bg-zinc-200"
              )}
            >
              {preferences.savedLibrary.some((s: any) => s.type === 'concept' && s.content === output) ? (
                <><BookmarkCheck className="w-5 h-5" /> {language === 'ar' ? 'محفوظ في المكتبة' : 'Saved to Library'}</>
              ) : (
                <><Bookmark className="w-5 h-5" /> {language === 'ar' ? 'حفظ في المكتبة' : 'Save to Library'}</>
              )}
            </button>
          </div>
        )}
      </div>
    </div>
  </motion.div>
)});
