import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/models/drive_models.dart';
import '../telegram_service/telegram_service.dart';
import 'file_metadata_codec.dart';
import 'storage_database.dart';

/// Orchestrates local SQLite index, Telegram Topic sync, pinned gzip index backup,
/// cross-device recovery, and 30-day Trash auto-purge.
class StorageIndexService {
  static const indexBackupFileName = 'tank_drive_index.json.gz';

  final StorageDatabase db;
  final TelegramService telegram;

  StorageIndexService({required this.db, required this.telegram});

  /// Syncs files across ALL 5 dedicated per-category Telegram channels.
  Future<int> syncFromCategoryChannels(Map<FileCategory, int> categoryChats) async {
    int totalIndexed = 0;
    final seenChatIds = <int>{};

    for (final entry in categoryChats.entries) {
      final chatId = entry.value;
      if (chatId == 0 || !seenChatIds.add(chatId)) continue;

      final defaultCategory = categoryChats.values.toSet().length == 1
          ? null // Saved Messages holds mixed categories
          : entry.key;

      int fromMessageId = 0;
      for (int page = 0; page < 4; page++) {
        List<Map<String, dynamic>> messages;
        try {
          messages = await telegram.getChatHistory(
            chatId,
            fromMessageId: fromMessageId,
            limit: 50,
          );
        } catch (_) {
          break;
        }
        if (messages.isEmpty) break;

        for (final msg in messages) {
          final indexed = await _indexMessageIfMedia(
            msg,
            chatId: chatId,
            topicNames: const {1: 'General'},
            fallbackCategory: defaultCategory,
          );
          if (indexed) totalIndexed++;
        }

        fromMessageId = (messages.last['id'] as num).toInt();
        if (messages.length < 50) break;
      }
    }

    await db.setSyncMeta('last_sync_ms', DateTime.now().millisecondsSinceEpoch.toString());
    return totalIndexed;
  }

  /// Full sync on new device or manual refresh (legacy single chat / Saved Messages):
  Future<int> syncFromTelegram(int chatId) async {
    // 1. Sync topics
    final topics = await telegram.listForumTopics(chatId);
    final topicNameMap = <int, String>{1: 'General'};

    for (final t in topics) {
      topicNameMap[t.topicId] = t.title;
      await db.upsertFolder(
        DriveFolder(
          topicId: t.topicId,
          name: t.title,
          icon: t.topicId == 1 ? Icons.home_work_rounded : Icons.folder_rounded,
          color: Color(0xFF000000 | t.iconColor),
          itemCount: 0,
          totalBytes: 0,
          isGeneral: t.topicId == 1,
          isAutoBackup: t.title == 'نسخ الكاميرا التلقائي',
        ),
      );
    }

    // 2. Restore from pinned index backup if found
    try {
      final pinned = await telegram.getPinnedMessage(chatId);
      if (pinned != null) {
        await _tryRestorePinnedSnapshot(pinned);
      }
    } catch (_) {
      // Skip pinned backup restore if brand-new vault or temporarily unavailable
    }

    // 3. Scan recent chat messages and index any missing media/documents
    int indexedCount = 0;
    int fromMessageId = 0;
    for (int page = 0; page < 10; page++) {
      final messages = await telegram.getChatHistory(
        chatId,
        fromMessageId: fromMessageId,
        limit: 100,
      );
      if (messages.isEmpty) break;

      for (final msg in messages) {
        final indexed = await _indexMessageIfMedia(
          msg,
          chatId: chatId,
          topicNames: topicNameMap,
        );
        if (indexed) indexedCount++;
      }

      fromMessageId = (messages.last['id'] as num).toInt();
      if (messages.length < 100) break;
    }

    await db.setSyncMeta('last_sync_ms', DateTime.now().millisecondsSinceEpoch.toString());
    return indexedCount;
  }

