import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../core/errors/app_errors.dart';
import '../core/models/drive_models.dart';
import '../storage_index/chunk_engine.dart';
import '../storage_index/file_metadata_codec.dart';
import '../storage_index/storage_database.dart';
import '../storage_index/storage_index.dart';
import '../telegram_service/telegram_service.dart';
import 'aes_encryption_service.dart';
import 'foreground_transfer_service.dart';

class _QueuedUploadJob {
  final String taskId;
  final int chatId;
  final int topicId;
  final String folderName;
  final String localPath;
  final bool encrypt;
  final String? encryptionPassphrase;
  final int maxChunkBytes;
  final List<String> tags;
  bool paused = false;
  bool cancelled = false;
  int activeTdFileId = 0;

  _QueuedUploadJob({
    required this.taskId,
    required this.chatId,
    required this.topicId,
    required this.folderName,
    required this.localPath,
    required this.encrypt,
    required this.encryptionPassphrase,
    required this.maxChunkBytes,
    required this.tags,
  });
}

/// Manages multi-file background uploads & downloads with Pause/Resume/Cancel,
/// automatic network-restore retry, chunking, AES-256 encryption, speed/ETA, and foreground notifications.
class UploadManagerService {
  final TelegramService telegram;
  final StorageIndexService indexService;
  final AesEncryptionService aes;
  final ChunkEngine chunkEngine;
  final void Function()? onIndexChanged;

  final _uuid = const Uuid();
  final _tasks = <String, TransferTask>{};
  final _uploadQueue = <_QueuedUploadJob>[];
  final _jobsById = <String, _QueuedUploadJob>{};
  final _tasksController = StreamController<List<TransferTask>>.broadcast();

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  StreamSubscription<TelegramFileProgressEvent>? _progressSub;
  final _activeJobsByTdFileId = <int, (_QueuedUploadJob, int, int, DateTime)>{};
  bool _processing = false;

