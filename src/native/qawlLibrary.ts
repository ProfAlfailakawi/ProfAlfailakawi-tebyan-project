import { collection, getDocs, query, where } from 'firebase/firestore';
import { db } from '../lib/firebase';
import { IS_DEMO_MODE } from '../lib/demoMode';
import { mockQuestions as fallbackMock } from '../components/tabs/QawlFasl/mockData';
import { loadDemoLibrary } from '../data/demoLibrary';
import type { QawlFaslQuestion } from '../components/tabs/QawlFasl/types';
import { mergeQawlLibrary, plain, visibleQawlLibrary } from './qawlMerge';

export { mergeQawlLibrary, plain };

export async function loadQawlLibrary(): Promise<{ questions: QawlFaslQuestion[]; demo: boolean }> {
  if (IS_DEMO_MODE) {
    const library = await loadDemoLibrary();
    return { questions: (library.length ? library : fallbackMock).map(plain), demo: true };
  }
  const snap = await getDocs(query(collection(db, 'qawl_fasl_questions'), where('status', '==', 'published')));
  const published = snap.docs.map((d) => ({ id: d.id, ...d.data() } as QawlFaslQuestion));
  const publicLibrary = published.length ? [] : await loadDemoLibrary();
  return { questions: visibleQawlLibrary(published, publicLibrary).map(plain), demo: false };
}
