import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Disk cache manager for local image/video thumbnails with size tracking and cleanup.
class ThumbnailCacheService {
  static const int maxCacheBytes = 250 * 1024 * 1024; // 250 MB LRU ceiling

  Future<Directory> _cacheDir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'tank_drive_thumbs'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> getThumbnailFile(String fileId) async {
    final dir = await _cacheDir();
    return File(p.join(dir.path, '$fileId.thumb'));
  }

  Future<int> getCacheSizeBytes() async {
    final dir = await _cacheDir();
    int total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  /// Removes oldest thumbnails if cache exceeds [maxCacheBytes].
  Future<void> evictIfNeeded() async {
    final dir = await _cacheDir();
    final entries = <(File, DateTime, int)>[];
    int total = 0;

    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        final stat = await entity.stat();
        entries.add((entity, stat.modified, stat.size));
        total += stat.size;
      }
    }

    if (total <= maxCacheBytes) return;
    entries.sort((a, b) => a.$2.compareTo(b.$2)); // oldest first

    for (final entry in entries) {
      if (total <= (maxCacheBytes * 0.75)) break;
      await entry.$1.delete();
      total -= entry.$3;
    }
  }

  Future<void> clearCache() async {
    final dir = await _cacheDir();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
      await dir.create(recursive: true);
    }
  }
}
