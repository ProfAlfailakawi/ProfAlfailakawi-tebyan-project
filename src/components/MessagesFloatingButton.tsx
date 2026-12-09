import React, { useState } from 'react';
import { motion, AnimatePresence } from 'motion/react';
import { MessageSquare, X, Send, CheckCircle, AlertCircle } from 'lucide-react';
import { collection, serverTimestamp } from 'firebase/firestore';
import { addDoc } from '../lib/firestoreWrites';
import { db } from '../lib/firebase';
import { CONTACT_LIMITS, buildContactRequest, sendContactRequest } from '../lib/contactRequest';
import { TebyanTooltip } from './TebyanTooltip';
import { SmartIconWrapper } from './common/SmartIconGuidance';
import { hapticError, hapticSuccess } from '../lib/nativeHaptics';

export function MessagesFloatingButton() {
  const [isOpen, setIsOpen] = useState(false);
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [message, setMessage] = useState('');
  const [isSending, setIsSending] = useState(false);
  const [isSent, setIsSent] = useState(false);
  const [sendFailed, setSendFailed] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!name || !message || !email) return;
    
    setIsSending(true);
    setSendFailed(false);
    // Success is shown only after Firestore accepts the write.
    const result = await sendContactRequest(
      (data) => addDoc(collection(db, 'contact_requests'), data),
      buildContactRequest({ name, email, message, source: 'floating_button' }, serverTimestamp()),
    );
    setIsSending(false);
    if (!result.ok) {
      console.error(result.error);
      hapticError();
      setSendFailed(true);
      return;
    }
    hapticSuccess();
    setIsSent(true);
    setName('');
    setEmail('');
    setMessage('');
    setTimeout(() => {
      setIsOpen(false);
      setTimeout(() => setIsSent(false), 500); // reset after closing
    }, 3000);
  };

  return (
    <>
      <SmartIconWrapper
        id="messages_floating"
        guidanceText="رسائل التواصل: لإرسال رسالتك أو استفسارك المباشر لمشرفي تبيان."
        side="top"
        className="fixed bottom-6 right-6 z-[100]"
      >
        <motion.button
          className="h-12 w-12 md:h-13 md:w-13 rounded-full bg-white/90 text-[color:var(--tb-lilac-deep)] border border-[color:var(--tb-c-c9bedf)]/50 shadow-xl flex items-center justify-center hover:scale-105 transition-transform global-floating-buttons"
          onClick={() => setIsOpen(!isOpen)}
          whileTap={{ scale: 0.9 }}
        >
          <MessageSquare className="w-5 h-5" />
          <span className="sr-only">تواصل معنا</span>
        </motion.button>
      </SmartIconWrapper>
      
      <AnimatePresence>
        {isOpen && (
          <motion.div
            initial={{ opacity: 0, scale: 0.8, y: 20 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.8, y: 20 }}
            className="fixed bottom-24 right-6 z-[90] w-[min(340px,calc(100vw-2rem))] max-h-[min(600px,calc(100dvh-8rem))] bg-white rounded-[32px] shadow-2xl border border-zinc-200 overflow-y-auto overflow-x-hidden flex flex-col"
          >
            <div className="p-5 border-b border-zinc-100 flex justify-between items-center bg-zinc-50/50">
              <h3 className="font-bold text-lg text-slate-900">أرسل لي رسالة</h3>
              <button 
                onClick={() => setIsOpen(false)}
                className="w-8 h-8 flex items-center justify-center bg-white rounded-full border border-zinc-200 text-zinc-500 hover:text-rose-500 hover:border-rose-200 transition-colors"
              >
                <X className="w-4 h-4"/>
              </button>
            </div>
            {isSent ? (
               <motion.div 
                 initial={{ opacity: 0, scale: 0.9 }}
                 animate={{ opacity: 1, scale: 1 }}
                 className="p-10 text-center flex flex-col items-center justify-center gap-4 bg-emerald-50/30"
               >
                 <div className="w-16 h-16 bg-emerald-100 text-emerald-600 rounded-full flex items-center justify-center mb-2">
                   <motion.div
                     initial={{ scale: 0 }}
                     animate={{ scale: 1 }}
                     transition={{ type: "spring", stiffness: 200, damping: 15, delay: 0.2 }}
                   >
                     <CheckCircle className="w-8 h-8" />
                   </motion.div>
                 </div>
                 <p className="font-black text-xl text-slate-800">تم إرسال رسالتك!</p>
                 <p className="text-sm text-slate-500 font-medium leading-relaxed">شكراً لتواصلك. نقدر وقتك وسنقوم بمراجعة رسالتك قريباً.</p>
               </motion.div>
            ) : (
                <form onSubmit={handleSubmit} className="p-5 flex flex-col gap-4">
                    <div>
                      <input 
                          type="text" 
                          placeholder="اسمك الكريم" 
                          maxLength={CONTACT_LIMITS.name}
                          className="w-full p-4 rounded-2xl border border-zinc-200 bg-zinc-50 focus:bg-white focus:border-lilac-soft focus:ring-4 focus:ring-lilac/10 transition-all outline-none text-zinc-900 placeholder:text-zinc-400 font-medium cursor-text pointer-events-auto"
                          value={name}
                          onChange={(e) => setName(e.target.value)}
                          required
                      />
                    </div>
                    <div className="relative pointer-events-auto">
                      <input 
                          type="email" 
                          placeholder="البريد الإلكتروني للتواصل" 
                          maxLength={CONTACT_LIMITS.email}
                          className="w-full p-4 rounded-2xl border border-zinc-200 bg-zinc-50 focus:bg-white focus:border-lilac-soft focus:ring-4 focus:ring-lilac/10 transition-all outline-none text-zinc-900 placeholder:text-zinc-400 font-medium cursor-text pointer-events-auto text-right"
                          value={email}
                          onChange={(e) => setEmail(e.target.value)}
                          required
                          dir="rtl"
                      />
                    </div>
                    <div className="relative pointer-events-auto">
                      <textarea
                          placeholder="اكتب رسالتك أو استفسارك هنا..."
                          maxLength={CONTACT_LIMITS.message}
                          className="w-full p-4 rounded-2xl border border-zinc-200 bg-zinc-50 focus:bg-white focus:border-lilac-soft focus:ring-4 focus:ring-lilac/10 transition-all outline-none text-zinc-900 placeholder:text-zinc-400 font-medium h-32 resize-none leading-relaxed cursor-text pointer-events-auto"
                          value={message}
                          onChange={(e) => setMessage(e.target.value)}
                          required
                      />
                    </div>
                    {sendFailed && (
                      <div role="alert" className="bg-rose-50 text-rose-700 p-3 rounded-2xl flex items-center gap-2 text-sm font-semibold">
                        <AlertCircle className="w-4 h-4 shrink-0" />
                        <span>لم تُرسَل رسالتك. تحقّق من الاتصال وأعد المحاولة.</span>
                      </div>
                    )}
                    <button 
                        type="submit"
                        disabled={isSending}
                        className="bg-slate-900 text-white p-4 rounded-2xl font-bold flex items-center justify-center gap-2 hover:bg-slate-800 disabled:opacity-70 disabled:bg-slate-800 active:scale-[0.98] transition-all mt-2"
                    >
                        {isSending ? 'جاري الإرسال...' : 'إرسال الرسالة'}
                        {!isSending && <Send className="w-4 h-4 rtl:-scale-x-100" />}
                    </button>
                </form>
            )}
          </motion.div>
        )}
      </AnimatePresence>
    </>
  );
}
