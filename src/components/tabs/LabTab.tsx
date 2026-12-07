import React from 'react';
import { motion, useReducedMotion } from 'motion/react';
import { Zap, RefreshCw, Box, Camera, Mic, Play, Volume2, Sparkles, LayoutGrid, ChevronDown, Loader2, Radio, Download, Pause, Lightbulb, Target, Rocket, Users, Timer, Wrench, Snowflake, Handshake } from 'lucide-react';
import ReactMarkdown from 'react-markdown';
import { cn } from '../../lib/utils';
import { TabHeader } from '../TabHeader';
import { DnaStepper } from '../dna/DnaKit';
import { KnowledgeMemoryService } from '../../services/knowledgeMemoryService';
import { proxyGenerateContent, proxyGenerateAudio } from '../../lib/aiProxy';
import { getServiceName, getServiceNameBilingual } from '../../constants/serviceRegistry';

declare global {
  namespace JSX {
    interface IntrinsicElements {
      'model-viewer': any;
    }
  }
}

const labTools = [
  { id: 'collider', ar: 'مُصادم الأفكار', en: 'Cognitive Collider', tooltip: { ar: 'دمج وتصادم الأفكار المتناقضة لتوليد أفكار جديدة', en: 'Collide contradicting ideas to generate new ones' } },
  { id: 'collision', ar: 'مرايا العقول', en: 'Perspectives Collision', tooltip: { ar: 'مجلس افتراضي يناقش فكرتك من زوايا متضاربة ومتكاملة', en: 'Virtual council discussing your idea from conflicting angles' } },
  { id: 'podcast', ar: 'بودكاست واقعي', en: 'Realistic Podcast', tooltip: { ar: 'يحوله إلى حوار طبيعي جداً بين شخص أو أكثر، لا قراءة نصية', en: 'Turns it into a natural multi-voice conversation, not a read-aloud text' } },
  { id: 'symbols', ar: 'توليد الرموز', en: 'Symbol Factory', tooltip: { ar: 'تحويل المفاهيم المجردة إلى رموز بصرية تعبيرية عميقة', en: 'Transform abstract concepts into profound visual symbols' } },
  { id: 'sound', ar: 'صوت الأفكار', en: 'Idea Echo', tooltip: { ar: 'تحويل ترددات ورنين الأفكار إلى تمثيلات بصرية موجية', en: 'Transform idea frequencies and resonance into visual waveforms' } },
  { id: 'design', ar: 'تصميم استراتيجي', en: 'Strategic Design', tooltip: { ar: 'تصميم مسارات وخطط شاملة وممنهجة', en: 'Design systematic strategic paths' } },
  { id: 'scout', ar: 'كشاف الأدوات', en: 'Tool Scout', tooltip: { ar: 'البحث عن أفضل الأدوات التقنية المناسبة لاحتياجاتك', en: 'Find best tech tools for your needs' } },
  { id: 'personas', ar: 'تحليل الشخصيات', en: 'Persona Analysis', tooltip: { ar: 'تحليل شخصيات الأفراد والدوافع النفسية', en: 'Analyze personas and psychological motives' } },
  { id: 'udl', ar: 'تدقيق الشمولية', en: 'Inclusivity Audit', tooltip: { ar: 'فحص التوافق مع مبادئ التصميم الشامل', en: 'Audit compliance with universal design principles' } },
  { id: 'mindmap', ar: 'خريطة ذهنية', en: 'Mind Map', tooltip: { ar: 'توليد خرائط ذهنية بصرية للمفاهيم المعقدة', en: 'Generate visual mind maps for complex concepts' } },
  { id: 'family', ar: 'التبسيط الشامل', en: 'Universal Explain', tooltip: { ar: 'تبسيط المعلومات المعقدة لشرحها لأي شخص', en: 'Simplify complex info for anyone' } },
  { id: 'career', ar: 'خريطة المهن', en: 'Career Map', tooltip: { ar: 'رسم مسارات مهنية مستقبلية مبنية على المهارات', en: 'Map future careers based on skills' } },
  { id: 'workshop', ar: 'مصنع الورش', en: 'Workshop Factory', tooltip: { ar: 'تصميم ورش عمل ولقاءات تفاعلية متكاملة', en: 'Design complete interactive workshops' } }
];

