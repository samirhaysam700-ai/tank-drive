import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/providers/app_providers.dart';
import '../../telegram_service/telegram_service.dart';
import '../widgets/common_widgets.dart';

/// Smart cold-start router: skips Onboarding automatically once API keys & Telegram session exist.
class BootScreen extends ConsumerStatefulWidget {
  const BootScreen({super.key});

  @override
  ConsumerState<BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends ConsumerState<BootScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    final store = ref.read(secureStoreProvider);
    final creds = await store.readApiCredentials();

    if (creds == null) {
      if (mounted) context.go('/onboarding');
      return;
    }

    // Load cached SQLite files/folders immediately for instant UI responsiveness.
    try {
      await ref.read(foldersProvider.notifier).reloadFromDb();
      await ref.read(filesProvider.notifier).reloadFromDb();
    } catch (_) {}

    final tg = ref.read(telegramServiceProvider);
    final settings = ref.read(settingsProvider);

    try {
      await tg.initialize(credentials: creds);
      final authState = await tg.refreshAuthState();

      if (!mounted) return;

      if (authState == TelegramAuthState.ready) {
        try {
          final account = await tg.getCurrentUser();
          ref.read(settingsProvider.notifier).updateAccount(account);
          final chatId = await tg.ensureVaultChat(
            target: settings.storageTarget == StorageTarget.tankDriveGroup
                ? VaultStorageTarget.tankDriveGroup
                : VaultStorageTarget.savedMessages,
          );
          ref.read(activeVaultChatIdProvider.notifier).state = chatId;

          // Sync Telegram history in background without delaying launch.
          unawaited(() async {
            try {
              await ref.read(storageIndexProvider).syncFromTelegram(chatId);
              await ref.read(foldersProvider.notifier).reloadFromDb();
              await ref.read(filesProvider.notifier).reloadFromDb();
            } catch (_) {}
          }());
        } catch (_) {}

        final lockEnabled = await store.readAppLockEnabled();
        if (!mounted) return;
        context.go(lockEnabled ? '/lock' : '/home');
      } else {
        context.go('/login');
      }
    } catch (_) {
      if (mounted) context.go('/onboarding');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const TankLogoMark(size: 84),
            const SizedBox(height: 18),
            const Text(
              'Tank Drive',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.8,
                color: scheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
