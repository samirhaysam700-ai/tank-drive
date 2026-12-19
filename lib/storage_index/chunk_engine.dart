import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class FileChunkDescriptor {
  final String groupId;
  final int index;
  final int totalChunks;
  final String localPath;
  final int sizeBytes;

  const FileChunkDescriptor({
    required this.groupId,
    required this.index,
    required this.totalChunks,
    required this.localPath,
    required this.sizeBytes,
  });
}

/// Low-memory streaming splitter & reassembler for files exceeding Telegram's 2GB / 4GB per-file cap.
class ChunkEngine {
  static const int standardLimitBytes = 1950 * 1024 * 1024; // 1.95 GB
  static const int premiumLimitBytes = 3950 * 1024 * 1024; // 3.95 GB
  static const int _ioBufferBytes = 1024 * 1024; // 1 MB streaming buffer

  final _uuid = const Uuid();

  /// Computes SHA-256 hex digest of a file using streaming I/O.
  Future<String> computeSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Splits [sourceFile] into temporary chunk files if it exceeds [maxChunkBytes].
  /// Returns a single descriptor pointing to [sourceFile] directly when no splitting is needed.
  Future<List<FileChunkDescriptor>> splitIfNeeded({
    required File sourceFile,
    required Directory tempDir,
    int maxChunkBytes = standardLimitBytes,
  }) async {
    final totalSize = await sourceFile.length();
    final groupId = _uuid.v4();

    if (totalSize <= maxChunkBytes) {
      return [
        FileChunkDescriptor(
          groupId: groupId,
          index: 0,
          totalChunks: 1,
          localPath: sourceFile.path,
          sizeBytes: totalSize,
        ),
      ];
    }

    final totalChunks = (totalSize / maxChunkBytes).ceil();
    final chunkDir = Directory(p.join(tempDir.path, 'chunks_$groupId'));
    await chunkDir.create(recursive: true);

    final baseName = p.basename(sourceFile.path);
    final raf = await sourceFile.open(mode: FileMode.read);
    final chunks = <FileChunkDescriptor>[];

    try {
      for (int i = 0; i < totalChunks; i++) {
        final remainingTotal = totalSize - (i * maxChunkBytes);
        final targetSize =
            remainingTotal < maxChunkBytes ? remainingTotal : maxChunkBytes;

        final outPath = p.join(
          chunkDir.path,
          '$baseName.part${(i + 1).toString().padLeft(3, '0')}',
        );
        final outFile = File(outPath);
        final sink = outFile.openWrite();

        int written = 0;
        try {
          while (written < targetSize) {
            final toRead = (targetSize - written) < _ioBufferBytes
                ? (targetSize - written)
                : _ioBufferBytes;
            final bytes = await raf.read(toRead);
            if (bytes.isEmpty) break;
            sink.add(bytes);
            written += bytes.length;
          }
          await sink.flush();
        } finally {
          await sink.close();
        }

        chunks.add(
          FileChunkDescriptor(
            groupId: groupId,
            index: i,
            totalChunks: totalChunks,
            localPath: outPath,
            sizeBytes: written,
          ),
        );
      }
    } finally {
      await raf.close();
    }

    return chunks;
  }

  /// Reassembles ordered chunk files into [outputFile] using streaming I/O.
  Future<File> reassemble({
    required List<File> orderedChunkFiles,
    required File outputFile,
    String? expectedSha256,
  }) async {
    await outputFile.parent.create(recursive: true);
    final sink = outputFile.openWrite();
    try {
      for (final chunk in orderedChunkFiles) {
        await sink.addStream(chunk.openRead());
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final actual = await computeSha256(outputFile);
      if (actual != expectedSha256) {
        if (await outputFile.exists()) {
          await outputFile.delete();
        }
        throw StateError('Reassembled file SHA-256 mismatch');
      }
    }
    return outputFile;
  }
}
