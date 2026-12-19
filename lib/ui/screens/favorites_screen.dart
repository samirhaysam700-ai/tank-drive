import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/common_widgets.dart';

class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final favs = ref
        .watch(filesProvider)
        .where((f) => !f.isTrashed && f.isFavorite)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(s.favorites)),
      body: favs.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.star_outline_rounded,
                    size: 56,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.35),
                  ),
                  const SizedBox(height: 10),
                  Text(s.t('لا توجد ملفات في المفضلة بعد', 'No favorite files yet')),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: favs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final file = favs[i];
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
    );
  }
}
