import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/common_widgets.dart';

/// Fast local SQLite-backed search UI with instant Name, Category, and Date range filters.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _queryController = TextEditingController();
  FileCategory? _selectedCategory;
  int _dateWindowDays = 0; // 0 = All, 1 = Today, 7 = Week, 30 = Month

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final query = _queryController.text.trim().toLowerCase();
    final files = ref.watch(filesProvider).where((f) {
      if (f.isTrashed) return false;
      if (_selectedCategory != null && f.category != _selectedCategory) {
        return false;
      }
      if (_dateWindowDays > 0 &&
          DateTime.now().difference(f.uploadedAt).inDays > _dateWindowDays) {
        return false;
      }
      if (query.isEmpty) return true;
      return f.name.toLowerCase().contains(query) ||
          f.folderName.toLowerCase().contains(query) ||
          f.tags.any((t) => t.toLowerCase().contains(query));
    }).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsetsDirectional.only(end: 16),
          child: TextField(
            controller: _queryController,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: s.searchHint,
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _queryController.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _queryController.clear();
                        setState(() {});
                      },
                    ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Category filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(
              children: [
                FilterChip(
                  label: Text(s.t('الكل', 'All')),
                  selected: _selectedCategory == null,
                  onSelected: (_) => setState(() => _selectedCategory = null),
                ),
                const SizedBox(width: 8),
                for (final cat in FileCategory.values) ...[
                  FilterChip(
                    avatar: Icon(cat.icon, size: 16, color: cat.color),
                    label: Text(cat.label(s.isAr)),
                    selected: _selectedCategory == cat,
                    onSelected: (_) => setState(() {
                      _selectedCategory = _selectedCategory == cat ? null : cat;
                    }),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          // Date filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: Row(
              children: [
                for (final entry in [
                  (0, s.t('أي وقت', 'Any time')),
                  (1, s.t('اليوم', 'Today')),
                  (7, s.t('آخر 7 أيام', 'Last 7 days')),
                  (30, s.t('آخر 30 يوم', 'Last 30 days')),
                ]) ...[
                  ChoiceChip(
                    label: Text(entry.$2),
                    selected: _dateWindowDays == entry.$1,
                    onSelected: (_) => setState(() => _dateWindowDays = entry.$1),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: files.isEmpty
                ? Center(
                    child: Text(
                      s.t('لا توجد نتائج مطابقة للبحث', 'No matching files found'),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: files.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final file = files[i];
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
          ),
        ],
      ),
    );
  }
}
