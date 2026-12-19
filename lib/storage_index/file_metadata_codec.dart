import 'dart:convert';
import '../core/models/drive_models.dart';

/// Compact JSON metadata stored inside each Telegram Document message caption.
/// Kept intentionally terse so captions never exceed Telegram's 1024-character limit.
class FileCaptionMetadata {
  static const int schemaVersion = 1;

  final String name;
  final String extension;
  final FileCategory category;
  final int sizeBytes;
  final DateTime uploadedAt;
  final List<String> tags;
  final bool isEncrypted;
  final String? chunkGroupId;
  final int chunkIndex;
  final int chunkTotal;
  final String? sha256;

  const FileCaptionMetadata({
    required this.name,
    required this.extension,
    required this.category,
    required this.sizeBytes,
    required this.uploadedAt,
    this.tags = const [],
    this.isEncrypted = false,
    this.chunkGroupId,
    this.chunkIndex = 0,
    this.chunkTotal = 1,
    this.sha256,
  });

  bool get isChunked => chunkTotal > 1 && chunkGroupId != null;

  String toCompactJson() {
    final map = <String, dynamic>{
      'td': schemaVersion,
      'n': name,
      'e': extension.toUpperCase(),
      'c': category.name,
      's': sizeBytes,
      't': uploadedAt.millisecondsSinceEpoch ~/ 1000,
      if (tags.isNotEmpty) 'tg': tags.take(6).toList(),
      if (isEncrypted) 'enc': 1,
      if (chunkGroupId != null) 'g': chunkGroupId,
      if (chunkTotal > 1) 'ci': chunkIndex,
      if (chunkTotal > 1) 'ct': chunkTotal,
      if (sha256 != null && sha256!.isNotEmpty) 'sha': sha256,
    };
    return jsonEncode(map);
  }

  static FileCaptionMetadata? tryParse(String caption) {
    final trimmed = caption.trim();
    if (!trimmed.startsWith('{') || !trimmed.endsWith('}')) return null;
    try {
      final raw = jsonDecode(trimmed) as Map<String, dynamic>;
      if (raw['td'] == null || raw['n'] == null) return null;
      final name = raw['n'] as String;
      final ext = ((raw['e'] as String?) ?? extractExtension(name)).toUpperCase();
      final catName = raw['c'] as String?;
      final category = FileCategory.values.firstWhere(
        (c) => c.name == catName,
        orElse: () => detectCategoryFromExtension(ext),
      );
      final ts = (raw['t'] as num?)?.toInt();
      return FileCaptionMetadata(
        name: name,
        extension: ext,
        category: category,
        sizeBytes: (raw['s'] as num?)?.toInt() ?? 0,
        uploadedAt: ts != null
            ? DateTime.fromMillisecondsSinceEpoch(ts * 1000)
            : DateTime.now(),
        tags: ((raw['tg'] as List?) ?? const []).map((e) => e.toString()).toList(),
        isEncrypted: raw['enc'] == 1 || raw['enc'] == true,
        chunkGroupId: raw['g'] as String?,
        chunkIndex: (raw['ci'] as num?)?.toInt() ?? 0,
        chunkTotal: (raw['ct'] as num?)?.toInt() ?? 1,
        sha256: raw['sha'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  static String extractExtension(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot == filename.length - 1) return 'FILE';
    return filename.substring(dot + 1).toUpperCase();
  }

  static FileCategory detectCategoryFromExtension(String ext) {
    switch (ext.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
      case 'gif':
      case 'heic':
      case 'heif':
      case 'bmp':
      case 'svg':
      case 'raw':
      case 'dng':
        return FileCategory.photos;
      case 'mp4':
      case 'mkv':
      case 'mov':
      case 'avi':
      case 'webm':
      case 'flv':
      case 'wmv':
      case '3gp':
      case 'm4v':
        return FileCategory.videos;
      case 'mp3':
      case 'm4a':
      case 'wav':
      case 'flac':
      case 'ogg':
      case 'opus':
      case 'aac':
      case 'wma':
        return FileCategory.audio;
      case 'pdf':
      case 'doc':
      case 'docx':
      case 'xls':
      case 'xlsx':
      case 'ppt':
      case 'pptx':
      case 'txt':
      case 'md':
      case 'csv':
      case 'rtf':
      case 'epub':
      case 'json':
      case 'xml':
        return FileCategory.docs;
      default:
        return FileCategory.other;
    }
  }
}
