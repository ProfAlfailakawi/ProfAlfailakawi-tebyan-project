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

/**
 * The native «اسأل» screen's style picker (apple/…/TebyanLogic.swift TAskModes): `[MODE:story]` ahead of the context
 * opens the door on that style. It always travels with the prefill mark, so the style's field is filled and nothing runs.
 */
export const ASK_MODE_MARK = '[MODE:';

export function readAskMode(value?: string): { mode?: string; rest?: string } {
  const m = value ? /^\[MODE:([a-z]{1,20})\]/.exec(value) : null;
  if (!m) return { rest: value };
  return { mode: m[1], rest: value!.slice(m[0].length) };
}
