import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'vault.dart';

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
  final homeKey = GlobalKey<_VaultHomeState>();
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'KeyVault',
    locale: Locale(arabic ? 'ar' : 'en'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF55D6B3),
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF0C1420),
      cardTheme: const CardThemeData(color: Color(0xFF152334)),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
      ),
    ),
    builder: (context, child) => Listener(
      onPointerDown: (_) => homeKey.currentState?.activity(),
      child: child!,
    ),
    home: VaultHome(
      key: homeKey,
      arabic: arabic,
      onLanguage: () => setState(() => arabic = !arabic),
    ),
  );
}

class VaultHome extends StatefulWidget {
  final bool arabic;
  final VoidCallback onLanguage;
  const VaultHome({super.key, required this.arabic, required this.onLanguage});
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
  bool loading = true,
      busy = false,
      bio = false,
      reveal = false,
      favorites = false;
  int tab = 0, epoch = 0;
  Timer? timer;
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
      if (session != null) {
        lock();
      } else {
        epoch++;
      }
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
    if (store == null || problem != null) return;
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
          opened = await VaultCrypto.unlock(envelope!, password);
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

  Future<String?> passwordDialog(String title) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: tr('كلمة المرور الرئيسية', 'Master password'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(tr('تأكيد', 'Confirm')),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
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

  Future<void> edit([VaultEntry? entry]) async {
    final s = session;
    if (s == null) return;
    final result = await Navigator.of(context).push<VaultEntry>(
      MaterialPageRoute(
        builder: (_) => EntryEditor(arabic: widget.arabic, entry: entry),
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
    if (s == null) return;
    await operation(() async {
      final encoded = Uint8List.fromList(utf8.encode(s.envelope.encode()));
      final ok = await channel.invokeMethod<bool>('exportBackup', {
        'data': encoded,
      });
      if (ok == true) {
        message(
          tr(
            'حُفظت نسخة مشفرة. احتفظ بكلمة مرورها.',
            'Encrypted backup saved. Keep its password.',
          ),
        );
      }
    });
  }

  Future<void> restore() async {
    if (envelope != null || store == null || problem != null) return;
    try {
      final bytes = await channel.invokeMethod<Uint8List>('pickBackup');
      if (bytes == null || !mounted) return;
      final imported = VaultEnvelope.decode(utf8.decode(bytes));
      final password = await passwordDialog(
        tr('أدخل كلمة مرور النسخة', 'Enter backup password'),
      );
      if (password == null || !mounted) return;
      await operation(() async {
        final checked = await VaultCrypto.unlock(imported, password);
        checked.lock();
        await store!.persist(imported, createOnly: true);
        envelope = imported;
        await refreshBio();
        message(
          tr(
            'تم الاستيراد. افتح الخزنة بكلمة المرور.',
            'Imported. Unlock with the master password.',
          ),
        );
      });
    } catch (_) {
      message(tr('لم يتم استيراد الملف', 'Backup import failed'));
    }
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
              Icon(Icons.shield_outlined),
              SizedBox(width: 10),
              Text('KeyVault', style: TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
          actions: [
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
                          ? GeneratorPanel(arabic: widget.arabic, onCopy: copy)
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
            const Icon(Icons.shield, size: 72, color: Color(0xFF55D6B3)),
            const SizedBox(height: 24),
            heading(
              envelope == null
                  ? tr('أنشئ خزنتك', 'Create your vault')
                  : tr('خزنتك مقفلة', 'Vault locked'),
              tr(
                'خصوصية محلية. بدون خادم أو إنترنت.',
                'Local privacy. No server or internet.',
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
                onPressed: busy ? null : enter,
                icon: const Icon(Icons.lock_open),
                label: Text(
                  envelope == null
                      ? tr('إنشاء', 'Create')
                      : tr('فتح', 'Unlock'),
                ),
              ),
              if (bio)
                OutlinedButton.icon(
                  onPressed: busy ? null : bioUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: Text(tr('فتح بالبصمة', 'Biometric unlock')),
                ),
              if (envelope == null)
                TextButton(
                  onPressed: busy ? null : restore,
                  child: Text(
                    tr('استيراد نسخة مشفرة', 'Restore encrypted backup'),
                  ),
                ),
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
    final query = search.text.trim().toLowerCase();
    final items =
        s.entries
            .where(
              (e) =>
                  (!favorites || e.favorite) &&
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
        heading(
          tr('خزنة كلمات المرور', 'Password vault'),
          tr('بياناتك تبقى على جهازك', 'Your data stays on your device'),
        ),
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
              ),
            ),
            Expanded(
              child: _stat(
                tr('مكررة', 'Reused'),
                audit['reused']!,
                Icons.copy_all,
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
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilterChip(
            label: Text(tr('المفضلة', 'Favorites')),
            selected: favorites,
            onSelected: (v) => setState(() => favorites = v),
          ),
        ),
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
              subtitle: Text(
                [e.username, e.category].where((v) => v.isNotEmpty).join(' • '),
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
                      } else {
                        edit(e);
                      }
                    },
                    itemBuilder: (_) => [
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

  Widget _stat(String label, int number, IconData icon) => Card(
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
          leading: const Icon(Icons.file_download_outlined),
          title: Text(tr('تصدير نسخة مشفرة', 'Export encrypted backup')),
          subtitle: Text(
            tr(
              'تحتاج كلمة المرور الرئيسية لاستعادتها',
              'Master password required to restore',
            ),
          ),
          onTap: busy ? null : backup,
        ),
      ),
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
  bool lower = true, upper = true, digits = true, symbols = true;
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
  const EntryEditor({super.key, required this.arabic, this.entry});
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
    password = TextEditingController(text: e?.password);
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
      enableSuggestions: !secret,
      autocorrect: !secret,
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
                    appBar: AppBar(title: const Text('KeyVault')),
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
