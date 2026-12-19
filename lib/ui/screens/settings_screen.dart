import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/errors/app_errors.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/ota_updater_service.dart';
import '../../core/theme/app_colors.dart';
import '../../telegram_service/telegram_service.dart';
import '../widgets/common_widgets.dart';

/// Complete Settings Screen covering Storage Target ("Tank Drive" group vs Saved Messages),
/// Auto Backup, AES-256 Encryption Passphrase, App Lock PIN/Biometric, Theme/Language,
/// Index Sync & Pinned Backup, API Credentials Change, and Logout & Wipe.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _setAesPassphrase(BuildContext context, WidgetRef ref) async {
    final s = ref.read(stringsProvider);
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('كلمة مرور تشفير AES-256', 'AES-256 Encryption Passphrase')),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(
            hintText: s.t('أدخل كلمة مرور قوية...', 'Enter strong passphrase...'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(
            onPressed: () async {
              if (controller.text.trim().length >= 6) {
                await ref
                    .read(secureStoreProvider)
                    .saveAesPassphrase(controller.text.trim());
                ref.read(settingsProvider.notifier).toggleEncryption(true);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
  }

  Future<void> _setAppPin(BuildContext context, WidgetRef ref) async {
    final s = ref.read(stringsProvider);
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('تعيين رمز PIN (4 أرقام)', 'Set 4-Digit App PIN')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 4,
          obscureText: true,
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(
            onPressed: () async {
              if (controller.text.trim().length == 4) {
                await ref.read(secureStoreProvider).saveAppPin(controller.text.trim());
                ref.read(settingsProvider.notifier).toggleAppLock(true);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
  }

  Future<void> _runSync(BuildContext context, WidgetRef ref, {bool exportBackup = false}) async {
    final s = ref.read(stringsProvider);
    final chatId = ref.read(activeVaultChatIdProvider);
    if (chatId == null) return;
    try {
      final index = ref.read(storageIndexProvider);
      if (exportBackup) {
        await index.exportPinnedIndexBackup(chatId);
      } else {
        await index.syncFromTelegram(chatId);
        await ref.read(foldersProvider.notifier).reloadFromDb();
        await ref.read(filesProvider.notifier).reloadFromDb();
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              exportBackup
                  ? s.t('تم حفظ نسخة احتياطية مثبّتة من الفهرس داخل الجروب',
                      'Pinned index backup saved in Tank Drive group')
                  : s.t('تمت مزامنة الفهرس من تليجرام بنجاح', 'Index synced from Telegram'),
            ),
          ),
        );
      }
    } on TankException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.localizedMessage(isAr: s.isAr))),
        );
      }
    }
  }

  Future<void> _checkForOtaUpdate(BuildContext context, WidgetRef ref) async {
    final s = ref.read(stringsProvider);
    final updater = OtaUpdaterService();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.t('جاري التحقق من تحديثات GitHub...', 'Checking GitHub Releases...'))),
    );
    try {
      final release = await updater.checkForUpdate();
      if (!context.mounted) return;
      if (release == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.t(
              'أنت تستخدم أحدث إصدار (${OtaUpdaterService.currentVersion})',
              'You are on the latest version (${OtaUpdaterService.currentVersion})',
            )),
          ),
        );
        return;
      }

      double progress = 0;
      bool downloading = false;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: Text(s.t('تحديث جديد متاح (${release.tagName})', 'Update Available (${release.tagName})')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(release.notes),
                if (downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: progress),
                  const SizedBox(height: 6),
                  Text('${(progress * 100).round()}%'),
                ],
              ],
            ),
            actions: [
              if (!downloading)
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(s.cancel),
                ),
              FilledButton(
                onPressed: downloading
                    ? null
                    : () async {
                        setState(() => downloading = true);
                        try {
                          await updater.downloadAndInstall(
                            release,
                            onProgress: (p) {
                              if (ctx.mounted) setState(() => progress = p);
                            },
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        } catch (e) {
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('$e')),
                            );
                          }
                        }
                      },
                child: Text(s.t('تحميل وتثبيت التحديث', 'Download & Install')),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.t('تعذر التحقق من التحديثات: $e', 'Update check failed: $e'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          // Connected Telegram Account Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      settings.connectedName.isNotEmpty
                          ? settings.connectedName.substring(0, 1)
                          : 'T',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          settings.connectedName,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          settings.connectedPhone,
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurface.withValues(alpha: 0.68),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Chip(
                    avatar: const Icon(Icons.verified_rounded,
                        size: 16, color: AppColors.success),
                    label: Text(
                      settings.isPremiumTelegram ? 'Premium (4GB)' : s.t('متصل', 'Connected'),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const PrivacyReassuranceBanner(),
          const SizedBox(height: 20),

          // Section 1: Storage Target
          _SectionTitle(s.t('مكان التخزين', 'Storage Location')),
          Card(
            child: Column(
              children: [
                RadioListTile<StorageTarget>(
                  value: StorageTarget.tankDriveGroup,
                  groupValue: settings.storageTarget,
                  onChanged: (v) async {
                    notifier.setStorageTarget(v!);
                    await ref
                        .read(secureStoreProvider)
                        .saveStorageTarget('tank_drive_group');
                    final tg = ref.read(telegramServiceProvider);
                    if (tg.currentAuthState == TelegramAuthState.ready) {
                      final cid = await tg.ensureVaultChat(
                        target: VaultStorageTarget.tankDriveGroup,
                      );
                      ref.read(activeVaultChatIdProvider.notifier).state = cid;
                    }
                  },
                  title: Text(s.t('جروب خاص "Tank Drive" (الافتراضي)',
                      'Private Group "Tank Drive" (Default)')),
                  subtitle: Text(s.t(
                    'يدعم المجلدات (Topics) وفهرس احتياطي مثبّت',
                    'Supports Topic folders & pinned index backup',
                  )),
                ),
                const Divider(),
                RadioListTile<StorageTarget>(
                  value: StorageTarget.savedMessages,
                  groupValue: settings.storageTarget,
                  onChanged: (v) async {
                    notifier.setStorageTarget(v!);
                    await ref
                        .read(secureStoreProvider)
                        .saveStorageTarget('saved_messages');
                    final tg = ref.read(telegramServiceProvider);
                    if (tg.currentAuthState == TelegramAuthState.ready) {
                      final cid = await tg.ensureVaultChat(
                        target: VaultStorageTarget.savedMessages,
                      );
                      ref.read(activeVaultChatIdProvider.notifier).state = cid;
                    }
                  },
                  title: Text(s.t('الرسائل المحفوظة (Saved Messages)',
                      'Saved Messages')),
                  subtitle: Text(s.t(
                    'تخزين مباشر في محادثة الرسائل المحفوظة بحسابك',
                    'Store directly inside your Telegram Saved Messages',
                  )),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Section 2: Auto Backup & Security
          _SectionTitle(s.t('النسخ الاحتياطي والأمان', 'Backup & Security')),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.photo_camera_back_rounded),
                  title: Text(s.t('الرفع التلقائي للكاميرا (Auto Backup)',
                      'Camera Auto Backup')),
                  subtitle: Text(s.t('حفظ صور وفيديوهات الكاميرا في مجلد مخصص',
                      'Automatically back up camera media to dedicated folder')),
                  value: settings.autoBackupEnabled,
                  onChanged: notifier.toggleAutoBackup,
                ),
                if (settings.autoBackupEnabled) ...[
                  const Divider(),
                  SwitchListTile(
                    secondary: const Icon(Icons.wifi_rounded),
                    title: Text(s.t('الرفع عبر Wi-Fi فقط', 'Upload on Wi-Fi only')),
                    value: settings.autoBackupWifiOnly,
                    onChanged: notifier.toggleAutoBackupWifi,
                  ),
                ],
                const Divider(),
                SwitchListTile(
                  secondary: const Icon(Icons.enhanced_encryption_rounded),
                  title: Text(s.t('تشفير AES-256 قبل الرفع',
                      'Client-side AES-256 Encryption')),
                  subtitle: Text(s.t('تشفير الملفات بكلمة سرك قبل وصولها لتليجرام',
                      'Encrypt files with your passphrase before uploading')),
                  value: settings.encryptionEnabled,
                  onChanged: (enabled) {
                    if (enabled) {
                      _setAesPassphrase(context, ref);
                    } else {
                      notifier.toggleEncryption(false);
                    }
                  },
                ),
                const Divider(),
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint_rounded),
                  title: Text(s.t('قفل التطبيق (بصمة / PIN)',
                      'App Lock (Biometric / PIN)')),
                  subtitle: Text(s.t(
                    'يُقفل التطبيق تلقائياً ويطلب بصمتك الحقيقية عند الرجوع إليه',
                    'Locks automatically and asks for your fingerprint on resume',
                  )),
                  value: settings.appLockEnabled,
                  onChanged: (enabled) {
                    if (enabled) {
                      _setAppPin(context, ref);
                    } else {
                      notifier.toggleAppLock(false);
                    }
                  },
                ),
                if (settings.appLockEnabled) ...[
                  const Divider(),
                  SwitchListTile(
                    secondary: const Icon(Icons.verified_user_outlined),
                    title: Text(s.t('تفعيل بصمة الإصبع الحقيقية',
                        'Enable Real Fingerprint Unlock')),
                    value: settings.biometricEnabled,
                    onChanged: notifier.toggleBiometric,
                  ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.lock_open_rounded),
                    title: Text(s.t('تجربة شاشة القفل والبصمة الآن',
                        'Test Lock & Fingerprint Now')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/lock'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Section 3: Appearance & Language
          _SectionTitle(s.t('المظهر واللغة', 'Appearance & Language')),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: Text(s.t('المظهر', 'Theme')),
                  trailing: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                          value: ThemeMode.light,
                          label: Text(s.t('فاتح', 'Light'))),
                      ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text(s.t('داكن', 'Dark'))),
                      ButtonSegment(
                          value: ThemeMode.system,
                          label: Text(s.t('النظام', 'Auto'))),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (v) => notifier.setThemeMode(v.first),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.translate_rounded),
                  title: Text(s.t('اللغة', 'Language')),
                  trailing: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'ar', label: Text('العربية')),
                      ButtonSegment(value: 'en', label: Text('EN')),
                    ],
                    selected: {settings.locale.languageCode},
                    onSelectionChanged: (v) => notifier.setLocale(Locale(v.first)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Section 4: Index & Cache
          _SectionTitle(s.t('الفهرس والكاش', 'Index & Cache')),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.sync_rounded),
                  title: Text(s.t('مزامنة الفهرس من تليجرام',
                      'Sync Index from Telegram')),
                  subtitle: Text(s.t('إعادة بناء SQLite من الرسالة المثبّتة ورسائل الجروب',
                      'Rebuild local SQLite index from pinned backup & group history')),
                  onTap: () => _runSync(context, ref, exportBackup: false),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.push_pin_outlined),
                  title: Text(s.t('حفظ نسخة احتياطية مثبّتة للفهرس',
                      'Export Pinned Index Backup')),
                  subtitle: Text(s.t('تثبيت ملف فهرس مضغوط داخل جروب Tank Drive',
                      'Pin compressed SQLite snapshot in Tank Drive group')),
                  onTap: () => _runSync(context, ref, exportBackup: true),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: Text(s.t('مسح كاش التصغيرات', 'Clear Thumbnail Cache')),
                  trailing: Text(formatBytes(settings.localCacheBytes)),
                  onTap: notifier.clearCache,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.system_update_rounded),
                  title: Text(s.t('التحقق من التحديثات الهوائية (GitHub)',
                      'Check for OTA Updates (GitHub)')),
                  subtitle: const Text(
                    'v${OtaUpdaterService.currentVersion} (build ${OtaUpdaterService.currentBuildNumber})',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _checkForOtaUpdate(context, ref),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Section 5: API & Account Danger Zone
          _SectionTitle(s.t('بيانات API والحساب', 'API & Account')),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.key_rounded),
                  title: Text(s.t('تغيير بيانات API', 'Change API Credentials')),
                  subtitle: Text(s.t('تحديث api_id و api_hash المخزّنين محلياً',
                      'Update locally stored api_id & api_hash')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await ref.read(secureStoreProvider).clearApiCredentials();
                    if (context.mounted) context.go('/onboarding');
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.logout_rounded, color: AppColors.danger),
                  title: Text(
                    s.t('تسجيل الخروج وحذف البيانات المحلية',
                        'Log Out & Wipe Local Data'),
                    style: const TextStyle(
                        color: AppColors.danger, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(s.t(
                    'يحذف الجلسة والفهرس المحلي فقط (ملفاتك على تليجرام تبقى آمنة)',
                    'Removes local session & SQLite cache only (Telegram files remain safe)',
                  )),
                  onTap: () {
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(s.t('تأكيد تسجيل الخروج', 'Confirm Logout')),
                        content: Text(s.t(
                          'سيتم مسح بيانات الجلسة ومفاتيح API والفهرس المحلي من هذا الجهاز.',
                          'Local session, API credentials, and SQLite index will be wiped.',
                        )),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: Text(s.cancel),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.danger,
                            ),
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await ref.read(telegramServiceProvider).logoutAndWipeSession();
                              await ref.read(storageDbProvider).wipeDatabase();
                              await ref.read(thumbnailCacheProvider).clearCache();
                              if (context.mounted) context.go('/onboarding');
                            },
                            child: Text(s.t('تسجيل الخروج', 'Log Out')),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
