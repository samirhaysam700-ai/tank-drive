import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/models/drive_models.dart';

class ApiCredentials {
  final int apiId;
  final String apiHash;

  const ApiCredentials({required this.apiId, required this.apiHash});

  static String? validate({required String apiIdRaw, required String apiHashRaw, bool isAr = true}) {
    final id = apiIdRaw.trim();
    final hash = apiHashRaw.trim();

    if (!RegExp(r'^\d{5,12}$').hasMatch(id)) {
      return isAr
          ? 'قيمة api_id غير صالحة: يجب أن تحتوي على أرقام فقط (من 5 إلى 12 رقم).'
          : 'Invalid api_id: digits only (5–12 digits).';
    }
    if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(hash)) {
      return isAr
          ? 'قيمة api_hash غير صالحة: يجب أن تكون 32 حرفاً ورقماً (Hex) بالضبط.'
          : 'Invalid api_hash: must be exactly 32 hexadecimal characters.';
    }
    return null;
  }
}

/// Encrypted device-only credential store backed by Android Keystore / EncryptedSharedPreferences.
/// Never transmits user API credentials, session keys, or encryption secrets to any third party.
class SecureCredentialStore {
  static const _kApiId = 'tank_api_id';
  static const _kApiHash = 'tank_api_hash';
  static const _kTdlibDbKey = 'tank_tdlib_db_key';
  static const _kVaultChatId = 'tank_vault_chat_id';
  static const _kCategoryChatPrefix = 'tank_cat_chat_';
  static const _kSessionReady = 'tank_session_ready';
  static const _kStorageTarget = 'tank_storage_target';
  static const _kPinHash = 'tank_app_pin_hash';
  static const _kPinSalt = 'tank_app_pin_salt';
  static const _kAppLockEnabled = 'tank_app_lock_enabled';
  static const _kBiometricEnabled = 'tank_biometric_enabled';
  static const _kAesPassphrase = 'tank_aes_passphrase';

  final FlutterSecureStorage _storage;

  SecureCredentialStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  Future<void> saveApiCredentials(ApiCredentials creds) async {
    await _storage.write(key: _kApiId, value: creds.apiId.toString());
    await _storage.write(key: _kApiHash, value: creds.apiHash.trim());
  }

  Future<ApiCredentials?> readApiCredentials() async {
    final idStr = await _storage.read(key: _kApiId);
    final hash = await _storage.read(key: _kApiHash);
    final id = int.tryParse(idStr ?? '');
    if (id == null || hash == null || hash.length != 32) return null;
    return ApiCredentials(apiId: id, apiHash: hash);
  }

  Future<void> clearApiCredentials() async {
    await _storage.delete(key: _kApiId);
    await _storage.delete(key: _kApiHash);
  }

  /// Generates or retrieves a random 32-byte key to encrypt the local TDLib SQLite database.
  Future<String> getOrCreateTdlibDbKey() async {
    final existing = await _storage.read(key: _kTdlibDbKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final encoded = base64Encode(bytes);
    await _storage.write(key: _kTdlibDbKey, value: encoded);
    return encoded;
  }

  Future<void> saveVaultChatId(int chatId) =>
      _storage.write(key: _kVaultChatId, value: chatId.toString());

  Future<int?> readVaultChatId() async {
    final v = await _storage.read(key: _kVaultChatId);
    return int.tryParse(v ?? '');
  }

  Future<void> saveCategoryChatId(FileCategory category, int chatId) =>
      _storage.write(key: '$_kCategoryChatPrefix${category.name}', value: chatId.toString());

  Future<int?> readCategoryChatId(FileCategory category) async {
    final v = await _storage.read(key: '$_kCategoryChatPrefix${category.name}');
    return int.tryParse(v ?? '');
  }

  Future<Map<FileCategory, int>> readAllCategoryChatIds() async {
    final map = <FileCategory, int>{};
    for (final cat in FileCategory.values) {
      final id = await readCategoryChatId(cat);
      if (id != null && id != 0) map[cat] = id;
    }
    return map;
  }

  Future<void> saveAllCategoryChatIds(Map<FileCategory, int> chatIds) async {
    for (final entry in chatIds.entries) {
      await saveCategoryChatId(entry.key, entry.value);
    }
  }

  Future<void> saveSessionReady(bool ready) =>
      _storage.write(key: _kSessionReady, value: ready ? '1' : '0');

  Future<bool> readSessionReady() async =>
      (await _storage.read(key: _kSessionReady)) == '1';

  Future<void> saveStorageTarget(String target) =>
      _storage.write(key: _kStorageTarget, value: target);

  Future<String?> readStorageTarget() => _storage.read(key: _kStorageTarget);

  Future<void> saveAppPin(String pin) async {
    final rng = Random.secure();
    final salt = base64Encode(List<int>.generate(16, (_) => rng.nextInt(256)));
    final digest = sha256.convert(utf8.encode('$salt:$pin')).toString();
    await _storage.write(key: _kPinSalt, value: salt);
    await _storage.write(key: _kPinHash, value: digest);
  }

  Future<bool> verifyAppPin(String pin) async {
    final salt = await _storage.read(key: _kPinSalt);
    final stored = await _storage.read(key: _kPinHash);
    if (salt == null || stored == null) return pin == '1234';
    final digest = sha256.convert(utf8.encode('$salt:$pin')).toString();
    return digest == stored;
  }

  Future<void> saveAppLockEnabled(bool enabled) =>
      _storage.write(key: _kAppLockEnabled, value: enabled ? '1' : '0');

  Future<bool> readAppLockEnabled() async =>
      (await _storage.read(key: _kAppLockEnabled)) == '1';

  Future<void> saveBiometricEnabled(bool enabled) =>
      _storage.write(key: _kBiometricEnabled, value: enabled ? '1' : '0');

  Future<bool> readBiometricEnabled() async {
    final v = await _storage.read(key: _kBiometricEnabled);
    return v == null || v == '1';
  }

  Future<void> saveAesPassphrase(String passphrase) =>
      _storage.write(key: _kAesPassphrase, value: passphrase);

  Future<String?> readAesPassphrase() => _storage.read(key: _kAesPassphrase);

  Future<void> wipeAll() => _storage.deleteAll();
}
