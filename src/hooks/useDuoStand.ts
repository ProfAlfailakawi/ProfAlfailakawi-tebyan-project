import { useEffect, useState } from 'react';

/** «وضع الوقفة»: the app's shell sets html[data-duo-stand] and --duo-fold-top/bottom (DuoStand.swift). */
export function useDuoStand(): boolean {
  const read = () => typeof document !== 'undefined' && document.documentElement.hasAttribute('data-duo-stand');
  const [standing, setStanding] = useState(read);
  useEffect(() => {
    const on = () => setStanding(read());
    window.addEventListener('duo-stand', on);
    on();
    return () => window.removeEventListener('duo-stand', on);
  }, []);
  return standing;
}
