# بناء APK مهيأ بالمصادقة باستخدام GitHub Actions

هذه طريقة اختبار فقط. لا ترفع ملف المفتاح إلى Git، ولا تشارك كلمة مروره، ولا تستخدم كلمات مرور حقيقية في التطبيق. **لا تجعل المستودع يقبل تعديلات Workflow غير موثوقة**؛ من يستطيع تعديل وتشغيل workflow قد يستطيع الوصول إلى Secrets. احتفظ بنسخة محلية احتياطية آمنة من مفتاح التوقيع؛ فقدانه يعني تعذر تحديث النسخة التي تحمل توقيعه.

## 1. تجهيز Firebase
- مشروع Firebase الخاص بك: تفعيل Email/Password وGoogle، وتسجيل Android package `dev.galal.keyvault`.
- سجل SHA-1 وSHA-256 لمفتاح الاختبار الثابت (`keyvault.p12`, alias `keyvault`)، ثم نزّل أحدث `google-services.json`.
- لا تضع `google-services.json` في Git. لا تستخدم ملف service account أو client secret.

## 2. حفظ البيانات في GitHub Secrets
في مستودع KeyVault: Settings → Secrets and variables → Actions → Secrets → New repository secret. أضف:

| الاسم | القيمة (تدخلها بنفسك فقط) |
|---|---|
| `KEYVAULT_FIREBASE_JSON` | كامل نص google-services.json المحدث من Firebase (تعريفات العميل، وليست مفتاح إدارة) |
| `KEYVAULT_SIGNING_P12_BASE64` | محتوى ملف PKCS12 مشفر بالـ Base64، دون أسطر إضافية |
| `KEYVAULT_SIGNING_PASSWORD` | كلمة مرور المفتاح التي أنشأتها محليًا، لا تكتبها في Terminal أو Git |

Base64 **ترميز وليس تشفيرًا**. لا تطبع القيمة أو تشاركها. الأفضل استخدام GitHub CLI إذا كان مثبتًا ومسجلاً بالحساب الصحيح:
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\.keyvault-signing\keyvault.p12")) | gh secret set KEYVAULT_SIGNING_P12_BASE64 --repo galalmohammed20/KeyVault
```
بديل واجهة GitHub: عطّل مزامنة الحافظة وسجلها قبل النسخ، استخدم `Set-Clipboard -Value ([Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\.keyvault-signing\keyvault.p12")))` ثم الصق **مباشرة داخل حقل Secret** واحفظ؛ امسح الحافظة (`Set-Clipboard -Value ''`). لا تُرسل صور شاشة القيم أو محتوى المفتاح. كلمة مرور المفتاح تُكتب في حقل السر مباشرة. لا ترسل الأسرار إلى المساعد.

في تبويب **Variables**، أضف Repository variable:
- `KEYVAULT_SIGNING_SHA256` = بصمة SHA256 العامة التي سجلتها في Firebase، كاملة مع النقطتين أو بدونهما.

## 3. البناء
- ادفع تحديث المصدر v0.5.0 بعد مراجعة التغييرات. Push إلى main يشغل اختبار Offline تلقائيًا دون استخدام أي أسرار.
- افتح Actions → Android APK (test only) → Run workflow. اختر main، فعّل **cloud_auth** ثم Run workflow. هذا فقط يستخدم الأسرار.
- يستخرج المساعد البرمجي بيانات Firebase من ملف JSON، ويتحقق من package name وWeb OAuth client ID. لا يطبع القيم. يستدعي Flutter مع Dart defines ويجري الاختبارات.
- بعد اكتمال Gradle/Flutter، تُستخدم أسرار المفتاح في خطوة التوقيع فقط لإعادة توقيع APK، ثم يحذف الملف المؤقت ويقارن شهادة المخرج ببصمة SHA256 المسجلة. لا يصل سر المفتاح إلى خطوة بناء Gradle أو الرفع. لا يتم نشر Release تلقائيًا.
- عند النجاح، نزّل Artifact باسم `SitrKey-v0.5.0-AUTH-TEST-arm64` وافحص `SHA256SUMS.txt`. لا تخلطه بملف `SitrKey-v0.5.0-OFFLINE-TEST-arm64` غير المهيأ.
- أنشئ pre-release بعد نجاح CI، وأرفق APK المهيأ والبصمة. بيانات Firebase العميل تظهر داخل تطبيق APK بطبيعتها، لذا يجب مراجعة إعدادات المشروع؛ لا تعتمد على إخفائها كآلية أمان.

## 4. اختبار الهاتف
- لا تحذف تطبيقًا موجودًا لحل مشكلة اختلاف التوقيع. التوقيع الجديد مختلف عن debug السابق؛ صدّر نسخة وهمية اختبارية وتحقق منها، واستخدم جهاز اختبار منفصلًا إن لم يسمح Android بتحديث التطبيق.
- التحقق من SHA256 لملف APK مقابل `SHA256SUMS.txt` لا يغني عن فحص شهادة التوقيع. الهاش الملفي يتغير بين الإصدارات، أما بصمة الشهادة فتظل ثابتة.
- جرّب Offline أولًا، ثم التسجيل ببريد اختبار، التحقق، الدخول والخروج، Google، إلغاء العملية، ثم العودة للخزنة. لا تختبر بكلمات سر حساباتك الحقيقية. تأكد أن البيانات المحلية لا تتغير.
- لا توجد مزامنة تلقائية أو استعادة Master Password عبر Firebase. هذه مرحلة المصادقة فقط.

المراجع الرسمية: [GitHub Secrets](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets)، [Android apksigner](https://developer.android.com/tools/apksigner)، [Firebase Android config](https://firebase.google.com/support/guides/init-options).

إعداد Firestore للمزامنة عند الطلب منفصل عن إعداد المصادقة. راجع SYNC_AR.md وانشر القواعد المقيّدة قبل الاختبار.
