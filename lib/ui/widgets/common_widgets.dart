import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';

/// Official Tank Drive brand mark using the user's TD Cloud & Folder icon asset.
class TankLogoMark extends StatelessWidget {
  final double size;
  const TankLogoMark({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(size * 0.24);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.34),
            blurRadius: size * 0.36,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          'assets/images/app_icon.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}

/// Privacy reassurance banner reminding the user their data never leaves their Telegram account.
class PrivacyReassuranceBanner extends ConsumerWidget {
  const PrivacyReassuranceBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.secondary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_user_rounded, color: scheme.secondary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              s.privacyReassurance,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Visual thumbnail widget for photos, videos, audio, docs & archives.
class FileThumbnailBox extends StatelessWidget {
  final DriveFile file;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;

  const FileThumbnailBox({
    super.key,
    required this.file,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });

  @override
  Widget build(BuildContext context) {
    final isMedia = file.category == FileCategory.photos ||
        file.category == FileCategory.videos;
    final hasLocalImage = file.category == FileCategory.photos &&
        file.localPath != null &&
        file.localPath!.isNotEmpty &&
        File(file.localPath!).existsSync();

    return ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isMedia
                ? [
                    file.previewTint.withValues(alpha: 0.85),
                    file.previewTint.withValues(alpha: 0.40),
                  ]
                : [
                    file.category.color.withValues(alpha: 0.16),
                    file.category.color.withValues(alpha: 0.06),
                  ],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (hasLocalImage)
              Positioned.fill(
                child: Image.file(
                  File(file.localPath!),
                  fit: BoxFit.cover,
                  cacheWidth: 360,
                  errorBuilder: (_, __, ___) => Icon(
                    file.category.icon,
                    size: (height != null && height! < 64) ? 24 : 38,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              )
            else
              Icon(
                file.category.icon,
                size: (height != null && height! < 64) ? 24 : 38,
                color: isMedia ? Colors.white.withValues(alpha: 0.92) : file.category.color,
              ),
            if (file.chunkCount > 1)
              PositionedDirectional(
                bottom: 6,
                start: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${file.chunkCount}x',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              bottom: 6,
              end: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isMedia
                      ? Colors.black.withValues(alpha: 0.55)
                      : file.category.color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  file.extension,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isMedia ? Colors.white : file.category.color,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grid card for a single DriveFile with multi-select and quick action trigger.
class DriveFileGridCard extends StatelessWidget {
  final DriveFile file;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMore;

  const DriveFileGridCard({
    super.key,
    required this.file,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: FileThumbnailBox(file: file)),
                    if (selectionMode)
                      PositionedDirectional(
                        top: 6,
                        end: 6,
                        child: CircleAvatar(
                          radius: 12,
                          backgroundColor: selected
                              ? scheme.primary
                              : Colors.black.withValues(alpha: 0.45),
                          child: Icon(
                            selected ? Icons.check_rounded : Icons.circle_outlined,
                            size: 15,
                            color: selected ? scheme.onPrimary : Colors.white,
                          ),
                        ),
                      )
                    else if (file.isFavorite)
                      const PositionedDirectional(
                        top: 6,
                        end: 6,
                        child: Icon(
                          Icons.star_rounded,
                          size: 18,
                          color: AppColors.goldDark,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onMore,
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.more_vert_rounded, size: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${formatBytes(file.sizeBytes)} • ${file.folderName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// List row for a single DriveFile.
class DriveFileListTile extends StatelessWidget {
  final DriveFile file;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMore;

  const DriveFileListTile({
    super.key,
    required this.file,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.35)
          : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 1.6 : 1,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        onTap: onTap,
        onLongPress: onLongPress,
        leading: FileThumbnailBox(
          file: file,
          width: 48,
          height: 48,
          borderRadius: BorderRadius.circular(12),
        ),
        title: Text(
          file.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Row(
          children: [
            Text(
              formatBytes(file.sizeBytes),
              style: const TextStyle(fontSize: 12),
            ),
            const Text(' • ', style: TextStyle(fontSize: 12)),
            Flexible(
              child: Text(
                file.folderName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            if (file.isFavorite) ...[
              const SizedBox(width: 6),
              const Icon(Icons.star_rounded, size: 14, color: AppColors.goldDark),
            ],
          ],
        ),
        trailing: selectionMode
            ? Checkbox(value: selected, onChanged: (_) => onTap())
            : IconButton(
                icon: const Icon(Icons.more_vert_rounded),
                onPressed: onMore,
              ),
      ),
    );
  }
}

/// Modal Bottom Sheet for single-file actions (Download, Share, Favorite, Rename, Move, Delete).
Future<void> showFileActionsSheet(
  BuildContext context,
  WidgetRef ref,
  DriveFile file,
) async {
  final s = ref.read(stringsProvider);
  final folders = ref.read(foldersProvider);

  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: FileThumbnailBox(file: file, width: 46, height: 46),
                title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${formatBytes(file.sizeBytes)} • Topic: ${file.folderName}',
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: Text(s.t('فتح الملف', 'Open File')),
                onTap: () async {
                  Navigator.pop(ctx);
                  final local = await _ensureLocalFile(context, ref, file);
                  if (local != null) {
                    await OpenFilex.open(local.path);
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.download_rounded),
                title: Text(s.download),
                onTap: () async {
                  Navigator.pop(ctx);
                  final local = await _ensureLocalFile(context, ref, file);
                  if (local != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(s.t('تم تنزيل الملف بنجاح', 'File downloaded')),
                      ),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_rounded),
                title: Text(s.share),
                onTap: () async {
                  Navigator.pop(ctx);
                  final local = await _ensureLocalFile(context, ref, file);
                  if (local != null) {
                    await Share.shareXFiles([XFile(local.path)], text: file.name);
                  }
                },
              ),
              ListTile(
                leading: Icon(
                  file.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: file.isFavorite ? AppColors.goldDark : null,
                ),
                title: Text(
                  file.isFavorite
                      ? s.t('إزالة من المفضلة', 'Remove from Favorites')
                      : s.t('إضافة للمفضلة', 'Add to Favorites'),
                ),
                onTap: () {
                  ref.read(filesProvider.notifier).toggleFavorite(file.id);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline_rounded),
                title: Text(s.rename),
                onTap: () {
                  Navigator.pop(ctx);
                  _showRenameDialog(context, ref, file);
                },
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_move_rounded),
                title: Text(s.move),
                onTap: () {
                  Navigator.pop(ctx);
                  _showMoveDialog(context, ref, file, folders);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                title: Text(
                  s.t('نقل إلى سلة المحذوفات', 'Move to Trash'),
                  style: const TextStyle(color: AppColors.danger),
                ),
                onTap: () {
                  ref.read(filesProvider.notifier).moveToTrash(file.id);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<File?> _ensureLocalFile(
  BuildContext context,
  WidgetRef ref,
  DriveFile file,
) async {
  if (file.localPath != null &&
      file.localPath!.isNotEmpty &&
      await File(file.localPath!).exists()) {
    return File(file.localPath!);
  }
  if (file.tdFileId == 0) return null;
  try {
    final downloaded = await ref
        .read(uploadManagerProvider)
        .downloadFile(file: file, tdFileId: file.tdFileId);
    return downloaded;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
    return null;
  }
}

Future<void> _showRenameDialog(
  BuildContext context,
  WidgetRef ref,
  DriveFile file,
) async {
  final s = ref.read(stringsProvider);
  final controller = TextEditingController(text: file.name);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.rename),
      content: TextField(controller: controller, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        FilledButton(
          onPressed: () {
            if (controller.text.trim().isNotEmpty) {
              ref.read(filesProvider.notifier).renameFile(file.id, controller.text.trim());
            }
            Navigator.pop(ctx);
          },
          child: Text(s.save),
        ),
      ],
    ),
  );
}

Future<void> _showMoveDialog(
  BuildContext context,
  WidgetRef ref,
  DriveFile file,
  List<DriveFolder> folders,
) async {
  final s = ref.read(stringsProvider);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('نقل إلى مجلد (Topic)', 'Move to Folder (Topic)')),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: folders.length,
          separatorBuilder: (_, __) => const Divider(),
          itemBuilder: (_, i) {
            final folder = folders[i];
            return ListTile(
              leading: Icon(folder.icon, color: folder.color),
              title: Text(folder.name),
              trailing: folder.topicId == file.topicId
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () {
                ref.read(filesProvider.notifier).moveFile(file.id, folder);
                Navigator.pop(ctx);
              },
            );
          },
        ),
      ),
    ),
  );
}

/// Dialog for creating a new Topic folder.
Future<void> showNewFolderDialog(BuildContext context, WidgetRef ref) async {
  final s = ref.read(stringsProvider);
  final controller = TextEditingController();
  Color selectedColor = AppColors.goldDark;
  final palette = [
    AppColors.goldDark,
    AppColors.tealDark,
    AppColors.catDocs,
    AppColors.catVideos,
    AppColors.catPhotos,
  ];

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(s.t('إنشاء مجلد جديد (Topic)', 'Create New Folder (Topic)')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                hintText: s.t('اسم المجلد...', 'Folder name...'),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final c in palette)
                  GestureDetector(
                    onTap: () => setState(() => selectedColor = c),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: c,
                      child: selectedColor == c
                          ? const Icon(Icons.check, size: 16, color: Colors.white)
                          : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                ref
                    .read(foldersProvider.notifier)
                    .createFolder(name, selectedColor, Icons.folder_rounded);
              }
              Navigator.pop(ctx);
            },
            child: Text(s.t('إنشاء', 'Create')),
          ),
        ],
      ),
    ),
  );
}
