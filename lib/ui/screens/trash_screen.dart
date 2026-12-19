import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../widgets/common_widgets.dart';

/// 30-day local Trash screen before permanent deletion from Telegram group.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    final trashed =
        ref.watch(filesProvider).where((f) => f.isTrashed).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(s.trash),
        actions: [
          if (trashed.isNotEmpty)
            TextButton(
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(s.t('إفراغ سلة المحذوفات؟', 'Empty Trash?')),
                    content: Text(
                      s.t(
                        'سيتم حذف جميع الملفات في السلة نهائياً من جروب تليجرام ولا يمكن التراجع.',
                        'All items will be permanently deleted from your Telegram group.',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(s.cancel),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.danger,
                        ),
                        onPressed: () {
                          ref.read(filesProvider.notifier).emptyTrash();
                          Navigator.pop(ctx);
                        },
                        child: Text(s.t('إفراغ نهائي', 'Empty')),
                      ),
                    ],
                  ),
                );
              },
              child: Text(
                s.t('إفراغ السلة', 'Empty'),
                style: const TextStyle(color: AppColors.danger),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.auto_delete_rounded, color: AppColors.warning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.t(
                      'تُحفظ الملفات المحذوفة محلياً لمدة 30 يوماً قبل حذف رسالتها نهائياً من تليجرام.',
                      'Deleted items stay in Trash for 30 days before permanent deletion from Telegram.',
                    ),
                    style: const TextStyle(fontSize: 12.5, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: trashed.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 56,
                          color: scheme.onSurface.withValues(alpha: 0.35),
                        ),
                        const SizedBox(height: 10),
                        Text(s.t('سلة المحذوفات فارغة', 'Trash is empty')),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: trashed.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final file = trashed[i];
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              FileThumbnailBox(file: file, width: 48, height: 48),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      file.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      s.t(
                                        '${formatBytes(file.sizeBytes)} • متبقي ${file.daysLeftInTrash} يوم',
                                        '${formatBytes(file.sizeBytes)} • ${file.daysLeftInTrash}d left',
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: file.daysLeftInTrash <= 7
                                            ? AppColors.danger
                                            : scheme.onSurface.withValues(alpha: 0.62),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: s.restore,
                                icon: const Icon(Icons.restore_rounded,
                                    color: AppColors.success),
                                onPressed: () => ref
                                    .read(filesProvider.notifier)
                                    .restoreFromTrash(file.id),
                              ),
                              IconButton(
                                tooltip: s.deleteForever,
                                icon: const Icon(Icons.delete_forever_rounded,
                                    color: AppColors.danger),
                                onPressed: () => ref
                                    .read(filesProvider.notifier)
                                    .deletePermanently(file.id),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
