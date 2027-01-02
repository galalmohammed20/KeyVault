# تحديث SitrKey v0.6.0 إلى v0.6.1

حزمة تحديث للمستودع الحالي عند commit `384bd4ae14ed11de5f3e9d06f1a56fdc62525731`. رقم الإصدار 0.6.1+8. لا تغير معرف التطبيق `dev.galal.keyvault` أو توقيع التطبيق أو بيانات الخزنة أو قواعد Firebase.

1. احتفظ بنسخة احتياطية مشفرة وتحقق منها. لا تحذف التطبيق المثبت من Google Play.
2. افتح PowerShell ونفذ:
   `cd "$HOME\Downloads\KeyVault"` ثم `git status --short` و `git rev-parse HEAD`. تابع إذا كان المستودع نظيفًا ويطابق commit أعلاه.
3. فك ZIP التحديث في المستودع الحالي فقط: `Expand-Archive -LiteralPath "$HOME\Downloads\SitrKey-v0.6.1-update.zip" -DestinationPath . -Force`.
4. تحقق من `Select-String -Path pubspec.yaml -Pattern '^version:'` و `git status --short`. لا تضف مفاتيح أو بيانات حقيقية.
5. بعد مراجعة التغييرات وبموافقتك: `git add .` ثم `git commit -m "Improve SitrKey account flows and feedback"` ثم `git push origin main`.
6. بعد نجاح CI شغّل Android App Bundle (Play internal testing only) من Actions، ونزّل SitrKey-v0.6.1-PLAY-INTERNAL، وقارن SHA256SUMS.txt مع الملف.
7. أنشئ إصدارًا جديدًا لمسار الاختبار الداخلي في Play Console باستخدام AAB رقم 8. لا تغيّر مفاتيح التوقيع. اختبر التحديث من المتجر دون حذف التطبيق.
8. في Firebase Authentication > Sign-in method تأكد أن Email/Password مفعّل، ثم على الهاتف اختبر مستخدمًا تجريبيًا منفصلًا بكلمة حساب جديدة؛ إنشاء الحساب، تأكيد البريد، تحديث الحالة، تسجيل الخروج، الدخول بالبريد، استعادة كلمة مرور الحساب، ثم Google. لا تستخدم بياناتك الحقيقية ولا تزامن خزنة شخصية إلى حساب تجريبي.
9. اختبر Offline وGoogle Sign-In والبصمة واستعادة النسخة المشفرة/المزامنة ببيانات وهمية فقط. لا تنتقل للاختبار المغلق قبل معالجة الأخطاء والتحقق من مراجعة Google. لا توجد عملية نشر تلقائي.
