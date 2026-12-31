import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'vault.dart';
import 'backup.dart';
import 'account.dart';
import 'account_screen.dart';
import 'sync.dart';

const channel = MethodChannel('dev.keyvault.app/native');
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KeyVaultApp());
}

class KeyVaultApp extends StatefulWidget {
  const KeyVaultApp({super.key});
  @override
  State<KeyVaultApp> createState() => _KeyVaultAppState();
}

class _KeyVaultAppState extends State<KeyVaultApp> {
  bool arabic = true;
  bool showAccount = false;
  final accountGateway = FirebaseAccountGateway();
  final homeKey = GlobalKey<_VaultHomeState>();
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'SitrKey',
    locale: Locale(arabic ? 'ar' : 'en'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF2FD4B5),
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF101B2D),
      cardTheme: CardThemeData(
        color: const Color(0xFF1C2C3F),
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF34465B)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF101B2D),
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Color(0xFF1C2C3F),
        indicatorColor: Color(0xFF235347),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        filled: true,
      ),
    ),
    builder: (context, child) => Listener(
      onPointerDown: (_) => homeKey.currentState?.activity(),
      child: child!,
    ),
    home: showAccount
        ? AccountScreen(
            arabic: arabic,
            gateway: accountGateway,
            onClose: () => setState(() => showAccount = false),
          )
        : VaultHome(
            key: homeKey,
            arabic: arabic,
            onLanguage: () => setState(() => arabic = !arabic),
            onAccount: () => setState(() => showAccount = true),
            syncIdentity: accountGateway.configured
                ? accountGateway.syncIdentity
                : null,
          ),
  );
}

class VaultHome extends StatefulWidget {
  final bool arabic;
  final VoidCallback onLanguage;
  final VoidCallback? onAccount;
  final Future<SyncIdentity> Function()? syncIdentity;
  final SyncTransport? syncTransport;
  const VaultHome({
    super.key,
    required this.arabic,
    required this.onLanguage,
    this.onAccount,
    this.syncIdentity,
    this.syncTransport,
  });
  @override
  State<VaultHome> createState() => _VaultHomeState();
}

