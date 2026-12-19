import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:tank_drive/core/errors/app_errors.dart';
import 'package:tank_drive/core/models/drive_models.dart';
import 'package:tank_drive/storage_index/chunk_engine.dart';
import 'package:tank_drive/storage_index/file_metadata_codec.dart';
import 'package:tank_drive/telegram_service/secure_credential_store.dart';
import 'package:tank_drive/upload_manager/aes_encryption_service.dart';

void main() {
  group('ApiCredentials validation', () {
    test('accepts valid digits-only api_id and 32-char hex api_hash', () {
      final err = ApiCredentials.validate(
        apiIdRaw: '12345678',
        apiHashRaw: '0123456789abcdef0123456789abcdef',
      );
      expect(err, isNull);
    });

    test('rejects non-numeric api_id and malformed api_hash', () {
      expect(
        ApiCredentials.validate(
          apiIdRaw: 'abc123',
          apiHashRaw: '0123456789abcdef0123456789abcdef',
        ),
        isNotNull,
      );
      expect(
        ApiCredentials.validate(
          apiIdRaw: '12345678',
          apiHashRaw: 'too_short',
        ),
        isNotNull,
      );
    });
  });

  group('FileCaptionMetadata codec', () {
    test('serializes compact JSON and parses back accurately', () {
      final meta = FileCaptionMetadata(
        name: 'عقد_المشروع.pdf',
        extension: 'PDF',
        category: FileCategory.docs,
        sizeBytes: 4200000,
        uploadedAt: DateTime.fromMillisecondsSinceEpoch(1766000000000),
        tags: const ['عمل', 'مهم'],
        isEncrypted: true,
        chunkGroupId: 'grp-1',
        chunkIndex: 1,
        chunkTotal: 2,
        sha256: 'deadbeef',
      );

      final encoded = meta.toCompactJson();
      expect(encoded.length, lessThan(512));

      final decoded = FileCaptionMetadata.tryParse(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.name, 'عقد_المشروع.pdf');
      expect(decoded.category, FileCategory.docs);
      expect(decoded.isEncrypted, isTrue);
      expect(decoded.chunkIndex, 1);
      expect(decoded.chunkTotal, 2);
      expect(decoded.tags, ['عمل', 'مهم']);
    });
  });

  group('AesEncryptionService (AES-256-GCM)', () {
    final aes = AesEncryptionService();

    test('encrypts and decrypts payload cleanly', () async {
      final plain = Uint8List.fromList(List.generate(4096, (i) => i % 251));
      final enc = await aes.encryptBytes(plaintext: plain, passphrase: 'TankDrive#2026');
      expect(enc, isNot(equals(plain)));

      final dec = await aes.decryptBytes(envelope: enc, passphrase: 'TankDrive#2026');
      expect(dec, equals(plain));
    });

    test('throws decryptionFailed on wrong passphrase', () async {
      final plain = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      final enc = await aes.encryptBytes(plaintext: plain, passphrase: 'correct-pass');

      expect(
        () => aes.decryptBytes(envelope: enc, passphrase: 'wrong-pass'),
        throwsA(
          isA<TankException>()
              .having((e) => e.code, 'code', TankErrorCode.decryptionFailed),
        ),
      );
    });
  });

  group('ChunkEngine split & reassemble', () {
    test('splits large file into ordered chunks and reassembles with SHA-256 match', () async {
      final engine = ChunkEngine();
      final tmp = await Directory.systemTemp.createTemp('tank_chunk_test_');
      try {
        final src = File('${tmp.path}/sample.bin');
        final data = Uint8List.fromList(List.generate(25000, (i) => (i * 7) % 256));
        await src.writeAsBytes(data, flush: true);
        final origSha = await engine.computeSha256(src);

        final chunks = await engine.splitIfNeeded(
          sourceFile: src,
          tempDir: tmp,
          maxChunkBytes: 10000,
        );
        expect(chunks.length, 3);

        final rebuilt = File('${tmp.path}/rebuilt.bin');
        await engine.reassemble(
          orderedChunkFiles: chunks.map((c) => File(c.localPath)).toList(),
          outputFile: rebuilt,
          expectedSha256: origSha,
        );

        expect(await rebuilt.readAsBytes(), equals(data));
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('TankException TDLib error parsing', () {
    test('parses FLOOD_WAIT seconds and returns Arabic message', () {
      final ex = TankException.fromTdError(429, 'Too Many Requests: retry after 47');
      expect(ex.code, TankErrorCode.floodWait);
      expect(ex.floodWaitSeconds, 47);
      expect(ex.localizedMessage(isAr: true), contains('47'));
    });

    test('parses unexpected setAuthenticationPhoneNumber error cleanly', () {
      final ex = TankException.fromTdError(400, 'Call to setAuthenticationPhoneNumber unexpected');
      expect(ex.code, TankErrorCode.unexpectedAuthState);
      expect(ex.localizedMessage(isAr: true), contains('غير متزامنة'));
    });
  });

  group('Per-category Telegram channels', () {
    test('defines unique clearly labeled Arabic channel titles for all 5 types', () {
      final titles = FileCategory.values.map((c) => c.channelTitle).toList();
      expect(titles.length, 5);
      expect(titles.toSet().length, 5);
      for (final cat in FileCategory.values) {
        expect(cat.channelTitle, startsWith('Tank Drive - '));
        expect(cat.channelDescription, isNotEmpty);
      }
      expect(FileCategory.photos.channelTitle, contains('الصور'));
      expect(FileCategory.videos.channelTitle, contains('الفيديو'));
      expect(FileCategory.audio.channelTitle, contains('الصوت'));
      expect(FileCategory.docs.channelTitle, contains('المستندات'));
      expect(FileCategory.other.channelTitle, contains('أخرى'));
    });

    test('preserves chatId through DriveFile copyWith', () {
      final file = DriveFile(
        id: 'msg_-100123_55',
        messageId: 55,
        chatId: -100123,
        topicId: 1,
        folderName: FileCategory.videos.channelTitle,
        name: 'clip.mp4',
        extension: 'MP4',
        category: FileCategory.videos,
        sizeBytes: 1024,
        uploadedAt: DateTime.fromMillisecondsSinceEpoch(1766000000000),
      );
      expect(file.chatId, -100123);
      expect(file.copyWith(name: 'renamed.mp4').chatId, -100123);
      expect(file.copyWith(chatId: -100456).chatId, -100456);
    });
  });
}