  UploadManagerService({
    required this.telegram,
    required this.indexService,
    AesEncryptionService? aes,
    ChunkEngine? chunkEngine,
    this.onIndexChanged,
  })  : aes = aes ?? AesEncryptionService(),
        chunkEngine = chunkEngine ?? ChunkEngine() {
    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      if (!results.contains(ConnectivityResult.none)) {
        _retryFailedOnReconnect();
      }
    });
    _progressSub = telegram.fileProgressStream.listen(_handleFileProgress);
  }

  void _handleFileProgress(TelegramFileProgressEvent event) {
    final active = _activeJobsByTdFileId[event.tdFileId];
    if (active == null) return;
    final (job, bytesBeforeChunk, totalOrigSize, startTime) = active;
    if (job.cancelled) return;

    final totalDone = (bytesBeforeChunk + event.uploadedSize).clamp(0, totalOrigSize);
    final elapsedSec =
        DateTime.now().difference(startTime).inMilliseconds / 1000.0;
    final speed = elapsedSec > 0 ? totalDone / elapsedSec : 0.0;
    final remainingBytes = (totalOrigSize - totalDone).clamp(0, totalOrigSize);
    final eta = speed > 0 ? (remainingBytes / speed).round() : 0;

    _updateTask(
      job.taskId,
      transferredBytes: totalDone,
      speedBytesPerSec: speed,
      etaSeconds: eta,
    );

    final pct = totalOrigSize > 0
        ? ((totalDone / totalOrigSize) * 100).round().clamp(0, 100)
        : 0;
    final task = _tasks[job.taskId];
    if (task != null) {
      unawaited(ForegroundTransferService.updateProgress(
        title: 'Tank Drive — رفع ($pct%)',
        body: '${task.fileName} • ${(speed / (1024 * 1024)).toStringAsFixed(1)} MB/s',
        progressPercent: pct,
      ));
    }
  }

  Stream<List<TransferTask>> get tasksStream => _tasksController.stream;
  List<TransferTask> get currentTasks => _tasks.values.toList();

  Future<String> enqueueUpload({
    required int chatId,
    required int topicId,
    required String folderName,
    required String localPath,
    bool encrypt = false,
    String? encryptionPassphrase,
    bool isPremiumAccount = false,
    List<String> tags = const [],
  }) async {
    final file = File(localPath);
    if (!await file.exists()) {
      throw const TankException(
        TankErrorCode.fileTooLarge,
        technicalDetail: 'Selected file does not exist on disk',
      );
    }

    final sizeBytes = await file.length();
    if (sizeBytes <= 0) {
      throw const TankException(
        TankErrorCode.fileTooLarge,
        technicalDetail: 'Selected file is empty (0 bytes)',
      );
    }
    final name = p.basename(localPath);
    final ext = FileCaptionMetadata.extractExtension(name);
    final category = FileCaptionMetadata.detectCategoryFromExtension(ext);
    final taskId = _uuid.v4();

    final maxChunk = isPremiumAccount
        ? ChunkEngine.premiumLimitBytes
        : ChunkEngine.standardLimitBytes;
    final estChunks = (sizeBytes / maxChunk).ceil().clamp(1, 999);

    _tasks[taskId] = TransferTask(
      id: taskId,
      fileName: name,
      category: category,
      direction: TransferDirection.upload,
      status: TransferStatus.queued,
      totalBytes: sizeBytes,
      transferredBytes: 0,
      currentChunk: 1,
      totalChunks: estChunks,
      isEncrypted: encrypt,
    );
    _emitTasks();

    final job = _QueuedUploadJob(
      taskId: taskId,
      chatId: chatId,
      topicId: topicId,
      folderName: folderName,
      localPath: localPath,
      encrypt: false, // AES password encryption disabled by user preference
      encryptionPassphrase: null,
      maxChunkBytes: maxChunk,
      tags: tags,
    );
    _jobsById[taskId] = job;
    _uploadQueue.add(job);

    unawaited(_drainUploadQueue());
    return taskId;
  }

  Future<void> _drainUploadQueue() async {
    if (_processing) return;
    _processing = true;

    try {
      while (_uploadQueue.isNotEmpty) {
        final jobIndex = _uploadQueue.indexWhere((j) => !j.paused && !j.cancelled);
        if (jobIndex < 0) break;

        final job = _uploadQueue.removeAt(jobIndex);
        await _executeUploadJob(job);
      }
    } finally {
      _processing = false;
      final hasActive = _tasks.values.any(
        (t) => t.status == TransferStatus.active || t.status == TransferStatus.queued,
      );
      if (!hasActive) {
        await ForegroundTransferService.stop();
      }
    }
  }

  Future<void> _executeUploadJob(_QueuedUploadJob job) async {
    final task = _tasks[job.taskId];
    if (task == null || job.cancelled) return;

    final startTime = DateTime.now();
    _updateTask(job.taskId, status: TransferStatus.active, errorMessage: '');

    try {
      await ForegroundTransferService.startIfNeeded(
        title: 'Tank Drive — جاري الرفع',
        body: task.fileName,
      );

      final tempDir = await getTemporaryDirectory();
      final workingFile = File(job.localPath);
      final origSize = await workingFile.length();
      final sha = await chunkEngine.computeSha256(workingFile);

      // 1. Automatic chunking if file exceeds 2GB (or 4GB for Premium) — zero AES wrapping
      final chunks = await chunkEngine.splitIfNeeded(
        sourceFile: workingFile,
        tempDir: tempDir,
        maxChunkBytes: job.maxChunkBytes,
      );

      final origName = p.basename(job.localPath);
      final ext = FileCaptionMetadata.extractExtension(origName);
      final category = FileCaptionMetadata.detectCategoryFromExtension(ext);
      final now = DateTime.now();

      final indexedChunks = <IndexedChunkRecord>[];
      int primaryMsgId = 0;
      int primaryTdFileId = 0;
      int bytesDoneBeforeChunk = 0;

      for (final chunk in chunks) {
        if (job.cancelled) return;
        while (job.paused) {
          await Future.delayed(const Duration(milliseconds: 300));
          if (job.cancelled) return;
        }

        // Clean human-readable caption inside Telegram (no raw JSON dump!)
        final cleanCaption = chunks.length > 1
            ? '$origName (جزء ${chunk.index + 1}/${chunk.totalChunks})'
            : origName;

        int assignedFileId = 0;
        Map<String, dynamic> sent;
        try {
          sent = await telegram.sendDocument(
            chatId: job.chatId,
            topicId: job.topicId,
            localPath: chunk.localPath,
            captionJson: cleanCaption,
            waitForSendComplete: true,
            onTdFileIdAssigned: (fid) {
              assignedFileId = fid;
              job.activeTdFileId = fid;
              _activeJobsByTdFileId[fid] = (job, bytesDoneBeforeChunk, origSize, startTime);
            },
          );
        } finally {
          if (assignedFileId != 0) {
            _activeJobsByTdFileId.remove(assignedFileId);
          }
          job.activeTdFileId = 0;
        }

        if (job.cancelled) return;

        final msgId = (sent['id'] as num?)?.toInt() ?? 0;
        final content = sent['content'] as Map<String, dynamic>?;
        int tdFileId = assignedFileId;
        final contentType = content?['@type'] as String?;
        if (contentType == 'messageDocument') {
          final doc = content?['document'] as Map<String, dynamic>?;
          tdFileId = ((doc?['document'] as Map<String, dynamic>?)?['id'] as num?)?.toInt() ?? tdFileId;
        } else if (contentType == 'messageVideo') {
          final video = content?['video'] as Map<String, dynamic>?;
          tdFileId = ((video?['video'] as Map<String, dynamic>?)?['id'] as num?)?.toInt() ?? tdFileId;
        } else if (contentType == 'messageAudio') {
          final audio = content?['audio'] as Map<String, dynamic>?;
          tdFileId = ((audio?['audio'] as Map<String, dynamic>?)?['id'] as num?)?.toInt() ?? tdFileId;
        }

        if (chunk.index == 0) {
          primaryMsgId = msgId;
          primaryTdFileId = tdFileId;
        }

        if (chunks.length > 1) {
          indexedChunks.add(
            IndexedChunkRecord(
              chunkGroupId: chunk.groupId,
              chunkIndex: chunk.index,
              messageId: msgId,
              tdFileId: tdFileId,
              sizeBytes: chunk.sizeBytes,
            ),
          );
        }

        bytesDoneBeforeChunk += chunk.sizeBytes;
        final elapsedSec =
            DateTime.now().difference(startTime).inMilliseconds / 1000.0;
        final speed = elapsedSec > 0 ? bytesDoneBeforeChunk / elapsedSec : 0.0;
        final remainingBytes = (origSize - bytesDoneBeforeChunk).clamp(0, origSize);
        final eta = speed > 0 ? (remainingBytes / speed).round() : 0;

        _updateTask(
          job.taskId,
          transferredBytes: bytesDoneBeforeChunk.clamp(0, origSize),
          speedBytesPerSec: speed,
          etaSeconds: eta,
          currentChunk: (chunk.index + 1).clamp(1, chunks.length),
          totalChunks: chunks.length,
        );

        final pct = origSize > 0
            ? ((bytesDoneBeforeChunk / origSize) * 100).round().clamp(0, 100)
            : 100;
        await ForegroundTransferService.updateProgress(
          title: 'Tank Drive — رفع ($pct%)',
          body: '${task.fileName} • ${(speed / (1024 * 1024)).toStringAsFixed(1)} MB/s',
          progressPercent: pct,
        );
      }

      // 3. Upsert into SQLite local index (save chatId & localPath for instant preview & exact delete!)
      final fileId = chunks.length > 1
          ? chunks.first.groupId
          : 'msg_${job.chatId}_$primaryMsgId';
      await indexService.db.upsertFile(
        DriveFile(
          id: fileId,
          messageId: primaryMsgId,
          chatId: job.chatId,
          tdFileId: primaryTdFileId,
          localPath: chunks.length == 1 ? job.localPath : null,
          topicId: job.topicId,
          folderName: job.folderName,
          name: origName,
          extension: ext,
          category: category,
          sizeBytes: origSize,
          uploadedAt: now,
          isEncrypted: false,
          chunkCount: chunks.length,
          tags: job.tags,
          previewTint: category.color,
        ),
        tdFileId: primaryTdFileId,
        localPath: chunks.length == 1 ? job.localPath : null,
        chunkGroupId: chunks.length > 1 ? chunks.first.groupId : null,
        sha256: sha,
      );
      if (indexedChunks.isNotEmpty) {
        await indexService.db.upsertChunks(indexedChunks);
      }

      _updateTask(
        job.taskId,
        status: TransferStatus.completed,
        transferredBytes: origSize,
        etaSeconds: 0,
      );
      _jobsById.remove(job.taskId);
      onIndexChanged?.call();
    } on TankException catch (e) {
      _updateTask(
        job.taskId,
        status: e.code == TankErrorCode.floodWait
            ? TransferStatus.floodWait
            : TransferStatus.failed,
        errorMessage: e.localizedMessage(isAr: true),
      );
      if (e.code == TankErrorCode.networkOffline) {
        _uploadQueue.add(job); // Re-queued for automatic reconnect retry
      }
    } catch (e) {
      _updateTask(
        job.taskId,
        status: TransferStatus.failed,
        errorMessage: e.toString(),
      );
    }
  }

  /// Downloads a file (handling multi-chunk reassembly & AES-256 decryption seamlessly).
  Future<File> downloadFile({
    required DriveFile file,
    required int tdFileId,
    String? chunkGroupId,
    String? expectedSha256,
    String? decryptionPassphrase,
  }) async {
    final taskId = _uuid.v4();
    _tasks[taskId] = TransferTask(
      id: taskId,
      fileName: file.name,
      category: file.category,
      direction: TransferDirection.download,
      status: TransferStatus.active,
      totalBytes: file.sizeBytes,
      transferredBytes: 0,
      totalChunks: file.chunkCount,
      isEncrypted: file.isEncrypted,
    );
    _emitTasks();

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final downloadsDir = Directory(p.join(docsDir.path, 'TankDriveDownloads'));
      await downloadsDir.create(recursive: true);

      if (file.localPath != null && await File(file.localPath!).exists()) {
        _updateTask(
          taskId,
          status: TransferStatus.completed,
          transferredBytes: file.sizeBytes,
        );
        return File(file.localPath!);
      }

      File assembled;
      if (file.chunkCount > 1 && chunkGroupId != null) {
        final chunks = await indexService.db.getChunksForGroup(chunkGroupId);
        final downloadedChunkFiles = <File>[];
        for (int i = 0; i < chunks.length; i++) {
          final path = await telegram.downloadFile(tdFileId: chunks[i].tdFileId);
          downloadedChunkFiles.add(File(path));
          _updateTask(
            taskId,
            currentChunk: i + 1,
            transferredBytes: ((i + 1) / chunks.length * file.sizeBytes).round(),
          );
        }
        final target = File(p.join(downloadsDir.path, file.name));
        assembled = await chunkEngine.reassemble(
          orderedChunkFiles: downloadedChunkFiles,
          outputFile: target,
          expectedSha256: file.isEncrypted ? null : expectedSha256,
        );
      } else {
        final localPath = await telegram.downloadFile(tdFileId: tdFileId);
        assembled = File(localPath);
      }

      await indexService.db.updateLocalPath(file.id, assembled.path);
      onIndexChanged?.call();

      File finalFile = assembled;
      if (file.isEncrypted) {
        final decryptedTarget = File(p.join(downloadsDir.path, file.name));
        finalFile = await aes.decryptFile(
          input: assembled,
          output: decryptedTarget,
          passphrase: decryptionPassphrase ?? '',
        );
      }

      _updateTask(
        taskId,
        status: TransferStatus.completed,
        transferredBytes: file.sizeBytes,
      );
      return finalFile;
    } on TankException catch (e) {
      _updateTask(
        taskId,
        status: TransferStatus.failed,
        errorMessage: e.localizedMessage(isAr: true),
      );
      rethrow;
    }
  }

  void pauseTask(String taskId) {
    for (final j in _uploadQueue) {
      if (j.taskId == taskId) j.paused = true;
    }
    _updateTask(taskId, status: TransferStatus.paused);
  }

  void resumeTask(String taskId) {
    final existing = _jobsById[taskId];
    if (existing != null) {
      existing.paused = false;
      existing.cancelled = false;
      if (!_uploadQueue.any((j) => j.taskId == taskId)) {
        _uploadQueue.add(existing);
      }
    }
    _updateTask(taskId, status: TransferStatus.queued, errorMessage: '');
    unawaited(_drainUploadQueue());
  }

  void cancelTask(String taskId) {
    final activeJob = _jobsById[taskId];
    if (activeJob != null) {
      activeJob.cancelled = true;
      if (activeJob.activeTdFileId != 0) {
        unawaited(telegram.cancelUpload(activeJob.activeTdFileId));
        _activeJobsByTdFileId.remove(activeJob.activeTdFileId);
      }
    }
    for (final j in _uploadQueue) {
      if (j.taskId == taskId) j.cancelled = true;
    }
    _uploadQueue.removeWhere((j) => j.taskId == taskId);
    _jobsById.remove(taskId);
    _tasks.remove(taskId);
    _emitTasks();
  }

  void _retryFailedOnReconnect() {
    bool resumed = false;
    for (final entry in _tasks.entries) {
      if (entry.value.status == TransferStatus.failed) {
        _updateTask(entry.key, status: TransferStatus.queued);
        resumed = true;
      }
    }
    if (resumed) {
      unawaited(_drainUploadQueue());
    }
  }

  void _updateTask(
    String id, {
    TransferStatus? status,
    int? transferredBytes,
    double? speedBytesPerSec,
    int? etaSeconds,
    int? currentChunk,
    int? totalChunks,
    String? errorMessage,
  }) {
    final prev = _tasks[id];
    if (prev == null) return;
    _tasks[id] = TransferTask(
      id: prev.id,
      fileName: prev.fileName,
      category: prev.category,
      direction: prev.direction,
      status: status ?? prev.status,
      totalBytes: prev.totalBytes,
      transferredBytes: transferredBytes ?? prev.transferredBytes,
      speedBytesPerSec: speedBytesPerSec ?? prev.speedBytesPerSec,
      etaSeconds: etaSeconds ?? prev.etaSeconds,
      currentChunk: currentChunk ?? prev.currentChunk,
      totalChunks: totalChunks ?? prev.totalChunks,
      isEncrypted: prev.isEncrypted,
      errorMessage: errorMessage ?? prev.errorMessage,
    );
    _emitTasks();
  }

  void _emitTasks() {
    if (!_tasksController.isClosed) {
      _tasksController.add(_tasks.values.toList());
    }
  }

  Future<void> dispose() async {
    await _connSub?.cancel();
    await _progressSub?.cancel();
    await _tasksController.close();
  }
}