class _VaultHomeState extends State<VaultHome> with WidgetsBindingObserver {
  final master = TextEditingController(),
      confirm = TextEditingController(),
      search = TextEditingController();
  VaultStore? store;
  VaultEnvelope? envelope;
  VaultSession? session;
  String? problem;
  DateTime? backupWrittenAt;
  bool backupVerified = false;
  bool loading = true,
      busy = false,
      bio = false,
      reveal = false,
      favorites = false;
  int tab = 0, epoch = 0;
  Timer? timer, cooldownTimer;
  final throttle = UnlockThrottle();
  AuditFilter auditFilter = AuditFilter.all;
  String tr(String ar, String en) => widget.arabic ? ar : en;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    cooldownTimer?.cancel();
    session?.lock();
    master.dispose();
    confirm.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // Dismiss password dialogs even when the vault was already locked.
      lock();
    }
  }

  Future<void> initialize() async {
    try {
      final dir = await channel.invokeMethod<String>('directory');
      if (dir == null) throw StateError('Storage unavailable');
      store = VaultStore(File('$dir/vault.kv'));
      if (await store!.exists()) envelope = await store!.load();
      await refreshBio();
    } catch (_) {
      problem = tr(
        'تعذر فتح ملف الخزنة. لم يتم حذف أي بيانات.',
        'Could not read storage. No data was deleted.',
      );
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> refreshBio() async {
    final id = envelope?.id;
    if (id == null) {
      bio = false;
      return;
    }
    try {
      bio = await channel.invokeMethod<bool>('bioHas', {'id': id}) ?? false;
    } catch (_) {
      bio = false;
    }
  }

  void activity() {
    timer?.cancel();
    if (session != null) timer = Timer(const Duration(seconds: 90), lock);
  }

  void lock() {
    epoch++;
    timer?.cancel();
    session?.lock();
    session = null;
    master.clear();
    confirm.clear();
    search.clear();
    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      setState(() {
        tab = 0;
        reveal = false;
        favorites = false;
        auditFilter = AuditFilter.all;
      });
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> operation(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (_) {
      message(
        tr(
          'تعذرت العملية. تحقق من كلمة المرور أو الملف وحاول مجددًا.',
          'Operation failed. Check the password or file and try again.',
        ),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> enter() async {
    if (store == null ||
        problem != null ||
        throttle.remainingSeconds(DateTime.now()) > 0) {
      return;
    }
    if (envelope == null &&
        (master.text != confirm.text || master.text.length < 14)) {
      message(
        tr(
          'استخدم عبارة مرور من 14 حرفًا على الأقل، وتأكد من التطابق.',
          'Use a matching passphrase of at least 14 characters.',
        ),
      );
      return;
    }
    final password = master.text;
    master.clear();
    confirm.clear();
    reveal = false;
    final activeEpoch = epoch;
    await operation(() async {
      VaultSession? opened;
      try {
        if (envelope == null) {
          opened = await VaultCrypto.create(password);
          await store!.persist(opened.envelope, createOnly: true);
          envelope = opened.envelope;
        } else {
          try {
            opened = await VaultCrypto.unlock(envelope!, password);
            throttle.success();
            cooldownTimer?.cancel();
          } catch (_) {
            throttle.failure(DateTime.now());
            cooldownTimer?.cancel();
            if (throttle.remainingSeconds(DateTime.now()) > 0) {
              cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
                if (!mounted ||
                    throttle.remainingSeconds(DateTime.now()) == 0) {
                  t.cancel();
                }
                if (mounted) setState(() {});
              });
            }
            rethrow;
          }
        }
        if (!mounted || activeEpoch != epoch) return;
        session = opened;
        opened = null;
        activity();
        await refreshBio();
      } finally {
        opened?.lock();
      }
    });
  }

  Future<void> bioUnlock() async {
    final env = envelope;
    if (env == null) return;
    final activeEpoch = epoch;
    await operation(() async {
      final bytes = await channel.invokeMethod<Uint8List>('bioUnlock', {
        'id': env.id,
      });
      if (bytes == null) return;
      VaultSession? opened;
      try {
        opened = await VaultCrypto.unlockWithKey(env, bytes);
        if (mounted && activeEpoch == epoch) {
          throttle.success();
          cooldownTimer?.cancel();
          session = opened;
          opened = null;
          activity();
        }
      } finally {
        wipe(bytes);
        opened?.lock();
      }
    });
  }

  Future<void> enableBio() async {
    final s = session;
    if (s == null) return;
    // Require the current master password before enrolling a new device key.
    final pass = await passwordDialog(
      tr('تأكيد كلمة المرور الرئيسية', 'Confirm master password'),
    );
    if (pass == null || session != s || !mounted) return;
    await operation(() async {
      final verified = await VaultCrypto.unlock(s.envelope, pass);
      final key = verified.keyForBiometrics();
      verified.lock();
      try {
        if (session != s) return;
        await channel.invokeMethod<bool>('bioEnable', {
          'id': s.envelope.id,
          'key': key,
        });
        await refreshBio();
        message(
          bio
              ? tr('تم تفعيل فتح الخزنة بالبصمة', 'Biometric unlock enabled')
              : tr('لم يتم التفعيل', 'Not enabled'),
        );
      } finally {
        wipe(key);
      }
    });
  }

  Future<String?> passwordDialog(String title) => showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ConfirmPasswordDialog(arabic: widget.arabic, title: title),
  );

  Future<void> changeMasterPassword() async {
    final s = session;
    if (s == null || busy) return;
    final passwords = await showDialog<(String, String)>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MasterPasswordDialog(arabic: widget.arabic),
    );
    if (!mounted || session != s || passwords == null) return;
    await operation(() async {
      final next = await VaultCrypto.changePassword(
        s.envelope,
        passwords.$1,
        passwords.$2,
      );
      if (session != s) return;
      await store!.persist(next);
      envelope = next;
      if (session == s) {
        s.envelope = next;
        activity();
        message(
          tr(
            'تم تغيير كلمة المرور. أنشئ نسخة احتياطية مشفرة جديدة.',
            'Master password changed. Create a new encrypted backup.',
          ),
        );
      }
    });
  }

  Future<void> saveEntries(List<VaultEntry> next) async {
    final s = session;
    if (s == null) return;
    await operation(() async {
      final nextEnvelope = await s.encryptEntries(next);
      if (session != s) return;
      await store!.persist(nextEnvelope);
      envelope = nextEnvelope;
      if (session == s) {
        s.envelope = nextEnvelope;
        s.entries = next;
        activity();
        if (mounted) setState(() {});
      }
    });
  }

  Future<void> copy(String password) async {
    if (session == null) return;
    try {
      await channel.invokeMethod('copySecret', {'text': password});
      activity();
      message(
        tr(
          'تم النسخ مؤقتًا. ستُمسح الحافظة إن أمكن.',
          'Copied temporarily. Clipboard will be cleared when possible.',
        ),
      );
    } catch (_) {
      message(tr('تعذر النسخ', 'Copy failed'));
    }
  }

  Future<void> edit([VaultEntry? entry, String? generated]) async {
    final s = session;
    if (s == null) return;
    final result = await Navigator.of(context).push<VaultEntry>(
      MaterialPageRoute(
        builder: (_) => EntryEditor(
          arabic: widget.arabic,
          entry: entry,
          generated: generated,
        ),
      ),
    );
    if (result == null || session != s) return;
    await saveEntries([
      for (final e in s.entries)
        if (e.id != result.id) e,
      result,
    ]);
  }

  Future<void> delete(VaultEntry e) async {
    final s = session;
    if (s == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('حذف الحساب؟', 'Delete account?')),
        content: Text(
          tr(
            'لن يمكن استرجاعه إلا من نسخة احتياطية سابقة.',
            'Recoverable only from an earlier backup.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('حذف', 'Delete')),
          ),
        ],
      ),
    );
    if (yes == true && session == s) {
      await saveEntries(s.entries.where((x) => x.id != e.id).toList());
    }
  }

  Future<void> backup() async {
    final s = session;
    if (s == null || busy) return;
    await operation(() async {
      final encoded = EncryptedBackup.encode(s.envelope);
      final name = EncryptedBackup.filename(DateTime.now());
      final ok = await channel.invokeMethod<bool>('exportBackup', {
        'data': encoded,
        'name': name,
      });
      if (ok == true) {
        backupWrittenAt = DateTime.now();
        message(
          tr(
            'كُتب الملف المشفر. إذا اخترت Drive فتحقق من اكتمال رفعه هناك.',
            'Encrypted file written. If you chose Drive, check that its upload finishes.',
          ),
        );
      }
    });
  }

  Future<void> checkBackup() async {
    if (busy) return;
    await operation(() async {
      final bytes = await channel.invokeMethod<Uint8List>('pickBackup');
      if (bytes == null || !mounted) return;
      final imported = EncryptedBackup.decode(bytes);
      final password = await passwordDialog(
        tr('أدخل كلمة مرور النسخة للتحقق', 'Enter backup password to verify'),
      );
      if (password == null || !mounted) return;
      final activeEpoch = epoch;
      await EncryptedBackup.verify(imported, password);
      if (!mounted || epoch != activeEpoch) return;
      backupVerified = true;
      message(
        tr(
          'نجح التحقق من النسخة. لم تتغير الخزنة الحالية.',
          'Verified backup. Your current vault was not changed.',
        ),
      );
    });
  }

  Future<void> restore() async {
    final target = store;
    if (envelope != null || target == null || problem != null || busy) return;
    await operation(() async {
      final bytes = await channel.invokeMethod<Uint8List>('pickBackup');
      if (bytes == null || !mounted) return;
      final imported = EncryptedBackup.decode(bytes);
      final password = await passwordDialog(
        tr('أدخل كلمة مرور النسخة', 'Enter backup password'),
      );
      if (password == null || !mounted || envelope != null) return;
      final restored = await EncryptedBackup.restore(
        target,
        imported,
        password,
      );
      envelope = restored;
      await refreshBio();
      message(
        tr(
          'تم استيراد النسخة المشفرة. افتح بكلمة مرور النسخة.',
          'Encrypted backup imported. Unlock using the backup password.',
        ),
      );
    });
  }

  Widget backupCenter({required bool canExport}) => BackupCenter(
    arabic: widget.arabic,
    busy: busy,
    lastWrittenAt: backupWrittenAt,
    verified: backupVerified,
    onExport: canExport ? backup : null,
    onVerify: checkBackup,
    onRestore: envelope == null && problem == null ? restore : null,
  );

  Widget syncCard({bool restoreOnly = false}) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sync_lock, color: Color(0xFF2FD4B5)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('المزامنة المشفرة', 'Encrypted sync'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            widget.syncIdentity == null
                ? tr(
                    'غير متاحة في هذه النسخة غير المهيأة.',
                    'Unavailable in this unconfigured build.',
                  )
                : tr(
                    'اختيارية • عند الطلب فقط • لا استبدال عند التعارض. سجل الدخول أولًا إلى حساب موثّق.',
                    'Optional • On demand only • Conflicts never silently overwrite. Sign in to a verified account first.',
                  ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: busy || widget.syncIdentity == null ? null : syncNow,
            icon: const Icon(Icons.cloud_sync_outlined),
            label: Text(
              restoreOnly
                  ? tr('استعادة من السحابة', 'Restore from cloud')
                  : tr('مزامنة الآن', 'Sync now'),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> syncNow() async {
    final target = store;
    final identityProvider = widget.syncIdentity;
    final local = envelope;
    final s = session;
    if (target == null ||
        identityProvider == null ||
        problem != null ||
        busy ||
        (local != null && s == null)) {
      return;
    }
    final activeEpoch = epoch;
    bool active() =>
        mounted && epoch == activeEpoch && session == s && envelope == local;
    final stamps = SyncStampStore(
      File('${target.file.parent.path}/sitrkey-sync-v1.json'),
    );
    final transport = widget.syncTransport ?? FirestoreSyncTransport();
    await operation(() async {
      try {
        final identity = await identityProvider();
        if (!active()) return;
        final stamp = await stamps.load();
        final remote = await transport.read(identity);
        if (!active()) return;
        final plan = await SyncPlanner.preview(
          identity: identity,
          local: local,
          stamp: stamp,
          remote: remote,
        );
        if (!active()) return;
        if (plan.action == SyncAction.conflict) {
          message(
            tr(
              'يوجد تعارض أو حساب مختلف. لم تُعدّل أي خزنة. احتفظ بنسخة مشفرة وراجع الخزنة على الجهاز الآخر.',
              'Conflict or different account. No vault was changed. Keep an encrypted backup and review the other device.',
            ),
          );
          return;
        }
        if (plan.action == SyncAction.empty) {
          message(
            tr(
              'لا توجد خزنة سحابية لهذا الحساب.',
              'No cloud vault for this account.',
            ),
          );
          return;
        }
        final description = switch (plan.action) {
          SyncAction.upload => tr(
            'رفع لقطة مشفرة من الخزنة المحلية.',
            'Upload an encrypted snapshot of the local vault.',
          ),
          SyncAction.download => tr(
            'تحديث الخزنة المحلية غير المعدّلة بالنسخة الأحدث من السحابة. احتفظ بنسخة احتياطية أولًا.',
            'Update the unchanged local vault with the cloud snapshot. Keep a backup first.',
          ),
          SyncAction.restore => tr(
            'استعادة الخزنة المشفرة إلى جهاز لا يحتوي على خزنة.',
            'Restore an encrypted vault to a device with no local vault.',
          ),
          SyncAction.unchanged => tr(
            'النسختان متطابقتان؛ تسجيل حالة المزامنة لهذا الحساب فقط.',
            'Snapshots match; record sync state for this account only.',
          ),
          _ => '',
        };
        if (!mounted) return;
        final yes = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(
              tr('تأكيد المزامنة الاختيارية', 'Confirm optional sync'),
            ),
            content: Text(
              '${identity.email}\n\n$description\n\n${tr('لا تُرسل كلمة مرور الخزنة أو المفتاح غير المشفر. الحساب لا يستطيع فتح الخزنة.', 'The vault password and unwrapped key are not sent. Account sign-in cannot unlock the vault.')}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('إلغاء', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('متابعة', 'Continue')),
              ),
            ],
          ),
        );
        if (yes != true || !active()) return;
        final password = await passwordDialog(
          plan.action == SyncAction.restore ||
                  plan.action == SyncAction.download
              ? tr('كلمة مرور الخزنة السحابية', 'Cloud vault master password')
              : tr('تأكيد كلمة المرور الرئيسية', 'Confirm master password'),
        );
        if (password == null || !active()) return;
        final fresh = await identityProvider();
        if (!active()) return;
        if (!fresh.sameAccount(identity)) throw const SyncFailure('conflict');
        final result = await SyncExecutor(transport, target, stamps).apply(
          identity: fresh,
          plan: plan,
          password: password,
          localSession: s,
          isActive: active,
          onLocalPersisted: (next) {
            envelope = next;
            lock(); // never keep stale plaintext or silently unlock after import
          },
        );
        if (!mounted) return;
        if (result == SyncAction.download || result == SyncAction.restore) {
          await refreshBio();
          message(
            tr(
              'تم جلب الخزنة المشفرة. افتحها بكلمة مرورها.',
              'Encrypted vault downloaded. Unlock using its password.',
            ),
          );
        } else {
          message(tr('تمت المزامنة المشفرة.', 'Encrypted sync completed.'));
        }
      } on SyncFailure catch (error) {
        if (!mounted || error.code == 'cancelled') return;
        final notice = switch (error.code) {
          'signin' => tr(
            'سجّل الدخول بحساب موثّق أولًا.',
            'Sign in to a verified account first.',
          ),
          'conflict' => tr(
            'تغيرت الخزنة أو الحساب. لم تُستبدل البيانات بسبب التعارض.',
            'Vault or identity changed. Conflict prevented an overwrite.',
          ),
          'access' => tr(
            'لم تسمح قاعدة البيانات بالوصول. تحقق من قواعد Firestore.',
            'Cloud access denied. Check Firestore rules.',
          ),
          'size' => tr(
            'الخزنة كبيرة جدًا للمزامنة الحالية. استخدم النسخ الاحتياطي.',
            'Vault exceeds the current sync size limit. Use backup instead.',
          ),
          _ => tr(
            'تعذر إكمال المزامنة. تحقق من الاتصال ثم افحص الحالة من جديد؛ لا تُعد المحاولة بشكل أعمى.',
            'Sync did not complete. Check the connection and inspect state again; do not blindly retry.',
          ),
        };
        message(notice);
      }
    });
  }

  Widget heading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 6),
      Text(
        subtitle,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: Colors.white60),
      ),
      const SizedBox(height: 20),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final s = session;
    return Listener(
      onPointerDown: (_) => activity(),
      child: Scaffold(
        appBar: AppBar(
          title: const Row(
            children: [
              Image(
                image: AssetImage('assets/brand/sitrkey_mark.png'),
                width: 32,
                height: 32,
              ),
              SizedBox(width: 10),
              Text('SitrKey', style: TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
          actions: [
            if (widget.onAccount != null)
              IconButton(
                tooltip: tr('الحساب الاختياري', 'Optional account'),
                onPressed: loading || busy
                    ? null
                    : () {
                        lock();
                        widget.onAccount!();
                      },
                icon: const Icon(Icons.account_circle_outlined),
              ),
            TextButton(
              onPressed: widget.onLanguage,
              child: Text(widget.arabic ? 'EN' : 'عربي'),
            ),
            if (s != null)
              IconButton(
                tooltip: tr('قفل', 'Lock'),
                onPressed: lock,
                icon: const Icon(Icons.lock_outline),
              ),
          ],
        ),
        body: SafeArea(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : s == null
              ? _locked()
              : Column(
                  children: [
                    if (busy) const LinearProgressIndicator(),
                    Expanded(
                      child: tab == 0
                          ? _accounts(s)
                          : tab == 1
                          ? GeneratorPanel(
                              arabic: widget.arabic,
                              onCopy: copy,
                              onUse: (p) => edit(null, p),
                            )
                          : _settings(s),
                    ),
                  ],
                ),
        ),
        floatingActionButton: s != null && tab == 0
            ? FloatingActionButton.extended(
                onPressed: busy ? null : () => edit(),
                icon: const Icon(Icons.add),
                label: Text(tr('حساب جديد', 'New account')),
              )
            : null,
        bottomNavigationBar: s == null
            ? null
            : NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: (v) => setState(() => tab = v),
                destinations: [
                  NavigationDestination(
                    icon: const Icon(Icons.lock_outline),
                    label: tr('الخزنة', 'Vault'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.password),
                    label: tr('المولّد', 'Generator'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.settings_outlined),
                    label: tr('الإعدادات', 'Settings'),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _locked() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 104,
                height: 104,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF235C55), Color(0xFF182B41)],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: const Color(0xFF398D7B)),
                ),
                padding: const EdgeInsets.all(13),
                child: const Image(
                  image: AssetImage('assets/brand/sitrkey_mark.png'),
                ),
              ),
            ),
            const SizedBox(height: 24),
            heading(
              envelope == null
                  ? tr('أنشئ خزنتك', 'Create your vault')
                  : tr('خزنتك مقفلة', 'Vault locked'),
              tr(
                'خزنة محلية تعمل بدون حساب أو إنترنت.',
                'Local vault. No account or internet required.',
              ),
            ),
            if (problem != null)
              Text(problem!, style: const TextStyle(color: Colors.orange)),
            if (problem == null) ...[
              TextField(
                controller: master,
                obscureText: !reveal,
                enableSuggestions: false,
                autocorrect: false,
                enabled: !busy,
                maxLength: 1024,
                decoration: InputDecoration(
                  labelText: tr('كلمة المرور الرئيسية', 'Master password'),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => reveal = !reveal),
                    icon: Icon(
                      reveal ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
              ),
              if (envelope == null) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: confirm,
                  obscureText: !reveal,
                  enabled: !busy,
                  enableSuggestions: false,
                  autocorrect: false,
                  maxLength: 1024,
                  decoration: InputDecoration(
                    labelText: tr('تأكيد كلمة المرور', 'Confirm password'),
                  ),
                ),
                Text(
                  tr(
                    'لا يمكن استرداد الخزنة دون كلمة المرور. اختر عبارة طويلة.',
                    'The vault cannot be recovered without its password. Choose a long passphrase.',
                  ),
                  style: const TextStyle(color: Colors.orangeAccent),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: busy || throttle.remainingSeconds(DateTime.now()) > 0
                    ? null
                    : enter,
                icon: const Icon(Icons.lock_open),
                label: Text(
                  envelope == null
                      ? tr('إنشاء', 'Create')
                      : tr('فتح', 'Unlock'),
                ),
              ),
              if (throttle.remainingSeconds(DateTime.now()) > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    tr(
                      'حاول مجددًا بعد ${throttle.remainingSeconds(DateTime.now())} ثانية',
                      'Try again in ${throttle.remainingSeconds(DateTime.now())} seconds',
                    ),
                  ),
                ),
              if (bio)
                OutlinedButton.icon(
                  onPressed: busy ? null : bioUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: Text(tr('فتح بالبصمة', 'Biometric unlock')),
                ),
              const SizedBox(height: 12),
              backupCenter(canExport: false),
              if (envelope == null) syncCard(restoreOnly: true),
            ],
            if (busy) const LinearProgressIndicator(),
            const SizedBox(height: 20),
            Text(
              tr(
                'نسخة تجريبية تعليمية. لا تستخدم كلمات مرور حقيقية حتى مراجعتها أمنيًا.',
                'Educational preview. Do not store real credentials before security review.',
              ),
              style: const TextStyle(color: Colors.white54),
            ),
          ],
        ),
      ),
    ),
  );
  Widget _accounts(VaultSession s) {
    final audit = auditEntries(s.entries);
    final reused = reusedEntryIds(s.entries);
    final query = search.text.trim().toLowerCase();
    final items =
        s.entries
            .where(
              (e) =>
                  (!favorites || e.favorite) &&
                  (auditFilter == AuditFilter.all ||
                      (auditFilter == AuditFilter.weak &&
                          appearsWeak(e.password)) ||
                      (auditFilter == AuditFilter.reused &&
                          reused.contains(e.id))) &&
                  (query.isEmpty ||
                      [
                        e.title,
                        e.username,
                        e.url,
                        e.category,
                      ].any((v) => v.toLowerCase().contains(query))),
            )
            .toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 100),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF173D43), Color(0xFF16273B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF326055)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.verified_user_outlined,
                    color: Color(0xFF2FD4B5),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        'خزنة محلية • تعمل دون إنترنت',
                        'LOCAL VAULT • OFFLINE FIRST',
                      ),
                      style: const TextStyle(
                        color: Color(0xFF2FD4B5),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Text(
                tr('خزنة كلمات المرور', 'Password vault'),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'خزنتك محلية. المزامنة المشفرة اختيارية.',
                  'Local vault. Encrypted sync is optional.',
                ),
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _stat(
                tr('الحسابات', 'Accounts'),
                s.entries.length,
                Icons.folder_outlined,
              ),
            ),
            Expanded(
              child: _stat(
                tr('ضعيفة*', 'Weak*'),
                audit['weak']!,
                Icons.warning_amber,
                onTap: () => setState(() => auditFilter = AuditFilter.weak),
              ),
            ),
            Expanded(
              child: _stat(
                tr('مكررة', 'Reused'),
                audit['reused']!,
                Icons.copy_all,
                onTap: () => setState(() => auditFilter = AuditFilter.reused),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            '* تقدير محلي بسيط وليس مقياسًا شاملًا.',
            '* Local heuristic, not a comprehensive strength score.',
          ),
          style: const TextStyle(fontSize: 11, color: Colors.white54),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: tr('بحث', 'Search'),
            suffixIcon: search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('مسح البحث', 'Clear search'),
                    onPressed: () => setState(search.clear),
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: Text(tr('الكل', 'All')),
              selected: auditFilter == AuditFilter.all,
              onSelected: (_) => setState(() => auditFilter = AuditFilter.all),
            ),
            FilterChip(
              label: Text(tr('المفضلة', 'Favorites')),
              selected: favorites,
              onSelected: (v) => setState(() => favorites = v),
            ),
            FilterChip(
              label: Text(tr('ضعيفة', 'Weak')),
              selected: auditFilter == AuditFilter.weak,
              onSelected: (v) => setState(
                () => auditFilter = v ? AuditFilter.weak : AuditFilter.all,
              ),
            ),
            FilterChip(
              label: Text(tr('مكررة', 'Reused')),
              selected: auditFilter == AuditFilter.reused,
              onSelected: (v) => setState(
                () => auditFilter = v ? AuditFilter.reused : AuditFilter.all,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(28),
            child: Center(
              child: Text(
                tr(
                  'لا توجد حسابات هنا. أضف حسابًا تجريبيًا.',
                  'No accounts here. Add a sample account.',
                ),
              ),
            ),
          ),
        for (final e in items)
          Card(
            child: ListTile(
              leading: CircleAvatar(
                child: Text(e.title.trim().characters.first.toUpperCase()),
              ),
              title: Text(e.title),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      e.username,
                      e.category,
                    ].where((v) => v.isNotEmpty).join(' • '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (appearsWeak(e.password) || reused.contains(e.id))
                    Text(
                      [
                        if (appearsWeak(e.password)) tr('ضعيفة', 'Weak'),
                        if (reused.contains(e.id)) tr('مكررة', 'Reused'),
                      ].join(' • '),
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
              onTap: busy ? null : () => edit(e),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (e.favorite)
                    const Icon(Icons.star, color: Colors.amber, size: 18),
                  IconButton(
                    tooltip: tr('نسخ كلمة المرور', 'Copy password'),
                    onPressed: busy ? null : () => copy(e.password),
                    icon: const Icon(Icons.copy),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'delete') {
                        delete(e);
                      } else if (v == 'copyUser') {
                        copy(e.username);
                      } else {
                        edit(e);
                      }
                    },
                    itemBuilder: (_) => [
                      if (e.username.isNotEmpty)
                        PopupMenuItem(
                          value: 'copyUser',
                          child: Text(tr('نسخ اسم المستخدم', 'Copy username')),
                        ),
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(tr('تعديل', 'Edit')),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(tr('حذف', 'Delete')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _stat(
    String label,
    int number,
    IconData icon, {
    VoidCallback? onTap,
  }) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: const Color(0xFF55D6B3)),
            const SizedBox(height: 8),
            Text(
              '$number',
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
  Widget _settings(VaultSession s) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      heading(
        tr('الحماية والإعدادات', 'Protection & settings'),
        tr('تحكم في الخزنة المحلية', 'Control your local vault'),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.fingerprint),
          title: Text(tr('فتح بالبصمة', 'Biometric unlock')),
          subtitle: Text(
            bio
                ? tr('مفعّل على هذا الجهاز', 'Enabled on this device')
                : tr(
                    'يتطلب بصمة قوية مسجلة في Android',
                    'Requires enrolled strong Android biometrics',
                  ),
          ),
          trailing: Switch(
            value: bio,
            onChanged: busy
                ? null
                : (v) async {
                    if (v) {
                      await enableBio();
                    } else {
                      await operation(() async {
                        await channel.invokeMethod('bioDisable', {
                          'id': s.envelope.id,
                        });
                        await refreshBio();
                      });
                    }
                  },
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.key_outlined),
          title: Text(
            tr('تغيير كلمة المرور الرئيسية', 'Change master password'),
          ),
          subtitle: Text(
            tr(
              'يتطلب كلمة المرور الحالية؛ البيانات تبقى مشفرة',
              'Requires the current password; data stays encrypted',
            ),
          ),
          onTap: busy ? null : changeMasterPassword,
        ),
      ),
      backupCenter(canExport: true),
      syncCard(),
      Card(
        child: ListTile(
          leading: const Icon(Icons.timer_outlined),
          title: Text(tr('قفل تلقائي', 'Auto-lock')),
          subtitle: Text(
            tr(
              'بعد 90 ثانية من عدم اللمس أو عند مغادرة التطبيق',
              'After 90 seconds without touch or on background',
            ),
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.shield_outlined),
          title: const Text('AES-256-GCM • Argon2id'),
          subtitle: Text(
            tr(
              'تشفير محلي. هذه نسخة تجريبية تحتاج مراجعة مستقلة.',
              'Local encryption. Experimental version requiring independent review.',
            ),
          ),
        ),
      ),
      FilledButton.tonalIcon(
        onPressed: lock,
        icon: const Icon(Icons.lock),
        label: Text(tr('قفل الخزنة', 'Lock vault')),
      ),
    ],
  );
}

