import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/app_router.dart';
import '../../telegram_service/secure_credential_store.dart';
import '../../telegram_service/telegram_service.dart';
import '../widgets/common_widgets.dart';

/// Instant cold-start router:
/// Reads only local secure storage + cached SQLite index so the app opens immediately,
/// then connects TDLib and syncs the 5 per-category channels cleanly in the background.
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

    // 1. Read local-only state in parallel (fast — zero network calls!)
    final results = await Future.wait([
      store.readApiCredentials(),
      store.readSessionReady(),
      store.readAppLockEnabled(),
      store.readAllCategoryChatIds(),
      store.readVaultChatId(),
      store.readStorageTarget(),
    ]);

    final creds = results[0] as ApiCredentials?;
    final sessionReady = results[1] as bool;
    final lockEnabled = results[2] as bool;
    final cachedCatChats = results[3] as Map<FileCategory, int>;
    final cachedVaultId = results[4] as int?;
    final savedTargetStr = results[5] as String?;

    if (creds == null) {
      if (mounted) context.go('/onboarding');
      return;
    }

    // Load cached SQLite files/folders immediately for instant UI responsiveness.
    try {
      await Future.wait([
        ref.read(foldersProvider.notifier).reloadFromDb(),
        ref.read(filesProvider.notifier).reloadFromDb(),
      ]);
    } catch (_) {}

    if (cachedCatChats.isNotEmpty) {
      ref.read(activeCategoryChatIdsProvider.notifier).state = cachedCatChats;
      ref.read(activeVaultChatIdProvider.notifier).state =
          cachedCatChats[FileCategory.docs] ?? cachedCatChats.values.first;
    } else if (cachedVaultId != null) {
      ref.read(activeVaultChatIdProvider.notifier).state = cachedVaultId;
    }

    final target = savedTargetStr == 'saved_messages'
        ? VaultStorageTarget.savedMessages
        : VaultStorageTarget.tankDriveGroup;

    // Grab the root ProviderContainer BEFORE navigating away (BootScreen will unmount).
    final container = ProviderScope.containerOf(context, listen: false);

    // 2. If user already logged in before, enter Home/Lock IMMEDIATELY without blocking on TDLib!
    if (sessionReady) {
      if (!mounted) return;
      context.go(lockEnabled ? '/lock' : '/home');
      unawaited(_connectAndSyncInBackground(container, creds, target));
      return;
    }

    // 3. First-time session (not yet logged in): connect TDLib briefly to check auth state.
    final tg = ref.read(telegramServiceProvider);
    try {
      await tg.initialize(credentials: creds);
      final authState = await tg.refreshAuthState();
      if (!mounted) return;

      if (authState == TelegramAuthState.ready) {
        await store.saveSessionReady(true);
        if (!mounted) return;
        context.go(lockEnabled ? '/lock' : '/home');
        unawaited(_connectAndSyncInBackground(container, creds, target));
      } else {
        context.go('/login');
      }
    } catch (_) {
      if (mounted) context.go('/onboarding');
    }
  }

  Future<void> _connectAndSyncInBackground(
    ProviderContainer container,
    ApiCredentials creds,
    VaultStorageTarget target,
  ) async {
    final tg = container.read(telegramServiceProvider);
    final store = container.read(secureStoreProvider);

    try {
      await tg.initialize(credentials: creds);
      final authState = await tg.refreshAuthState();

      if (authState == TelegramAuthState.waitingPhone ||
          authState == TelegramAuthState.waitingCode ||
          authState == TelegramAuthState.waitingPassword) {
        await store.saveSessionReady(false);
        appRouter.go('/login');
        return;
      }
      if (authState != TelegramAuthState.ready) return;

      await store.saveSessionReady(true);

      // Update connected account badge
      try {
        final account = await tg.getCurrentUser();
        container.read(settingsProvider.notifier).updateAccount(account);
      } catch (_) {}

      // Ensure the 5 dedicated category channels (idempotent + mutex-guarded — zero duplicates!)
      final catChats = await tg.ensureCategoryChannels(target: target);
      if (catChats.isNotEmpty) {
        container.read(activeCategoryChatIdsProvider.notifier).state = catChats;
        container.read(activeVaultChatIdProvider.notifier).state =
            catChats[FileCategory.docs] ?? catChats.values.first;

        // Sync recent messages across all category channels in background
        final index = container.read(storageIndexProvider);
        await index.syncFromCategoryChannels(catChats);
        await container.read(foldersProvider.notifier).reloadFromDb();
        await container.read(filesProvider.notifier).reloadFromDb();
      }
    } catch (_) {
      // Never crash or kick the user out on transient offline launch.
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
