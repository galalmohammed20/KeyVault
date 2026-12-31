import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'account.dart';

/// Independent top-level screen: the vault is locked and unmounted before this
/// screen opens. Android provider activities cannot cause the vault to unlock.
class AccountScreen extends StatefulWidget {
  final bool arabic;
  final AccountGateway gateway;
  final VoidCallback onClose;
  const AccountScreen({
    super.key,
    required this.arabic,
    required this.gateway,
    required this.onClose,
  });
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen>
    with WidgetsBindingObserver {
  final email = TextEditingController();
  final password = TextEditingController();
  CloudProfile? profile;
  bool busy = false, ready = false;
  String? notice;
  String tr(String ar, String en) => widget.arabic ? ar : en;
  AccountGateway get gateway => widget.gateway;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (gateway.configured) open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      password.clear();
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => notice = tr(
            'لم تكتمل العملية. تحقق من الاتصال والإعدادات أو بيانات الحساب؛ يمكنك العودة للخزنة المحلية.',
            'Operation did not complete. Check the connection, account details or configuration; you can return to the local vault.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          password.clear();
        });
      }
    }
  }

  Future<void> open() => run(() async {
    final value = await gateway.open();
    if (mounted) {
      setState(() {
        profile = value;
        ready = true;
      });
    }
  });
  bool validEmail(String value) =>
      value.length <= 254 &&
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
  void invalid() => setState(
    () => notice = tr(
      'أدخل بريدًا صالحًا وكلمة مرور الحساب من 12 حرفًا على الأقل عند التسجيل.',
      'Enter a valid email and, for registration, an account password of at least 12 characters.',
    ),
  );
  Future<void> signIn({required bool create}) async {
    final address = email.text.trim(), pass = password.text;
    if (!validEmail(address) ||
        pass.isEmpty ||
        (create && pass.length < 12) ||
        pass.length > 1024) {
      invalid();
      return;
    }
    await run(() async {
      final value = create
          ? await gateway.register(address, pass)
          : await gateway.emailSignIn(address, pass);
      if (mounted) {
        setState(() {
          profile = value;
          email.clear();
        });
      }
    });
  }

  Future<void> reset() async {
    final address = email.text.trim();
    if (!validEmail(address)) {
      invalid();
      return;
    }
    await run(() async {
      await gateway.resetPassword(address);
      if (mounted) {
        setState(
          () => notice = tr(
            'إذا كان البريد مسجلًا، فابحث عن رسالة الاستعادة. هذا لا يستعيد كلمة مرور الخزنة.',
            'If the email is registered, check for a recovery email. This does not recover the vault password.',
          ),
        );
      }
    });
  }

  Future<void> google() => run(() async {
    final value = await gateway.googleSignIn();
    if (mounted) {
      setState(() {
        profile = value;
        email.clear();
      });
    }
  });
  Future<void> verify() => run(() async {
    await gateway.sendVerification();
    if (mounted) {
      setState(
        () => notice = tr(
          'تم طلب رسالة التحقق؛ افتح بريدك ثم حدّث الحالة.',
          'Verification email requested; check your email and refresh status.',
        ),
      );
    }
  });
  Future<void> refresh() => run(() async {
    final value = await gateway.refresh();
    if (mounted) setState(() => profile = value);
  });
  Future<void> logout() => run(() async {
    await gateway.signOut();
    if (mounted) {
      setState(() {
        profile = null;
        email.clear();
        notice = tr(
          'تم تسجيل الخروج. الخزنة المحلية لم تتغير.',
          'Signed out. The local vault is unchanged.',
        );
      });
    }
  });
  Future<void> privacy() async {
    // Open only the fixed public privacy/deletion resource, even when signed out.
    try {
      await const MethodChannel(
        'dev.keyvault.app/native',
      ).invokeMethod<bool>('openPrivacy');
    } catch (_) {
      if (mounted) {
        setState(
          () => notice = tr(
            'تعذر فتح المتصفح. افتح الرابط: https://galalmohammed20.github.io/KeyVault/privacy.html',
            'Could not open browser. Visit https://galalmohammed20.github.io/KeyVault/privacy.html',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) widget.onClose();
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('حساب SitrKey', 'SitrKey account')),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: tr('العودة للخزنة', 'Return to vault'),
          onPressed: widget.onClose,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.account_circle_outlined, size: 64),
                  const SizedBox(height: 12),
                  Text(
                    tr('حساب اختياري', 'Optional account'),
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        tr(
                          'تسجيل الدخول منفصل عن الخزنة المحلية ولا يفتحها حساب Google. المزامنة المشفرة اختيارية ومن داخل الخزنة فقط؛ لا يوجد رفع عند تسجيل الدخول. استخدم كلمة مختلفة عن كلمة مرور الخزنة.',
                          'Account sign-in is separate from the local vault and cannot unlock it. Optional encrypted sync is initiated from the vault only; signing in never uploads it. Use a different password from the vault password.',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (busy) ...[
                    const LinearProgressIndicator(),
                    Text(
                      tr(
                        'يمكنك العودة إلى الخزنة الآن، وقد يكتمل طلب الحساب لاحقًا.',
                        'You can return to the vault now; the account request may finish later.',
                      ),
                    ),
                  ],
                  if (!gateway.configured) ...[
                    Text(
                      tr(
                        'المصادقة السحابية غير مهيأة في هذا البناء التجريبي. تستطيع استخدام الخزنة بدون حساب.',
                        'Cloud authentication is not configured in this test build. You can use the vault without an account.',
                      ),
                    ),
                  ] else if (!ready) ...[
                    if (!busy)
                      FilledButton(
                        onPressed: open,
                        child: Text(tr('إعادة المحاولة', 'Retry connection')),
                      ),
                  ] else if (profile != null) ...[
                    Card(
                      child: ListTile(
                        leading: Icon(
                          profile!.emailVerified
                              ? Icons.verified_user_outlined
                              : Icons.mail_outline,
                        ),
                        title: Text(profile!.name ?? profile!.email),
                        subtitle: Text(
                          '${profile!.email}\n${tr('حالة البريد:', 'Email status:')} ${profile!.emailVerified ? tr('مؤكد', 'Verified') : tr('غير مؤكد', 'Unverified')}',
                        ),
                      ),
                    ),
                    if (!profile!.emailVerified)
                      OutlinedButton(
                        onPressed: busy ? null : verify,
                        child: Text(
                          tr('طلب رسالة تحقق', 'Send verification email'),
                        ),
                      ),
                    OutlinedButton(
                      onPressed: busy ? null : refresh,
                      child: Text(tr('تحديث الحالة', 'Refresh status')),
                    ),
                    FilledButton.tonal(
                      onPressed: busy ? null : logout,
                      child: Text(tr('تسجيل الخروج', 'Sign out')),
                    ),
                  ] else ...[
                    TextField(
                      controller: email,
                      maxLength: 254,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: tr('البريد الإلكتروني', 'Email address'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: password,
                      maxLength: 1024,
                      enabled: !busy,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: tr(
                          'كلمة مرور الحساب (ليست كلمة الخزنة)',
                          'Account password (not vault password)',
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy ? null : () => signIn(create: false),
                      child: Text(
                        tr('تسجيل الدخول بالبريد', 'Sign in with email'),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : () => signIn(create: true),
                      child: Text(tr('إنشاء حساب', 'Create account')),
                    ),
                    TextButton(
                      onPressed: busy ? null : reset,
                      child: Text(
                        tr(
                          'نسيت كلمة مرور الحساب؟',
                          'Forgot account password?',
                        ),
                      ),
                    ),
                    const Divider(),
                    OutlinedButton.icon(
                      onPressed: busy || !gateway.googleConfigured
                          ? null
                          : google,
                      icon: const Icon(Icons.person_outline),
                      label: Text(
                        tr('متابعة باستخدام Google', 'Continue with Google'),
                      ),
                    ),
                    if (!gateway.googleConfigured)
                      Text(
                        tr(
                          'يحتاج Google إلى إعداد OAuth وتوقيع Android.',
                          'Google requires OAuth and Android signing configuration.',
                        ),
                      ),
                  ],
                  const Divider(),
                  OutlinedButton.icon(
                    onPressed: privacy,
                    icon: const Icon(Icons.privacy_tip_outlined),
                    label: Text(
                      tr(
                        'الخصوصية وطلب حذف الحساب والبيانات',
                        'Privacy and account/data deletion request',
                      ),
                    ),
                  ),
                  Text(
                    tr(
                      'يمكنك طلب حذف حساب SitrKey ونسخته السحابية حتى بعد إلغاء تثبيت التطبيق. لا يؤدي الطلب إلى مسح الخزنة المحلية أو ملفات النسخ التي صدّرتها بنفسك.',
                      'Request deletion of your SitrKey account and cloud copy even after uninstalling the app. This does not erase your local vault or files you exported yourself.',
                    ),
                  ),
                  if (notice != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(notice!),
                    ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: widget.onClose,
                    child: Text(
                      tr(
                        'العودة إلى الخزنة (Offline)',
                        'Return to vault (Offline)',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
