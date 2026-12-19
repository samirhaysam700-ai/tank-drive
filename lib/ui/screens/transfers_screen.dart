import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';

/// Upload & Download Queue Screen with Speed, ETA, Chunks, Pause/Resume/Cancel & FloodWait status.
class TransfersScreen extends ConsumerWidget {
  const TransfersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final tasks = ref.watch(transfersProvider);
    final active = tasks.where((t) => t.status != TransferStatus.completed).toList();
    final completed =
        tasks.where((t) => t.status == TransferStatus.completed).toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.t('الرفع والتحميل', 'Uploads & Downloads')),
          bottom: TabBar(
            tabs: [
              Tab(
                text: s.t('قيد التنفيذ (${active.length})', 'Active (${active.length})'),
              ),
              Tab(
                text: s.t('المكتملة (${completed.length})', 'Completed (${completed.length})'),
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildTaskList(context, ref, active, showServiceBanner: true),
            _buildTaskList(context, ref, completed, showServiceBanner: false),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskList(
    BuildContext context,
    WidgetRef ref,
    List<TransferTask> items, {
    required bool showServiceBanner,
  }) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    final floodWaitSec = ref.watch(floodWaitSecondsProvider).valueOrNull ?? 0;

    if (items.isEmpty) {
      return Center(
        child: Text(
          s.t('لا توجد عمليات حالياً', 'No transfers right now'),
          style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.6)),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        if (showServiceBanner) ...[
          if (floodWaitSec > 0) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_top_rounded, color: AppColors.warning),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.t(
                        'تأخير تلقائي لحماية الحساب (FloodWait): الاستئناف بعد $floodWaitSec ثانية.',
                        'Smart FloodWait cooldown: resuming automatically in ${floodWaitSec}s.',
                      ),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, color: scheme.secondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.t(
                      'الرفع يعمل في الخلفية مع إعادة المحاولة التلقائية وحماية FloodWait الذكية.',
                      'Background service active with auto-retry & smart FloodWait protection.',
                    ),
                    style: const TextStyle(fontSize: 12.5, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (final task in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _TransferCard(task: task),
          ),
      ],
    );
  }
}

class _TransferCard extends ConsumerWidget {
  final TransferTask task;
  const _TransferCard({required this.task});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    final isUpload = task.direction == TransferDirection.upload;
    final pct = (task.progress * 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: task.category.color.withValues(alpha: 0.15),
                  child: Icon(
                    isUpload ? Icons.cloud_upload_rounded : Icons.cloud_download_rounded,
                    color: task.category.color,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              task.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (task.isEncrypted)
                            const Padding(
                              padding: EdgeInsetsDirectional.only(start: 6),
                              child: Icon(Icons.lock_rounded,
                                  size: 14, color: AppColors.goldDark),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        task.status == TransferStatus.completed
                            ? '${formatBytes(task.totalBytes)} • ${s.t("مكتمل", "Completed")}'
                            : '${formatBytes(task.transferredBytes)} / ${formatBytes(task.totalBytes)}'
                                '${task.totalChunks > 1 ? ' • ${s.t("جزء", "Chunk")} ${task.currentChunk}/${task.totalChunks}' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
                if (task.status != TransferStatus.completed) ...[
                  if (task.status == TransferStatus.failed ||
                      task.status == TransferStatus.floodWait)
                    IconButton(
                      tooltip: s.t('إعادة المحاولة', 'Retry'),
                      icon: const Icon(Icons.refresh_rounded, color: AppColors.warning),
                      onPressed: () =>
                          ref.read(transfersProvider.notifier).retry(task.id),
                    )
                  else
                    IconButton(
                      icon: Icon(
                        task.status == TransferStatus.paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                      ),
                      onPressed: () =>
                          ref.read(transfersProvider.notifier).togglePause(task.id),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () =>
                        ref.read(transfersProvider.notifier).cancel(task.id),
                  ),
                ] else
                  const Icon(Icons.check_circle_rounded, color: AppColors.success),
              ],
            ),
            if (task.status != TransferStatus.completed) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: task.status == TransferStatus.active && task.progress == 0
                      ? null
                      : task.progress,
                  minHeight: 7,
                  color: task.status == TransferStatus.failed
                      ? AppColors.danger
                      : (task.status == TransferStatus.paused ||
                              task.status == TransferStatus.floodWait)
                          ? AppColors.warning
                          : scheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    switch (task.status) {
                      TransferStatus.paused => s.t('متوقف مؤقتاً', 'Paused'),
                      TransferStatus.failed => s.t('فشل النقل', 'Failed'),
                      TransferStatus.floodWait => s.t('انتظار FloodWait', 'FloodWait'),
                      TransferStatus.queued => s.t('في قائمة الانتظار', 'Queued'),
                      TransferStatus.active => task.speedBytesPerSec > 0
                          ? '${(task.speedBytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s'
                          : s.t('جاري الرفع إلى تليجرام...', 'Uploading to Telegram...'),
                      TransferStatus.completed => s.t('مكتمل', 'Completed'),
                    },
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: task.status == TransferStatus.failed
                          ? AppColors.danger
                          : null,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    task.status == TransferStatus.active && task.etaSeconds > 0
                        ? '$pct% • ${s.t("متبقي", "ETA")} ${formatEta(task.etaSeconds, s.isAr)}'
                        : '$pct%',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
              if (task.errorMessage != null && task.errorMessage!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  task.errorMessage!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.danger,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
