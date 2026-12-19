import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../storage_index/file_metadata_codec.dart';
import '../../telegram_service/telegram_service.dart';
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

    final settings = ref.read(settingsProvider);
    var catChats = ref.read(activeCategoryChatIdsProvider);
    if (catChats.length < FileCategory.values.length) {
      // Channels may still be initializing in background right after instant launch.
      final tg = ref.read(telegramServiceProvider);
      if (tg.currentAuthState == TelegramAuthState.ready) {
        try {
          catChats = await tg.ensureCategoryChannels(
            target: settings.storageTarget == StorageTarget.tankDriveGroup
                ? VaultStorageTarget.tankDriveGroup
                : VaultStorageTarget.savedMessages,
          );
          if (catChats.isNotEmpty) {
            ref.read(activeCategoryChatIdsProvider.notifier).state = catChats;
            ref.read(activeVaultChatIdProvider.notifier).state =
                catChats[FileCategory.docs] ?? catChats.values.first;
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(s.t('تعذّر تجهيز قنوات تليجرام: $e', 'Failed to prepare Telegram channels: $e'))),
            );
          }
          return;
        }
      }
    }

    final fallbackChatId = ref.read(activeVaultChatIdProvider);
    if (catChats.isEmpty && fallbackChatId == null) {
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

    final manager = ref.read(uploadManagerProvider);
    int queued = 0;
    for (final picked in result.files) {
      final path = picked.path;
      if (path == null || path.isEmpty) continue;
      final ext = FileCaptionMetadata.extractExtension(picked.name);
      final category = FileCaptionMetadata.detectCategoryFromExtension(ext);
      final targetChatId = catChats[category] ?? fallbackChatId;
      if (targetChatId == null || targetChatId == 0) continue;

      try {
        await manager.enqueueUpload(
          chatId: targetChatId,
          topicId: 1,
          folderName: category.channelTitle,
          localPath: path,
          encrypt: false,
          encryptionPassphrase: null,
          isPremiumAccount: settings.isPremiumTelegram,
        );
        queued++;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(s.t('تعذّر قراءة الملف (${picked.name}): $e', 'Could not read (${picked.name}): $e'))),
          );
        }
      }
    }

    if (queued > 0 && mounted) {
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
