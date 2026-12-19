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

  /// Full sync on new device or manual refresh:
  /// 1) Sync Forum Topics -> folders table
  /// 2) Download & restore pinned gzipped index snapshot if available
  /// 3) Scan recent chat history messages to pick up any newer uploads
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

    // 3. Scan recent chat messages and index any missing documents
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
        final indexed = await _indexMessageIfDocument(msg, topicNameMap);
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

  Future<bool> _indexMessageIfDocument(
    Map<String, dynamic> msg,
    Map<int, String> topicNames,
  ) async {
    final content = msg['content'] as Map<String, dynamic>?;
    if (content?['@type'] != 'messageDocument') return false;

    final doc = content?['document'] as Map<String, dynamic>?;
    final fileName = (doc?['file_name'] as String?) ?? '';
    if (fileName == indexBackupFileName) return false;

    final docFile = doc?['document'] as Map<String, dynamic>?;
    final tdFileId = (docFile?['id'] as num?)?.toInt() ?? 0;
    final docSize = (docFile?['size'] as num?)?.toInt() ?? 0;
    final localMap = docFile?['local'] as Map<String, dynamic>?;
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
    final category = meta?.category ?? FileCaptionMetadata.detectCategoryFromExtension(ext);
    final folderName = topicNames[topicId] ?? 'General';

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

    final fileId = meta?.chunkGroupId ?? 'msg_$msgId';
    await db.upsertFile(
      DriveFile(
        id: fileId,
        messageId: msgId,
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
  Future<int> purgeExpiredTrash(int chatId) async {
    final expiredIds = await db.getExpiredTrashIds(retentionDays: 30);
    if (expiredIds.isEmpty) return 0;

    final allMsgIds = <int>[];
    for (final id in expiredIds) {
      allMsgIds.addAll(await db.removeFilePermanently(id));
    }
    await telegram.deleteMessages(chatId, allMsgIds);
    return expiredIds.length;
  }

  /// Immediately deletes a single file (and all its chunks) from Telegram & SQLite.
  Future<void> deletePermanently(int chatId, String fileId) async {
    final msgIds = await db.removeFilePermanently(fileId);
    await telegram.deleteMessages(chatId, msgIds);
  }
}
