import { KnowledgeMemoryService } from '../services/knowledgeMemoryService';

/**
 * تشغيل «المستشار»: نفس السطر ونفس التعليمات ونفس ذاكرة الأفكار التي يستعملها `OracleTab`،
 * في موضع واحد تقرؤه الشاشة على الويب والشاشة الأصلية في تطبيق Apple (src/native/NativeBridge.tsx)،
 * فلا تتفرّق البرومبتات بين نسختين.
 */
export async function runOracle(input: string, persona: string, language: 'ar' | 'en'): Promise<string> {
  const promptInstructed = `${input}\n\nيرجى تقديم الإجابة في نقاط قصيرة ومباشرة وفقرات صغيرة جداً لتسهيل القراءة على الهاتف.`;
  const res = await KnowledgeMemoryService.processUnderstanding(
    promptInstructed,
    `أنت مستشار خبير (شخصية: ${persona}). قدم استشارة شاملة وعميقة ومباشرة.`,
    { temperature: 0.7 },
    async (prompt) => {
      const { universalOracle } = await import('../services/gemini');
      return (await universalOracle(prompt, persona, language)) || '';
    },
  );
  return res.text || '';
}
