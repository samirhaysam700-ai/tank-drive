import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../core/models/drive_models.dart';
import '../core/theme/app_colors.dart';

class IndexedChunkRecord {
  final String chunkGroupId;
  final int chunkIndex;
  final int messageId;
  final int tdFileId;
  final int sizeBytes;

  const IndexedChunkRecord({
    required this.chunkGroupId,
    required this.chunkIndex,
    required this.messageId,
    required this.tdFileId,
    required this.sizeBytes,
  });

  Map<String, dynamic> toMap() => {
        'chunk_group_id': chunkGroupId,
        'chunk_index': chunkIndex,
        'message_id': messageId,
        'td_file_id': tdFileId,
        'size_bytes': sizeBytes,
      };

  static IndexedChunkRecord fromMap(Map<String, dynamic> m) => IndexedChunkRecord(
        chunkGroupId: m['chunk_group_id'] as String,
        chunkIndex: (m['chunk_index'] as num).toInt(),
        messageId: (m['message_id'] as num).toInt(),
        tdFileId: (m['td_file_id'] as num).toInt(),
        sizeBytes: (m['size_bytes'] as num).toInt(),
      );
}

/// Fast local SQLite database indexing all Tank Drive folders (Topics), files, chunks, favorites, and 30-day Trash.
class StorageDatabase {
  static const _dbName = 'tank_drive_index.db';
  static const _dbVersion = 3;

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);
    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return _db!;
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      try {
        await db.execute('ALTER TABLE files ADD COLUMN local_path TEXT');
      } catch (_) {}
    }
    if (oldVersion < 3) {
      try {
        await db.execute('ALTER TABLE files ADD COLUMN chat_id INTEGER NOT NULL DEFAULT 0');
      } catch (_) {}
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE folders (
        topic_id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        color_value INTEGER NOT NULL,
        icon_code INTEGER NOT NULL,
        is_general INTEGER NOT NULL DEFAULT 0,
        is_auto_backup INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE files (
        id TEXT PRIMARY KEY,
        message_id INTEGER NOT NULL,
        chat_id INTEGER NOT NULL DEFAULT 0,
        td_file_id INTEGER NOT NULL DEFAULT 0,
        local_path TEXT,
        topic_id INTEGER NOT NULL,
        folder_name TEXT NOT NULL,
        name TEXT NOT NULL,
        extension TEXT NOT NULL,
        category TEXT NOT NULL,
        size_bytes INTEGER NOT NULL,
        uploaded_at INTEGER NOT NULL,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_encrypted INTEGER NOT NULL DEFAULT 0,
        chunk_group_id TEXT,
        chunk_count INTEGER NOT NULL DEFAULT 1,
        tags_json TEXT NOT NULL DEFAULT '[]',
        deleted_at INTEGER,
        sha256 TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE file_chunks (
        chunk_group_id TEXT NOT NULL,
        chunk_index INTEGER NOT NULL,
        message_id INTEGER NOT NULL,
        td_file_id INTEGER NOT NULL DEFAULT 0,
        size_bytes INTEGER NOT NULL,
        PRIMARY KEY (chunk_group_id, chunk_index)
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('CREATE INDEX idx_files_topic_deleted ON files(topic_id, deleted_at)');
    await db.execute('CREATE INDEX idx_files_cat_deleted ON files(category, deleted_at)');
    await db.execute('CREATE INDEX idx_files_name ON files(name COLLATE NOCASE)');
    await db.execute('CREATE INDEX idx_files_uploaded ON files(uploaded_at DESC)');

    // Seed General root topic
    await db.insert('folders', {
      'topic_id': 1,
      'name': 'General',
      'color_value': AppColors.goldDark.toARGB32(),
      'icon_code': Icons.home_work_rounded.codePoint,
      'is_general': 1,
      'is_auto_backup': 0,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> upsertFolder(DriveFolder folder) async {
    final db = await database;
    await db.insert(
      'folders',
      {
        'topic_id': folder.topicId,
        'name': folder.name,
        'color_value': folder.color.toARGB32(),
        'icon_code': folder.icon.codePoint,
        'is_general': folder.isGeneral ? 1 : 0,
        'is_auto_backup': folder.isAutoBackup ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<DriveFolder>> getFoldersWithStats() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT f.topic_id, f.name, f.color_value, f.icon_code, f.is_general, f.is_auto_backup,
             COUNT(fi.id) AS item_count,
             COALESCE(SUM(fi.size_bytes), 0) AS total_bytes
      FROM folders f
      LEFT JOIN files fi ON fi.topic_id = f.topic_id AND fi.deleted_at IS NULL
      GROUP BY f.topic_id
      ORDER BY f.is_general DESC, f.is_auto_backup DESC, f.name ASC
    ''');

    return rows.map((r) {
      return DriveFolder(
        topicId: (r['topic_id'] as num).toInt(),
        name: r['name'] as String,
        icon: _iconFromCodePoint((r['icon_code'] as num).toInt()),
        color: Color((r['color_value'] as num).toInt()),
        itemCount: (r['item_count'] as num).toInt(),
        totalBytes: (r['total_bytes'] as num).toInt(),
        isGeneral: (r['is_general'] as num) == 1,
        isAutoBackup: (r['is_auto_backup'] as num) == 1,
      );
    }).toList();
  }

  static IconData _iconFromCodePoint(int codePoint) {
    if (codePoint == Icons.home_work_rounded.codePoint) {
      return Icons.home_work_rounded;
    }
    if (codePoint == Icons.photo_camera_back_rounded.codePoint) {
      return Icons.photo_camera_back_rounded;
    }
    if (codePoint == Icons.work_rounded.codePoint) {
      return Icons.work_rounded;
    }
    if (codePoint == Icons.movie_creation_rounded.codePoint) {
      return Icons.movie_creation_rounded;
    }
    if (codePoint == Icons.menu_book_rounded.codePoint) {
      return Icons.menu_book_rounded;
    }
    return Icons.folder_rounded;
  }

  Future<void> deleteFolder(int topicId) async {
    final db = await database;
    await db.delete('folders', where: 'topic_id = ? AND is_general = 0', whereArgs: [topicId]);
  }

  Future<void> upsertFile(
    DriveFile file, {
    int tdFileId = 0,
    String? localPath,
    String? chunkGroupId,
    String? sha256,
  }) async {
    final db = await database;
    final resolvedTdFileId = tdFileId != 0 ? tdFileId : file.tdFileId;
    final resolvedLocalPath = localPath ?? file.localPath;
    await db.insert(
      'files',
      {
        'id': file.id,
        'message_id': file.messageId,
        'chat_id': file.chatId,
        'td_file_id': resolvedTdFileId,
        'local_path': resolvedLocalPath,
        'topic_id': file.topicId,
        'folder_name': file.folderName,
        'name': file.name,
        'extension': file.extension,
        'category': file.category.name,
        'size_bytes': file.sizeBytes,
        'uploaded_at': file.uploadedAt.millisecondsSinceEpoch,
        'is_favorite': file.isFavorite ? 1 : 0,
        'is_encrypted': file.isEncrypted ? 1 : 0,
        'chunk_group_id': chunkGroupId,
        'chunk_count': file.chunkCount,
        'tags_json': jsonEncode(file.tags),
        'deleted_at': file.deletedAt?.millisecondsSinceEpoch,
        'sha256': sha256,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertChunks(List<IndexedChunkRecord> chunks) async {
    if (chunks.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (final c in chunks) {
      batch.insert('file_chunks', c.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<IndexedChunkRecord>> getChunksForGroup(String groupId) async {
    final db = await database;
    final rows = await db.query(
      'file_chunks',
      where: 'chunk_group_id = ?',
      whereArgs: [groupId],
      orderBy: 'chunk_index ASC',
    );
    return rows.map(IndexedChunkRecord.fromMap).toList();
  }

  /// Paginated query supporting fast lazy loading across thousands of files.
  Future<List<DriveFile>> queryFiles({
    int? topicId,
    FileCategory? category,
    bool onlyFavorites = false,
    bool onlyTrashed = false,
    String? searchQuery,
    int? withinDays,
    String orderBy = 'uploaded_at DESC',
    int limit = 60,
    int offset = 0,
  }) async {
    final db = await database;
    final where = <String>[];
    final args = <Object?>[];

    where.add(onlyTrashed ? 'deleted_at IS NOT NULL' : 'deleted_at IS NULL');

    if (topicId != null) {
      where.add('topic_id = ?');
      args.add(topicId);
    }
    if (category != null) {
      where.add('category = ?');
      args.add(category.name);
    }
    if (onlyFavorites) {
      where.add('is_favorite = 1');
    }
    if (withinDays != null && withinDays > 0) {
      final cutoff = DateTime.now()
          .subtract(Duration(days: withinDays))
          .millisecondsSinceEpoch;
      where.add('uploaded_at >= ?');
      args.add(cutoff);
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final pattern = '%${searchQuery.trim()}%';
      where.add('(name LIKE ? OR folder_name LIKE ? OR tags_json LIKE ?)');
      args.addAll([pattern, pattern, pattern]);
    }

    final rows = await db.query(
      'files',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );

    return rows.map(_rowToDriveFile).toList();
  }

  Future<void> updateLocalPath(String fileId, String localPath) async {
    final db = await database;
    await db.update(
      'files',
      {'local_path': localPath},
      where: 'id = ?',
      whereArgs: [fileId],
    );
  }

  Future<void> setFavorite(String fileId, bool isFavorite) async {
    final db = await database;
    await db.update(
      'files',
      {'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [fileId],
    );
  }

  Future<void> renameFile(String fileId, String newName) async {
    final db = await database;
    await db.update('files', {'name': newName}, where: 'id = ?', whereArgs: [fileId]);
  }

  Future<void> moveFile(String fileId, int newTopicId, String newFolderName) async {
    final db = await database;
    await db.update(
      'files',
      {'topic_id': newTopicId, 'folder_name': newFolderName},
      where: 'id = ?',
      whereArgs: [fileId],
    );
  }

  Future<void> softDeleteFile(String fileId) async {
    final db = await database;
    await db.update(
      'files',
      {'deleted_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [fileId],
    );
  }

  Future<void> restoreFile(String fileId) async {
    final db = await database;
    await db.update(
      'files',
      {'deleted_at': null},
      where: 'id = ?',
      whereArgs: [fileId],
    );
  }

  Future<int> getFileChatId(String fileId) async {
    final db = await database;
    final rows = await db.query(
      'files',
      columns: ['chat_id'],
      where: 'id = ?',
      whereArgs: [fileId],
    );
    if (rows.isEmpty) return 0;
    return (rows.first['chat_id'] as num?)?.toInt() ?? 0;
  }

  /// Returns all Telegram message IDs associated with a file (including multi-part chunks)
  /// and removes the file + chunk records locally.
  Future<List<int>> removeFilePermanently(String fileId) async {
    final db = await database;
    final rows = await db.query('files', where: 'id = ?', whereArgs: [fileId]);
    if (rows.isEmpty) return const [];

    final row = rows.first;
    final messageIds = <int>[(row['message_id'] as num).toInt()];
    final groupId = row['chunk_group_id'] as String?;

    if (groupId != null) {
      final chunks = await getChunksForGroup(groupId);
      for (final c in chunks) {
        if (!messageIds.contains(c.messageId)) {
          messageIds.add(c.messageId);
        }
      }
      await db.delete('file_chunks', where: 'chunk_group_id = ?', whereArgs: [groupId]);
    }

    await db.delete('files', where: 'id = ?', whereArgs: [fileId]);
    return messageIds;
  }

  Future<List<String>> getExpiredTrashIds({int retentionDays = 30}) async {
    final db = await database;
    final cutoff = DateTime.now()
        .subtract(Duration(days: retentionDays))
        .millisecondsSinceEpoch;
    final rows = await db.query(
      'files',
      columns: ['id'],
      where: 'deleted_at IS NOT NULL AND deleted_at <= ?',
      whereArgs: [cutoff],
    );
    return rows.map((r) => r['id'] as String).toList();
  }

  Future<Map<String, dynamic>> exportSnapshotMap() async {
    final db = await database;
    final folders = await db.query('folders');
    final files = await db.query('files');
    final chunks = await db.query('file_chunks');
    return {
      'version': 1,
      'exported_at': DateTime.now().millisecondsSinceEpoch,
      'folders': folders,
      'files': files,
      'file_chunks': chunks,
    };
  }

  Future<void> importSnapshotMap(Map<String, dynamic> snapshot) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final f in ((snapshot['folders'] as List?) ?? const [])) {
        await txn.insert(
          'folders',
          Map<String, Object?>.from(f as Map),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final fi in ((snapshot['files'] as List?) ?? const [])) {
        await txn.insert(
          'files',
          Map<String, Object?>.from(fi as Map),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final c in ((snapshot['file_chunks'] as List?) ?? const [])) {
        await txn.insert(
          'file_chunks',
          Map<String, Object?>.from(c as Map),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> setSyncMeta(String key, String value) async {
    final db = await database;
    await db.insert(
      'sync_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getSyncMeta(String key) async {
    final db = await database;
    final rows = await db.query('sync_meta', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  Future<void> wipeDatabase() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);
    await _db?.close();
    _db = null;
    await deleteDatabase(path);
  }

  DriveFile _rowToDriveFile(Map<String, dynamic> r) {
    final cat = FileCategory.values.firstWhere(
      (c) => c.name == r['category'],
      orElse: () => FileCategory.other,
    );
    final tagsRaw = (r['tags_json'] as String?) ?? '[]';
    final tags = (jsonDecode(tagsRaw) as List).map((e) => e.toString()).toList();
    final deletedMs = (r['deleted_at'] as num?)?.toInt();

    return DriveFile(
      id: r['id'] as String,
      messageId: (r['message_id'] as num).toInt(),
      chatId: (r['chat_id'] as num?)?.toInt() ?? 0,
      tdFileId: (r['td_file_id'] as num?)?.toInt() ?? 0,
      localPath: r['local_path'] as String?,
      topicId: (r['topic_id'] as num).toInt(),
      folderName: r['folder_name'] as String,
      name: r['name'] as String,
      extension: r['extension'] as String,
      category: cat,
      sizeBytes: (r['size_bytes'] as num).toInt(),
      uploadedAt: DateTime.fromMillisecondsSinceEpoch((r['uploaded_at'] as num).toInt()),
      isFavorite: (r['is_favorite'] as num) == 1,
      isEncrypted: (r['is_encrypted'] as num) == 1,
      chunkCount: (r['chunk_count'] as num).toInt(),
      tags: tags,
      deletedAt: deletedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(deletedMs)
          : null,
      previewTint: cat.color,
    );
  }
}
