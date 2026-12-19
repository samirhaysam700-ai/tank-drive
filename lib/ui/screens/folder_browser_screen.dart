import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/common_widgets.dart';

/// Folder Browser: Shows all Topic folders when [topicId] is null, or files inside that Topic.
class FolderBrowserScreen extends ConsumerWidget {
  final int? topicId;
  const FolderBrowserScreen({super.key, this.topicId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final folders = ref.watch(foldersProvider);
    final allFiles = ref.watch(filesProvider).where((f) => !f.isTrashed).toList();
    final viewMode = ref.watch(viewModeProvider);
    final sort = ref.watch(sortOptionProvider);

    final activeFolder = topicId == null
        ? null
        : folders.where((f) => f.topicId == topicId).firstOrNull;

    final folderFiles = allFiles
        .where((f) => topicId == null || f.topicId == topicId)
        .toList();

    folderFiles.sort((a, b) {
      return switch (sort) {
        SortOption.newest => b.uploadedAt.compareTo(a.uploadedAt),
        SortOption.oldest => a.uploadedAt.compareTo(b.uploadedAt),
        SortOption.nameAsc => a.name.compareTo(b.name),
        SortOption.sizeDesc => b.sizeBytes.compareTo(a.sizeBytes),
      };
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(activeFolder?.name ?? s.t('ملفاتي والمجلدات', 'My Files & Folders')),
        actions: [
          PopupMenuButton<SortOption>(
            tooltip: s.t('ترتيب', 'Sort'),
            icon: const Icon(Icons.sort_rounded),
            initialValue: sort,
            onSelected: (v) => ref.read(sortOptionProvider.notifier).state = v,
            itemBuilder: (_) => [
              PopupMenuItem(value: SortOption.newest, child: Text(s.t('الأحدث أولاً', 'Newest first'))),
              PopupMenuItem(value: SortOption.oldest, child: Text(s.t('الأقدم أولاً', 'Oldest first'))),
              PopupMenuItem(value: SortOption.nameAsc, child: Text(s.t('الاسم (أ - ي)', 'Name (A-Z)'))),
              PopupMenuItem(value: SortOption.sizeDesc, child: Text(s.t('الحجم (الأكبر)', 'Largest size'))),
            ],
          ),
          IconButton(
            tooltip: viewMode == FileViewMode.grid ? 'List' : 'Grid',
            icon: Icon(
              viewMode == FileViewMode.grid
                  ? Icons.view_list_rounded
                  : Icons.grid_view_rounded,
            ),
            onPressed: () {
              ref.read(viewModeProvider.notifier).state =
                  viewMode == FileViewMode.grid ? FileViewMode.list : FileViewMode.grid;
            },
          ),
          if (topicId == null)
            IconButton(
              tooltip: s.newFolder,
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: () => showNewFolderDialog(context, ref),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (topicId == null) ...[
            Text(
              s.t('مجلدات تليجرام (Topics)', 'Telegram Folders (Topics)'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: folders.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.55,
              ),
              itemBuilder: (context, i) {
                final folder = folders[i];
                return Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => context.push('/folder/${folder.topicId}'),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(folder.icon, color: folder.color, size: 26),
                              const Spacer(),
                              if (!folder.isGeneral)
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  iconSize: 18,
                                  onSelected: (action) {
                                    if (action == 'delete') {
                                      ref
                                          .read(foldersProvider.notifier)
                                          .deleteFolder(folder.topicId);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(s.delete),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          const Spacer(),
                          Text(
                            folder.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${folder.itemCount} • ${formatBytes(folder.totalBytes)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 22),
            Text(
              s.t('كل الملفات', 'All Files'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
          ],
          if (folderFiles.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 64),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.folder_open_rounded,
                      size: 56,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.35),
                    ),
                    const SizedBox(height: 10),
                    Text(s.t('المجلد فارغ حالياً', 'This folder is empty')),
                  ],
                ),
              ),
            )
          else if (viewMode == FileViewMode.grid)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: folderFiles.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (context, i) {
                final file = folderFiles[i];
                return DriveFileGridCard(
                  file: file,
                  selected: false,
                  selectionMode: false,
                  onTap: () => context.push('/preview/${file.id}'),
                  onLongPress: () => showFileActionsSheet(context, ref, file),
                  onMore: () => showFileActionsSheet(context, ref, file),
                );
              },
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: folderFiles.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final file = folderFiles[i];
                return DriveFileListTile(
                  file: file,
                  selected: false,
                  selectionMode: false,
                  onTap: () => context.push('/preview/${file.id}'),
                  onLongPress: () => showFileActionsSheet(context, ref, file),
                  onMore: () => showFileActionsSheet(context, ref, file),
                );
              },
            ),
        ],
      ),
    );
  }
}
