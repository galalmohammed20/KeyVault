# بناء APK باستخدام GitHub Actions
- ارفع محتويات مجلد KeyVault إلى مستودع KeyVault جديد، وليس الملف المضغوط نفسه.
- بعد الدفع إلى main: Actions > Android APK (test only) > أحدث تشغيل.
- انتظر نجاح جميع الخطوات. عندها فقط يظهر Artifacts > KeyVault-v0.1.0-TEST-arm64.
- نزّل ZIP الناتج وفك ضغطه. يحتوي ملف APK و SHA256SUMS.txt. قارِن البصمة عبر PowerShell:
  Get-FileHash .\KeyVault-v0.1.0-TEST-arm64.apk -Algorithm SHA256
- النسخة ARM64 للاختبار ببيانات وهمية، غير مراجعة أمنيًا، بتوقيع debug. قد يختلف التوقيع في بناء لاحق. لا تحذف أي تطبيق يحمل بيانات لأجل تثبيت تحديث. لا تصلح لاستخدام الحسابات الحقيقية.
- إنشاء APK على GitHub لم ينجح بعد لأن سير العمل لم يُشغّل.