export const LabTab = React.memo(({ language, initialValue, onValueUsed, handleTabChange }: { language: 'ar' | 'en', initialValue?: string, onValueUsed?: () => void, handleTabChange: any }) => {
  const [activeLabTool, setActiveLabTool] = React.useState('podcast');
  const [activeLabPurpose, setActiveLabPurpose] = React.useState('understand');
  const [showLabPurposePicker, setShowLabPurposePicker] = React.useState(false);
  const [labInput, setLabInput] = React.useState('');
  const [labInput2, setLabInput2] = React.useState(''); // For Collider
  const [labColliderResult, setLabColliderResult] = React.useState<string | null>(null);
  const [labDesign, setLabDesign] = React.useState<any>(null);
  const [labScout, setLabScout] = React.useState<any[]>([]);

  React.useEffect(() => {
    if (initialValue) {
      if (labTools.some(t => t.id === initialValue)) {
        setActiveLabTool(initialValue);
        resetAllLabResults();
      } else {
        setLabInput(initialValue);
      }
      if (onValueUsed) onValueUsed();
    }
  }, [initialValue, onValueUsed]);
  const [labPersonas, setLabPersonas] = React.useState<any[]>([]);
  const [labPodcast, setLabPodcast] = React.useState<any>(null);
  const [labPodcastAudioUrl, setLabPodcastAudioUrl] = React.useState<string | null>(null);
  const [labPodcastAudioMessage, setLabPodcastAudioMessage] = React.useState<string | null>(null);
  const [labPodcastSpeechText, setLabPodcastSpeechText] = React.useState<string>('');
  const [isLabPodcastPlaying, setIsLabPodcastPlaying] = React.useState(false);
  // Decorative loops play a few cycles then rest; none for reduced motion (MotionConfig only covers transforms).
  const reduceMotion = useReducedMotion();
  const loops = (n: number) => (reduceMotion ? 0 : n);
  const labPodcastAudioRef = React.useRef<HTMLAudioElement | null>(null);
  const [isLabBrowserSpeaking, setIsLabBrowserSpeaking] = React.useState(false);
  const [labUdl, setLabUdl] = React.useState<any[]>([]);
  const [labMindMap, setLabMindMap] = React.useState<any>(null);
  const [labFamilyExplanation, setLabFamilyExplanation] = React.useState('');
  const [labCareer, setLabCareer] = React.useState<any[]>([]);
  const [labWorkshop, setLabWorkshop] = React.useState<any>(null);
  const [labSymbol, setLabSymbol] = React.useState<any>(null);
  const [labSound, setLabSound] = React.useState<any>(null);
  const [labCollision, setLabCollision] = React.useState<any>(null);
  const [isLoading, setIsLoading] = React.useState(false);
  const [error, setError] = React.useState<string | null>(null);

  const labPurposes = React.useMemo(() => ([
    { id: 'understand', title: { ar: 'أريد فهمها ببساطة', en: 'Understand it simply' }, hint: { ar: 'تبسيط وخريطة ذهنية وزوايا متعددة', en: 'Simplify, map, and see angles' }, toolIds: ['podcast', 'family', 'mindmap', 'collision'] },
    { id: 'create', title: { ar: 'أريد فكرة جديدة', en: 'Create a new idea' }, hint: { ar: 'تصادم أفكار ورموز وصوت للفكرة', en: 'Collide ideas, symbols, and resonance' }, toolIds: ['collider', 'symbols', 'sound'] },
    { id: 'build', title: { ar: 'أريد تحويلها لمشروع', en: 'Turn it into a project' }, hint: { ar: 'تصميم ومسارات مهنية وورش', en: 'Design, careers, and workshops' }, toolIds: ['design', 'career', 'workshop'] },
    { id: 'audit', title: { ar: 'أريد فحصها بجدية', en: 'Audit it seriously' }, hint: { ar: 'شخصيات وشمولية وأدوات مناسبة', en: 'Personas, inclusivity, and tools' }, toolIds: ['personas', 'udl', 'scout'] }
  ]), [language]);

  const activeLabPurposeMeta = React.useMemo(() => activeLabPurpose === 'all'
    ? { id: 'all', title: { ar: 'المختبر الكامل', en: 'Full lab' }, hint: { ar: 'كل أدوات المختبر كما هي', en: 'All lab tools unchanged' }, toolIds: labTools.map(t => t.id) }
    : (labPurposes.find(p => p.id === activeLabPurpose) || labPurposes[0]), [activeLabPurpose, labPurposes]);

  const visibleLabTools = React.useMemo(() => {
    const selected = activeLabPurposeMeta;
    return labTools.filter(tool => selected.toolIds.includes(tool.id));
  }, [activeLabPurposeMeta]);

  const playIdeaSound = React.useCallback((freq: number, amp: number, type: string) => {
    try {
      const AudioCtxClass = window.AudioContext || (window as any).webkitAudioContext;
      if (!AudioCtxClass) return;
      
      const audioCtx = new AudioCtxClass();
      const oscillator = audioCtx.createOscillator();
      const gainNode = audioCtx.createGain();

      // Normalize wave type
      const validTypes: OscillatorType[] = ['sine', 'square', 'sawtooth', 'triangle'];
      const normalizedType = type.toLowerCase() as OscillatorType;
      oscillator.type = validTypes.includes(normalizedType) ? normalizedType : 'sine';
      
      oscillator.frequency.setValueAtTime(freq, audioCtx.currentTime);

      // Enveloping (Fade in/out to avoid popping)
      const volume = (amp / 100) * 0.2; // Keep it safe for ears
      gainNode.gain.setValueAtTime(0, audioCtx.currentTime);
      gainNode.gain.linearRampToValueAtTime(volume, audioCtx.currentTime + 0.1);
      gainNode.gain.exponentialRampToValueAtTime(0.0001, audioCtx.currentTime + 2);

      oscillator.connect(gainNode);
      gainNode.connect(audioCtx.destination);

      oscillator.start();
      oscillator.stop(audioCtx.currentTime + 2);
    } catch (e) {
      console.error("Audio Synthesis error:", e);
    }
  }, []);

  React.useEffect(() => {
    if (labSound && !isLoading) {
      // Auto-play on first load
      const timer = setTimeout(() => {
        playIdeaSound(labSound.frequency, labSound.amplitude, labSound.waveType);
      }, 500);
      return () => clearTimeout(timer);
    }
  }, [labSound, isLoading, playIdeaSound]);

  const [permissionStatus, setPermissionStatus] = React.useState<'idle' | 'prompting' | 'granted' | 'denied'>('idle');

  const requestPermissions = async () => {
    setPermissionStatus('prompting');
    try {
      // Request camera and microphone
      const stream = await navigator.mediaDevices.getUserMedia({ video: true, audio: true });
      // Stop the stream immediately
      stream.getTracks().forEach(track => track.stop());
      setPermissionStatus('granted');
    } catch (err) {
      console.error("Permission denied:", err);
      setPermissionStatus('denied');
    }
  };

  React.useEffect(() => {
    // Only collider check if needed
  }, [activeLabTool]);

  const resetAllLabResults = () => {
    setLabColliderResult(null);
    setLabDesign(null); 
    setLabScout([]); 
    setLabPersonas([]); 
    setLabPodcast(null); 
    if (labPodcastAudioUrl) URL.revokeObjectURL(labPodcastAudioUrl);
    setLabPodcastAudioUrl(null);
    setLabPodcastAudioMessage(null);
    setLabPodcastSpeechText('');
    setIsLabPodcastPlaying(false);
    setIsLabBrowserSpeaking(false); 
    setLabUdl([]); 
    setLabMindMap(null); 
    setLabFamilyExplanation(''); 
    setLabCareer([]); 
    setLabWorkshop(null);
    setLabSymbol(null);
    setLabSound(null);
    setLabCollision(null);
  };


  const buildLabFallbackPodcast = (topic: string) => ({
    title: language === 'ar' ? `بودكاست واقعي: ${topic.slice(0, 48)}` : `Realistic Podcast: ${topic.slice(0, 48)}`,
    guests: language === 'ar' ? ['المحاور', 'ضيف متخصص'] : ['Host', 'Specialist Guest'],
    dialogue: language === 'ar'
      ? [
          { speaker: 'المحاور', text: `خلينا نبدأ من الفكرة نفسها: ${topic}` },
          { speaker: 'ضيف متخصص', text: 'الفكرة تحتاج تفكيك هادئ، ثم تحويلها إلى خطوات صغيرة قابلة للفهم.' },
          { speaker: 'المحاور', text: 'يعني لا نكتفي بالانبهار، نريد معنى عملياً واضحاً.' },
          { speaker: 'ضيف متخصص', text: 'بالضبط، القيمة تظهر حين تتحول الفكرة إلى قرار أو سلوك أو تجربة نافعة.' }
        ]
      : [
          { speaker: 'Host', text: `Let us start with the core idea: ${topic}` },
          { speaker: 'Specialist Guest', text: 'It needs calm unpacking, then small understandable steps.' },
          { speaker: 'Host', text: 'So we are not chasing surprise; we want practical meaning.' },
          { speaker: 'Specialist Guest', text: 'Exactly. The value appears when the idea becomes a useful action.' }
        ],
    conclusion: language === 'ar' ? 'الفكرة الجيدة لا تنتهي في الأذن؛ تبدأ حين تغيّر طريقة النظر.' : 'A good idea does not end in the ear; it begins when it changes how we see.'
  });

  const podcastToSpeechText = (podcast: any) => {
    const dialogue = Array.isArray(podcast?.dialogue) ? podcast.dialogue : [];
    const firstSpeaker = dialogue.find((line: any) => line?.speaker)?.speaker;
    const lines = dialogue
      .map((line: any, index: number) => {
        const role = line?.speaker === firstSpeaker || index === 0 ? 'Host' : 'Guest';
        return `${role}: ${line?.text || ''}`;
      })
      .filter((line: string) => line.replace(/^(Host|Guest):\s*/, '').trim())
      .join('\n');
    const closing = podcast?.conclusion ? `\nGuest: ${podcast.conclusion}` : '';
    return `${lines}${closing}`.trim();
  };

  const toggleLabPodcastPlayback = async () => {
    const player = labPodcastAudioRef.current;
    if (!player || !labPodcastAudioUrl) return;
    if (isLabPodcastPlaying) {
      player.pause();
      setIsLabPodcastPlaying(false);
      return;
    }
    try {
      await player.play();
      setIsLabPodcastPlaying(true);
    } catch (_) {
      setIsLabPodcastPlaying(false);
    }
  };

  const makeBlobAudioUrl = (audio: any) => {
    if (!audio?.audioData) return null;
    try {
      const binary = atob(audio.audioData);
      const bytes = new Uint8Array(binary.length);
      for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
      return URL.createObjectURL(new Blob([bytes], { type: audio.mimeType || 'audio/wav' }));
    } catch (error) {
      console.error('Invalid lab audio payload:', error);
      return null;
    }
  };

  const playLabPodcastInBrowser = () => false;

  const stopLabBrowserSpeech = () => {
    setIsLabBrowserSpeaking(false);
  };

  const handleRunLabTool = async () => {
    if (!labInput.trim()) return;
    setIsLoading(true);
    setError(null);
    try {
      const { 
        generateInstructionalDesign, scoutTools, generatePersonas, auditUDL,
        generateMindMap, explainSimply, careerCompass, generateWorkshop, universalOracle,
        generateSymbol, generateIdeaSound, generatePerspectivesCollision, generateResurrectionPodcast
      } = await import('../../services/gemini');
      resetAllLabResults();
      
      const contextQuery = activeLabTool === 'collider' ? `${labInput} VS ${labInput2}` : labInput;

      switch (activeLabTool) {
        case 'collider': 
           if (!labInput2.trim()) { throw new Error("يجب توفير الفكرة الثانية للتصادم!"); }
           const colliderPrompt = `أنت في وضع "مُصادم الأفكار". لقد رمى المستخدم هذين المفهومين المتناقضين في الثقب الأسود:
                المفهوم الأول: "${labInput}"
                المفهوم الثاني: "${labInput2}"
                مهمتك: دمج هذين المفهومين بطريقة مسرحية وفلسفية وتوليد وليدة فكرية جديدة تماماً ومدهشة. اخلق بعداً ثالثاً لم يُفكر به من قبل.`;
           const colliderRes = await KnowledgeMemoryService.processUnderstanding(
               contextQuery,
               colliderPrompt,
               { temperature: 0.9 },
               async (q, p) => await universalOracle(p, 'Cognitive Collider', language) || ''
           );
           setLabColliderResult(colliderRes.text);
           break;
        case 'design': setLabDesign(await generateInstructionalDesign(labInput, "General")); break;
        case 'scout': setLabScout(await scoutTools(labInput)); break;
        case 'personas': setLabPersonas(await generatePersonas(labInput)); break;
        case 'udl': setLabUdl(await auditUDL(labInput)); break;
        case 'mindmap': setLabMindMap(await generateMindMap(labInput)); break;
        case 'family': setLabFamilyExplanation(await explainSimply(labInput, 'شخص غير خبير', language) || ''); break;
        case 'career': setLabCareer(await careerCompass(labInput, language)); break;
        case 'workshop': setLabWorkshop(await generateWorkshop(labInput, language)); break;
        case 'symbols':
          const symbolRes = await KnowledgeMemoryService.processUnderstanding(
              labInput,
              "توليد رمز بصري فلسفي",
              { temperature: 0.8 },
              async () => {
                  const res = await generateSymbol(labInput, language);
                  return JSON.stringify(res);
              }
          );
          try {
              setLabSymbol(JSON.parse(symbolRes.text));
          } catch(e) {
              setLabSymbol(symbolRes.text);
          }
          break;
        case 'sound':
          setLabSound(await generateIdeaSound(labInput, language));
          break;
        case 'collision':
          setLabCollision(await generatePerspectivesCollision(labInput, language));
          break;
        case 'podcast': {
          setLabPodcastAudioMessage(null);
          if (labPodcastAudioUrl) URL.revokeObjectURL(labPodcastAudioUrl);
          stopLabBrowserSpeech();
          setLabPodcastAudioUrl(null);
          setLabPodcastSpeechText('');
          let podcastResult: any;
          try {
            podcastResult = await generateResurrectionPodcast(labInput, language);
          } catch (podcastError) {
            console.error('Lab podcast script error:', podcastError);
            podcastResult = buildLabFallbackPodcast(labInput);
            setLabPodcastAudioMessage(null);
          }
          setLabPodcast(podcastResult);
          try {
            const finalSpeechText = podcastToSpeechText(podcastResult);
            setLabPodcastSpeechText(finalSpeechText);
            const audio = await proxyGenerateAudio({ text: finalSpeechText, style: 'podcast' });
            const audioUrl = makeBlobAudioUrl(audio);
            if (audioUrl) {
              setLabPodcastAudioUrl(audioUrl);
              setLabPodcastAudioMessage(null);
            } else {
              setLabPodcastAudioMessage('__retry__');
            }
          } catch (audioError: any) {
            console.error('Lab podcast audio error:', audioError);
            setLabPodcastAudioMessage('__retry__');
          }
          break;
        }
      }
    } catch (err: any) {
      setError("أعتذر، المحرك مزدحم حالياً بالأفكار.. جرّب مرة أخرى بعد قليل.");
    } finally {
      setIsLoading(false);
    }
  };

  React.useEffect(() => {
    if (!isLoading && (labSymbol || labColliderResult || labWorkshop || labDesign || labScout.length > 0 || labPersonas.length > 0 || labUdl.length > 0 || labMindMap || labFamilyExplanation || labCareer.length > 0 || labSound || labPodcast)) {
       setTimeout(() => {
           document.getElementById('lab-results')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
       }, 100);
    }
  }, [isLoading, labSymbol, labColliderResult, labWorkshop, labDesign, labScout, labPersonas, labUdl, labMindMap, labFamilyExplanation, labCareer, labSound, labPodcast]);

  return (
    <motion.div initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -20 }} className="space-y-8 px-2">
       <TabHeader 
         icon={Zap}
         title={getServiceNameBilingual('creativelab')}
         description={{ 
             ar: 'استخدم أدوات المختبر المتنوعة لابتكار حلول وتصاميم استراتيجية متقدمة مبنية على أسس علمية.', 
             en: 'Use various lab tools to innovate advanced strategic solutions and designs based on scientific principles.' 
         }}
         language={language}
         onBack={() => handleTabChange('discover', '')}
         onClose={() => handleTabChange('discover', '', true)}
       />
       <div className="bg-white rounded-[32px] p-8 shadow-[0_2px_8px_rgba(0,0,0,0.04)] border border-[color:var(--tb-sky)]/15 space-y-10">
         <div className="space-y-5">
           <div className="flex items-center justify-between gap-4 flex-wrap">
             <div>
               <h2 className="text-xl font-black flex items-center gap-2 text-navy">
                 <Sparkles className="w-5 h-5" />
                 {language === 'ar' ? 'ماذا تريد من المختبر؟' : 'What do you need from the lab?'}
               </h2>
               <p className="hidden md:block text-sm text-ink-mute font-bold mt-2">
                 {language === 'ar' ? 'اختر مقصدك أولاً؛ الأدوات كلها موجودة، لكن تبيان يقرّب لك الأنسب.' : 'Choose your intent first; all tools remain available, Tibyan simply brings the best fit closer.'}
               </p>
             </div>
             <button
               type="button"
               onClick={() => { setActiveLabPurpose('all'); setShowLabPurposePicker(false); }}
               className="px-5 py-3 rounded-full bg-[#8E7AAE] text-white font-black text-xs flex items-center gap-2 hover:bg-lilac active:scale-95 transition-all"
             >
               <LayoutGrid className="w-4 h-4" />
               {language === 'ar' ? 'المختبر الكامل' : 'Full lab'}
             </button>
           </div>

           <div className="space-y-3">
             <button
               type="button"
               onClick={() => setShowLabPurposePicker(v => !v)}
               className="w-full flex items-center justify-between gap-3 rounded-[20px] border border-[color:var(--tb-sky)]/18 bg-white/88 px-4 py-3 text-right shadow-sm active:scale-[0.99] transition-all"
             >
               <div>
                 <div className="font-black text-sm md:text-base text-navy">{language === 'ar' ? activeLabPurposeMeta.title.ar : activeLabPurposeMeta.title.en}</div>
                 <div className="text-xs md:text-xs font-bold text-ink-mute mt-0.5">{language === 'ar' ? activeLabPurposeMeta.hint.ar : activeLabPurposeMeta.hint.en}</div>
               </div>
               <ChevronDown className={cn("w-5 h-5 text-lilac transition-transform", showLabPurposePicker && "rotate-180")} />
             </button>
             {showLabPurposePicker && (
               <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
                 {labPurposes.filter(purpose => purpose.id !== 'all').map(purpose => (
                   <button
                     key={purpose.id}
                     type="button"
                     onClick={() => { setActiveLabPurpose(purpose.id); setShowLabPurposePicker(false); }}
                     className={cn(
                       "text-right p-4 rounded-[22px] border transition-all active:scale-[0.98]",
                       activeLabPurpose === purpose.id ? "bg-[#8E7AAE] text-white border-[color:var(--tb-lilac-soft)] shadow-lg" : "bg-[#F7F5F2] text-[color:var(--tb-c-3d4a5a)] border-[color:var(--tb-sky)]/15 hover:bg-white hover:border-zinc-300"
                     )}
                   >
                     <div className="font-black text-sm mb-1">{language === 'ar' ? purpose.title.ar : purpose.title.en}</div>
                     <div className={cn("text-xs leading-relaxed font-bold", activeLabPurpose === purpose.id ? "text-white/70" : "text-ink-mute")}>{language === 'ar' ? purpose.hint.ar : purpose.hint.en}</div>
                   </button>
                 ))}
               </div>
             )}
           </div>

           <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 md:flex md:flex-wrap pb-4">
             {visibleLabTools.map(tool => (
               <button 
                 key={tool.id} 
                 onClick={() => {
                   setActiveLabTool(tool.id);
                   resetAllLabResults();
                 }} 
                 title={language === 'ar' ? tool.tooltip.ar : tool.tooltip.en}
                 aria-pressed={activeLabTool === tool.id}
                 className={cn(
                   "w-full md:w-auto px-5 md:px-6 py-3 rounded-[22px] md:rounded-full border text-sm font-bold transition-all break-words text-wrap md:whitespace-nowrap cursor-pointer text-start md:text-center", 
                   activeLabTool === tool.id ? "bg-[#8E7AAE] text-white border-[color:var(--tb-lilac-soft)] shadow-[0_8px_30px_rgb(0,0,0,0.04)]" : "bg-white text-ink-mute border-[color:var(--tb-sky)]/15 hover:border-zinc-300"
                 )}
               >
                 <span>{language === 'ar' ? tool.ar : tool.en}</span>
                 <span className={cn("block text-xs mt-1 font-medium", activeLabTool === tool.id ? "text-white/60" : "text-ink-mute")}>{language === 'ar' ? tool.tooltip.ar : tool.tooltip.en}</span>
               </button>
             ))}
           </div>
         </div>
         
         <div className="flex flex-col md:flex-row gap-4">
            {activeLabTool === 'collider' ? (
                <div className="flex-1 flex flex-col md:flex-row gap-4">
                    <input 
                      value={labInput} 
                      onChange={(e) => setLabInput(e.target.value)} 
                      className="flex-1 p-6 border-2 border-[color:var(--tb-sky)]/25 bg-white rounded-[16px] text-xl font-bold focus:border-lilac-soft outline-none transition-all placeholder:text-zinc-300" 
                      placeholder={language === 'ar' ? "الفكرة الأولى (مثال: العدمية)..." : "Concept A..."} 
                    />
                    <div className="flex items-center justify-center -mx-2 z-10 hidden md:flex">
                        <div className="w-10 h-10 bg-[#8E7AAE] text-white rounded-full flex items-center justify-center font-black shadow-lg">VS</div>
                    </div>
                    <input 
                      value={labInput2} 
                      onChange={(e) => setLabInput2(e.target.value)} 
                      className="flex-1 p-6 border-2 border-[color:var(--tb-sky)]/25 bg-white rounded-[16px] text-xl font-bold focus:border-rose-200 outline-none transition-all placeholder:text-zinc-300" 
                      placeholder={language === 'ar' ? "الفكرة الثانية (مثال: الأمل)..." : "Concept B..."} 
                    />
                </div>
            ) : activeLabTool === 'artest' ? null : (
                <input 
                  value={labInput} 
                  onChange={(e) => setLabInput(e.target.value)} 
                  className="flex-1 p-6 border-2 border-[color:var(--tb-sky)]/25 bg-white rounded-[16px] text-xl font-bold focus:border-[color:var(--tb-sky)]/40 outline-none transition-all" 
                  placeholder={language === 'ar' ? "أدخل الموضوع أو التحدي..." : "Enter topic or challenge..."} 
                />
            )}
            
            {true && (
              <button 
                onClick={handleRunLabTool} 
                disabled={isLoading || (activeLabTool === 'collider' && (!labInput || !labInput2))}
                className={cn(
                  "tebyan-run-action md:px-12 py-4 rounded-[16px] font-bold shadow-[0_2px_8px_rgba(0,0,0,0.04)] transition-all flex items-center justify-center gap-3",
                  (isLoading || (activeLabTool === 'collider' && (!labInput || !labInput2))) ? "bg-zinc-400 cursor-not-allowed" : activeLabTool === 'collider' ? "bg-gradient-to-r from-lilac to-rose-600 text-white hover:opacity-90 cursor-pointer" : "bg-[#8E7AAE] text-white hover:bg-zinc-900 cursor-pointer"
                )}
              >
                {isLoading ? (
                  <>
                    <RefreshCw className="w-5 h-5 animate-spin" />
                    <span>{language === 'ar' ? 'جاري التحليل...' : 'Analyzing...'}</span>
                  </>
                ) : activeLabTool === 'collider' ? (
                  <span className="inline-flex items-center gap-2">{language === 'ar' ? 'تصادم' : 'COLLIDE'}<Zap className="inline w-4 h-4 align-[-3px]" aria-hidden="true" /></span>
                ) : activeLabTool === 'podcast' ? (
                  <span>{language === 'ar' ? 'إنشاء بودكاست واقعي' : 'Create Realistic Podcast'}</span>
                ) : (
                  <span>{language === 'ar' ? 'تشغيل المختبر' : 'Run Lab'}</span>
                )}
              </button>
            )}
         </div>
         
  
         {error && <div className="text-rose-500 font-bold">{error}</div>}
  
         <div id="lab-results" className="space-y-8 animate-in fade-in slide-in-from-top-4 relative min-h-[200px]">
            {isLoading ? (
               <motion.div 
                 initial={{ opacity: 0 }}
                 animate={{ opacity: 1 }}
                 className="w-full bg-transparent rounded-[24px] md:rounded-[32px] flex flex-col items-center justify-center space-y-6 py-32 border-2 border-dashed border-[color:var(--tb-sky)]/40"
               >
                 <div className="relative">
                   <div className="w-20 h-20 border-8 border-[color:var(--tb-sky)]/15 rounded-full"></div>
                   <RefreshCw className="w-20 h-20 text-navy animate-spin absolute top-0 left-0" />
                 </div>
                 <div className="text-2xl md:text-3xl font-bold text-navy">
                   {language === 'ar' ? 'جاري التحليل والابتكار...' : 'Analyzing & Innovating...'}
                 </div>
                 <p className="text-ink-mute font-bold max-w-md text-center text-sm px-6">
                   {language === 'ar' ? 'نقوم حالياً باستخدام محركات الذكاء الاصطناعي لإنشاء مخرجات دقيقة ومخصصة لك.' : 'We are utilizing AI engines to create precise and customized outputs for you.'}
                 </p>
               </motion.div>
            ) : (
              <>
                {activeLabTool === 'symbols' && labSymbol && (
                   <motion.div 
                     initial={{ scale: 0.8, opacity: 0 }}
                     animate={{ scale: 1, opacity: 1 }}
                     className="flex flex-col items-center gap-8 py-12 bg-[#F7F5F2] rounded-[40px] border border-[color:var(--tb-sky)]/15 shadow-inner"
                   >
                     <div className="relative w-56 h-56 flex items-center justify-center">
                        <motion.div 
                           animate={{ 
                             rotate: [0, 90, 180, 270, 360],
                             borderRadius: ["30% 70% 70% 30% / 30% 30% 70% 70%", "50% 50% 20% 80% / 25% 80% 20% 75%"]
                           }}
                           transition={{ duration: 15, repeat: loops(2), ease: "linear" }}
                           className="w-full h-full bg-black/[0.03] border border-[color:var(--tb-lilac-soft)]/5 backdrop-blur-sm"
                        />
                        <div className="absolute inset-0 flex items-center justify-center">
                           <div className="relative">
                             <motion.div 
                               animate={{ scale: [1, 1.1, 1], opacity: [0.3, 0.5, 0.3] }}
                               transition={{ duration: 3, repeat: loops(3) }}
                               className="absolute inset-0 bg-black/20 blur-2xl rounded-full"
                             />
                             <Box className="w-16 h-16 text-navy relative z-10" />
                           </div>
                        </div>
                     </div>
                     <div className="text-center space-y-6 max-w-xl px-6">
                         <div className="space-y-3">
                           <h3 className={cn(
                             "text-4xl md:text-5xl font-black text-navy",
                             language === 'en' && "uppercase"
                           )}>
                             {labSymbol.symbolName}
                           </h3>
                           <div className="h-1.5 w-24 bg-black mx-auto rounded-full opacity-20" />
                        </div>
                        <p className="text-ink-soft font-bold leading-relaxed italic text-xl px-8 block">
                           {labSymbol.description}
                        </p>
                        <div className="pt-8 border-t border-[color:var(--tb-sky)]/40 mt-6 w-full">
                           <div className="inline-block px-5 py-1.5 bg-[color:var(--tb-lilac-bg)] text-ink-mute text-xs font-black uppercase tracking-[0.2em] rtl:tracking-normal mb-4 rounded-full border border-[color:var(--tb-sky)]/25">
                              {language === 'ar' ? 'البعد الفلسفي' : 'PHILOSOPHICAL ESSENCE'}
                           </div>
                           <p className="text-lg font-bold text-navy leading-relaxed max-w-lg mx-auto">{labSymbol.significance}</p>
                        </div>
                     </div>
                   </motion.div>
                 )}

                 {activeLabTool === 'sound' && labSound && (
                   <motion.div 
                     initial={{ opacity: 0, y: 20 }}
                     animate={{ opacity: 1, y: 0 }}
                     className="bg-[color:var(--tb-lilac-bg)] text-navy p-8 md:p-12 rounded-[40px] flex flex-col items-center gap-10 overflow-hidden relative shadow-2xl border border-white/5"
                   >
                     {/* ... sound UI ... */}
                     
                     <div className="w-full max-w-lg space-y-4 text-center mb-4 relative z-20">
                        <div className="inline-flex items-center gap-2 px-4 py-2 bg-white/5 rounded-full border border-white/10 text-xs text-brand-emerald font-black">
                           <Zap className="w-3 h-3" />
                           {language === 'ar' ? 'رنين الأفكار: لكل فكرة بصمة صوتية في الوعي' : 'IDEA RESONANCE: EVERY CONCEPT HAS A SONIC SIGNATURE'}
                        </div>
                     </div>

                     <div className="flex gap-1.5 h-40 items-center relative z-10 group cursor-pointer" onClick={() => playIdeaSound(labSound.frequency, labSound.amplitude, labSound.waveType)}>
                        {[...Array(40)].map((_, i) => (
                           <motion.div 
                              key={i}
                              animate={{ 
                                height: [20, Math.random() * 140 + 20, 20],
                                opacity: [0.3, 0.8, 0.3],
                                backgroundColor: i % 2 === 0 ? "rgba(var(--mood-primary-rgb), 1)" : "rgba(255,255,255,0.4)"
                              }}
                              transition={{ 
                                duration: 0.3 + (i * 0.02), 
                                repeat: loops(6),
                                ease: "easeInOut"
                              }}
                              className="w-1.5 bg-white/20 rounded-full shadow-[0_0_8px_rgba(255,255,255,0.1)]"
                           />
                        ))}
                        <div className="absolute inset-0 flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity bg-black/40 rounded-3xl backdrop-blur-md">
                           <div className="bg-white text-navy p-4 rounded-full shadow-2xl scale-75 group-hover:scale-100 transition-transform">
                              <Play className="w-8 h-8 fill-current" />
                           </div>
                        </div>
                     </div>

                     <div className="text-center space-y-6 relative z-10">
                        <div className="space-y-2">
                           <div className="text-xs font-black text-white/40 uppercase tracking-[0.4em]">
                              {language === 'ar' ? 'الرنين الإدراكي' : 'COGNITIVE RESONANCE'}
                           </div>
                           <h4 className="text-5xl md:text-7xl font-black text-white italic drop-shadow-xl">
                              {labInput}
                           </h4>
                        </div>

                        <div className="max-w-md mx-auto p-8 bg-white/5 rounded-[32px] border border-white/10 backdrop-blur-md shadow-2xl">
                           <p className="text-xl font-bold text-white/90 leading-relaxed italic">
                              "{labSound.sonicDescription}"
                           </p>
                        </div>

                        <div className="grid grid-cols-3 gap-4 md:gap-8 justify-center mt-6">
                           <button 
                             onClick={() => playIdeaSound(labSound.frequency, labSound.amplitude, labSound.waveType)}
                             className="bg-white text-navy p-4 rounded-2xl border border-white/20 hover:bg-zinc-200 transition-all flex flex-col items-center justify-center group shadow-xl"
                           >
                              <Volume2 className="w-5 h-5 mb-1 group-hover:scale-[1.03] transition-transform" />
                              <div className="text-xs font-black uppercase">{language === 'ar' ? 'استماع' : 'LISTEN'}</div>
                           </button>
                           <div className="bg-white/5 p-4 rounded-2xl border border-white/10">
                              <div className="text-xs text-ink-mute font-black uppercase mb-1">{language === 'ar' ? 'التردد' : 'PITCH'}</div>
                              <div className="text-xl font-black text-white">{labSound.frequency}<span className="text-xs ml-0.5 opacity-50">Hz</span></div>
                           </div>
                           <div className="bg-white/5 p-4 rounded-2xl border border-white/10">
                              <div className="text-xs text-ink-mute font-black uppercase mb-1">{language === 'ar' ? 'النمط' : 'WAVE'}</div>
                              <div className="text-base font-black text-white truncate">{labSound.waveType}</div>
                           </div>
                        </div>
                     </div>
                   </motion.div>
                 )}

                 {activeLabTool === 'collision' && labCollision && (
                   <motion.div 
                     initial={{ opacity: 0, y: 20 }}
                     animate={{ opacity: 1, y: 0 }}
                     className="bg-[#F7F5F2] rounded-[40px] p-8 md:p-12 border border-[color:var(--tb-sky)]/25"
                   >
                      <div className="text-center mb-12">
                         <div className="inline-block px-4 py-1.5 bg-[#8E7AAE] text-white rounded-full text-xs font-bold mb-4 uppercase">
                           {language === 'ar' ? 'مجلس مرايا العقول' : 'COUNCIL OF MIRRORS'}
                         </div>
                         <h3 className="text-3xl font-black text-navy">
                           "{labInput}"
                         </h3>
                      </div>

                      <div className="space-y-6 mb-12">
                         {labCollision.dialogue?.map((msg: any, i: number) => (
                           <motion.div 
                             key={i}
                             initial={{ opacity: 0, x: i % 2 === 0 ? -20 : 20 }}
                             animate={{ opacity: 1, x: 0 }}
                             transition={{ delay: i * 0.2 }}
                             className={cn(
                               "flex flex-col gap-2 p-6 rounded-[24px] max-w-2xl",
                               i % 2 === 0 ? "bg-[#FAF9F6]/88 border border-[color:var(--tb-sky)]/15 shadow-sm self-start ml-auto" : "bg-[color:var(--tb-lilac-bg)] text-navy border border-[color:var(--tb-lilac-soft)] self-end mr-auto"
                             )}
                           >
                             <div className="flex items-center gap-3 mb-2">
                               <div className="w-10 h-10 rounded-full bg-zinc-200 flex items-center justify-center font-bold text-lg text-navy">
                                 {msg.character?.[0]}
                               </div>
                               <div>
                                 <div className={cn("font-black text-lg", i % 2 !== 0 && "text-white")}>{msg.character}</div>
                                 <div className={cn("text-xs font-bold", i % 2 === 0 ? "text-ink-mute" : "text-ink-mute")}>{msg.role}</div>
                               </div>
                             </div>
                             <p className="font-medium leading-relaxed italic">
                               "{msg.message}"
                             </p>
                           </motion.div>
                         ))}
                      </div>

                      <div className="bg-mood-primary/10 rounded-[32px] p-8 border border-mood-primary/20 text-center">
                         <div className="text-mood-primary text-sm font-black uppercase mb-4">
                           {language === 'ar' ? 'الخلاصة الجوهرية' : 'SYNTHESIS'}
                         </div>
                         <p className="text-xl font-bold text-navy leading-relaxed">
                           {labCollision.synthesis}
                         </p>
                      </div>
                   </motion.div>
                 )}

                 {activeLabTool === 'podcast' && labPodcast && (
                   <motion.div
                     initial={{ opacity: 0, y: 20 }}
                     animate={{ opacity: 1, y: 0 }}
                     className="tbn-dark bg-[#182231] text-white rounded-[36px] p-5 md:p-8 border border-[color:var(--tb-c-c9a961)]/20 shadow-[0_24px_80px_rgba(24,34,49,0.22)] overflow-hidden relative"
                   >
                     <div className="absolute inset-x-0 top-0 h-1 bg-[color:var(--tb-c-c9a961)]" />
                     <div className="absolute inset-0 opacity-[0.06] pointer-events-none [background-image:linear-gradient(90deg,#fff_1px,transparent_1px),linear-gradient(0deg,#fff_1px,transparent_1px)] [background-size:34px_34px]" />
                     <div className="relative z-10 space-y-7">
                       <div className="flex flex-col md:flex-row md:items-start md:justify-between gap-5">
                         <div className="space-y-3">
                           <div className="inline-flex items-center gap-2 px-3 py-1.5 rounded-full bg-[color:var(--tb-c-c9a961)]/12 border border-[color:var(--tb-c-c9a961)]/25 text-xs font-black uppercase text-[color:var(--tb-c-f3d99a)]">
                             <Radio className="w-4 h-4" />
                             {language === 'ar' ? 'استوديو تبيان' : 'TEBYAN STUDIO'}
                           </div>
                           <h3 className="text-2xl md:text-4xl font-black leading-tight max-w-3xl">
                             {labPodcast.title}
                           </h3>
                         </div>
                         {labPodcast.guests?.length > 0 && (
                           <div className="flex flex-wrap md:justify-end gap-2 max-w-md">
                             {labPodcast.guests.slice(0, 2).map((guest: string, i: number) => (
                               <span key={i} className="px-3 py-1.5 rounded-full bg-white/[0.07] border border-white/10 text-xs font-black text-white/75">
                                 {guest}
                               </span>
                             ))}
                           </div>
                         )}
                       </div>

                       <div className="rounded-[28px] bg-[color:var(--tb-c-f7f1e3)] text-[color:var(--tb-c-171411)] border border-[color:var(--tb-c-c9a961)]/20 p-5 md:p-7 shadow-[inset_0_1px_0_rgba(255,255,255,0.65)]">
                         <div className="h-28 md:h-36 flex items-center justify-center gap-1.5 md:gap-2 overflow-hidden" aria-hidden="true">
                           {Array.from({ length: 42 }).map((_, i) => {
                             const height = 20 + ((i * 17) % 74);
                             return (
                               <span
                                 key={i}
                                 className={cn(
                                   "w-1.5 md:w-2 rounded-full bg-[#182231] transition-opacity",
                                   isLabPodcastPlaying ? "animate-pulse opacity-80" : "opacity-25"
                                 )}
                                 style={{
                                   height: `${height}%`,
                                   animationDelay: `${(i % 9) * 90}ms`,
                                   animationDuration: `${850 + (i % 5) * 120}ms`
                                 }}
                               />
                             );
                           })}
                         </div>

                         {labPodcastAudioUrl ? (
                           <div className="flex flex-col md:flex-row items-stretch md:items-center justify-center gap-3 pt-5 border-t border-[color:var(--tb-navy)]/10">
                             <audio
                               ref={labPodcastAudioRef}
                               src={labPodcastAudioUrl}
                               preload="none"
                               onPlay={() => setIsLabPodcastPlaying(true)}
                               onPause={() => setIsLabPodcastPlaying(false)}
                               onEnded={() => setIsLabPodcastPlaying(false)}
                               className="hidden"
                             >
                               {language === 'ar' ? 'المتصفح لا يدعم تشغيل الصوت.' : 'Your browser does not support audio playback.'}
                             </audio>
                             <button
                               type="button"
                               onClick={toggleLabPodcastPlayback}
                               className="inline-flex items-center justify-center gap-2 rounded-full bg-[#182231] px-6 py-3 text-sm font-black text-white shadow-[0_12px_24px_rgba(24,34,49,0.18)] active:scale-95 transition-all"
                             >
                               {isLabPodcastPlaying ? <Pause className="w-4 h-4" /> : <Play className="w-4 h-4" />}
                               {isLabPodcastPlaying ? (language === 'ar' ? 'إيقاف' : 'Pause') : (language === 'ar' ? 'استماع' : 'Listen')}
                             </button>
                             <a
                               href={labPodcastAudioUrl}
                               download="tebyan-podcast.wav"
                               className="inline-flex items-center justify-center gap-2 rounded-full bg-white px-6 py-3 text-sm font-black text-[color:var(--tb-navy)] border border-[color:var(--tb-navy)]/10 active:scale-95 transition-all"
                             >
                               <Download className="w-4 h-4" />
                               {language === 'ar' ? 'تحميل' : 'Download'}
                             </a>
                             <button
                               type="button"
                               onClick={handleRunLabTool}
                               disabled={isLoading}
                               className="inline-flex items-center justify-center gap-2 rounded-full bg-[#8E7AAE] px-6 py-3 text-sm font-black text-white disabled:opacity-60 active:scale-95 transition-all"
                             >
                               <RefreshCw className="w-4 h-4" />
                               {language === 'ar' ? 'نسخة جديدة' : 'New take'}
                             </button>
                           </div>
                         ) : labPodcastAudioMessage ? (
                           <div className="flex items-center justify-center pt-5 border-t border-[color:var(--tb-navy)]/10">
                             <button
                               type="button"
                               onClick={handleRunLabTool}
                               disabled={isLoading}
                               className="inline-flex items-center gap-2 rounded-full bg-[#182231] px-6 py-3 text-sm font-black text-white shadow-sm disabled:opacity-60"
                             >
                               <Volume2 className="w-4 h-4" />
                               {language === 'ar' ? 'إعادة التجهيز' : 'Prepare again'}
                             </button>
                           </div>
                         ) : (
                           <div className="flex items-center justify-center gap-3 pt-5 border-t border-[color:var(--tb-navy)]/10">
                             <Loader2 className="w-5 h-5 animate-spin text-[color:var(--tb-navy)]" />
                             <p className="text-sm font-black leading-relaxed text-[color:var(--tb-navy)]/70">{language === 'ar' ? 'جارٍ تجهيز الصوت...' : 'Preparing audio...'}</p>
                           </div>
                         )}
                       </div>
                     </div>
                   </motion.div>
                 )}

                 {activeLabTool === 'collider' && labColliderResult && (
                  <motion.div 
                     initial={{ scale: 0.9, opacity: 0 }}
                     animate={{ scale: 1, opacity: 1 }}
                     className="tbn-dark bg-[#182231] text-zinc-100 rounded-[32px] p-8 md:p-12 relative overflow-hidden shadow-2xl"
                  >
                     <div className="absolute top-0 right-0 w-64 h-64 bg-lilac/10 rounded-full blur-[100px]"></div>
                     <div className="absolute bottom-0 left-0 w-64 h-64 bg-rose-500/10 rounded-full blur-[100px]"></div>
                     <div className="relative z-10 flex flex-col items-center">
                         <div className="w-20 h-20 bg-gradient-to-br from-lilac to-rose-500 rounded-full shadow-[0_0_50px_rgba(168,85,247,0.3)] flex items-center justify-center mb-10">
                            <Zap className="w-10 h-10 text-white tbn-pulse-few" />
                         </div>
                         <div className="markdown-body font-serif rtl:font-sans text-xl md:text-2xl leading-[1.8] text-center text-white [&_p]:!text-white [&_h1]:!text-white [&_h2]:!text-white [&_h3]:!text-white [&_strong]:!text-lilac [&_li]:!text-white/90">
                            <ReactMarkdown>{labColliderResult}</ReactMarkdown>
                         </div>
                     </div>
                  </motion.div>
                )}

                {activeLabTool === 'design' && labDesign && (
                  <div className="space-y-6">
                    {/* ADDIE strip: a station is lit when that phase came back with content. */}
                    <div className="bg-white rounded-[24px] px-4 pt-5 pb-4 border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)]">
                      <DnaStepper
                        key={['analysis', 'design', 'development', 'implementation', 'evaluation'].map((k) => String(labDesign[k] || '').length).join('-')}
                        size="sm"
                        reveal
                        ariaLabel={language === 'ar' ? 'مراحل التصميم التعليمي ADDIE' : 'ADDIE instructional design phases'}
                        steps={[
                          ['analysis', 'التحليل', 'Analysis'],
                          ['design', 'التصميم', 'Design'],
                          ['development', 'التطوير', 'Development'],
                          ['implementation', 'التنفيذ', 'Implementation'],
                          ['evaluation', 'التقويم', 'Evaluation'],
                        ].map(([key, ar, en]) => ({
                          key,
                          label: language === 'ar' ? ar : en,
                          state: labDesign[key] ? 'done' : 'pending',
                        }))}
                      />
                    </div>
                    <div className="grid grid-cols-1 md:grid-cols-5 gap-4">
                      {['analysis', 'design', 'development', 'implementation', 'evaluation'].map((key, i) => {
                        const val = labDesign[key];
                        const stepNames: Record<string, {ar: string, en: string, color: string}> = {
                          analysis: { ar: 'التحليل', en: 'Analysis', color: 'bg-blue-500' },
                          design: { ar: 'التصميم', en: 'Design', color: 'bg-lilac' },
                          development: { ar: 'التطوير', en: 'Development', color: 'bg-lilac' },
                          implementation: { ar: 'التنفيذ', en: 'Implementation', color: 'bg-[color:var(--tb-c-eef4f1)]0' },
                          evaluation: { ar: 'التقويم', en: 'Evaluation', color: 'bg-rose-500' }
                        };
                        const step = stepNames[key] || { ar: key, en: key, color: 'bg-[#F7F5F2]0' };
                        
                        return (
                          <motion.div 
                            key={key} 
                            initial={{ opacity: 0, y: 20 }}
                            animate={{ opacity: 1, y: 0 }}
                            transition={{ delay: i * 0.1 }}
                            className="bg-white rounded-[24px] p-6 border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] relative overflow-hidden group hover:border-[color:var(--tb-sky)]/40 transition-all flex flex-col h-full"
                          >
                            <div className={cn("absolute top-0 right-0 w-2 h-full", step.color)}></div>
                            <div className="flex flex-col h-full">
                              <div className={cn("w-10 h-10 rounded-[16px] mb-4 flex items-center justify-center text-white font-bold text-sm shadow-[0_2px_8px_rgba(0,0,0,0.04)]", step.color)}>
                                {i + 1}
                              </div>
                              <h4 className="text-sm font-bold uppercase text-ink-mute mb-3 tracking-widest">
                                {language === 'ar' ? step.ar : step.en}
                              </h4>
                              <div className="text-sm font-bold text-[color:var(--tb-c-3d4a5a)] leading-relaxed flex-grow markdown-body">
                                 <ReactMarkdown>{val || ''}</ReactMarkdown>
                              </div>
                            </div>
                          </motion.div>
                        );
                      })}
                    </div>
                  </div>
                )}
      
                {activeLabTool === 'scout' && labScout.length > 0 && (
                  <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
                    {labScout?.map((tool: any, i: number) => (
                      <motion.div 
                        key={i} 
                        initial={{ opacity: 0, scale: 0.9 }}
                        animate={{ opacity: 1, scale: 1 }}
                        transition={{ delay: i * 0.1 }}
                        className="bg-white p-8 rounded-[24px] md:rounded-[32px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] hover:shadow-[0_8px_30px_rgb(0,0,0,0.04)] hover:border-blue-200 transition-all"
                      >
                        <div className="w-12 h-12 bg-blue-50 rounded-[16px] flex items-center justify-center mb-6">
                           <Zap className="text-blue-500 w-6 h-6" />
                        </div>
                        <h4 className="text-2xl font-bold text-navy mb-3">{tool.name}</h4>
                        <p className="text-ink-soft font-bold leading-relaxed mb-6">{tool.description}</p>
                        <div className="bg-blue-50/50 p-4 rounded-[16px] border border-blue-100/50 text-sm font-bold text-navy italic">
                          <span className="font-bold"><Lightbulb className="inline w-4 h-4 align-[-3px]" aria-hidden="true" /> {language === 'ar' ? 'نصيحة:' : 'Tip:'}</span> {tool.usage_tip}
                        </div>
                      </motion.div>
                    ))}
                  </div>
                )}
      
                {activeLabTool === 'personas' && labPersonas.length > 0 && (
                   <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
                     {labPersonas?.map((p: any, i: number) => (
                       <motion.div 
                         key={i} 
                         initial={{ opacity: 0, y: 20 }}
                         animate={{ opacity: 1, y: 0 }}
                         transition={{ delay: i * 0.1 }}
                         className="bg-white p-8 rounded-[24px] md:rounded-[32px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] relative overflow-hidden"
                       >
                          <div className="absolute top-0 left-0 w-full h-2 bg-lilac/10"></div>
                          <div className="flex flex-wrap md:flex-nowrap items-center gap-4 mb-6">
                             <div className="w-14 h-14 bg-lilac-mist rounded-[16px] flex items-center justify-center text-lilac text-2xl font-bold">
                               {p?.name?.[0] || 'S'}
                             </div>
                             <div>
                               <h4 className="text-xl font-bold text-navy">{p.name}</h4>
                               <div className="text-xs font-bold text-lilac uppercase tracking-widest">{p.learning_style}</div>
                             </div>
                          </div>
                          <div className="space-y-6">
                             <div className="bg-[#F7F5F2] p-4 rounded-[16px] border border-[color:var(--tb-sky)]/15">
                                <div className="text-xs font-bold text-ink-mute uppercase mb-2">{language === 'ar' ? 'التحديات الرئيسية' : 'Key Challenges'}</div>
                                <div className="text-sm font-bold text-[color:var(--tb-c-3d4a5a)]">{p.challenges}</div>
                             </div>
                             <div className="bg-lilac-mist/30 p-4 rounded-[16px] border border-lilac-mist/30">
                                <div className="text-xs font-bold text-lilac uppercase mb-2">{language === 'ar' ? 'الاحتياجات الأساسية' : 'Core Needs'}</div>
                                <div className="text-sm font-bold text-lilac font-bold"><Target className="inline w-4 h-4 align-[-3px]" aria-hidden="true" /> {p.needs}</div>
                             </div>
                          </div>
                       </motion.div>
                     ))}
                   </div>
                )}
      
                {activeLabTool === 'udl' && labUdl.length > 0 && (
                   <div className="grid grid-cols-1 gap-4">
                     {labUdl?.map((item: any, i: number) => (
                       <motion.div 
                         key={i} 
                         initial={{ opacity: 0, x: -20 }}
                         animate={{ opacity: 1, x: 0 }}
                         transition={{ delay: i * 0.1 }}
                         className="flex flex-col md:flex-row gap-6 items-start md:items-center bg-white p-6 rounded-[24px] md:rounded-[32px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] hover:border-[color:var(--tb-c-a8c3bd)]/25 transition-colors"
                       >
                         <div className="px-6 py-2 bg-emerald-100 text-emerald-700 rounded-full text-xs font-bold break-words text-wrap md:whitespace-nowrap shadow-[0_2px_8px_rgba(0,0,0,0.04)]">
                           {item.category}
                         </div>
                         <div className="flex-1">
                           <div className="font-bold text-navy text-lg mb-1">{item.recommendation}</div>
                           <div className="text-sm font-bold text-ink-mute">
                             <span className="text-[color:var(--tb-c-6e948a)] font-bold">{language === 'ar' ? 'الأثر:' : 'Impact:'}</span> {item.impact}
                           </div>
                         </div>
                       </motion.div>
                     ))}
                   </div>
                )}
      
                {activeLabTool === 'mindmap' && labMindMap && (
                   <div className="space-y-12">
                     <div className="flex justify-center">
                       <motion.div 
                         initial={{ scale: 0 }}
                         animate={{ scale: 1 }}
                         className="bg-[#8E7AAE] text-white px-12 py-6 rounded-[24px] text-2xl md:text-3xl font-bold shadow relative z-20 border-4 border-zinc-800"
                       >
                          {labMindMap.central}
                       </motion.div>
                     </div>
                     <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-6 relative">
                        <div className="absolute top-1/2 bottom-0 left-1/2 w-1 bg-[color:var(--tb-lilac-bg)] -translate-x-1/2 z-0 hidden lg:block"></div>
                        {labMindMap.branches?.map((b: any, i: number) => (
                          <motion.div 
                            key={i} 
                            initial={{ opacity: 0, y: 20 }}
                            animate={{ opacity: 1, y: 0 }}
                            transition={{ delay: i * 0.1 }}
                            className="bg-white p-8 rounded-[24px] md:rounded-[32px] shadow-[0_2px_8px_rgba(0,0,0,0.04)] border border-[color:var(--tb-sky)]/40 relative z-10 hover:border-[color:var(--tb-lilac-soft)] transition-all hover:shadow-[0_2px_8px_rgba(0,0,0,0.04)]"
                          >
                             <h4 className="text-xl font-bold text-navy mb-3">{b.title}</h4>
                             <p className="text-sm font-bold text-ink-mute leading-relaxed">{b.description}</p>
                             <div className="absolute -top-3 -right-3 w-8 h-8 bg-[color:var(--tb-lilac-bg)] rounded-full flex items-center justify-center text-xs font-bold text-ink-mute">
                               {i + 1}
                             </div>
                          </motion.div>
                        ))}
                     </div>
                   </div>
                )}
      
                {activeLabTool === 'family' && labFamilyExplanation && (
                   <motion.div 
                     initial={{ opacity: 0 }}
                     animate={{ opacity: 1 }}
                     className="markdown-body p-12 bg-[#FAF9F6]/88 border-2 border-yellow-100 rounded-[24px] shadow-[0_2px_8px_rgba(0,0,0,0.04)] relative overflow-hidden"
                   >
                     <div className="absolute top-0 right-0 w-24 h-24 bg-yellow-400/10 rounded-full -mr-12 -mt-12"></div>
                     <div className="relative z-10 text-[color:var(--tb-c-273548)] leading-relaxed">
                       <ReactMarkdown>{labFamilyExplanation}</ReactMarkdown>
                     </div>
                   </motion.div>
                )}
      
                {activeLabTool === 'career' && labCareer.length > 0 && (
                   <div className="grid grid-cols-1 md:grid-cols-3 gap-8">
                     {labCareer?.map((job: any, i: number) => (
                       <motion.div 
                         key={i} 
                         initial={{ opacity: 0, scale: 0.95 }}
                         animate={{ opacity: 1, scale: 1 }}
                         transition={{ delay: i * 0.1 }}
                         className="bg-white p-5 md:p-8 lg:p-12 rounded-[24px] md:rounded-[32px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] hover:border-[color:var(--tb-lilac-soft)] transition-all group relative overflow-hidden"
                       >
                         <div className="absolute top-0 left-0 w-2 h-full bg-black transition-all group-hover:w-4"></div>
                         <h4 className="text-2xl font-bold text-navy mb-4 group-hover:text-navy transition-colors">{job.title}</h4>
                         <div className="space-y-6">
                           <div>
                             <div className="text-xs font-bold text-ink-mute uppercase mb-2">{language === 'ar' ? 'المهارات المطلوبة' : 'Required Skills'}</div>
                             <p className="text-sm font-bold text-ink-soft leading-relaxed">{job.skills}</p>
                           </div>
                           <div className="bg-brand-emerald/5 p-4 rounded-[16px] border border-brand-emerald/10 text-xs font-bold text-brand-emerald text-center">
                             <span className="bg-brand-emerald text-white px-2 py-0.5 rounded mr-1"><Rocket className="inline w-3.5 h-3.5 align-[-3px]" aria-hidden="true" /></span> {job.impact}
                           </div>
                         </div>
                       </motion.div>
                     ))}
                   </div>
                )}
      
                {activeLabTool === 'workshop' && labWorkshop && (
                  <div className="space-y-12 animate-in fade-in duration-500">
                    <div className="bg-[#8E7AAE] text-white p-16 rounded-[2.5rem] text-center space-y-6 shadow relative overflow-hidden">
                       <div className="absolute top-0 left-0 w-full h-full bg-[linear-gradient(45deg,transparent_25%,rgba(255,255,255,0.02)_50%,transparent_75%)] bg-[length:250%_250%] animate-[shimmer_5s_infinite]"></div>
                       <motion.h3 
                         initial={{ y: 20, opacity: 0 }}
                         animate={{ y: 0, opacity: 1 }}
                         className="text-3xl md:text-5xl font-bold leading-tight max-w-3xl mx-auto relative z-10"
                       >
                         {labWorkshop?.title}
                       </motion.h3>
                       <div className="flex flex-wrap justify-center gap-4 relative z-10">
                          <span className="bg-white/10 backdrop-blur-md px-6 py-2 rounded-full font-bold text-sm border border-white/10"><Users className="inline w-4 h-4 align-[-3px]" aria-hidden="true" /> {labWorkshop?.target_audience}</span>
                          <span className="bg-black px-6 py-2 rounded-full font-bold text-sm shadow-lg"><Timer className="inline w-4 h-4 align-[-3px]" aria-hidden="true" /> {labWorkshop?.duration}</span>
                       </div>
                    </div>
    
                    <div className="grid grid-cols-1 lg:grid-cols-2 gap-8">
                       <motion.div 
                         initial={{ y: 20, opacity: 0 }}
                         animate={{ y: 0, opacity: 1 }}
                         className="bg-white p-5 md:p-8 lg:p-12 rounded-[24px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)]"
                       >
                          <h4 className="text-xl font-bold text-ink-mute uppercase mb-6"><Target className="inline w-5 h-5 align-[-3px]" aria-hidden="true" /> {language === 'ar' ? 'الأهداف الرئيسية' : 'Core Objectives'}</h4>
                          <ul className="space-y-4">
                             {labWorkshop?.objectives?.map((obj: string, i: number) => (
                               <li key={i} className="flex flex-wrap gap-4 items-center bg-[#F7F5F2] p-4 rounded-[16px] border border-[color:var(--tb-sky)]/15 font-bold text-[color:var(--tb-c-3d4a5a)] transform transition-transform hover:translate-x-2">
                                  <div className="w-8 h-8 bg-[#8E7AAE] text-white rounded-lg flex items-center justify-center shrink-0 text-xs">{i+1}</div>
                                  {obj}
                               </li>
                             ))}
                          </ul>
                       </motion.div>
    
                       <motion.div 
                         initial={{ y: 20, opacity: 0 }}
                         animate={{ y: 0, opacity: 1 }}
                         transition={{ delay: 0.1 }}
                         className="bg-white p-5 md:p-8 lg:p-12 rounded-[24px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)]"
                       >
                          <h4 className="text-xl font-bold text-ink-mute uppercase mb-6"><Wrench className="inline w-5 h-5 align-[-3px]" aria-hidden="true" /> {language === 'ar' ? 'الأدوات والمواد' : 'Materials & Tools'}</h4>
                          <div className="flex flex-wrap gap-3">
                             {labWorkshop?.materials?.map((mat: string, i: number) => (
                               <span key={i} className="bg-lilac-mist text-lilac px-6 py-3 rounded-[16px] font-bold text-sm border border-lilac-mist shadow-[0_2px_8px_rgba(0,0,0,0.04)]">
                                 {mat}
                               </span>
                             ))}
                          </div>
                       </motion.div>
                    </div>
      
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-8">
                       <motion.div 
                         initial={{ x: -20, opacity: 0 }}
                         animate={{ x: 0, opacity: 1 }}
                         className="bg-white p-5 md:p-8 lg:p-12 rounded-[24px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] relative overflow-hidden hover:shadow-[0_8px_30px_rgb(0,0,0,0.04)] transition-shadow"
                       >
                          <h4 className="text-2xl font-bold text-navy mb-6 flex items-center gap-3">
                             <span className="w-10 h-10 bg-blue-100 rounded-xl flex items-center justify-center text-navy text-xl"><Snowflake className="inline w-5 h-5 align-[-3px]" aria-hidden="true" /></span>
                             {language === 'ar' ? 'كسر الجليد' : 'Ice Breaker'}
                          </h4>
                          <p className="text-2xl md:text-3xl font-bold leading-tight text-navy mb-4">"{labWorkshop?.icebreaker?.title}"</p>
                          <p className="text-ink-mute font-bold leading-relaxed">{labWorkshop?.icebreaker?.description}</p>
                       </motion.div>
                       
                       <motion.div 
                         initial={{ x: 20, opacity: 0 }}
                         animate={{ x: 0, opacity: 1 }}
                         className="bg-white p-5 md:p-8 lg:p-12 rounded-[24px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] relative overflow-hidden hover:shadow-[0_8px_30px_rgb(0,0,0,0.04)] transition-shadow"
                       >
                          <h4 className="text-2xl font-bold text-navy mb-6 flex items-center gap-3">
                             <span className="w-10 h-10 bg-emerald-100 rounded-xl flex items-center justify-center text-[color:var(--tb-c-5f837a)] text-xl"><Handshake className="inline w-5 h-5 align-[-3px]" aria-hidden="true" /></span>
                             {language === 'ar' ? 'النشاط التفاعلي' : 'Interactive Activity'}
                          </h4>
                          <h5 className="text-2xl font-bold text-navy mb-3">{labWorkshop?.interactive_activity?.title}</h5>
                          <p className="text-ink-mute font-bold leading-relaxed bg-[color:var(--tb-c-eef4f1)]/50 p-6 rounded-[16px] border border-[color:var(--tb-c-a8c3bd)]/40 italic">
                             {labWorkshop?.interactive_activity?.instructions}
                          </p>
                       </motion.div>
                    </div>
      
                    <div className="space-y-6">
                        <h4 className="text-2xl font-bold text-navy px-4 flex flex-wrap md:flex-nowrap items-center gap-4">
                          <span className="w-2 h-8 bg-black rounded-full"></span>
                          {language === 'ar' ? 'محاور الورشة' : 'Workshop Axes'}
                        </h4>
                        <div className="grid grid-cols-1 md:grid-cols-3 lg:grid-cols-4 gap-6">
                           {labWorkshop?.axes?.map((axis: any, i: number) => (
                             <motion.div 
                               key={i} 
                               initial={{ y: 20, opacity: 0 }}
                               animate={{ y: 0, opacity: 1 }}
                               transition={{ delay: i * 0.1 }}
                               className="bg-white p-8 rounded-[24px] md:rounded-[32px] border border-[color:var(--tb-sky)]/40 shadow-[0_2px_8px_rgba(0,0,0,0.04)] hover:scale-[1.02] transition-all group"
                             >
                               <div className="flex justify-between items-start mb-6">
                                  <div className="w-12 h-12 bg-[#8E7AAE] text-white rounded-[16px] flex items-center justify-center font-bold text-xl group-hover:bg-black transition-colors">
                                    {i + 1}
                                  </div>
                                  <span className="text-xs font-bold text-navy bg-black/10 px-4 py-2 rounded-full">{axis?.duration_minutes} min</span>
                               </div>
                               <h5 className="text-2xl font-bold text-navy mb-4">{axis?.title}</h5>
                               <ul className="space-y-4">
                                  {axis?.key_points?.map((pt: string, idx: number) => (
                                    <li key={idx} className="text-sm font-bold text-ink-soft flex gap-3 items-start">
                                       <div className="w-1.5 h-1.5 bg-zinc-300 rounded-full mt-2 shrink-0"></div>
                                       {pt}
                                    </li>
                                  ))}
                               </ul>
                             </motion.div>
                           ))}
                        </div>
                    </div>
      
                    <motion.div 
                       initial={{ y: 30, opacity: 0 }}
                       animate={{ y: 0, opacity: 1 }}
                       className="bg-[#8E7AAE] text-white p-16 rounded-[2.5rem] text-center shadow space-y-4"
                    >
                       <h4 className="text-white/40 font-bold uppercase tracking-[0.2em] rtl:tracking-normal text-xs">{language === 'ar' ? 'الخلاصة المدوية' : 'The Final Impression'}</h4>
                       <p className="text-2xl md:text-4xl font-bold italic leading-tight max-w-4xl mx-auto relative">
                         <span className="absolute -top-8 -left-8 text-8xl text-white/10 select-none">"</span>
                         {labWorkshop?.closing}
                         <span className="absolute -bottom-12 -right-8 text-8xl text-white/10 select-none">"</span>
                       </p>
                    </motion.div>
                  </div>
                )}
             </>
            )}
         </div>
       </div>
    </motion.div>
  );
});
