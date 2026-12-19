import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/common_widgets.dart';

/// Categories & Storage Analytics Screen:
/// Shows Photos, Videos, Audio, Documents, Other with counts, sizes, breakdown bar & filtered files.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  FileCategory? _selectedCategory;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;
    final files = ref.watch(filesProvider).where((f) => !f.isTrashed).toList();
    final settings = ref.watch(settingsProvider);

    final stats = {
      for (final cat in FileCategory.values)
        cat: files.where((f) => f.category == cat).toList(),
    };
    final totalBytes = files.fold<int>(0, (sum, f) => sum + f.sizeBytes);
    final filtered = _selectedCategory == null
        ? files
        : (stats[_selectedCategory] ?? const <DriveFile>[]);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('التصنيفات والمساحة', 'Categories & Storage')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          // Storage Analytics Breakdown Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        s.storageUsage,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      Text(
                        formatBytes(totalBytes),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.t(
                      'إجمالي ${files.length} ملف مفهرس • مساحة غير محدودة على حسابك في تليجرام',
                      '${files.length} indexed files • Unlimited storage on your Telegram account',
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: SizedBox(
                      height: 12,
                      child: Row(
                        children: [
                          for (final cat in FileCategory.values)
                            if (stats[cat]!.isNotEmpty)
                              Expanded(
                                flex: (stats[cat]!
                                            .fold<int>(0, (a, b) => a + b.sizeBytes) ~/
                                        1024)
                                    .clamp(1, 10000000),
                                child: ColoredBox(color: cat.color),
                              ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Icon(Icons.cleaning_services_rounded,
                          size: 18, color: scheme.secondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.t(
                            'الكاش المحلي للتصغيرات: ${formatBytes(settings.localCacheBytes)}',
                            'Local thumbnail cache: ${formatBytes(settings.localCacheBytes)}',
                          ),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            ref.read(settingsProvider.notifier).clearCache(),
                        child: Text(s.t('مسح الكاش', 'Clear')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 5 Category Cards
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              for (final cat in FileCategory.values)
                _CategoryCard(
                  category: cat,
                  count: stats[cat]!.length,
                  bytes: stats[cat]!.fold<int>(0, (a, b) => a + b.sizeBytes),
                  selected: _selectedCategory == cat,
                  isAr: s.isAr,
                  onTap: () {
                    setState(() {
                      _selectedCategory = _selectedCategory == cat ? null : cat;
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 20),

          Row(
            children: [
              Text(
                _selectedCategory == null
                    ? s.t('جميع الملفات المصنّفة', 'All Categorized Files')
                    : _selectedCategory!.label(s.isAr),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              if (_selectedCategory != null)
                TextButton(
                  onPressed: () => setState(() => _selectedCategory = null),
                  child: Text(s.t('عرض الكل', 'Show all')),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final file in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DriveFileListTile(
                file: file,
                selected: false,
                selectionMode: false,
                onTap: () => context.push('/preview/${file.id}'),
                onLongPress: () => showFileActionsSheet(context, ref, file),
                onMore: () => showFileActionsSheet(context, ref, file),
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  final FileCategory category;
  final int count;
  final int bytes;
  final bool selected;
  final bool isAr;
  final VoidCallback onTap;

  const _CategoryCard({
    required this.category,
    required this.count,
    required this.bytes,
    required this.selected,
    required this.isAr,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? category.color.withValues(alpha: 0.14) : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected ? category.color : scheme.outlineVariant,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: category.color.withValues(alpha: 0.16),
                    child: Icon(category.icon, size: 19, color: category.color),
                  ),
                  const Spacer(),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: category.color,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                category.label(isAr),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              Text(
                formatBytes(bytes),
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