  Future<void> _tryRestorePinnedSnapshot(Map<String, dynamic> pinnedMsg) async {
    final content = pinnedMsg['content'] as Map<String, dynamic>?;
    if (content?['@type'] != 'messageDocument') return;
    final doc = content?['document'] as Map<String, dynamic>?;
    final fileName = doc?['file_name'] as String?;
    if (fileName != indexBackupFileName) return;

    final fileObj = doc?['document'] as Map<String, dynamic>?;
    final tdFileId = (fileObj?['id'] as num?)?.toInt();
    if (tdFileId == null) return;

    final localPath = await telegram.downloadFile(tdFileId: tdFileId, priority: 32);
    if (localPath.isEmpty) return;

    final gzBytes = await File(localPath).readAsBytes();
    final jsonStr = utf8.decode(gzip.decode(gzBytes));
    final map = jsonDecode(jsonStr) as Map<String, dynamic>;
    await db.importSnapshotMap(map);
  }

  Future<bool> _indexMessageIfMedia(
    Map<String, dynamic> msg, {
    required int chatId,
    required Map<int, String> topicNames,
    FileCategory? fallbackCategory,
  }) async {
    final content = msg['content'] as Map<String, dynamic>?;
    final contentType = content?['@type'] as String?;

    Map<String, dynamic>? fileObj;
    String fileName = '';
    FileCategory? hintCategory = fallbackCategory;

    if (contentType == 'messageDocument') {
      final doc = content?['document'] as Map<String, dynamic>?;
      fileName = (doc?['file_name'] as String?) ?? '';
      if (fileName == indexBackupFileName) return false;
      fileObj = doc?['document'] as Map<String, dynamic>?;
    } else if (contentType == 'messageVideo') {
      final video = content?['video'] as Map<String, dynamic>?;
      fileName = (video?['file_name'] as String?) ?? '';
      fileObj = video?['video'] as Map<String, dynamic>?;
      hintCategory = FileCategory.videos;
    } else if (contentType == 'messageAudio') {
      final audio = content?['audio'] as Map<String, dynamic>?;
      fileName = (audio?['file_name'] as String?) ?? '';
      fileObj = audio?['audio'] as Map<String, dynamic>?;
      hintCategory = FileCategory.audio;
    } else if (contentType == 'messagePhoto') {
      final photo = content?['photo'] as Map<String, dynamic>?;
      final sizes = (photo?['sizes'] as List?) ?? const [];
      if (sizes.isEmpty) return false;
      final largest = sizes.last as Map<String, dynamic>;
      fileObj = largest['photo'] as Map<String, dynamic>?;
      final msgIdTmp = (msg['id'] as num?)?.toInt() ?? 0;
      fileName = 'photo_$msgIdTmp.jpg';
      hintCategory = FileCategory.photos;
    } else {
      return false;
    }

    if (fileObj == null) return false;
    final tdFileId = (fileObj['id'] as num?)?.toInt() ?? 0;
    final docSize = (fileObj['size'] as num?)?.toInt() ??
        (fileObj['expected_size'] as num?)?.toInt() ??
        0;
    final localMap = fileObj['local'] as Map<String, dynamic>?;
    final localPath = (localMap?['is_downloading_completed'] == true)
        ? (localMap?['path'] as String?)
        : null;
    final msgId = (msg['id'] as num).toInt();
    final topicObj = msg['topic_id'] as Map<String, dynamic>?;
    final topicId = ((topicObj?['forum_topic_id'] ?? msg['message_thread_id']) as num?)?.toInt() ?? 1;
    final captionText =
        ((content?['caption'] as Map<String, dynamic>?)?['text'] as String?) ?? '';

    final meta = FileCaptionMetadata.tryParse(captionText);
    final plainCaption = (meta == null && captionText.trim().isNotEmpty)
        ? captionText.trim()
        : '';
    final resolvedName = meta?.name ??
        (fileName.isNotEmpty
            ? fileName
            : (plainCaption.isNotEmpty ? plainCaption : 'file_$msgId'));
    final ext = meta?.extension ?? FileCaptionMetadata.extractExtension(resolvedName);
    final category = meta?.category ??
        (ext != 'FILE'
            ? FileCaptionMetadata.detectCategoryFromExtension(ext)
            : (hintCategory ?? FileCategory.other));
    final folderName = topicNames[topicId] ??
        (fallbackCategory != null ? fallbackCategory.channelTitle : 'General');

    if (meta != null && meta.isChunked) {
      await db.upsertChunks([
        IndexedChunkRecord(
          chunkGroupId: meta.chunkGroupId!,
          chunkIndex: meta.chunkIndex,
          messageId: msgId,
          tdFileId: tdFileId,
          sizeBytes: docSize,
        ),
      ]);
      // Only create parent file entry on chunk 0 (or update it)
      if (meta.chunkIndex != 0) return true;
    }

    final fileId = meta?.chunkGroupId ?? 'msg_${chatId}_$msgId';
    await db.upsertFile(
      DriveFile(
        id: fileId,
        messageId: msgId,
        chatId: chatId,
        tdFileId: tdFileId,
        localPath: localPath,
        topicId: topicId,
        folderName: folderName,
        name: resolvedName,
        extension: ext,
        category: category,
        sizeBytes: meta?.sizeBytes ?? docSize,
        uploadedAt: meta?.uploadedAt ??
            DateTime.fromMillisecondsSinceEpoch(
              ((msg['date'] as num?)?.toInt() ?? 0) * 1000,
            ),
        isEncrypted: meta?.isEncrypted ?? false,
        chunkCount: meta?.chunkTotal ?? 1,
        tags: meta?.tags ?? const [],
        previewTint: category.color,
      ),
      tdFileId: tdFileId,
      localPath: localPath,
      chunkGroupId: meta?.chunkGroupId,
      sha256: meta?.sha256,
    );
    return true;
  }

