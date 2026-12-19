import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../core/errors/app_errors.dart';

/// Client-side AES-256-GCM file encryption & decryption using PBKDF2-HMAC-SHA256 key derivation.
/// Binary envelope: [4B magic "TDK1"][16B salt][12B nonce][16B GCM tag][ciphertext...]
class AesEncryptionService {
  static final List<int> _magic = utf8.encode('TDK1');
  static const int _saltLen = 16;
  static const int _nonceLen = 12;
  static const int _macLen = 16;
  static const int _pbkdf2Iterations = 100000;

  final AesGcm _cipher = AesGcm.with256bits();
  final Pbkdf2 _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _pbkdf2Iterations,
    bits: 256,
  );

  List<int> _randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  Future<SecretKey> _deriveKey(String passphrase, List<int> salt) async {
    return _kdf.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
  }

  Future<Uint8List> encryptBytes({
    required Uint8List plaintext,
    required String passphrase,
  }) async {
    if (passphrase.isEmpty) {
      throw const TankException(TankErrorCode.encryptionPasswordRequired);
    }

    final salt = _randomBytes(_saltLen);
    final nonce = _randomBytes(_nonceLen);
    final key = await _deriveKey(passphrase, salt);

    final box = await _cipher.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
    );

    final builder = BytesBuilder(copy: false)
      ..add(_magic)
      ..add(salt)
      ..add(box.nonce)
      ..add(box.mac.bytes)
      ..add(box.cipherText);
    return builder.toBytes();
  }

  Future<Uint8List> decryptBytes({
    required Uint8List envelope,
    required String passphrase,
  }) async {
    if (passphrase.isEmpty) {
      throw const TankException(TankErrorCode.encryptionPasswordRequired);
    }

    const headerLen = 4 + _saltLen + _nonceLen + _macLen;
    if (envelope.length < headerLen) {
      throw const TankException(
        TankErrorCode.decryptionFailed,
        technicalDetail: 'Envelope too short',
      );
    }

    for (int i = 0; i < 4; i++) {
      if (envelope[i] != _magic[i]) {
        throw const TankException(
          TankErrorCode.decryptionFailed,
          technicalDetail: 'Invalid Tank Drive encryption header',
        );
      }
    }

    final salt = envelope.sublist(4, 4 + _saltLen);
    final nonceStart = 4 + _saltLen;
    final nonce = envelope.sublist(nonceStart, nonceStart + _nonceLen);
    final macStart = nonceStart + _nonceLen;
    final macBytes = envelope.sublist(macStart, macStart + _macLen);
    final cipherText = envelope.sublist(macStart + _macLen);

    final key = await _deriveKey(passphrase, salt);
    try {
      final clear = await _cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: key,
      );
      return Uint8List.fromList(clear);
    } catch (e) {
      throw TankException(
        TankErrorCode.decryptionFailed,
        technicalDetail: e.toString(),
      );
    }
  }

  Future<File> encryptFile({
    required File input,
    required File output,
    required String passphrase,
  }) async {
    final inPath = input.path;
    final outPath = output.path;
    await Isolate.run(() async {
      final service = AesEncryptionService();
      final plain = await File(inPath).readAsBytes();
      final encrypted = await service.encryptBytes(
        plaintext: plain,
        passphrase: passphrase,
      );
      final outFile = File(outPath);
      await outFile.parent.create(recursive: true);
      await outFile.writeAsBytes(encrypted, flush: true);
    });
    return File(outPath);
  }

  Future<File> decryptFile({
    required File input,
    required File output,
    required String passphrase,
  }) async {
    final inPath = input.path;
    final outPath = output.path;
    await Isolate.run(() async {
      final service = AesEncryptionService();
      final raw = await File(inPath).readAsBytes();
      final plain = await service.decryptBytes(
        envelope: raw,
        passphrase: passphrase,
      );
      final outFile = File(outPath);
      await outFile.parent.create(recursive: true);
      await outFile.writeAsBytes(plain, flush: true);
    });
    return File(outPath);
  }
}
