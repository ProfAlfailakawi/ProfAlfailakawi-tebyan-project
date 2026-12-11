import React from 'react';
import { createPortal } from 'react-dom';
import { useDuoStand } from '../../hooks/useDuoStand';
import { DemoStarters } from '../../components/ui/DemoStarters';
import { motion } from 'motion/react';
import { ClipboardCheck, RefreshCw, Crown, PartyPopper, CheckCircle2, XCircle } from 'lucide-react';
import { cn } from '../../lib/utils';
import { useAuth } from '../AuthProvider';
import { getGenderWord } from '../../utils/genderHelper';
import ReactMarkdown from 'react-markdown';
import { TebyanLoader, TebyanButtonLoader } from '../ui/TebyanLoader';
import { TabHeader } from '../TabHeader';
import { DnaRing } from '../dna/DnaKit';
import { getServiceName, getServiceNameBilingual } from '../../constants/serviceRegistry';

export const QuizTab = React.memo(({ language, initialValue, onValueUsed, handleTabChange }: { language: 'ar' | 'en', initialValue?: string, onValueUsed?: () => void, handleTabChange: any }) => {
  const { userGender } = useAuth();
  const standing = useDuoStand();
  const [quizTopic, setQuizTopic] = React.useState(initialValue || '');

  React.useEffect(() => {
    if (initialValue && onValueUsed) {
        setQuizTopic(initialValue);
        onValueUsed();
    }
  }, [initialValue, onValueUsed]);
  
  const [questions, setQuestions] = React.useState<any[]>([]);
  const [currentQuestionIndex, setCurrentQuestionIndex] = React.useState(0);
  const [selectedAnswers, setSelectedAnswers] = React.useState<Record<number, string>>({});
  const [showFeedback, setShowFeedback] = React.useState(false);
  const [score, setScore] = React.useState(0);
  const [isFinished, setIsFinished] = React.useState(false);
  const [isLoading, setIsLoading] = React.useState(false);
  const [error, setError] = React.useState<string | null>(null);

  const startQuiz = async () => {
    if (!quizTopic.trim() || isLoading) return;
    setIsLoading(true);
    setError(null);
    setQuestions([]);
    setSelectedAnswers({});
    setIsFinished(false);
    setScore(0);
    try {
      const { generateQuiz } = await import('../../services/gemini');
      const q = await generateQuiz(quizTopic);
      setQuestions(q);
      setCurrentQuestionIndex(0);
    } catch (err: any) {
      setError(err.message);
    } finally {
      setIsLoading(false);
    }
  };

  const handleSelect = (option: string) => {
    if (showFeedback || isFinished) return;
    setSelectedAnswers(prev => ({ ...prev, [currentQuestionIndex]: option }));
    setShowFeedback(true);
    
    if (option === questions[currentQuestionIndex].answer) {
      setScore(prev => prev + 1);
    }
  };

  const handleNext = () => {
    setShowFeedback(false);
    if (currentQuestionIndex < questions.length - 1) {
      setCurrentQuestionIndex(prev => prev + 1);
    } else {
      setIsFinished(true);
      window.dispatchEvent(new CustomEvent('add_xp', { detail: { amount: 100 } }));
    }
  };

  const reset = () => {
    setQuestions([]);
    setCurrentQuestionIndex(0);
    setSelectedAnswers({});
    setShowFeedback(false);
    setIsFinished(false);
    setScore(0);
  };

  // «وضع الوقفة» (iPhone Duo half open, standing): the question above the fold, the choices below it. A layer
  // over the page, from the same state, so closing the posture shows the page exactly as it was.
  const quizStand = () => {
    const ar = language === 'ar';
    const current = questions[currentQuestionIndex];
    const right = selectedAnswers[currentQuestionIndex] === current.answer;
    return createPortal(
      <div className="tebyan-stand" dir={ar ? 'rtl' : 'ltr'} role="group" aria-label={ar ? 'الاختبار' : 'Quiz'}>
        <div className="tebyan-stand__show">
          <p className="tebyan-stand__count">
            {isFinished ? (ar ? 'اكتمل الاختبار!' : 'Quiz Completed!') : (ar ? `السؤال ${currentQuestionIndex + 1} من ${questions.length}` : `Question ${currentQuestionIndex + 1} of ${questions.length}`)}
          </p>
          <p className="tebyan-stand__text">
            {isFinished ? (ar ? `نتيجتك النهائية: ${score} من ${questions.length}` : `Your final score: ${score} out of ${questions.length}`) : current.question}
          </p>
          {!isFinished && showFeedback && (
            <p className="tebyan-stand__verdict" data-right={right ? '' : undefined} role="status">
              {right ? (ar ? 'إجابة رائعة! استمر هكذا.' : 'Great job! Keep going.') : (ar ? `للأسف إجابة خاطئة. الإجابة الصحيحة هي: ${current.answer}` : `Wrong answer. The correct one is: ${current.answer}`)}
            </p>
          )}
        </div>
        <div className="tebyan-stand__control">
          {isFinished ? (
            <button type="button" className="tebyan-stand__primary" onClick={reset}>{ar ? 'اختبار جديد' : 'New Quiz'}</button>
          ) : (
            <>
              <div className="tebyan-stand__options">
                {current.options?.map((opt: string, i: number) => (
                  <button
                    key={i}
                    type="button"
                    className="tebyan-stand__option"
                    data-state={!showFeedback ? undefined : opt === current.answer ? 'right' : selectedAnswers[currentQuestionIndex] === opt ? 'wrong' : 'other'}
                    disabled={showFeedback}
                    onClick={() => handleSelect(opt)}
                  >
                    {opt}
                  </button>
                ))}
              </div>
              {showFeedback && (
                <button type="button" className="tebyan-stand__primary" onClick={handleNext}>
                  {currentQuestionIndex === questions.length - 1 ? (ar ? 'عرض النتيجة النهائية' : 'Show Final Results') : (ar ? 'السؤال التالي' : 'Next Question')}
                </button>
              )}
            </>
          )}
        </div>
      </div>,
      document.body,
    );
  };

   return (
  <motion.div initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -20 }} className="space-y-8 px-2">
     {standing && questions.length > 0 && !isLoading && quizStand()}
     <TabHeader 
       icon={ClipboardCheck}
       title={getServiceNameBilingual('quizzes')}
       description={{ 
           ar: getGenderWord(userGender, 'أدخل الموضوع الذي تريد اختبار معلوماتك فيه، وسأقوم بإنشاء أسئلة متنوعة لتقييم فهمك.', 'أدخلي الموضوع الذي تريدين اختبار معلوماتكِ فيه، وسأقوم بإنشاء أسئلة متنوعة لتقييم فهمكِ.', 'أدخل الموضوع الذي تود اختبار معلوماتك فيه.'), 
           en: 'Enter a topic, and I will generate diverse questions to assess your understanding.' 
       }}
       language={language}
       onBack={() => handleTabChange('discover', '')}
       onClose={() => handleTabChange('discover', '', true)}
     />
     <div 
        className="tebyan-tab-surface bg-white rounded-[32px] p-5 md:p-8 border border-lilac-soft/25 shadow-[0_2px_8px_rgba(0,0,0,0.04)] space-y-6 relative overflow-hidden"
        onClick={(e) => {
          if (e.target === e.currentTarget) {
            if (isFinished) reset();
            else if (questions.length) reset();
          }
        }}
      >
        {isLoading ? (
          <motion.div 
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            className="flex flex-col items-center justify-center space-y-6 py-20"
          >
            <TebyanLoader size={48} label={language === 'ar' ? 'جاري إعداد الاختبار' : 'Preparing the quiz'} />
            <div className="font-serif text-2xl md:text-3xl font-bold text-navy text-center">
              {language === 'ar' ? 'جاري تأسيس الاختبار...' : 'Generating quiz...'}
            </div>
            <div className="px-6 py-3 bg-lilac-mist text-ink-soft rounded-full font-semibold text-center">
              {language === 'ar' ? getGenderWord(userGender, 'نحن نعد لك أسئلة مخصصة لتقييم فهمك', 'نحن نعد لكِ أسئلة مخصصة لتقييم فهمكِ', 'نحن نعد أسئلة مخصصة لتقييم فهمك') : 'We are preparing custom questions to assess your understanding'}
            </div>
          </motion.div>
        ) : (
          <>
            {!questions.length ? (
              <div className="space-y-4">
                <p className="text-ink-soft font-bold">{language === 'ar' ? 'أدخل الموضوع الذي جئت من أجله لإنشاء الاختبار المخصص لك:' : 'Enter the topic you came for to create your custom quiz:'}</p>
<DemoStarters tab="quiz" language={language} onPick={setQuizTopic} className="mb-3" />
                <input 
                  value={quizTopic} 
                  onChange={(e) => setQuizTopic(e.target.value)} 
                  className="w-full p-4 md:p-6 text-base md:text-xl font-medium border border-[color:var(--tb-lilac-deep)]/20 bg-white rounded-[16px] outline-none focus:border-[color:var(--tb-lilac-deep)]/50" 
                  placeholder={language === 'ar' ? "مثال: مهارات القرن الحادي والعشرين..." : "Example: 21st Century Skills..."} 
                />
                <button 
                  onClick={startQuiz} 
                  disabled={isLoading}
                  title={language === 'ar' ? 'بدء إنشاء الاختبار الذكي' : 'Start smart quiz generation'}
                  className={cn(
                    "w-full py-5 rounded-[16px] font-bold text-xl shadow-lg transition-all flex items-center justify-center gap-3",
                    isLoading ? "bg-zinc-400 cursor-not-allowed" : "bg-lilac text-white hover:bg-lilac-deep cursor-pointer"
                  )}
                >
                  {isLoading ? (
                    <>
                      <TebyanButtonLoader className="text-current" />
                      <span>{language === 'ar' ? 'جاري التأسيس...' : 'Generating...'}</span>
                    </>
                  ) : (
                    <span>{language === 'ar' ? 'ابدأ تأسيس الاختبار الآن' : 'Start Quiz Generation'}</span>
                  )}
                </button>
                {error && <div role="alert" className="rounded-2xl border border-rose-200 bg-rose-50 px-4 py-3 text-rose-700 font-bold">{error}</div>}
              </div>
            ) : isFinished ? (
              <motion.div 
                initial={{ scale: 0.9, opacity: 0 }}
                animate={{ scale: 1, opacity: 1 }}
                className="text-center py-20 space-y-8"
              >
                <div className="flex justify-center">
                  <DnaRing
                    value={score}
                    max={questions.length}
                    size={132}
                    stroke={9}
                    tone="lilac"
                    label={<span className="flex flex-col items-center gap-1 text-navy">{score === questions.length ? <Crown className="w-7 h-7 text-lilac" aria-hidden="true" /> : <PartyPopper className="w-7 h-7 text-lilac" aria-hidden="true" />}<span className="text-xl font-black" dir="ltr">{score}/{questions.length}</span></span>}
                    ariaLabel={language === 'ar' ? `النتيجة: ${score} من ${questions.length}` : `Score: ${score} of ${questions.length}`}
                  />
                </div>
                <div className="space-y-2">
                   <h3 className="text-3xl md:text-4xl font-bold text-navy">{language === 'ar' ? 'اكتمل الاختبار!' : 'Quiz Completed!'}</h3>
                   <p className="text-xl font-bold text-ink-soft">
                     {language === 'ar' ? `نتيجتك النهائية: ${score} من ${questions.length}` : `Your final score: ${score} out of ${questions.length}`}
                   </p>
                </div>
                <div className="flex flex-wrap gap-4 justify-center">
                   <button 
                     onClick={reset}
                     className="px-8 py-4 bg-lilac text-white rounded-[16px] font-bold shadow-lg hover:bg-lilac-deep transition-all cursor-pointer"
                    >
                      {language === 'ar' ? 'اختبار جديد' : 'New Quiz'}
                    </button>
                </div>
              </motion.div>
            ) : (
              <div className="space-y-8">
                <div className="bg-ivory p-4 rounded-[16px] space-y-3">
                <div className="flex justify-between items-center">
                  <div className="space-x-4">
                    <span className="font-bold text-lilac">{language === 'ar' ? `السؤال ${currentQuestionIndex + 1} من ${questions.length}` : `Question ${currentQuestionIndex + 1} of ${questions.length}`}</span>
                    <span className="text-ink-mute font-bold ml-4">|</span>
                    <span className="text-ink-soft font-bold ml-4">{language === 'ar' ? `النتيجة: ${score}` : `Score: ${score}`}</span>
                  </div>
                  <button 
                    onClick={reset} 
                    title={language === 'ar' ? 'إغلاق الاختبار والعودة' : 'Close quiz and return'}
                    className="text-rose-500 font-bold hover:underline cursor-pointer"
                  >
                    {language === 'ar' ? 'خروج' : 'Exit'}
                  </button>
                </div>
                <div role="progressbar" aria-valuemin={0} aria-valuemax={questions.length} aria-valuenow={currentQuestionIndex + (showFeedback ? 1 : 0)} aria-label={language === 'ar' ? 'تقدّم الاختبار' : 'Quiz progress'} className="h-2 w-full overflow-hidden rounded-full bg-lilac-soft/20">
                  <div className="h-full rounded-full bg-lilac transition-[width] duration-500 ease-out" style={{ width: `${((currentQuestionIndex + (showFeedback ? 1 : 0)) / questions.length) * 100}%` }} />
                </div>
                </div>
                
                <div className="p-8 border-2 border-lilac-soft/25 rounded-[24px] md:rounded-[32px] space-y-6">
                  <h3 className="font-serif text-2xl md:text-3xl font-bold text-navy leading-snug">{questions[currentQuestionIndex].question}</h3>
                  
                  <div className="grid gap-3">
                    {questions[currentQuestionIndex].options?.map((opt: string, i: number) => {
                      const isSelected = selectedAnswers[currentQuestionIndex] === opt;
                      const isCorrect = opt === questions[currentQuestionIndex].answer;
                      
                      return (
                        <button 
                          key={i} 
                          onClick={() => handleSelect(opt)}
                          disabled={showFeedback}
                          title={language === 'ar' ? 'اختيار هذه الإجابة' : 'Select this answer'}
                          className={cn(
                            "p-5 text-right rounded-[16px] border-2 font-bold transition-all flex justify-between items-center",
                            !showFeedback && "bg-white border-lilac-soft/20 hover:border-lilac hover:bg-lilac-mist/60 cursor-pointer",
                            showFeedback && isCorrect && "tbn-pop bg-emerald-50 border-emerald-500 text-emerald-800",
                            showFeedback && isSelected && !isCorrect && "bg-red-50 border-red-500 text-red-700",
                            showFeedback && !isSelected && !isCorrect && "opacity-50 border-zinc-100 bg-zinc-50 cursor-default"
                          )}
                        >
                          <span>{opt}</span>
                          {showFeedback && isCorrect && <CheckCircle2 className="ml-2 w-5 h-5 shrink-0" aria-label="صحيح" />}
                          {showFeedback && isSelected && !isCorrect && <XCircle className="ml-2 w-5 h-5 shrink-0" aria-label="خطأ" />}
                        </button>
                      );
                    })}
                  </div>

                  {showFeedback && (
                    <motion.div 
                      initial={{ opacity: 0, height: 0 }}
                      animate={{ opacity: 1, height: 'auto' }}
                      className={cn(
                        "p-6 rounded-[16px] font-bold",
                        selectedAnswers[currentQuestionIndex] === questions[currentQuestionIndex].answer 
                        ? "bg-emerald-100 text-emerald-800"
                        : "bg-red-100 text-red-800"
                      )}
                    >
                      {selectedAnswers[currentQuestionIndex] === questions[currentQuestionIndex].answer 
                        ? (language === 'ar' ? 'إجابة رائعة! استمر هكذا.' : 'Great job! Keep going.')
                        : (language === 'ar' ? `للأسف إجابة خاطئة. الإجابة الصحيحة هي: ${questions[currentQuestionIndex].answer}` : `Wrong answer. The correct one is: ${questions[currentQuestionIndex].answer}`)
                      }
                    </motion.div>
                  )}
                </div>
     
                <div className="flex flex-wrap gap-4">
                  <button 
                    onClick={handleNext}
                    disabled={!showFeedback}
                    title={language === 'ar' ? 'الانتقال للسؤال القادم' : 'Move to next question'}
                    className={cn(
                      "flex-1 py-5 rounded-[16px] font-bold text-xl transition-all shadow-lg",
                      showFeedback 
                        ? "bg-lilac text-white cursor-pointer hover:bg-lilac-deep" 
                        : "bg-lilac-mist text-ink-mute cursor-not-allowed"
                    )}
                  >
                    {currentQuestionIndex === questions.length - 1 ? (language === 'ar' ? 'عرض النتيجة النهائية' : 'Show Final Results') : (language === 'ar' ? 'السؤال التالي' : 'Next Question')}
                  </button>
                </div>
              </div>
            )}
          </>
        )}
      </div>
   </motion.div>
 )});
