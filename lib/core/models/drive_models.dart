import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

enum FileCategory { photos, videos, audio, docs, other }

extension FileCategoryX on FileCategory {
  Color get color {
    switch (this) {
      case FileCategory.photos:
        return AppColors.catPhotos;
      case FileCategory.videos:
        return AppColors.catVideos;
      case FileCategory.audio:
        return AppColors.catAudio;
      case FileCategory.docs:
        return AppColors.catDocs;
      case FileCategory.other:
        return AppColors.catOther;
    }
  }

  IconData get icon {
    switch (this) {
      case FileCategory.photos:
        return Icons.image_rounded;
      case FileCategory.videos:
        return Icons.play_circle_fill_rounded;
      case FileCategory.audio:
        return Icons.graphic_eq_rounded;
      case FileCategory.docs:
        return Icons.description_rounded;
      case FileCategory.other:
        return Icons.inventory_2_rounded;
    }
  }

  String label(bool isAr) {
    switch (this) {
      case FileCategory.photos:
        return isAr ? 'صور' : 'Photos';
      case FileCategory.videos:
        return isAr ? 'فيديو' : 'Videos';
      case FileCategory.audio:
        return isAr ? 'صوت' : 'Audio';
      case FileCategory.docs:
        return isAr ? 'مستندات' : 'Documents';
      case FileCategory.other:
        return isAr ? 'أخرى' : 'Other';
    }
  }

  /// Dedicated private Telegram channel title for this file category.
  String get channelTitle {
    switch (this) {
      case FileCategory.photos:
        return 'Tank Drive - الصور';
      case FileCategory.videos:
        return 'Tank Drive - الفيديو';
      case FileCategory.audio:
        return 'Tank Drive - الصوت';
      case FileCategory.docs:
        return 'Tank Drive - المستندات';
      case FileCategory.other:
        return 'Tank Drive - أخرى';
    }
  }

  /// Clear Arabic description shown inside the Telegram channel header.
  String get channelDescription {
    switch (this) {
      case FileCategory.photos:
        return 'قناة Tank Drive الخاصة لتخزين الصور فقط (بدون ضغط)';
      case FileCategory.videos:
        return 'قناة Tank Drive الخاصة لتخزين الفيديوهات فقط (بدون ضغط)';
      case FileCategory.audio:
        return 'قناة Tank Drive الخاصة لتخزين المقاطع الصوتية فقط';
      case FileCategory.docs:
        return 'قناة Tank Drive الخاصة لتخزين المستندات والملفات النصية فقط';
      case FileCategory.other:
        return 'قناة Tank Drive الخاصة لتخزين الملفات الأخرى فقط';
    }
  }
}

class DriveFile {
  final String id;
  final int messageId;
  final int chatId;
  final int tdFileId;
  final String? localPath;
  final int topicId;
  final String folderName;
  final String name;
  final String extension;
  final FileCategory category;
  final int sizeBytes;
  final DateTime uploadedAt;
  final bool isFavorite;
  final bool isEncrypted;
  final int chunkCount;
  final List<String> tags;
  final DateTime? deletedAt;
  final Color previewTint;

  const DriveFile({
    required this.id,
    required this.messageId,
    this.chatId = 0,
    this.tdFileId = 0,
    this.localPath,
    required this.topicId,
    required this.folderName,
    required this.name,
    required this.extension,
    required this.category,
    required this.sizeBytes,
    required this.uploadedAt,
    this.isFavorite = false,
    this.isEncrypted = false,
    this.chunkCount = 1,
    this.tags = const [],
    this.deletedAt,
    this.previewTint = AppColors.catDocs,
  });

  bool get isTrashed => deletedAt != null;

  int get daysLeftInTrash {
    if (deletedAt == null) return 30;
    final elapsed = DateTime.now().difference(deletedAt!).inDays;
    return (30 - elapsed).clamp(0, 30);
  }

  DriveFile copyWith({
    String? name,
    int? chatId,
    int? tdFileId,
    String? localPath,
    int? topicId,
    String? folderName,
    bool? isFavorite,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return DriveFile(
      id: id,
      messageId: messageId,
      chatId: chatId ?? this.chatId,
      tdFileId: tdFileId ?? this.tdFileId,
      localPath: localPath ?? this.localPath,
      topicId: topicId ?? this.topicId,
      folderName: folderName ?? this.folderName,
      name: name ?? this.name,
      extension: extension,
      category: category,
      sizeBytes: sizeBytes,
      uploadedAt: uploadedAt,
      isFavorite: isFavorite ?? this.isFavorite,
      isEncrypted: isEncrypted,
      chunkCount: chunkCount,
      tags: tags,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      previewTint: previewTint,
    );
  }
}

class DriveFolder {
  final int topicId;
  final String name;
  final IconData icon;
  final Color color;
  final int itemCount;
  final int totalBytes;
  final bool isGeneral;
  final bool isAutoBackup;

  const DriveFolder({
    required this.topicId,
    required this.name,
    required this.icon,
    required this.color,
    required this.itemCount,
    required this.totalBytes,
    this.isGeneral = false,
    this.isAutoBackup = false,
  });

  DriveFolder copyWith({String? name, int? itemCount}) {
    return DriveFolder(
      topicId: topicId,
      name: name ?? this.name,
      icon: icon,
      color: color,
      itemCount: itemCount ?? this.itemCount,
      totalBytes: totalBytes,
      isGeneral: isGeneral,
      isAutoBackup: isAutoBackup,
    );
  }
}

enum TransferDirection { upload, download }

enum TransferStatus { active, paused, queued, completed, failed, floodWait }

class TransferTask {
  final String id;
  final String fileName;
  final FileCategory category;
  final TransferDirection direction;
  final TransferStatus status;
  final int totalBytes;
  final int transferredBytes;
  final double speedBytesPerSec;
  final int etaSeconds;
  final int currentChunk;
  final int totalChunks;
  final bool isEncrypted;
  final String? errorMessage;

  const TransferTask({
    required this.id,
    required this.fileName,
    required this.category,
    required this.direction,
    required this.status,
    required this.totalBytes,
    required this.transferredBytes,
    this.speedBytesPerSec = 0,
    this.etaSeconds = 0,
    this.currentChunk = 1,
    this.totalChunks = 1,
    this.isEncrypted = false,
    this.errorMessage,
  });

  double get progress => totalBytes == 0 ? 0 : (transferredBytes / totalBytes).clamp(0.0, 1.0);

  TransferTask copyWith({TransferStatus? status, double? speedBytesPerSec}) {
    return TransferTask(
      id: id,
      fileName: fileName,
      category: category,
      direction: direction,
      status: status ?? this.status,
      totalBytes: totalBytes,
      transferredBytes: transferredBytes,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      etaSeconds: etaSeconds,
      currentChunk: currentChunk,
      totalChunks: totalChunks,
      isEncrypted: isEncrypted,
      errorMessage: errorMessage,
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String formatEta(int seconds, bool isAr) {
  if (seconds <= 0) return isAr ? 'ثوانٍ' : 'Few sec';
  if (seconds < 60) return isAr ? '$seconds ث' : '${seconds}s';
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  return isAr ? '$mins د $secs ث' : '${mins}m ${secs}s';
}
