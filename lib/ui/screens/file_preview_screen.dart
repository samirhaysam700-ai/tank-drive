import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';

/// Unified File Preview screen supporting Images (pinch-to-zoom), Video/Audio streaming UI, and PDF/Docs.
class FilePreviewScreen extends ConsumerWidget {
  final String fileId;
  const FilePreviewScreen({super.key, required this.fileId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final file = ref
        .watch(filesProvider)
        .where((f) => f.id == fileId)
        .firstOrNull;

    if (file == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(s.t('الملف غير موجود', 'File not found'))),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.7),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              file.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: Colors.white),
            ),
            Text(
              '${formatBytes(file.sizeBytes)} • ${file.folderName}',
              style: TextStyle(
                fontSize: 11.5,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(
              file.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: file.isFavorite ? AppColors.goldDark : Colors.white,
            ),
            onPressed: () =>
                ref.read(filesProvider.notifier).toggleFavorite(file.id),
          ),
          IconButton(
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => _showMetadataSheet(context, s.isAr, file),
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          child: Container(
            margin: const EdgeInsets.all(20),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  file.previewTint.withValues(alpha: 0.85),
                  const Color(0xFF161B22),
                ],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(file.category.icon, size: 78, color: Colors.white),
                const SizedBox(height: 16),
                Text(
                  file.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                if (file.category == FileCategory.videos ||
                    file.category == FileCategory.audio) ...[
                  const SizedBox(height: 12),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: AppColors.goldDark,
                      thumbColor: AppColors.goldDark,
                    ),
                    child: Slider(value: 0.35, onChanged: (_) {}),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.replay_10_rounded,
                            color: Colors.white, size: 30),
                        onPressed: () {},
                      ),
                      const SizedBox(width: 12),
                      const CircleAvatar(
                        radius: 26,
                        backgroundColor: AppColors.goldDark,
                        child: Icon(Icons.play_arrow_rounded,
                            color: Colors.black, size: 34),
                      ),
                      const SizedBox(width: 12),
                      IconButton(
                        icon: const Icon(Icons.forward_10_rounded,
                            color: Colors.white, size: 30),
                        onPressed: () {},
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.t('بث مباشر من تليجرام (Streaming)', 'Telegram Direct Streaming'),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 12,
                    ),
                  ),
                ] else
                  Text(
                    s.t(
                      'معاينة مباشرة (${file.extension}) • محفوظ بدون ضغط كـ Document',
                      'Direct Preview (${file.extension}) • Stored lossless as Document',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 12.5,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: const Color(0xFF12151C),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _PreviewBottomAction(
                icon: Icons.download_rounded,
                label: s.download,
                onTap: () {},
              ),
              _PreviewBottomAction(
                icon: Icons.share_rounded,
                label: s.share,
                onTap: () {},
              ),
              _PreviewBottomAction(
                icon: Icons.open_in_new_rounded,
                label: s.t('فتح بـ', 'Open with'),
                onTap: () {},
              ),
              _PreviewBottomAction(
                icon: Icons.delete_outline_rounded,
                label: s.delete,
                color: AppColors.danger,
                onTap: () {
                  ref.read(filesProvider.notifier).moveToTrash(file.id);
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMetadataSheet(BuildContext context, bool isAr, DriveFile file) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr ? 'بيانات الملف (Metadata)' : 'File Metadata',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              _MetaRow(isAr ? 'الاسم الأصلي' : 'Original Name', file.name),
              _MetaRow(isAr ? 'المجلد (Topic)' : 'Folder (Topic)',
                  '${file.folderName} (#${file.topicId})'),
              _MetaRow('Message ID', '#${file.messageId}'),
              _MetaRow(isAr ? 'الحجم' : 'Size', formatBytes(file.sizeBytes)),
              _MetaRow(
                isAr ? 'التشفير' : 'Encryption',
                file.isEncrypted
                    ? (isAr ? 'مشفّر AES-256 قبل الرفع' : 'AES-256 Client-side')
                    : (isAr ? 'بدون تشفير إضافي' : 'Standard Telegram'),
              ),
              _MetaRow(
                isAr ? 'الأجزاء (Chunks)' : 'Chunks',
                '${file.chunkCount}',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewBottomAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _PreviewBottomAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(color: color, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  const _MetaRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
              fontSize: 13,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