  /// Exports SQLite index to gzipped JSON, uploads to General topic, and pins it inside Tank Drive group.
  Future<void> exportPinnedIndexBackup(int chatId) async {
    final snapshot = await db.exportSnapshotMap();
    final gzBytes = gzip.encode(utf8.encode(jsonEncode(snapshot)));

    final tempDir = await getTemporaryDirectory();
    final outFile = File(p.join(tempDir.path, indexBackupFileName));
    await outFile.writeAsBytes(gzBytes, flush: true);

    final sent = await telegram.sendDocument(
      chatId: chatId,
      topicId: 1,
      localPath: outFile.path,
      captionJson: jsonEncode({
        'td_index': 1,
        'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      }),
    );

    final msgId = (sent['id'] as num?)?.toInt();
    if (msgId != null) {
      await telegram.pinMessage(chatId, msgId);
    }
  }

  /// Permanently deletes files that have been in local Trash for >= 30 days from Telegram and SQLite.
  Future<int> purgeExpiredTrash(int fallbackChatId) async {
    final expiredIds = await db.getExpiredTrashIds(retentionDays: 30);
    if (expiredIds.isEmpty) return 0;

    final byChat = <int, List<int>>{};
    for (final id in expiredIds) {
      final storedChatId = await db.getFileChatId(id);
      final targetChatId = storedChatId != 0 ? storedChatId : fallbackChatId;
      final msgIds = await db.removeFilePermanently(id);
      if (targetChatId != 0 && msgIds.isNotEmpty) {
        byChat.putIfAbsent(targetChatId, () => <int>[]).addAll(msgIds);
      }
    }
    for (final entry in byChat.entries) {
      await telegram.deleteMessages(entry.key, entry.value);
    }
    return expiredIds.length;
  }

  /// Immediately deletes a single file (and all its chunks) from its Telegram channel & SQLite.
  Future<void> deletePermanently(int fallbackChatId, String fileId) async {
    final storedChatId = await db.getFileChatId(fileId);
    final targetChatId = storedChatId != 0 ? storedChatId : fallbackChatId;
    final msgIds = await db.removeFilePermanently(fileId);
    if (targetChatId != 0) {
      await telegram.deleteMessages(targetChatId, msgIds);
    }
  }
}
