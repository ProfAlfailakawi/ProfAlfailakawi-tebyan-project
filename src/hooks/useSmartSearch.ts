import { useState, useEffect, useRef, useCallback } from 'react';
import { proxyGenerateContent } from '../lib/aiProxy';

// Same text → same suggestion: never pay for (or wait on) the model twice in one visit.
const suggestionCache = new Map<string, string>();

export function useSmartSearch(searchValue: string, minLength: number = 2, enabled: boolean = true) {
  const [smartSuggestion, setSmartSuggestion] = useState("");
  const [isSuggestionLoading, setIsSuggestionLoading] = useState(false);
  const latestInputRef = useRef(searchValue);
  const requestIdRef = useRef(0);

  useEffect(() => {
    latestInputRef.current = searchValue;
  }, [searchValue]);

  useEffect(() => {
    const currentText = searchValue.trim();
    if (!enabled || currentText.length < minLength) {
      requestIdRef.current += 1;
      setSmartSuggestion("");
      setIsSuggestionLoading(false);
      return;
    }

    const requestId = ++requestIdRef.current;
    const textForThisRequest = currentText;
    
    const known = suggestionCache.get(currentText);
    if (known !== undefined) {
      setSmartSuggestion(known && known !== currentText ? known : "");
      setIsSuggestionLoading(false);
      return;
    }

    setIsSuggestionLoading(true);

    const timer = window.setTimeout(async () => {
      try {
        const latestText = latestInputRef.current.trim();
        
        if (latestText !== textForThisRequest) return;
        
        const prompt = `أنت محرك إكمال وصياغة ذكي لموقع تربوي عربي.

مهمتك:
إعادة صياغة ما يكتبه المستخدم إلى سؤال بحث واضح وطبيعي.

القواعد:
- افهم السياق والمعنى.
- إذا أضاف المستخدم تفاصيل جديدة، أعد بناء الجملة كاملة.
- لا تعطِ جواباً أو نصيحة.
- لا تبحث في الإنترنت.
- لا تشرح.
- أخرج صياغة واحدة فقط.
- اجعلها قصيرة ومناسبة للبحث.
- افهم العامية الخليجية.
- صحح الأخطاء الإملائية تلقائياً.
- استخدم صياغة عامة، ولا تفترض أن الشخص ابن أو بنت المستخدم.

أمثلة:
شخص مراهق قريب مني يدخن
=> شخص مراهق قريب مني يدخن كيف أتصرف معه بطريقة صحيحة

مراهق قريب مني يدخن وبدا يتصرف بعنف
=> مراهق قريب مني يدخن وأصبح يتصرف بعنف كيف أتعامل معه تربوياً

شخص قريب مني لا يحافظ على الصلاة
=> شخص قريب مني لا يحافظ على الصلاة كيف أشجعه عليها بدون ضغط

أخرج JSON فقط:
{
  "refined_query": ""
}

نص المستخدم:
${latestText}`;

        const response = await proxyGenerateContent({
          model: "gemini-2.5-flash",
          contents: [{ role: 'user', parts: [{ text: prompt }] }],
          config: {
            responseMimeType: "application/json",
          },
          // اقتراح الصياغة أثناء الكتابة لا يفتح حوار الموافقة ولا يرسل شيئًا قبلها.
          consentMode: 'silent',
        });

        let suggestion = response.text?.trim() || "";
        
        try {
          const parsed = JSON.parse(suggestion);
          if (parsed && typeof parsed.refined_query === 'string') {
             suggestion = parsed.refined_query.trim();
          } else {
             suggestion = ""; // Fallback if no valid refined_query
          }
        } catch (e) {
          console.error("Failed to parse JSON for smart suggestion:", e, suggestion);
        }

        if (suggestionCache.size > 200) suggestionCache.clear();
        suggestionCache.set(latestText, suggestion);
        if (requestId !== requestIdRef.current) return;
        if (latestInputRef.current.trim() !== latestText) return;

        if (suggestion && suggestion !== latestText && suggestion.startsWith(latestText)) {
          setSmartSuggestion(suggestion);
        } else if (suggestion && suggestion !== latestText) {
          // If it doesn't strictly start with current string (e.g. rewrite), we can still use it.
          // The UI will handle how it renders.
          setSmartSuggestion(suggestion);
        } else {
          setSmartSuggestion("");
        }
      } catch (error: any) {
        if (error?.code === "AI_CONSENT_REQUIRED") {
          setSmartSuggestion("");
        } else if (error?.message === "AI_SERVICE_SUSPENDED") {
          setSmartSuggestion("عذراً، محرك الذكاء الاصطناعي يخضع للصيانة حالياً.");
        } else if (error?.message?.includes("ضغط") || error?.message?.includes("API_KEY_EXPIRED") || error?.message?.includes("منتهي")) {
          setSmartSuggestion("");
        } else {
          console.error("Smart search suggestion error:", error?.message || error);
        }
      } finally {
        if (requestId === requestIdRef.current) {
          setIsSuggestionLoading(false);
        }
      }
    }, 650);

    return () => clearTimeout(timer);
  }, [searchValue, minLength, enabled]);

  const cancelSuggestion = useCallback(() => {
    requestIdRef.current += 1;
    setIsSuggestionLoading(false);
    setSmartSuggestion("");
  }, []);

  return { smartSuggestion, isSuggestionLoading, setSmartSuggestion, cancelSuggestion };
}
