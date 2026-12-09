/**
 * Camera-denied hint. In the iOS app there is no browser: point to the system Settings path.
 * In the Mac app (mac = true) the path is macOS's: System Settings › Privacy & Security › Camera.
 */
export function cameraDeniedMessage(ar: boolean, native: boolean, mac = false): string {
  if (mac) {
    return ar
      ? 'يرجى السماح بالوصول إلى الكاميرا من «إعدادات النظام ‹ الخصوصية والأمن ‹ الكاميرا» ثم تفعيل Tebyan لتجربة الواقع المعزز.'
      : 'Please allow camera access in System Settings › Privacy & Security › Camera, then turn on Tebyan to experience AR.';
  }
  if (native) {
    return ar
      ? 'يرجى السماح بالوصول إلى الكاميرا من «الإعدادات ‹ Tebyan ‹ الكاميرا» لتجربة الواقع المعزز.'
      : 'Please allow camera access in Settings › Tebyan › Camera to experience AR.';
  }
  return ar
    ? 'يرجى السماح بالوصول للكاميرا في إعدادات المتصفح لتجربة الواقع المعزز.'
    : 'Please allow camera access in browser settings to experience AR.';
}
