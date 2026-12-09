/**
 * True only inside the iOS app (Capacitor hosted mode), never on the website.
 * App Store guideline 4.8: the app keeps just the site's own email + password
 * sign-in, so third-party (Google) sign-in buttons are hidden there.
 */
export function isAppleNativeShell(): boolean {
  if (typeof window === 'undefined') return false;
  const cap = (window as any).Capacitor;
  return !!(cap?.isNativePlatform?.() && cap?.getPlatform?.() === 'ios');
}

/**
 * True only inside تبيان's Mac app (apple/macos/MacShell.swift sets `window.__tebyanMac`). The Mac shell answers
 * Capacitor's platform question with 'ios' so it shares the iPhone app's reviewed behaviour, so code that means
 * "an iPhone in the hand" (Duo markers, Settings paths) must ask this too.
 */
export function isMacShell(): boolean {
  if (typeof window === 'undefined') return false;
  return (window as any).__tebyanMac === true;
}
