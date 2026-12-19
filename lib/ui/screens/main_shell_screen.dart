import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/errors/app_errors.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/common_widgets.dart';
import 'categories_screen.dart';
import 'folder_browser_screen.dart';
import 'home_screen.dart';
import 'transfers_screen.dart';

/// Adaptive Main Shell with 4-tab NavigationBar, active transfer badge, and real Upload/Create FAB.
class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen> {
  int _index = 0;

  Future<void> _pickAndUpload({required FileType type}) async {
    final s = ref.read(stringsProvider);
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: type,
    );
    if (result == null || result.files.isEmpty) return;

    final chatId = ref.read(activeVaultChatIdProvider);
    if (chatId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t(
            'يرجى تسجيل الدخول بحساب تليجرام أولاً للرفع إلى Tank Drive.',
            'Please sign in to Telegram first to upload to Tank Drive.',
          )),
        ),
      );
      return;
    }

    final settings = ref.read(settingsProvider);
    final passphrase = settings.encryptionEnabled
        ? await ref.read(secureStoreProvider).readAesPassphrase()
        : null;

    if (settings.encryptionEnabled && (passphrase == null || passphrase.isEmpty)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            const TankException(TankErrorCode.encryptionPasswordRequired)
                .localizedMessage(isAr: s.isAr),
          ),
        ),
      );
      return;
    }

    final manager = ref.read(uploadManagerProvider);
    for (final picked in result.files) {
      final path = picked.path;
      if (path == null) continue;
      await manager.enqueueUpload(
        chatId: chatId,
        topicId: 1,
        folderName: 'General',
        localPath: path,
        encrypt: settings.encryptionEnabled,
        encryptionPassphrase: passphrase,
        isPremiumAccount: settings.isPremiumTelegram,
      );
    }

    if (mounted) {
      setState(() => _index = 3); // Switch to Transfers tab
    }
  }

  void _openCreateUploadSheet() {
    final s = ref.read(stringsProvider);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.t('إضافة إلى تانك درايف', 'Add to Tank Drive'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _QuickActionTile(
                      icon: Icons.upload_file_rounded,
                      label: s.t('رفع ملفات', 'Upload Files'),
                      onTap: () {
                        Navigator.pop(ctx);
                        _pickAndUpload(type: FileType.any);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickActionTile(
                      icon: Icons.photo_library_rounded,
                      label: s.t('صور وفيديو', 'Photos & Video'),
                      onTap: () {
                        Navigator.pop(ctx);
                        _pickAndUpload(type: FileType.media);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickActionTile(
                      icon: Icons.create_new_folder_rounded,
                      label: s.newFolder,
                      onTap: () {
                        Navigator.pop(ctx);
                        showNewFolderDialog(context, ref);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final activeCount = ref
        .watch(transfersProvider)
        .where((t) =>
            t.status == TransferStatus.active ||
            t.status == TransferStatus.queued)
        .length;

    const pages = [
      HomeScreen(),
      FolderBrowserScreen(),
      CategoriesScreen(),
      TransfersScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateUploadSheet,
        icon: const Icon(Icons.add_rounded),
        label: Text(s.upload),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (v) => setState(() => _index = v),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: s.navHome,
          ),
          NavigationDestination(
            icon: const Icon(Icons.folder_outlined),
            selectedIcon: const Icon(Icons.folder_rounded),
            label: s.navFiles,
          ),
          NavigationDestination(
            icon: const Icon(Icons.donut_small_outlined),
            selectedIcon: const Icon(Icons.donut_small_rounded),
            label: s.navCategories,
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: activeCount > 0,
              label: Text('$activeCount'),
              child: const Icon(Icons.swap_vert_circle_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: activeCount > 0,
              label: Text('$activeCount'),
              child: const Icon(Icons.swap_vert_circle_rounded),
            ),
            label: s.navTransfers,
          ),
        ],
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
          child: Column(
            children: [
              Icon(icon, size: 28, color: scheme.primary),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
