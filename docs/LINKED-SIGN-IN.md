# «حسابٌ واحد» — الدخول بحساب Apple أو Google المربوط

> منقول من schedule-kw (`src/server/identityLinks.ts`) وMirasedu (#400)، ومكيَّف لمصادقة تبيان: حسابات Firebase Auth.
> الخادم: `functions/identityLinks.js` (تحمّله الدالة `api` و`server.ts` معاً) · المشترك: `src/shared/linked-sign-in.ts` ·
> الواجهة: `src/components/LinkedSignIn.tsx` و`src/lib/linkedSignIn.ts` · iPhone: `apple/ios/App/App/IdentitySheet.swift` و`Screens/Logic/IdentitySheetLogic.swift`.

## القاعدة

1. الحساب يُنشأ كما هو اليوم: بالبريد وكلمة المرور من شاشة الدخول، أو تنشئه الإدارة. **هذه الميزة لا تُنشئ حساباً أبداً.**
2. صاحب الحساب يفتح «حسابي» ← «حساب Apple أو Google»، يكتب كلمة مروره، ثم «ربط».
3. بعدها يدخل من شاشة الدخول بزرّ «الدخول بـApple/Google».
4. هوية غير مربوطة تُرفض برسالة «غير مربوط». الهوية تُعرف بـ`sha256(provider|sub)` وحده؛ **البريد لا يُستعمل لأي قرار**،
   فحساب Google يحمل بريد المشرف لا يفتح شيئاً. صلاحية المشرف من الحساب نفسه (المعرّف الثابت أو المطالبة `admin`، انظر `docs/ADMIN-ACCESS.md`)،
   والرمز المخصّص الذي يصدره الخادم لا يحمل أي مطالبة.

## التكييف مع Firebase Auth

- الخادم يتحقق من رمز الهوية بنفسه بمكتبة `jose` على مفاتيح المزوّد المنشورة: RS256 فقط، المُصدِر، الجمهور، `azp`، عمر أقصى 15 دقيقة، و`nonce` بمقارنة ثابتة الزمن.
- الدخول الناجح ينتهي برمز Firebase مخصّص (`createCustomToken(uid)`) تستعمله الصفحة في `signInWithCustomToken`. الجلسة بعدها جلسة Firebase عادية، والقواعد كما هي.
- «إعادة كتابة كلمة المرور» قبل الربط: الصفحة تعيد التحقق بها لدى Firebase (`reauthenticateWithCredential`) ثم تطلب رمزاً جديداً.
  الخادم لا يقبل بدء الربط إلا برمزٍ `sign_in_provider = password` و`auth_time` أحدث من 3 دقائق. محاولات كلمة المرور الخاطئة يحدّها Firebase،
  وبدء الربط محدود بخمس مرات في 15 دقيقة لكل حساب (يُحجز في معاملة Firestore قبل أي فحص آخر).
- تغيير كلمة المرور أو إعادة تعيينها يحرّك `tokensValidAfterTime` في Firebase؛ أي ربطٍ أقدم منه ساقط. حذف الحساب (`eraseUserData`) يكتب علامة إسقاط ثم يحذف الروابط.
  الحساب الموقوف (`disabled`) يُرفض.
- الحالة العابرة (التدفّقات والنوايا والتذاكر) في Firestore لا في الذاكرة، فتبقى صحيحةً مع إعادة تشغيل الدالة: المجموعات
  `identityFlows` و`identityIntents` و`identityTickets` و`identityLinks` و`identityGuards`، وكلها ممنوعة على العميل (القاعدة الافتراضية «لا»).
  كل وثيقة عابرة تحمل `expiresAt` (Timestamp). الوثيقة المنتهية لا تُقبل أبداً؛ ولحذفها تلقائياً يمكن (اختيارياً) تفعيل سياسة TTL على الحقل `expiresAt` للمجموعات الثلاث.

## التدفّق في المتصفح

1. `POST /api/auth/identity/{signin|link}/start` ← رابط المزوّد + `bind` (سرّ لهذا التبويب في sessionStorage؛ Firebase Hosting يحذف كل كعكة عدا `__session`).
2. Google: `response_type=id_token`، `response_mode=fragment`. Apple: `response_type=code id_token`، `response_mode=fragment`، بلا نطاقات (الـcode لا يُبدَّل أبداً).
3. صفحة العودة `GET /api/auth/identity/{provider}/return` تقرأ «#» وتمحوه، وترسل الرمز إلى `POST …/complete` مع `bind`. CSP صارمة، سكربت من الأصل نفسه، `no-store`.
4. الخادم يعيد تذكرة لمرة واحدة (دقيقتان) وتوجيهاً إلى `/?idp=continue`؛ الصفحة تصرفها بـ`/redeem` (دخول) أو `/link/confirm` (ربط، برمز الحساب نفسه).

## التدفّق في تطبيق iPhone (iOS 17.4+)

الصفحة تولّد verifier وتسجّل challenge = SHA-256 لدى الخادم، ثم تطلب من التطبيق فتح ورقة `ASWebAuthenticationSession` على
`/api/auth/identity/app/start?challenge=…`. الورقة تنتهي على `https://tebyan.dr-alfailakawi.com/api/auth/identity/app/done#code=…`
(لا يستقبله إلا تطبيقنا بفضل `webcredentials` الموجودة في `App.entitlements` و`apple-app-site-association`). الكود لا يُصرف إلا مع الـverifier الذي بقي في الصفحة.

- في تطبيق iPhone لا يظهر Google وحده دون Apple (إرشاد App Store 4.8).
- iOS أقدم من 17.4، وAndroid، وتطبيق Mac: لا أزرار. الحسابات المربوطة تعمل من المتصفح.
- زرّ Google القديم (Firebase popup، وهو يُنشئ حساباً) يبقى كما هو ما دام `IDENTITY_GOOGLE_CLIENT_ID` غير معيّن، ويختفي حين يُفعَّل الدخول المربوط.

## خصائص الأمان

| الخاصية | أين |
|---|---|
| قائمة مسارات حرفية (13) يقارنها اختبار بما سُجّل | `IDENTITY_ROUTES` |
| `state` لمرة واحدة ومربوط بالتبويب (`bind`)، و`nonce` في الرمز | `complete()` |
| الربط بكلمة مرور أُعيدت كتابتها للتوّ، وحدّ لكل حساب | `link/start` |
| هوية واحدة لحساب واحد، وهوية واحدة لكل مزوّد في الحساب | `commitLink()` |
| تغيير/إعادة تعيين كلمة المرور، حذف الحساب، إيقافه: يسقط الربط | `liveAccount()`، `eraseUserData` |
| لا رمز ولا `sub` ولا تذكرة ولا بريد في السجلات | اختبار التسرّب |
| المخزَّن: `sha256(provider|sub)` ووسم مقنّع للعرض فقط | `identityLinks` |

## الإعداد (يقوم به المالك؛ لا شيء منه في هذا التغيير)

**متغيّرات البيئة** على الدالة `api` (Cloud Functions الجيل الأول، المنطقة `us-central1`، المشروع `tebyan-app-2026`).
القيم ليست أسراراً لكنها لا تُرفع إلى Git: تُكتب في `functions/.env.tebyan-app-2026` على جهاز المالك (مستثنى في `.gitignore`) ثم `npm run deploy`.

| المتغيّر | القيمة |
|---|---|
| `IDENTITY_GOOGLE_CLIENT_ID` | معرّف عميل OAuth من نوع «Web application» في مشروع `tebyan-app-2026` |
| `IDENTITY_APPLE_SERVICES_ID` | Services ID لـSign in with Apple |
| `IDENTITY_EXTRA_ORIGINS` | اختياري: أصول https إضافية مفصولة بفواصل (مثل `https://tebyan-app-2026.web.app`)، وتُسجَّل عند المزوّدَين أيضاً |

**صلاحية واحدة:** `createCustomToken` بلا مفتاح خاص يستعمل IAM `signBlob`. حساب خدمة الدالة
(`tebyan-app-2026@appspot.gserviceaccount.com`) يحتاج دور «Service Account Token Creator» على نفسه، وواجهة «IAM Service Account Credentials API» مفعّلة. بلا تكلفة.

**Google** (Google Cloud console ← APIs & Services ← Credentials ← OAuth client ID، النوع Web application):
- Authorized JavaScript origins: `https://tebyan.dr-alfailakawi.com`
- Authorized redirect URIs: `https://tebyan.dr-alfailakawi.com/api/auth/identity/google/return`

**Apple** (developer.apple.com ← Identifiers ← Services IDs):
- Services ID جديد (مثلاً `com.dralfailakawi.tebyan.signin`) مفعّل عليه Sign in with Apple، والمعرّف الأساسي (Primary App ID) `com.dralfailakawi.tebyan.ios` (الفريق `55V8UB9X3H`). فعّل Sign in with Apple على المعرّف الأساسي أيضاً.
- Domains and Subdomains: `tebyan.dr-alfailakawi.com`
- Return URLs: `https://tebyan.dr-alfailakawi.com/api/auth/identity/apple/return`

مزوّدٌ متغيّره غير معيّن يبقى مطفأً: زرّه مخفي ومساراته ترفض.

بعد تفعيل Google المربوط يُستحسن إطفاء مزوّد Google في Firebase console ← Authentication، لأن واجهة Firebase العامة تبقى قادرة على إنشاء حسابات Google
ولو اختفى الزرّ. قبل ذلك: من دخل بـGoogle وحده (بلا كلمة مرور) يحتاج كلمة مرور ليربط (رابط إعادة تعيين كلمة المرور من لوحة المستخدمين).

## الاختبارات

- `tests/identity-links.test.ts` — المسارات على Express حقيقي بمفاتيح RSA محلية وFirestore في الذاكرة.
- `tests/linked-sign-in-client.test.ts` — منطق الواجهة وأسماء الجسر.
- `tests/rules/admin-rules.emulator.test.ts` (`npm run test:rules`) — مجموعات الربط ممنوعة على العميل.
- `apple/NativeTests/Tests/NativeCoreTests/IdentitySheetTests.swift` — منطق ورقة iPhone (`swift test`).
