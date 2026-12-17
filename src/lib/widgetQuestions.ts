/**
 * Android Home Screen widgets: the page hands the public Qawl Fasl questions it has already loaded to the app
 * (TebyanWidgetsPlugin.java), which leaves the sensitive ones out. A no-op everywhere else.
 */
import type { QawlFaslQuestion } from '../components/tabs/QawlFasl/types';

export function publishWidgetQuestions(questions: QawlFaslQuestion[], english: boolean): void {
  if (typeof window === 'undefined') return;
  const plugin = (window as any).Capacitor?.Plugins?.TebyanWidgets;
  if (!plugin?.publish || questions.length === 0) return;
  void Promise.resolve(plugin.publish({
    english,
    questions: questions.map(q => ({
      id: q.id,
      question: q.question || q.title || '',
      quickSummary: q.quickSummary || '',
      category: q.category || '',
      riskLevel: q.riskLevel || '',
      isDailyPick: Boolean((q as { isDailyPick?: boolean }).isDailyPick),
    })),
  })).catch(() => {});
}
