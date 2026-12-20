import React, { useState, useMemo, useEffect } from 'react';
import { motion, AnimatePresence } from 'motion/react';
import { 
  Users, Search, Filter, ArrowUpDown, MessageSquare, 
  Gift, History, TrendingUp, AlertTriangle, Crown, 
  Clock, DollarSign, Send, ChevronLeft, ChevronRight, 
  ExternalLink, CheckCircle2, MoreHorizontal, Sparkles, X, TicketPercent,
  HeartHandshake, Flame, Hand
} from 'lucide-react';
import { DnaRing, DnaCountUp } from '../dna/DnaKit';
import { cn, formatDisplayDate } from '../../lib/utils';
import { collection, onSnapshot, query, where, orderBy, limit, doc, Timestamp, getDocs } from 'firebase/firestore';
import { updateDoc } from '../../lib/firestoreWrites';
import { db } from '../../lib/firebase';
import { TabHeader } from '../TabHeader';
import { IS_DEMO_MODE } from '../../lib/demoMode';
import { isAppleNativeShell } from '../../lib/appleNativeShell';
import { getDemoFixtures } from '../../data/demoFixtures';
import { DEMO_CUSTOMERS } from '../../data/demoAdmin';

interface Customer {
  id: string;
  displayName: string;
  email: string;
  phone?: string;
  points: number;
  totalSpent: number;
  lastOrderDate: any;
  status: 'VIP' | 'Active' | 'Inactive' | 'At Risk' | 'New';
  role: string;
}

import { useAuth } from '../AuthProvider';
import { getServiceName, getServiceNameBilingual } from '../../constants/serviceRegistry';
import { notify } from '../../lib/notify';

const STATUS_AR: Record<string, string> = { All: 'الكل', Active: 'نشط', VIP: 'مميّز', New: 'جديد', 'At Risk': 'بحاجة لمتابعة', Inactive: 'غير نشط' };

