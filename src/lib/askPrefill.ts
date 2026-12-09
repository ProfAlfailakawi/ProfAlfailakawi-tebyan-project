/**
 * A question typed in the Mac app's ask field, handed to the web «اسأل» when the native Ask screen is not shown
 * (apple/macos/MacWorkspace.swift). It only fills the field: nothing is sent until the person presses «تشغيل»,
 * and that press goes through the usual AI consent (src/lib/aiProxy.ts).
 */
export const ASK_PREFILL_MARK = '[PREFILL]';

export function readAskPrefill(value?: string): { text: string; prefillOnly: boolean } {
  if (value && value.startsWith(ASK_PREFILL_MARK)) return { text: value.slice(ASK_PREFILL_MARK.length), prefillOnly: true };
  return { text: value ?? '', prefillOnly: false };
}
