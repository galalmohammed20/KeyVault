# إعداد حساب KeyVault الاختياري (v0.4.0 Preview)

**التكامل البرمجي ليس حسابًا سحابيًا جاهزًا.** إصدار CI الافتراضي لا يحتوي على إعداد مشروع Firebase، ويظل مفتوحًا للاستخدام المحلي فقط. لا توجد مزامنة تلقائية بعد، ولا نرفع محتويات الخزنة أو مفاتيحها أو كلمة المرور الرئيسية إلى Firebase. حساب الهوية منفصل عن الخزنة. لا تستخدم بيانات حقيقية قبل المراجعة والاختبارات على هاتف فعلية.

## مرحلة إعداد مشروعك الخاص
1. افتح https://console.firebase.google.com/ وأنشئ مشروعًا منفصلًا للاختبار، دون تفعيل Analytics أو خدمات قاعدة البيانات غير المطلوبة. لا يلزم مشاركة بيانات دخول حساب Google مع أي شخص. راجع الحصص والتكلفة قبل تفعيل أي خطة مدفوعة.
2. سجّل تطبيق Android باسم الحزمة الموجود أصلًا `dev.galal.keyvault`. لا تغيّر Application ID.
3. من Authentication > Sign-in method فعّل Email/Password وGoogle. اضبط سياسة كلمة المرور (حد أدنى مناسب، مثل 12)، وتفعيل الحماية من تعداد البريد إن كانت متاحة.
4. Google يحتاج شهادة توقيع Android ثابتة. احسب SHA-1 وSHA-256 من **مفتاح التوقيع الخاص بمشروعك** وسجّلهما في إعدادات التطبيق. بناء GitHub السابق يستخدم مفتاح debug مؤقتًا، فلا تعتمد عليه كهوية ثابتة. لا ترفع keystore أو كلمة مروره إلى GitHub. لا تحذف تطبيقًا موجودًا لتجاوز اختلاف التوقيع؛ صدّر واختبر النسخة المشفرة ببيانات وهمية أولًا. نحتاج إعداد توقيع ثابت لبناء متوافق قبل Google الحقيقي.
5. بعد تفعيل Google، نزّل `google-services.json` من إعدادات Firebase للاحتفاظ به محليًا. من الملف الخاص بتطبيقك استخرج القيم إلى نسخة محلية من `config/firebase.example.json` باسم `config/firebase.local.json`:

| الإعداد في نموذج KeyVault | المصدر من Firebase |
|--|--|
| KV_FIREBASE_API_KEY | client.api_key.current_key |
| KV_FIREBASE_APP_ID | client.client_info.mobilesdk_app_id |
| KV_FIREBASE_SENDER_ID | project_info.project_number |
| KV_FIREBASE_PROJECT_ID | project_info.project_id |
| KV_GOOGLE_WEB_CLIENT_ID | OAuth client_id حيث client_type = 3 (Web) وليس Android |

اختر عنصر client الذي يحمل package_name الصحيح بالضبط. FirebaseOptions تستخدم هذه الإعدادات عند فتح شاشة الحساب فقط؛ لا يلزم وضع google-services.json داخل تطبيق Android لهذا المسار. لا تستخدم OAuth client secret أو service-account JSON أو كلمة مرور في هذا الملف. هذه المعرفات خاصة ببيئة البناء وليست أسرارًا تمنح صلاحية إدارة المشروع، ومع ذلك لا ترفع الملف المحلي إلى المستودع. حصر API key لا يغني عن سياسات الخادم.

## بناء GitHub Actions (v0.4.1)
راجع [دليل GitHub Auth](GITHUB_AUTH_AR.md) لإعداد Secrets وبناء نسخة مهيأة بتوقيع ثابت.

## تجربة محلية بعد تجهيز التوقيع والإعداد
```powershell
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter run --dart-define-from-file=config/firebase.local.json
```
أو بناء APK تجريبي (تأكد من تطابق توقيع Android المسجل):
```powershell
flutter build apk --release --target-platform android-arm64 --dart-define-from-file=config/firebase.local.json
```
لا تستخدم مفاتيح إدارة Firebase في APK. لا تطلب من أحد إرسالك كلمة مرور Google.

## اختبارات القبول الفعلية (غير منفذة بعد)
- بدون الإنترنت وبدون حساب: إنشاء خزنة وهمية، فتحها، إضافة بيانات، إغلاقها وإعادة فتحها.
- فتح شاشة الحساب يقفل الخزنة ويزيل شاشة الخزنة من الذاكرة؛ العودة تطلب Master Password أو البصمة ثانية.
- إنشاء حساب اختبار منفصل، طلب رسالة تحقق، تحديث حالة البريد، الخروج، تسجيل الدخول بالبريد واستعادة كلمة مرور الحساب.
- Google Sign-In بنجاح وإلغاء الاختيار؛ اختبار حساب مختلف. لا تفترض أن طريقتين ترتبطان بنفس الحساب؛ Firebase يدير هوية مزود الخدمة، ولا توجد ميزة دمج حسابات مخصصة هنا.
- عدم الاتصال أو الخطأ أثناء العملية: الرجوع للخزنة المحلية ممكن؛ قد يكتمل طلب الحساب الذي سبق بدءه في الخلفية.
- تحقق أن تسجيل الخروج أو تغيير الحساب لا يغيّر الملف المحلي ولا يفتح الخزنة؛ حساب Firebase لا يملك مفتاحها.
- لا تُرسل ملفات Vault عند اختبار المصادقة؛ الاختبار ببيانات وهمية فقط.

## المراجع الرسمية
- https://firebase.google.com/docs/auth/flutter/start
- https://firebase.google.com/docs/auth/flutter/password-auth
- https://firebase.google.com/docs/auth/flutter/federated-auth?hl=ar
- https://pub.dev/packages/google_sign_in_android
- https://firebase.google.com/support/guides/init-options