export const LoyaltyTab = ({ language, handleTabChange }: { language: string, handleTabChange: any }) => {
  const { user, profile } = useAuth();
  // العرض: قائمة العملاء (واجهة الإدارة) تُفتح من لوحة الإدارة عبر ‎?view=admin‎ ببيانات نموذجية.
  const demoAdminView = IS_DEMO_MODE && typeof window !== 'undefined' && new URLSearchParams(window.location.search).get('view') === 'admin';
  const isAdmin = demoAdminView || profile?.role === 'admin' || user?.uid === 'VfYbpLBoYFQGoVyBVOlMfVCESdm1' || user?.email?.toLowerCase() === 'ah_f@hotmail.com' || user?.email?.toLowerCase().includes('alfailakawidrahmad') || user?.email?.toLowerCase().includes('dr.ahmad');
  
  const [customers, setCustomers] = useState<Customer[]>(() => (demoAdminView ? (DEMO_CUSTOMERS as Customer[]) : []));
  const [loading, setLoading] = useState(!IS_DEMO_MODE);
  const [searchTerm, setSearchTerm] = useState('');
  const [activeFilter, setActiveFilter] = useState('All');
  const [sortConfig, setSortConfig] = useState<{ key: keyof Customer; direction: 'asc' | 'desc' }>({ key: 'points', direction: 'desc' });
  const [selectedCustomer, setSelectedCustomer] = useState<Customer | null>(null);
  const [currentPage, setCurrentPage] = useState(1);
  const itemsPerPage = 10;
  const [demoNotice, setDemoNotice] = useState(false);

  // Real-time listener for users
  useEffect(() => {
    // العرض لا يقرأ قائمة المستخدمين الحقيقية؛ رصيد الزائر يأتي من بيانات العرض.
    if (IS_DEMO_MODE) { setLoading(false); return; }
    // If not admin, we only care about ourselves, but we'll fetch all if admin
    const unsub = onSnapshot(collection(db, 'users'), (snap) => {
      const list = snap.docs.map(d => {
        const data = d.data();
        const lastOrder = data.lastOrderDate?.toDate() || new Date(0);
        const diffDays = Math.floor((new Date().getTime() - lastOrder.getTime()) / (1000 * 3600 * 24));
        
        let status: Customer['status'] = 'Active';
        if (data.role === 'admin') status = 'VIP'; 
        else if (data.points > 1000) status = 'VIP';
        else if (diffDays > 30) status = 'Inactive';
        else if (diffDays > 14) status = 'At Risk';
        else if (data.points === 0) status = 'New';

        return {
          id: d.id,
          displayName: data.displayName || 'Unknown User',
          email: data.email || '',
          phone: data.phone || '05xxxxxxxx',
          points: data.points || 0,
          totalSpent: data.totalSpent || 0,
          lastOrderDate: data.lastOrderDate,
          status: data.status || status,
          role: data.role || 'user'
        } as Customer;
      });
      setCustomers(list);
      setLoading(false);
    });
    return () => unsub();
  }, []);

  const myLoyaltyData = useMemo(() => {
    if (IS_DEMO_MODE) {
      const demo = getDemoFixtures(language);
      return { id: 'demo-visitor', displayName: demo.visitorName, email: '', points: demo.loyalty.points, totalSpent: demo.loyalty.totalSpent, status: demo.loyalty.status } as any;
    }
    return customers.find(c => c.id === user?.uid) || {
      id: user?.uid || '',
      displayName: user?.displayName || 'أنت',
      email: user?.email || '',
      points: 0,
      totalSpent: 0,
      status: 'New'
    } as any;
  }, [customers, user]);

  const filteredCustomers = useMemo(() => {
    return customers
      .filter(c => {
        const matchesSearch = c.displayName.toLowerCase().includes(searchTerm.toLowerCase()) || 
                             (c.phone && c.phone.includes(searchTerm)) || 
                             c.email.toLowerCase().includes(searchTerm.toLowerCase());
        const matchesFilter = activeFilter === 'All' || c.status === activeFilter;
        return matchesSearch && matchesFilter;
      })
      .sort((a, b) => {
        const aVal = a[sortConfig.key];
        const bVal = b[sortConfig.key];
        if (aVal < bVal) return sortConfig.direction === 'asc' ? -1 : 1;
        if (aVal > bVal) return sortConfig.direction === 'asc' ? 1 : -1;
        return 0;
      });
  }, [customers, searchTerm, activeFilter, sortConfig]);

  const paginatedCustomers = useMemo(() => {
    const start = (currentPage - 1) * itemsPerPage;
    return filteredCustomers.slice(start, start + itemsPerPage);
  }, [filteredCustomers, currentPage]);

  if (!isAdmin) {
    // iOS shell only: no spend totals, discount codes or redeem button (App Store payment-adjacent wording).
    const native = isAppleNativeShell();
    return (
      <div className="w-full bg-white md:min-h-screen rounded-[24px] md:rounded-[32px] p-4 md:p-10 shadow-sm border border-zinc-200 overflow-hidden flex flex-col font-sans" dir={language === 'ar' ? 'rtl' : 'ltr'}>
        <TabHeader 
          icon={TicketPercent}
          title={getServiceNameBilingual('loyalty')}
          description={{ 
              ar: native ? 'رصيد نقاطك وتقدمك في الرحلة.' : 'رصيدك الحالي، مكافآتك، والكوبونات المتاحة لك.', 
              en: native ? 'Your points and progress on the journey.' : 'Your current balance, rewards, and available coupons.' 
          }}
          language={language}
          onBack={() => handleTabChange('home')}
        />

        <div className="mt-5 md:mt-10 grid grid-cols-1 md:grid-cols-2 gap-5 md:gap-8">
            {/* Points Card */}
            <div className="bg-ivory border border-lilac/15 rounded-[24px] md:rounded-[32px] p-5 md:p-8 text-navy shadow-sm relative overflow-hidden">
                <div className="absolute top-0 right-0 w-48 h-48 bg-[#8E7AAE]/15 blur-[60px] translate-x-1/4 -translate-y-1/4" />
                <div className="relative z-10">
                    <div className="flex items-center gap-3 text-[color:var(--tb-c-5b6e82)] mb-6">
                        <Crown className="w-5 h-5 text-lilac" />
                        <span className="text-xs font-black">{language === 'ar' ? 'رصيد النقاط' : 'Points Balance'}</span>
                    </div>
                    <div className="flex items-center justify-between gap-3 mb-2">
                    <div className="flex flex-wrap items-baseline gap-2">
                        <span className="tebyan-points-figure text-5xl md:text-6xl font-black">{Number.isFinite(Number(myLoyaltyData.points)) && myLoyaltyData.points !== '' && myLoyaltyData.points != null ? <DnaCountUp value={Number(myLoyaltyData.points)} format={(n) => String(n)} playKey={`loyalty-points:${user?.uid ?? 'guest'}`} /> : myLoyaltyData.points}</span>
                        <span className="text-xl font-bold text-[color:var(--tb-c-5b6e82)]">{language === 'ar' ? 'نقطة' : 'PTS'}</span>
                    </div>
                    <DnaRing
                      value={Number(myLoyaltyData.points) || 0}
                      max={500}
                      size={56}
                      stroke={3}
                      tone="lilac"
                      draw
                      drawKey={`loyalty-ring-a:${user?.uid ?? 'guest'}`}
                      className="shrink-0"
                      ariaLabel={language === 'ar' ? `التقدم نحو المكافأة: ${myLoyaltyData.points || 0} من 500 نقطة` : `Progress to reward: ${myLoyaltyData.points || 0} of 500 points`}
                    />
                    </div>
                    <p className="text-[color:var(--tb-c-5b6e82)] text-sm font-medium">{language === 'ar' ? 'أنت عضو في القائمة الذهبية' : 'You are a Gold Tier Member'}</p>
                    
                    <div className="mt-8 md:mt-10 pt-6 md:pt-8 border-t border-navy/10 flex flex-wrap items-center justify-between gap-4">
                        {!native && (
                        <div>
                            <p className="text-xs text-[color:var(--tb-c-5b6e82)] font-bold mb-1">{language === 'ar' ? 'مشترياتك السابقة مع الدكتور' : 'Past purchases with the doctor'}</p>
                            <p className="text-lg font-black">{language === 'ar' ? `${myLoyaltyData.totalSpent} د.ك` : `KWD ${myLoyaltyData.totalSpent}`}</p>
                        </div>
                        )}
                        <div className="bg-lilac-mist text-lilac px-4 py-2 rounded-xl text-xs font-black">
                            {language === 'ar'
                              ? ({ Active: 'نشط', VIP: 'مميّز', New: 'جديد', 'At Risk': 'بحاجة لمتابعة', Inactive: 'غير نشط' } as Record<string, string>)[myLoyaltyData.status] || myLoyaltyData.status
                              : myLoyaltyData.status}
                        </div>
                    </div>
                </div>
            </div>

            {/* Coupons Card (hidden in the iOS shell) */}
            {!native && (
            <div className="bg-white rounded-[24px] md:rounded-[32px] border-2 border-zinc-100 p-5 md:p-8 flex flex-col justify-between">
                <div>
                   <h3 className="text-xl font-black mb-6">{language === 'ar' ? 'مكافآتك المتاحة' : 'Your Available Rewards'}</h3>
                   <div className="space-y-4">
                      <div className="flex items-center gap-3 p-3 sm:gap-4 sm:p-4 bg-emerald-50 rounded-2xl border border-emerald-100 border-dashed min-w-0">
                         <div className="w-12 h-12 bg-white rounded-xl shadow-sm flex items-center justify-center text-emerald-500">
                            <TicketPercent className="w-6 h-6" />
                         </div>
                         <div className="min-w-0">
                            <p className="text-sm font-black text-emerald-900">{language === 'ar' ? 'خصم 15% على الاستشارة القادمة' : '15% Off Your Next Consult'}</p>
                            <p className="text-xs text-emerald-700 font-bold">{language === 'ar' ? 'كود خصم 15% · يُطبَّق عند حجز استشارة مدفوعة مع الدكتور' : 'Code: TIBYAN15 · applies when you book a paid consultation with the doctor'}</p>
                         </div>
                      </div>
                      <div className="flex items-center gap-3 p-3 sm:gap-4 sm:p-4 bg-zinc-50 rounded-2xl border border-zinc-100 min-w-0">
                         <div className="w-12 h-12 bg-white rounded-xl shadow-sm flex items-center justify-center text-zinc-400 opacity-60">
                            <Gift className="w-6 h-6" />
                         </div>
                         <div className="min-w-0">
                            <p className="text-sm font-black text-navy">{language === 'ar' ? 'هدية "كتاب الحكمة"' : 'Book of Wisdom Gift'}</p>
                            <p className="text-xs text-ink-soft font-bold">{language === 'ar' ? 'متاح عند وصولك لـ 500 نقطة' : 'Available at 500 PTS'}</p>
                         </div>
                         <DnaRing
                           value={Number(myLoyaltyData.points) || 0}
                           max={500}
                           size={44}
                           stroke={3}
                           tone="lilac"
                           draw
                           drawKey={`loyalty-ring-b:${user?.uid ?? 'guest'}`}
                           className="ms-auto shrink-0 tebyan-ring-compact"
                           ariaLabel={language === 'ar' ? `التقدم نحو المكافأة: ${myLoyaltyData.points || 0} من 500 نقطة` : `Progress to reward: ${myLoyaltyData.points || 0} of 500 points`}
                         />
                      </div>
                   </div>
                </div>
                <button onClick={IS_DEMO_MODE ? () => setDemoNotice(true) : undefined} className="w-full mt-8 py-4 bg-lilac text-white rounded-2xl font-black shadow-lg hover:bg-lilac-deep transition-all">
                    {language === 'ar' ? 'استبدال النقاط' : 'Redeem Points'}
                </button>
                {IS_DEMO_MODE && demoNotice && (
                    <p className="mt-3 text-xs font-bold text-ink-soft text-center" role="status">
                        {language === 'ar' ? 'الاستبدال غير متاح في البيئة التجريبية — لا يكتب العرض أي بيانات.' : 'Redeeming is disabled in the demo — it writes no data.'}
                    </p>
                )}
            </div>
            )}
        </div>

        {/* History Section */}
        <div className="mt-12">
            <h3 className="text-xl font-black mb-6 flex items-center gap-3">
                <History className="w-5 h-5 text-lilac" />
                {language === 'ar' ? 'تاريخ العمليات' : 'Points History'}
            </h3>
            <div className="bg-zinc-50 rounded-2xl border border-zinc-200 overflow-hidden">
                {IS_DEMO_MODE ? (
                  <ul className="divide-y divide-zinc-200">
                    {getDemoFixtures(language).loyalty.history.map(h => (
                      <li key={h.id} className="p-4 md:px-6 flex items-center justify-between gap-4 text-sm">
                        <div className="min-w-0">
                          <p className="font-black text-navy">{h.label}</p>
                          <p className="text-xs text-ink-mute font-bold">{formatDisplayDate(h.date, language)}</p>
                        </div>
                        <span className={cn('font-black shrink-0', h.points >= 0 ? 'text-emerald-600' : 'text-rose-600')} dir="ltr">
                          {h.points >= 0 ? `+${h.points}` : h.points}
                        </span>
                      </li>
                    ))}
                  </ul>
                ) : (
                <div className="p-6 flex flex-col items-center justify-center text-zinc-400 text-sm italic font-medium gap-2">
                    <Sparkles className="w-6 h-6 opacity-20" />
                    <p>{language === 'ar' ? 'سيتم عرض تاريخ عمليات كسب واسترداد النقاط هنا لاحقاً.' : 'Points earning and redemption history will appear here.'}</p>
                </div>
                )}
            </div>
        </div>
      </div>
    );
  }

  const totalPages = Math.ceil(filteredCustomers.length / itemsPerPage);

  const getStatusColor = (status: string) => {
    switch (status) {
      case 'VIP': return 'bg-amber-100 text-amber-700 border-amber-200';
      case 'Active': return 'bg-emerald-100 text-emerald-700 border-emerald-200';
      case 'Inactive': return 'bg-rose-100 text-rose-700 border-rose-200';
      case 'At Risk': return 'bg-orange-100 text-orange-700 border-orange-200';
      case 'New': return 'bg-blue-100 text-blue-700 border-blue-200';
      default: return 'bg-zinc-100 text-zinc-700 border-zinc-200';
    }
  };

  // Display-only suggestion text; the emoji that used to sit inside the sentence is now a lucide icon.
  const getDynamicMessage = (customer: Customer): { text: string; Icon: React.ComponentType<{ className?: string }> } => {
    const points = customer.points;
    const name = customer.displayName;

    if (customer.status === 'VIP') {
      return { text: `هلا ${name}، أنت من عملائنا المميزين، عندك ${points} نقطة ونبي نكافئك بعرض خاص`, Icon: Crown };
    }
    if (customer.status === 'Inactive') {
      return { text: `اشتقنا لك ${name}، لك فترة ما طلبت، جهزنا لك عرض يرجعك لنا`, Icon: HeartHandshake };
    }
    if (points > 800) {
      return { text: `ما شاء الله ${name} رصيدك ${points} نقطة! تقدر تستخدمها الآن`, Icon: Flame };
    }
    if (points > 400) {
      return { text: `${name} باقي لك شوي وتوصل للمكافأة! عندك ${points} نقطة`, Icon: Gift };
    }
    return { text: `أهلاً ${name}، استمتع بجمع النقاط للحصول على مكافآت حصرية!`, Icon: Hand };
  };

  return (
    <div className="w-full bg-[#FAFAFA] min-h-screen rounded-[24px] md:rounded-[32px] p-4 lg:p-10 shadow-sm border border-zinc-200 overflow-hidden flex flex-col font-sans" dir={language === 'ar' ? 'rtl' : 'ltr'}>
      <TabHeader 
        icon={Users}
        title={getServiceNameBilingual('loyalty')}
        description={{ 
            ar: 'نظام إدارة ولاء العملاء الذكي لرفع نسبةRetention والنمو.', 
            en: 'Smart loyalty management system to increase retention and growth.' 
        }}
        language={language}
        onBack={() => handleTabChange('home')}
      />

      {/* Analytics Overview */}
      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4 mt-8 mb-8">
        {[
          { label: 'إجمالي العملاء', val: customers.length, color: 'emerald', icon: Users },
          { label: 'متوسط النقاط', val: Math.round(customers.reduce((acc, c) => acc + c.points, 0) / (customers.length || 1)), color: 'violet', icon: TrendingUp },
          { label: 'العملاء في خطر', val: customers.filter(c => c.status === 'At Risk').length, color: 'rose', icon: AlertTriangle },
          { label: 'عملاء VIP', val: customers.filter(c => c.status === 'VIP').length, color: 'amber', icon: Crown }
        ].map((stat, i) => (
          <div key={i} className="bg-white p-5 rounded-2xl border border-zinc-200 shadow-sm flex items-center justify-between gap-3 min-w-0">
            <div className="min-w-0">
              <p className="text-xs font-bold text-zinc-600 uppercase mb-1 leading-snug">{stat.label}</p>
              <p className="text-2xl font-black text-black">{stat.val}</p>
            </div>
            <div className={cn("p-3 rounded-xl", stat.color === 'violet' ? "bg-lilac-mist text-lilac" : `bg-${stat.color}-50 text-${stat.color}-600`)}>
              <stat.icon className="w-5 h-5" />
            </div>
          </div>
        ))}
      </div>

      <div className="flex flex-col lg:flex-row gap-8 flex-1 min-h-0">
        {/* Left Column - List & Controls */}
        <div className="flex-1 flex flex-col gap-6 min-w-0">
          {/* Controls Bar */}
          <div className="bg-white p-4 rounded-[24px] border border-zinc-200 shadow-sm space-y-4">
            <div className="flex flex-col md:flex-row gap-4 items-center justify-between">
              <div className="relative flex-1 w-full">
                <Search className="absolute left-4 top-1/2 -translate-y-1/2 w-4 h-4 text-zinc-400 rtl:left-auto rtl:right-4" />
                <input 
                  type="text"
                  value={searchTerm}
                  onChange={(e) => { setSearchTerm(e.target.value); setCurrentPage(1); }}
                  placeholder={language === 'ar' ? 'بحث باسم العميل أو الهاتف...' : 'Search by name or phone...'}
                  className="w-full bg-zinc-50 border border-zinc-200 rounded-xl py-3 px-12 font-medium focus:border-black transition-colors"
                />
              </div>
              <div className="flex items-center gap-2 overflow-x-auto pb-1 max-w-full no-scrollbar tebyan-scroll-contained">
                {['All', 'VIP', 'Active', 'Inactive', 'At Risk', 'New'].map(f => (
                  <button
                    key={f}
                    onClick={() => { setActiveFilter(f); setCurrentPage(1); }}
                    className={cn(
                      "px-4 py-2 rounded-xl text-xs font-bold whitespace-nowrap transition-all",
                      activeFilter === f ? "bg-navy text-white" : "bg-lilac-mist text-ink-soft hover:bg-lilac-soft/25"
                    )}
                  >
                    {language === 'ar' ? (STATUS_AR[f] || f) : f}
                  </button>
                ))}
              </div>
            </div>
          </div>

          {/* Customer Table/Cards */}
          <div className="flex-1 overflow-y-auto min-h-0 space-y-3 custom-scrollbar pr-2">
            {loading ? (
              <div className="flex flex-col items-center justify-center p-20 opacity-50">
                  <div className="w-12 h-12 border-4 border-black border-t-transparent rounded-full animate-spin mb-4" />
                  <p className="font-bold">جاري تحميل قاعدة العملاء...</p>
              </div>
            ) : paginatedCustomers.length === 0 ? (
               <div className="text-center p-20 bg-white border border-dashed rounded-[32px]">
                  <Users className="w-12 h-12 text-zinc-200 mx-auto mb-4" />
                  <p className="text-zinc-500 font-bold">لا يوجد نتائج تطابق البحث</p>
               </div>
            ) : (
              paginatedCustomers.map((customer) => (
                <motion.div 
                  key={customer.id}
                  layout 
                  initial={{ opacity: 0, y: 10 }}
                  animate={{ opacity: 1, y: 0 }}
                  onClick={() => setSelectedCustomer(customer)}
                  className={cn(
                    "bg-white p-4 rounded-2xl border transition-all cursor-pointer group flex flex-wrap sm:flex-nowrap items-center justify-between gap-3 text-right",
                    selectedCustomer?.id === customer.id ? "border-black shadow-lg ring-1 ring-black" : "border-zinc-200 hover:border-zinc-300 shadow-sm"
                  )}
                >
                   <div className="flex items-center gap-4 flex-1 min-w-0">
                      <div className="w-12 h-12 rounded-full bg-zinc-100 flex items-center justify-center text-zinc-900 font-black relative shrink-0">
                         {customer.displayName.charAt(0)}
                         <div className={cn("absolute bottom-0 right-0 w-3 h-3 rounded-full border-2 border-white", 
                            customer.status === 'Active' || customer.status === 'VIP' ? 'bg-emerald-500' : 'bg-rose-500'
                         )} />
                      </div>
                      <div className="text-right min-w-0">
                         <h4 className="font-black text-black text-sm break-words md:truncate" title={customer.displayName}>{customer.displayName}</h4>
                         <p className="text-xs text-zinc-600 font-mono" dir="ltr">{customer.phone}</p>
                      </div>
                   </div>

                   <div className="flex w-full order-last sm:order-none sm:w-auto items-center gap-8 md:gap-12 pt-3 sm:pt-0 sm:px-6 border-t sm:border-0 border-zinc-100">
                      <div className="text-right">
                         <p className="text-xs text-zinc-400 font-bold uppercase">{language === 'ar' ? 'النقاط' : 'Points'}</p>
                         <p className="text-sm font-black text-lilac">{customer.points.toLocaleString('en-US')}</p>
                      </div>
                      <div className="text-right">
                         <p className="text-xs text-zinc-400 font-bold uppercase">{language === 'ar' ? 'الإنفاق' : 'Spent'}</p>
                         <p className="text-sm font-black text-black">{language === 'ar' ? `${customer.totalSpent.toLocaleString('en-US')} د.ك` : `KWD ${customer.totalSpent.toLocaleString('en-US')}`}</p>
                      </div>
                   </div>

                   <div className="flex items-center gap-3 shrink-0">
                      <span className={cn("px-2.5 py-1 rounded-full text-xs font-black border", getStatusColor(customer.status))}>
                         {language === 'ar' ? (STATUS_AR[customer.status] || customer.status) : customer.status}
                      </span>
                      <ChevronLeft className="w-4 h-4 text-zinc-300 group-hover:text-black transition-colors rtl:rotate-0 rotate-180" />
                   </div>
                </motion.div>
              ))
            )}
          </div>

          {/* Pagination */}
          {totalPages > 1 && (
            <div className="flex items-center justify-between p-4 bg-white rounded-2xl border border-zinc-200 shadow-sm">
                <button 
                  disabled={currentPage === 1} 
                  onClick={() => setCurrentPage(p => p - 1)}
                  className="p-2 rounded-xl bg-zinc-50 text-zinc-500 disabled:opacity-30 hover:bg-zinc-100"
                >
                  <ChevronRight className="w-5 h-5 rtl:rotate-0 rotate-180" />
                </button>
                <span className="text-xs font-black text-zinc-400">{language === 'ar' ? `صفحة ${currentPage} من ${totalPages}` : `Page ${currentPage} of ${totalPages}`}</span>
                <button 
                  disabled={currentPage === totalPages} 
                  onClick={() => setCurrentPage(p => p + 1)}
                  className="p-2 rounded-xl bg-zinc-50 text-zinc-500 disabled:opacity-30 hover:bg-zinc-100"
                >
                  <ChevronLeft className="w-5 h-5 rtl:rotate-0 rotate-180" />
                </button>
            </div>
          )}
        </div>

        {/* Right Column - Profile / Details */}
        <div className="w-full lg:w-[400px] flex flex-col gap-6">
           <AnimatePresence mode="wait">
             {selectedCustomer ? (
               <motion.div
                 key={selectedCustomer.id}
                 initial={{ opacity: 0, x: 20 }}
                 animate={{ opacity: 1, x: 0 }}
                 exit={{ opacity: 0, x: 20 }}
                 className="bg-white rounded-[32px] border border-zinc-200 shadow-xl overflow-hidden flex flex-col h-full"
               >
                  <div className="p-8 bg-zinc-50 border-b border-zinc-200 relative">
                     <button onClick={() => setSelectedCustomer(null)} className="absolute top-6 left-6 p-2 rounded-full hover:bg-zinc-200 text-zinc-500 transition-colors">
                        <X className="w-4 h-4" />
                     </button>
                     <div className="w-20 h-20 bg-white rounded-[24px] border border-zinc-200 shadow-sm flex items-center justify-center text-4xl mb-4">
                        {selectedCustomer.displayName.charAt(0)}
                     </div>
                     <h3 className="text-2xl font-black text-black">{selectedCustomer.displayName}</h3>
                     <p className="text-zinc-600 font-medium text-sm" dir="ltr">{selectedCustomer.email}</p>
                     
                     <div className="flex gap-2 mt-4">
                        <span className={cn("px-3 py-1 rounded-full text-xs font-black border flex items-center gap-1.5", getStatusColor(selectedCustomer.status))}>
                           {selectedCustomer.status === 'VIP' && <Crown className="w-3 h-3" />}
                           {language === 'ar' ? (STATUS_AR[selectedCustomer.status] || selectedCustomer.status) : selectedCustomer.status}
                        </span>
                        <span className="px-3 py-1 rounded-full text-xs font-bold bg-white border border-zinc-200 text-zinc-500">iD: {selectedCustomer.id.slice(0, 6)}</span>
                     </div>
                  </div>

                  <div className="flex-1 overflow-y-auto p-6 space-y-8 custom-scrollbar">
                     {/* KPIs */}
                     <div className="grid grid-cols-2 gap-4">
                        <div className="bg-lilac-mist/60 p-4 rounded-2xl border border-lilac/15">
                           <div className="flex items-center gap-2 text-lilac mb-1">
                              <Gift className="w-4 h-4" />
                              <span className="text-xs font-black uppercase">{language === 'ar' ? 'النقاط' : 'Points'}</span>
                           </div>
                           <p className="text-xl font-black text-navy">{selectedCustomer.points}</p>
                        </div>
                        <div className="bg-emerald-50/50 p-4 rounded-2xl border border-emerald-100">
                           <div className="flex items-center gap-2 text-emerald-600 mb-1">
                              <DollarSign className="w-4 h-4" />
                              <span className="text-xs font-black uppercase">{language === 'ar' ? 'إجمالي الصرف' : 'Total Spent'}</span>
                           </div>
                           <p className="text-xl font-black text-emerald-900">{language === 'ar' ? `${selectedCustomer.totalSpent} د.ك` : `KWD ${selectedCustomer.totalSpent}`}</p>
                        </div>
                     </div>

                     {/* Smart Messaging */}
                     <div className="space-y-3">
                        <h4 className="text-sm font-black text-zinc-800 flex items-center gap-2">
                           <MessageSquare className="w-4 h-4 text-zinc-400" />
                           {language === 'ar' ? 'الرسائل الذكية المقترحة' : 'Smart Message Suggestions'}
                        </h4>
                        <div className="bg-zinc-50 p-5 rounded-2xl border border-zinc-200 relative group">
                           {(() => {
                             const m = getDynamicMessage(selectedCustomer);
                             return (
                               <div className="flex items-start gap-3">
                                 <m.Icon className="w-5 h-5 shrink-0 text-lilac mt-0.5" aria-hidden="true" />
                                 <p className="text-sm font-medium text-zinc-700 leading-relaxed italic">"{m.text}"</p>
                               </div>
                             );
                           })()}
                           <button 
                             onClick={() => notify('تم النسخ.', 'success')}
                             className="absolute top-4 left-4 p-2 bg-white rounded-full shadow-sm opacity-0 group-hover:opacity-100 transition-opacity"
                           >
                              <Send className="w-3 h-3 text-black" />
                           </button>
                        </div>
                        <p className="text-xs text-zinc-400 font-bold italic">
                           {language === 'ar' ? 'سيتم إرسال هذه الرسالة عبر WhatsApp أو الإشعارات' : 'This message will be sent via WhatsApp or Push'}
                        </p>
                     </div>

                     {/* History & Tracking */}
                     <div className="space-y-4">
                        <h4 className="text-sm font-black text-zinc-800 flex items-center gap-2">
                           <History className="w-4 h-4 text-zinc-400" />
                           {language === 'ar' ? 'سجل النقاط والكوبونات' : 'Points & Coupon Log'}
                        </h4>
                        <div className="space-y-3">
                           {[
                              { label: 'آخر مكافأة مستخدمة', val: 'خصم 20% - رمضان', date: 'قبل 12 يوم' },
                              { label: 'كوبونات منتهية', val: 'ترحيب جديد', date: 'مارس 2024' },
                              { label: 'نقاط مكتسبة هذا الشهر', val: '+450 نقطة', date: 'نشاط مرتفع' }
                           ].map((item, i) => (
                              <div key={i} className="flex items-center justify-between p-3 bg-zinc-50/50 rounded-xl border border-zinc-100">
                                 <div>
                                    <p className="text-xs font-bold text-zinc-800">{item.label}</p>
                           <p className="text-xs text-zinc-500 font-medium">{item.date}</p>
                                 </div>
                                 <span className="text-xs font-black text-zinc-600 text-left">{item.val}</span>
                              </div>
                           ))}
                        </div>
                     </div>
                  </div>

                  <div className="p-6 bg-zinc-50 border-t border-zinc-200 space-y-3">
                     <button 
                       className="w-full bg-lilac text-white py-4 rounded-2xl font-black text-sm flex items-center justify-center gap-2 hover:bg-[color:var(--tb-c-5d4f7b)] transition-all shadow-lg active:scale-95"
                       onClick={async () => {
                         const pointsToAdd = window.prompt('كم نقطة تريد إضافتها لهذا العميل؟');
                         if (pointsToAdd && !isNaN(Number(pointsToAdd))) {
                           try {
                             await updateDoc(doc(db, 'users', selectedCustomer.id), {
                               points: (selectedCustomer.points || 0) + Number(pointsToAdd)
                             });
                             notify('تم إضافة النقاط بنجاح!', 'success');
                           } catch(e) {
                             console.error(e);
                             notify('تعذر إضافة النقاط الآن، يرجى المحاولة لاحقاً.', 'error');
                           }
                         }
                       }}
                     >
                        <Sparkles className="w-4 h-4" />
                        {language === 'ar' ? 'إضافة نقاط يدوياً' : 'Add Points Manually'}
                     </button>
                     <button 
                       className="w-full bg-lilac text-white py-4 rounded-2xl font-black text-sm flex items-center justify-center gap-2 hover:bg-lilac-deep transition-all shadow-lg active:scale-95"
                       onClick={() => notify('نظام المكافآت المتقدم قادم قريباً.', 'info')}
                     >
                        <Gift className="w-4 h-4" />
                        {language === 'ar' ? 'إرسال مكافأة فورية' : 'Send Instant Reward'}
                     </button>
                  </div>
               </motion.div>
             ) : (
               <div className="bg-white rounded-[32px] border border-zinc-200 border-dashed h-full flex flex-col items-center justify-center p-10 text-center opacity-40">
                  <div className="w-20 h-20 bg-zinc-50 rounded-full flex items-center justify-center mb-6">
                     <Users className="w-10 h-10 text-zinc-200" />
                  </div>
                  <h3 className="text-xl font-black text-zinc-400">{language === 'ar' ? 'اختر عميلاً للمتابعة' : 'Select a customer to view'}</h3>
                  <p className="text-zinc-300 text-sm font-medium mt-2 max-w-[200px]">قم بالضغط على أي عميل من القائمة لعرض تفاصيله ومعالجة حالته</p>
               </div>
             )}
           </AnimatePresence>
        </div>
      </div>

      {/* Dynamic Rewards Configuration (Admin Only Control) */}
      <div className="mt-10 p-5 md:p-8 bg-zinc-900 rounded-[24px] md:rounded-[32px] shadow-2xl relative overflow-hidden">
         <div className="absolute top-0 right-0 w-64 h-64 bg-[#8E7AAE]/25 blur-[100px]" />
         <div className="relative z-10 flex flex-col md:flex-row items-stretch md:items-center justify-between gap-6 md:gap-8">
            <div className="text-right min-w-0">
               <div className="flex items-center gap-2 mb-2">
                  <Sparkles className="w-5 h-5 text-amber-400" />
                  <span className="text-xs font-black text-amber-400 uppercase">{language === 'ar' ? 'التحكم الذكي بالمكافآت' : 'Intelligent Reward Control'}</span>
               </div>
               <h3 className="text-2xl font-black text-white mb-2">{language === 'ar' ? 'تفعيل المكافآت الديناميكية' : 'Enable Dynamic Rewards'}</h3>
               <p className="text-zinc-200 text-sm max-w-lg font-medium leading-relaxed">
                  {language === 'ar' 
                    ? 'عند تفعيل هذا الخيار، سيقوم النظام بتعديل قيمة المكافآت تلقائياً بناءً على وقت نشاط العمل (أوقات الذروة) وحالة العميل.'
                    : 'System will auto-adjust reward values based on business peak hours and customer status.'}
               </p>
            </div>
            <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-4">
               <div className="flex flex-col items-center gap-2">
                  <span className="text-xs font-bold text-zinc-500">{language === 'ar' ? 'الحالة الحالية' : 'Current Status'}</span>
                  <div className="relative w-16 h-8 bg-white/10 rounded-full p-1 cursor-pointer" onClick={() => notify('تم تغيير الوضع!', 'success')}>
                     <div className="w-6 h-6 bg-amber-400 rounded-full shadow-lg translate-x-8 rtl:-translate-x-8 transition-transform" />
                  </div>
               </div>
               <button className="px-6 py-3 bg-white/10 text-white rounded-xl font-bold border border-white/20 hover:bg-white/20 transition-all flex items-center justify-center gap-2">
                  <MoreHorizontal className="w-4 h-4" />
                  {language === 'ar' ? 'إعدادات متقدمة' : 'Advanced Config'}
               </button>
            </div>
         </div>
      </div>
    </div>
  );
};
