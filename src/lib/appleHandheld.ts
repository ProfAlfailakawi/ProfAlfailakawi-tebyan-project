/**
 * «iPhone in the hand»: an iPhone/iPod user agent, or the iOS app (Capacitor reports 'ios').
 * The Mac app also answers 'ios' (apple/macos/MacShell.swift) but is a resizable desktop window, never a Duo:
 * its marker `window.__tebyanMac` excludes it, so a small Mac window never gets data-device="duo".
 */
type Env = { navigator?: { userAgent?: string }; Capacitor?: { getPlatform?: () => string }; __tebyanMac?: boolean };

export function isAppleHandheld(env: Env = (typeof window === 'undefined' ? {} : (window as unknown as Env))): boolean {
  try {
    if (env.__tebyanMac === true) return false;
    return /iPhone|iPod/.test(env.navigator?.userAgent ?? '') || env.Capacitor?.getPlatform?.() === 'ios';
  } catch {
    return false;
  }
}
