# تحديث SitrKey v0.5.0 التجريبي إلى v0.6.0

هذه حزمة تحديث للمستودع الحالي. يظل Dart package keyvault وAndroid Application ID dev.galal.keyvault وتنسيق الخزنة ومفتاح APK الحالي كما هي. الإصدار 0.6.0+7.

1. احتفظ بنسخة مشفرة تم التحقق منها من خزنة الاختبار. لا تحذف التطبيق.
2. افتح PowerShell داخل $HOME\Downloads\KeyVault وتحقق من git status --short ومن HEAD: 9b23a9bf9f50086ba5ad12b14bdeba2124ba2560 هو أساس هذه الحزمة.
3. فك ضغط SitrKey-v0.6.0-update.zip داخل المستودع الحالي فقط، ولا تُعد git init.
4. تحقق من pubspec.yaml وgit status --short --untracked-files=all. لا تضف أي مفاتيح أو بيانات حقيقية.
5. راجع التغييرات ثم commit/push إلى main بموافقتك. اترك إصدار v0.5.0 المنشور كما هو.
6. يُشغِّل push اختبار OFFLINE APK بالتوقيع المؤقت. لا تثبّته فوق إصدار AUTH الثابت. لإجراء اختبار ترقية APK استخدم بناء AUTH المعتاد بعد نجاح CI وقارن SHA256SUMS.
7. حضّر Play Console، مفتاح Upload منفصل، GitHub Pages وسياسة الخصوصية وقواعد Firestore حسب PLAY_AR.md. لا ترفع إصدار Production قبل التحقق. مسار Play الجديد AAB لا ينشر تلقائياً.
8. اختبر جميع الوظائف على الهاتف مع بيانات وهمية؛ لا تستخدم كلمات المرور الحقيقية قبل مراجعة أمنية مستقلة.