class GeneratorPanel extends StatefulWidget {
  final bool arabic;
  final ValueChanged<String>? onCopy;
  final ValueChanged<String>? onUse;
  const GeneratorPanel({
    super.key,
    required this.arabic,
    this.onCopy,
    this.onUse,
  });
  @override
  State<GeneratorPanel> createState() => _GeneratorPanelState();
}

class _GeneratorPanelState extends State<GeneratorPanel> {
  double length = 24;
  bool lower = true,
      upper = true,
      digits = true,
      symbols = true,
      excludeAmbiguous = false;
  String password = '';
  String tr(String a, String e) => widget.arabic ? a : e;
  @override
  void initState() {
    super.initState();
    password = generatePassword(const PasswordOptions());
  }

  void generate() {
    if (!lower && !upper && !digits && !symbols) {
      setState(() => password = '');
      return;
    }
    setState(
      () => password = generatePassword(
        PasswordOptions(
          length: length.toInt(),
          lower: lower,
          upper: upper,
          digits: digits,
          symbols: symbols,
          excludeAmbiguous: excludeAmbiguous,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    shrinkWrap: true,
    children: [
      Text(
        tr('مولّد كلمات المرور', 'Password generator'),
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 6),
      Text(
        tr(
          'توليد عشوائي محلي دون إنترنت',
          'Secure random generation • offline',
        ),
        style: const TextStyle(color: Color(0xFF2FD4B5)),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
            password.isEmpty
                ? tr('اختر مجموعة أحرف', 'Select a character set')
                : password,
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 22,
              color: Color(0xFF55D6B3),
            ),
          ),
        ),
      ),
      Text(tr('الطول: ', 'Length: ') + length.toInt().toString()),
      Slider(
        value: length,
        min: 12,
        max: 128,
        divisions: 116,
        label: length.toInt().toString(),
        onChanged: (v) {
          length = v;
          generate();
        },
      ),
      for (final pair in [
        (tr('أحرف صغيرة', 'Lowercase'), lower, (bool b) => lower = b),
        (tr('أحرف كبيرة', 'Uppercase'), upper, (bool b) => upper = b),
        (tr('أرقام', 'Numbers'), digits, (bool b) => digits = b),
        (tr('رموز', 'Symbols'), symbols, (bool b) => symbols = b),
      ])
        CheckboxListTile(
          title: Text(pair.$1),
          value: pair.$2,
          onChanged: (v) {
            pair.$3(v ?? false);
            generate();
          },
        ),
      SwitchListTile(
        title: Text(
          tr('استبعاد الأحرف المتشابهة', 'Exclude ambiguous characters'),
        ),
        subtitle: const Text('I l 1 O 0 o'),
        value: excludeAmbiguous,
        onChanged: (v) {
          excludeAmbiguous = v;
          generate();
        },
      ),
      FilledButton.icon(
        onPressed: generate,
        icon: const Icon(Icons.refresh),
        label: Text(tr('توليد جديد', 'Generate new')),
      ),
      if (widget.onCopy != null)
        OutlinedButton.icon(
          onPressed: password.isEmpty ? null : () => widget.onCopy!(password),
          icon: const Icon(Icons.copy),
          label: Text(tr('نسخ', 'Copy')),
        ),
      if (widget.onUse != null)
        OutlinedButton(
          onPressed: password.isEmpty ? null : () => widget.onUse!(password),
          child: Text(tr('استخدام كلمة المرور', 'Use password')),
        ),
    ],
  );
}

