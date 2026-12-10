# صلاحية المشرف في تبيان

## القاعدة

المشرف واحدٌ من اثنين فقط:

1. معرّف حساب المالك الثابت في Firebase (`VfYbpLBoYFQGoVyBVOlMfVCESdm1`).
2. حسابٌ يحمل المطالبة المخصّصة `admin: true` (custom claim). لا يضعها إلا `firebase-admin` بيد المالك.

البريد الإلكتروني **لا يمنح شيئاً**، مهما كان المزوّد (كلمة مرور، Google، Apple، رمز مخصّص)، ومهما كان موثّقاً.
من يملك صندوق بريدٍ أو حساب Google/Apple يحمل عنوان المشرف لا يصير مشرفاً.

القاعدة نفسها في أربعة أماكن، ويختبرها `tests/admin-access-utils-migration.test.ts`:

| المكان | الدالة |
|---|---|
| `firestore.rules` | `isAdmin()` |
| `functions/rippleModeration.js` (الدالة `api` وخادم `server.ts`) | `isAdminToken()` |
| `src/lib/adminAccess.ts` (واجهة فقط) | `isAdminIdentity()` و`hasAdminClaim()` |
| `src/components/AuthProvider.tsx` | الدور المعروض في الواجهة |

## ما تغيّر (ولماذا)

كانت القواعد تقبل قائمة بريدٍ ثابتة إذا جاء الدخول من مزوّدٍ غير كلمة المرور (Google…) أو من كلمة مرورٍ ببريدٍ موثّق،
وتسمح لصاحب ذلك البريد بأن يكتب لنفسه وثيقة `/admins/{uid}` تمنحه الإشراف دائماً.
أي حساب Google يحمل أحد تلك العناوين كان يصير مشرفاً، والدخول بـGoogle مفعّل في الموقع.

- `isAdmin()` لم يعد يقرأ البريد ولا `/admins/{uid}`.
- `/admins/{uid}` لا يكتبها أي عميل بعد الآن (`allow write: if false`). الوثائق القديمة تبقى ولا تمنح شيئاً.
- تنبيهات المشرف (APNs) تذهب إلى المالك وحده.

## إن احتاج حسابٌ آخر صلاحية المشرف

المالك وحده، من جهازه، بصلاحياته في المشروع (لا يُشغَّل في CI ولا عند النشر):

```sh
gcloud auth application-default login
node scripts/set-admin-claim.mjs --project tebyan-app-2026 --uid <UID>            # معاينة بلا كتابة
node scripts/set-admin-claim.mjs --project tebyan-app-2026 --uid <UID> --apply    # منح
node scripts/set-admin-claim.mjs --project tebyan-app-2026 --uid <UID> --revoke --apply   # سحب
```

الـUID من Firebase console ← Authentication. بعد المنح يخرج صاحب الحساب ويدخل من جديد (أو يضغط «إصلاح الصلاحيات يدوياً» في لوحة المستخدمين، فيُحدَّث رمزه).

## ما يُستحسن أن يراجعه المالك

وثائق `/admins` الموجودة الآن في Firestore: أي وثيقة لحسابٍ لا يعرفه المالك تعني أن أحداً دخل بأحد العناوين القديمة.
لم تعد تمنح شيئاً، لكن الحساب نفسه يستحق النظر.

## الاختبار

- `npm test` — منطق الواجهة والخادم وفحص المصادر.
- `npm run test:rules` — القواعد على محرّك Firestore الحقيقي (المحاكي، مشروع تجريبي `demo-tebyan-rules`، يحتاج Java 11+ وFirebase CLI).
