import React from 'react';
import { useAuth } from './AuthProvider';
import { Navigate, useNavigate } from 'react-router-dom';
import { publishNativeNav } from '../native/nativeNav';
import { IS_DEMO_MODE } from '../lib/demoMode';

export default function AdminRoute({ children }: { children: React.ReactNode }) {
  const { user, profile, loading } = useAuth();
  const navigate = useNavigate();

  // تطبيق Apple: شاشات الإدارة تحصل على غلاف أصلي بوجهتين (الرئيسية + لوحة الإدارة) في كل حالاتها
  // (تحميل/غير مسجّل/غير مصرّح/مدير)، فلا تبقى بلا طريق عودة ولا تظهر وجهات الصفحة السابقة المعطّلة.
  // الصلاحية نفسها تبقى في هذا المكوّن وفي قواعد Firestore؛ هنا وجهات تنقّل فقط.
  const goHome = React.useRef(() => navigate('/'));
  goHome.current = () => navigate('/');
  React.useEffect(() => {
    publishNativeNav(
      {
        items: [
          { id: 'home', label: 'الرئيسية', symbol: 'house', tab: true },
          { id: 'admin', label: 'الإدارة', symbol: 'shield.lefthalf.filled', tab: true },
        ],
        active: 'admin',
        search: false,
      },
      { open: (id) => { if (id === 'home') goHome.current(); } },
    );
    return () => publishNativeNav(null);
  }, []);

  // العرض: شاشات الإدارة تُفتح ببيانات نموذجية فقط، بلا حساب ولا Firestore.
  if (IS_DEMO_MODE) return <>{children}</>;

  console.log("AdminRoute Check:", { user: user?.email, profile, loading });

  const isAdmin = profile?.role === 'admin' || user?.uid === 'VfYbpLBoYFQGoVyBVOlMfVCESdm1' || user?.email?.toLowerCase() === 'ah_f@hotmail.com' || user?.email?.toLowerCase().includes('alfailakawidrahmad') || user?.email?.toLowerCase().includes('dr.ahmad');

  if (loading) return <div className="p-10 text-center font-bold text-slate-500">جاري التحقق من صلاحياتك... (لحظات)</div>;
  
  if (!user) {
    return <div className="min-h-dvh p-10 text-center font-sans" dir="rtl">
      <h2 className="text-xl font-bold text-red-500 mb-4">لم تسجّل دخولك بعد.</h2>
      <p>يُرجى تسجيل الدخول للمتابعة.</p>
      <p className="mt-6"><a href="/" className="inline-flex min-h-[44px] items-center rounded-xl border border-slate-300 px-5 font-bold underline">العودة للرئيسية</a></p>
    </div>;
  }

  if (!isAdmin) {
    return <div className="min-h-dvh p-10 text-center font-sans" dir="rtl">
      <h2 className="text-xl font-bold text-red-500 mb-4">غير مصرّح لك بالدخول</h2>
      <p>البريد الإلكتروني: <span dir="ltr">{user?.email}</span></p>
      <p>الدور: {profile?.role === 'admin' ? 'مدير' : profile?.role === 'user' ? 'مستخدم' : profile?.role}</p>
      <p>صلاحية المشرف: {isAdmin ? 'نعم' : 'لا'}</p>
      <p className="mt-6"><a href="/" className="inline-flex min-h-[44px] items-center rounded-xl border border-slate-300 px-5 font-bold underline">العودة للرئيسية</a></p>
    </div>;
  }

  return <>{children}</>;
}
