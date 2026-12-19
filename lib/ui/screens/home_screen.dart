import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../widgets/common_widgets.dart';

/// Home Screen: Search bar, Storage summary, Quick Folders (Topics), Recent files (Grid/List), Multi-select bar.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    final folders = ref.watch(foldersProvider);
    final files = ref.watch(filesProvider).where((f) => !f.isTrashed).toList();
    final viewMode = ref.watch(viewModeProvider);
    final selectedIds = ref.watch(selectedFileIdsProvider);
    final settings = ref.watch(settingsProvider);
    final selectionMode = selectedIds.isNotEmpty;

    final totalBytes = folders.fold<int>(0, (sum, f) => sum + f.totalBytes);
    final totalCount = folders.fold<int>(0, (sum, f) => sum + f.itemCount);

    void toggleSelection(String id) {
      final next = Set<String>.from(selectedIds);
      if (next.contains(id)) {
        next.remove(id);
      } else {
        next.add(id);
      }
      ref.read(selectedFileIdsProvider.notifier).state = next;
    }

    return Scaffold(
      appBar: selectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () =>
                    ref.read(selectedFileIdsProvider.notifier).state = {},
              ),
              title: Text(
                s.t('تم تحديد ${selectedIds.length}', '${selectedIds.length} selected'),
              ),
              actions: [
                IconButton(
                  tooltip: s.share,
                  icon: const Icon(Icons.share_rounded),
                  onPressed: () {},
                ),
                IconButton(
                  tooltip: s.delete,
                  icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                  onPressed: () {
                    for (final id in selectedIds) {
                      ref.read(filesProvider.notifier).moveToTrash(id);
                    }
                    ref.read(selectedFileIdsProvider.notifier).state = {};
                  },
                ),
              ],
            )
          : AppBar(
              title: Row(
                children: [
                  const TankLogoMark(size: 32),
                  const SizedBox(width: 10),
                  Text(s.appName),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: s.favorites,
                  icon: const Icon(Icons.star_outline_rounded),
                  onPressed: () => context.push('/favorites'),
                ),
                IconButton(
                  tooltip: s.trash,
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => context.push('/trash'),
                ),
                IconButton(
                  tooltip: s.settings,
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () => context.push('/settings'),
                ),
              ],
            ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Search Bar Pill
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => context.push('/search'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded,
                              color: scheme.onSurface.withValues(alpha: 0.6)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              s.searchHint,
                              style: TextStyle(
                                color: scheme.onSurface.withValues(alpha: 0.58),
                              ),
                            ),
                          ),
                          Icon(Icons.tune_rounded, size: 20, color: scheme.primary),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Storage Hero Card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient: LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [
                          scheme.primaryContainer,
                          scheme.secondaryContainer.withValues(alpha: 0.72),
                        ],
                      ),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: scheme.surface.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lock_rounded,
                                      size: 14, color: scheme.secondary),
                                  const SizedBox(width: 5),
                                  Text(
                                    settings.storageTarget ==
                                            StorageTarget.tankDriveGroup
                                        ? s.t('قنوات مخصّصة لكل نوع (5)',
                                            'Dedicated Category Channels (5)')
                                        : s.t('الرسائل المحفوظة', 'Saved Messages'),
                                    style: const TextStyle(
                                        fontSize: 11.5, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Text(
                              settings.isPremiumTelegram ? '4GB/file' : '2GB/file',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              formatBytes(totalBytes),
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                s.t('مخزّنة في $totalCount ملف', 'across $totalCount files'),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurface.withValues(alpha: 0.72),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: const SizedBox(
                            height: 8,
                            child: Row(
                              children: [
                                Expanded(flex: 42, child: ColoredBox(color: AppColors.catVideos)),
                                Expanded(flex: 28, child: ColoredBox(color: AppColors.catPhotos)),
                                Expanded(flex: 14, child: ColoredBox(color: AppColors.catDocs)),
                                Expanded(flex: 8, child: ColoredBox(color: AppColors.catAudio)),
                                Expanded(flex: 8, child: ColoredBox(color: AppColors.catOther)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Folders (Topics) Header
                  Row(
                    children: [
                      Text(
                        s.t('المجلدات (Topics)', 'Folders (Topics)'),
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => showNewFolderDialog(context, ref),
                        icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                        label: Text(s.newFolder),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 112,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: folders.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, i) {
                        final folder = folders[i];
                        return SizedBox(
                          width: 148,
                          child: Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () =>
                                  context.push('/folder/${folder.topicId}'),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 18,
                                          backgroundColor:
                                              folder.color.withValues(alpha: 0.16),
                                          child: Icon(folder.icon,
                                              size: 19, color: folder.color),
                                        ),
                                        const Spacer(),
                                        if (folder.isAutoBackup)
                                          Icon(Icons.cloud_sync_rounded,
                                              size: 16, color: scheme.secondary),
                                      ],
                                    ),
                                    const Spacer(),
                                    Text(
                                      folder.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 13.5, fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      s.t('${folder.itemCount} ملف', '${folder.itemCount} items'),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: scheme.onSurface.withValues(alpha: 0.6),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Recent Files Header + Grid/List Toggle
                  Row(
                    children: [
                      Text(
                        s.recentFiles,
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      SegmentedButton<FileViewMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: FileViewMode.grid,
                            icon: Icon(Icons.grid_view_rounded, size: 18),
                          ),
                          ButtonSegment(
                            value: FileViewMode.list,
                            icon: Icon(Icons.view_list_rounded, size: 18),
                          ),
                        ],
                        selected: {viewMode},
                        onSelectionChanged: (v) =>
                            ref.read(viewModeProvider.notifier).state = v.first,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Recent Files Grid or List
          if (viewMode == FileViewMode.grid)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.92,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final file = files[index];
                    return DriveFileGridCard(
                      file: file,
                      selected: selectedIds.contains(file.id),
                      selectionMode: selectionMode,
                      onTap: () {
                        if (selectionMode) {
                          toggleSelection(file.id);
                        } else {
                          context.push('/preview/${file.id}');
                        }
                      },
                      onLongPress: () => toggleSelection(file.id),
                      onMore: () => showFileActionsSheet(context, ref, file),
                    );
                  },
                  childCount: files.length,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              sliver: SliverList.separated(
                itemCount: files.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final file = files[index];
                  return DriveFileListTile(
                    file: file,
                    selected: selectedIds.contains(file.id),
                    selectionMode: selectionMode,
                    onTap: () {
                      if (selectionMode) {
                        toggleSelection(file.id);
                      } else {
                        context.push('/preview/${file.id}');
                      }
                    },
                    onLongPress: () => toggleSelection(file.id),
                    onMore: () => showFileActionsSheet(context, ref, file),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