class EntryEditor extends StatefulWidget {
  final bool arabic;
  final VaultEntry? entry;
  final String? generated;
  const EntryEditor({
    super.key,
    required this.arabic,
    this.entry,
    this.generated,
  });
  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  final key = GlobalKey<FormState>();
  late final TextEditingController title, url, user, password, category, notes;
  late bool favorite;
  bool show = false;
  String tr(String a, String e) => widget.arabic ? a : e;
  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    title = TextEditingController(text: e?.title);
    url = TextEditingController(text: e?.url);
    user = TextEditingController(text: e?.username);
    password = TextEditingController(text: e?.password ?? widget.generated);
    category = TextEditingController(text: e?.category);
    notes = TextEditingController(text: e?.notes);
    favorite = e?.favorite ?? false;
  }

  @override
  void dispose() {
    for (final c in [title, url, user, password, category, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget field(
    TextEditingController c,
    String label,
    int max, {
    bool required = false,
    bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: c,
      maxLength: max,
      obscureText: secret && !show,
      enableSuggestions: false,
      autocorrect: false,
      validator: (v) => required && (v == null || v.trim().isEmpty)
          ? tr('مطلوب', 'Required')
          : null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: secret
            ? IconButton(
                onPressed: () => setState(() => show = !show),
                icon: Icon(show ? Icons.visibility_off : Icons.visibility),
              )
            : null,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.entry == null
            ? tr('حساب جديد', 'New account')
            : tr('تعديل الحساب', 'Edit account'),
      ),
    ),
    body: Form(
      key: key,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          field(title, tr('اسم الموقع', 'Site name'), 200, required: true),
          field(url, tr('رابط الموقع', 'Website URL'), 500),
          field(user, tr('البريد أو اسم المستخدم', 'Email or username'), 500),
          field(
            password,
            tr('كلمة المرور', 'Password'),
            1024,
            required: true,
            secret: true,
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final p = await Navigator.push<String>(
                context,
                MaterialPageRoute(
                  builder: (ctx) => Scaffold(
                    appBar: AppBar(title: const Text('SitrKey')),
                    body: GeneratorPanel(
                      arabic: widget.arabic,
                      onUse: (p) => Navigator.pop(ctx, p),
                    ),
                  ),
                ),
              );
              if (p != null && mounted) password.text = p;
            },
            icon: const Icon(Icons.auto_awesome),
            label: Text(tr('توليد كلمة مرور', 'Generate password')),
          ),
          const SizedBox(height: 12),
          field(category, tr('التصنيف', 'Category'), 80),
          field(notes, tr('ملاحظات', 'Notes'), 2000),
          SwitchListTile(
            title: Text(tr('المفضلة', 'Favorite')),
            value: favorite,
            onChanged: (v) => setState(() => favorite = v),
          ),
          FilledButton.icon(
            onPressed: () {
              if (key.currentState!.validate()) {
                Navigator.pop(
                  context,
                  VaultEntry(
                    id: widget.entry?.id ?? newId(),
                    title: title.text.trim(),
                    url: url.text.trim(),
                    username: user.text,
                    password: password.text,
                    category: category.text.trim(),
                    notes: notes.text,
                    favorite: favorite,
                  ),
                );
              }
            },
            icon: const Icon(Icons.save_outlined),
            label: Text(tr('حفظ مشفر', 'Save encrypted')),
          ),
        ],
      ),
    ),
  );
}

