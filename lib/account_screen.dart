import 'package:firebase_auth/firebase_auth.dart';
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

enum _AccountMode { signIn, register, reset }

class _AccountScreenState extends State<AccountScreen>
    with WidgetsBindingObserver {
  final email = TextEditingController();
  final password = TextEditingController();
  CloudProfile? profile;
  bool busy = false, ready = false;
  String? notice;
  _AccountMode mode = _AccountMode.signIn;
  final confirmation = TextEditingController();
  void switchMode(_AccountMode value) {
    if (busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      mode = value;
      notice = null;
      password.clear();
      confirmation.clear();
    });
  }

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
    confirmation.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      password.clear();
      confirmation.clear();
    }
  }

  String failureMessage(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'network-request-failed':
          return tr(
            'لا يوجد اتصال مستقر. تحقق من الإنترنت ثم حاول مجددًا.',
            'Network unavailable. Check your connection and try again.',
          );
        case 'operation-not-allowed':
          return tr(
            'طريقة الدخول هذه غير مفعلة لدى مزود الحساب. تواصل مع الدعم.',
            'This sign-in method is not enabled. Contact support.',
          );
        case 'too-many-requests':
          return tr(
            'محاولات كثيرة. انتظر قليلًا ثم حاول مجددًا.',
            'Too many attempts. Wait and try again.',
          );
        case 'weak-password':
          return tr(
            'اختر كلمة مرور أقوى من 12 حرفًا على الأقل.',
            'Choose a stronger password of at least 12 characters.',
          );
        case 'invalid-email':
          return tr(
            'تحقق من صيغة البريد الإلكتروني.',
            'Check the email address.',
          );
        case 'invalid-credential':
        case 'wrong-password':
        case 'user-not-found':
        case 'user-disabled':
        case 'email-already-in-use':
        case 'account-exists-with-different-credential':
          return tr(
            'تعذر استخدام بيانات الحساب. تحقق منها أو جرّب الاستعادة أو طريقة الدخول السابقة.',
            'Account details could not be used. Check them, try recovery, or use your previous sign-in method.',
          );
      }
    }
    return tr(
      'لم تكتمل العملية. تحقق من الاتصال والإعدادات أو بيانات الحساب؛ يمكنك العودة للخزنة المحلية.',
      'Operation did not complete. Check the connection, account details or configuration; you can return to the local vault.',
    );
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => notice = failureMessage(error));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          password.clear();
          confirmation.clear();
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
  Future<void> signIn({required bool create}) async {
    final address = email.text.trim(), pass = password.text;
    if (!validEmail(address)) {
      setState(
        () => notice = tr(
          'أدخل بريدًا إلكترونيًا صالحًا.',
          'Enter a valid email address.',
        ),
      );
      return;
    }
    if (pass.isEmpty || pass.length > 1024 || (create && pass.length < 12)) {
      setState(
        () => notice = create
            ? tr(
                'كلمة مرور الحساب الجديد يجب أن تكون بين 12 و1024 حرفًا.',
                'New account password must be between 12 and 1024 characters.',
              )
            : tr(
                'أدخل كلمة مرور الحساب، وليس كلمة مرور الخزنة.',
                'Enter your account password, not the vault password.',
              ),
      );
      return;
    }
    if (create && pass != confirmation.text) {
      setState(
        () => notice = tr(
          'كلمتا المرور غير متطابقتين.',
          'Passwords do not match.',
        ),
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await run(() async {
      final value = create
          ? await gateway.register(address, pass)
          : await gateway.emailSignIn(address, pass);
      if (mounted) {
        setState(() {
          profile = value;
          email.clear();
          mode = _AccountMode.signIn;
          if (create && value != null && !value.emailVerified) {
            notice = tr(
              'تم إنشاء الحساب. اطلب رسالة تأكيد البريد لتفعيل المزامنة.',
              'Account created. Request an email verification link to enable sync.',
            );
          }
        });
      }
    });
  }

  Future<void> reset() async {
    final address = email.text.trim();
    if (!validEmail(address)) {
      setState(
        () => notice = tr(
          'أدخل بريدًا إلكترونيًا صالحًا.',
          'Enter a valid email address.',
        ),
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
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
        mode = _AccountMode.signIn;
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
                  Text(
                    tr('الحساب السحابي اختياري', 'Optional cloud account'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      'المزامنة المشفرة اختيارية. الحساب لا يفتح الخزنة.',
                      'Encrypted sync is optional. Your account cannot unlock the vault.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (notice != null &&
                      (!gateway.configured || !ready || profile != null))
                    Semantics(
                      liveRegion: true,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(notice!),
                        ),
                      ),
                    ),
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
                      Text(
                        tr(
                          'أكد بريدك لتمكين المزامنة: اطلب رسالة، افتح الرابط في بريدك، ثم حدّث الحالة.',
                          'To enable sync: request a verification email, open its link, then refresh status.',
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
                    if (mode != _AccountMode.reset)
                      SegmentedButton<_AccountMode>(
                        segments: [
                          ButtonSegment(
                            value: _AccountMode.signIn,
                            label: Text(tr('تسجيل الدخول', 'Sign in')),
                          ),
                          ButtonSegment(
                            value: _AccountMode.register,
                            label: Text(tr('إنشاء حساب', 'Register')),
                          ),
                        ],
                        selected: {mode},
                        onSelectionChanged: busy
                            ? null
                            : (values) => switchMode(values.single),
                        showSelectedIcon: false,
                      )
                    else
                      Text(
                        tr(
                          'استعادة كلمة مرور الحساب',
                          'Reset account password',
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    const SizedBox(height: 12),
                    if (mode == _AccountMode.register)
                      Text(
                        tr(
                          'أنشئ كلمة مرور جديدة للحساب، 12 حرفًا على الأقل. استخدم كلمة مختلفة عن كلمة الخزنة.',
                          'Create a new account password of at least 12 characters. Use a different password from the vault password.',
                        ),
                      ),
                    if (mode == _AccountMode.reset)
                      Text(
                        tr(
                          'استخدم بريد حسابك. لا يمكن استعادة كلمة مرور الخزنة بهذه الطريقة.',
                          'Use your account email. This cannot recover the vault password.',
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('account-email'),
                      controller: email,
                      maxLength: 254,
                      enabled: !busy,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: tr('البريد الإلكتروني', 'Email address'),
                        counterText: '',
                      ),
                    ),
                    if (mode != _AccountMode.reset) ...[
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('account-password'),
                        controller: password,
                        maxLength: 1024,
                        enabled: !busy,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: tr('كلمة مرور الحساب', 'Account password'),
                          counterText: '',
                        ),
                      ),
                    ],
                    if (mode == _AccountMode.register) ...[
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('account-confirm-password'),
                        controller: confirmation,
                        maxLength: 1024,
                        enabled: !busy,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: tr(
                            'تأكيد كلمة المرور',
                            'Confirm password',
                          ),
                          counterText: '',
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () {
                              if (mode == _AccountMode.reset) {
                                reset();
                              } else {
                                signIn(create: mode == _AccountMode.register);
                              }
                            },
                      child: Text(switch (mode) {
                        _AccountMode.signIn => tr(
                          'تسجيل الدخول بالبريد',
                          'Sign in with email',
                        ),
                        _AccountMode.register => tr(
                          'إنشاء الحساب الجديد',
                          'Create account',
                        ),
                        _AccountMode.reset => tr(
                          'إرسال رابط الاستعادة',
                          'Send recovery link',
                        ),
                      }),
                    ),
                    if (notice != null)
                      Semantics(
                        liveRegion: true,
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(notice!),
                          ),
                        ),
                      ),
                    if (mode == _AccountMode.signIn)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => switchMode(_AccountMode.reset),
                        child: Text(
                          tr(
                            'نسيت كلمة مرور الحساب؟',
                            'Forgot account password?',
                          ),
                        ),
                      ),
                    if (mode == _AccountMode.reset)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => switchMode(_AccountMode.signIn),
                        child: Text(
                          tr('العودة لتسجيل الدخول', 'Back to sign in'),
                        ),
                      ),
                    if (mode == _AccountMode.signIn) ...[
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