class MasterPasswordDialog extends StatefulWidget {
  final bool arabic;
  const MasterPasswordDialog({super.key, required this.arabic});

  @override
  State<MasterPasswordDialog> createState() => _MasterPasswordDialogState();
}

class _MasterPasswordDialogState extends State<MasterPasswordDialog> {
  final current = TextEditingController();
  final replacement = TextEditingController();
  final confirm = TextEditingController();
  final form = GlobalKey<FormState>();
  String tr(String ar, String en) => widget.arabic ? ar : en;

  @override
  void dispose() {
    current.dispose();
    replacement.dispose();
    confirm.dispose();
    super.dispose();
  }

  Widget field(
    TextEditingController controller,
    String label,
    String? Function(String?) validate,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      maxLength: 1024,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      validator: validate,
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('تغيير كلمة المرور الرئيسية', 'Change master password')),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(
                'لا يمكن استرجاع كلمة المرور. النسخ الاحتياطية القديمة تبقى مرتبطة بكلمتها القديمة.',
                'Passwords cannot be recovered. Existing backups retain their old password.',
              ),
            ),
            const SizedBox(height: 16),
            field(
              current,
              tr('الحالية', 'Current password'),
              (v) => v == null || v.isEmpty ? tr('مطلوب', 'Required') : null,
            ),
            field(
              replacement,
              tr('الجديدة', 'New password'),
              (v) => v == null || v.length < 14 || v == current.text
                  ? tr(
                      'عبارة جديدة ومختلفة من 14 حرفًا على الأقل',
                      'Use a different passphrase of at least 14 characters',
                    )
                  : null,
            ),
            field(
              confirm,
              tr('تأكيد الجديدة', 'Confirm new password'),
              (v) => v != replacement.text
                  ? tr('غير متطابقة', 'Does not match')
                  : null,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('إلغاء', 'Cancel')),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, (current.text, replacement.text));
          }
        },
        child: Text(tr('تغيير', 'Change')),
      ),
    ],
  );
}

/// User-controlled Android document picker, not an automatic Drive sync engine.
class BackupCenter extends StatelessWidget {
  final bool arabic, busy;
  final DateTime? lastWrittenAt;
  final bool verified;
  final VoidCallback? onExport, onVerify, onRestore;
  const BackupCenter({
    super.key,
    required this.arabic,
    required this.busy,
    this.lastWrittenAt,
    this.verified = false,
    this.onExport,
    this.onVerify,
    this.onRestore,
  });
  String tr(String ar, String en) => arabic ? ar : en;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.cloud_outlined,
                color: Color(0xFF2FD4B5),
                size: 30,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('مركز النسخ الاحتياطي', 'Backup center'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Google Drive أو التخزين المحلي. اختر الوجهة من نافذة Android إن كانت متاحة. يُحفظ ملف مشفر فقط.',
              'Google Drive or local storage. Choose an available destination in the Android picker. Only encrypted data is written.',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'نسخ يدوي • لا مزامنة تلقائية',
              'Manual backup • No automatic sync',
            ),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: const Color(0xFF2FD4B5)),
          ),
          const SizedBox(height: 12),
          if (onExport != null)
            FilledButton.icon(
              onPressed: busy ? null : onExport,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(tr('إنشاء نسخة مشفرة', 'Create encrypted backup')),
            ),
          OutlinedButton.icon(
            onPressed: busy ? null : onVerify,
            icon: const Icon(Icons.fact_check_outlined),
            label: Text(tr('التحقق من نسخة مشفرة', 'Verify encrypted backup')),
          ),
          if (onRestore != null)
            OutlinedButton.icon(
              onPressed: busy ? null : onRestore,
              icon: const Icon(Icons.restore),
              label: Text(tr('استيراد نسخة مشفرة', 'Restore encrypted backup')),
            ),
          if (onRestore == null)
            Text(
              tr(
                'الاستعادة متاحة قبل إنشاء خزنة جديدة فقط.',
                'Restore is available only before creating a new vault.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (lastWrittenAt != null) ...[
            const SizedBox(height: 8),
            Text(
              tr(
                    'آخر كتابة للملف في هذه الجلسة: ',
                    'Last file write this session: ',
                  ) +
                  MaterialLocalizations.of(
                    context,
                  ).formatTimeOfDay(TimeOfDay.fromDateTime(lastWrittenAt!)),
            ),
            Text(
              tr(
                'تحقق من اكتمال رفع Drive في تطبيق Google Drive نفسه.',
                'Check Drive upload completion in the Google Drive app.',
              ),
            ),
          ],
          if (verified)
            Text(
              tr(
                'نجح التحقق من نسخة خلال هذه الجلسة',
                'A backup was verified this session',
              ),
            ),
          const SizedBox(height: 8),
          Text(
            tr(
              'احتفظ بكلمة مرور النسخة. لا يمكن استرجاعها عبر حساب Google.',
              'Keep the backup password. Your Google account cannot recover it.',
            ),
            style: const TextStyle(color: Colors.orangeAccent),
          ),
        ],
      ),
    ),
  );
}

class ConfirmPasswordDialog extends StatefulWidget {
  final bool arabic;
  final String title;
  const ConfirmPasswordDialog({
    super.key,
    required this.arabic,
    required this.title,
  });
  @override
  State<ConfirmPasswordDialog> createState() => _ConfirmPasswordDialogState();
}

class _ConfirmPasswordDialogState extends State<ConfirmPasswordDialog> {
  final controller = TextEditingController();
  String tr(String ar, String en) => widget.arabic ? ar : en;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: controller,
      autofocus: true,
      maxLength: 1024,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: tr('كلمة المرور الرئيسية', 'Master password'),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('إلغاء', 'Cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text),
        child: Text(tr('تأكيد', 'Confirm')),
      ),
    ],
  );
}
