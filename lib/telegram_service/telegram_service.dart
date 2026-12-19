import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/errors/app_errors.dart';
import '../core/models/drive_models.dart';
import 'flood_wait_guard.dart';
import 'secure_credential_store.dart';
import 'tdlib_ffi_client.dart';

enum TelegramAuthState {
  uninitialized,
  waitingParameters,
  waitingPhone,
  waitingCode,
  waitingPassword,
  ready,
  loggingOut,
  closed,
}

enum VaultStorageTarget { tankDriveGroup, savedMessages }

class TelegramAccountInfo {
  final int userId;
  final String displayName;
  final String phoneNumber;
  final bool isPremium;

  const TelegramAccountInfo({
    required this.userId,
    required this.displayName,
    required this.phoneNumber,
    required this.isPremium,
  });

  /// Safe chunk ceiling below Telegram's hard 2GB / 4GB limit.
  int get maxSingleFileBytes =>
      isPremium ? 3950 * 1024 * 1024 : 1950 * 1024 * 1024;
}

class TelegramFileProgressEvent {
  final int tdFileId;
  final int expectedSize;
  final int uploadedSize;
  final int downloadedSize;
  final bool isUploadComplete;
  final bool isDownloadComplete;
  final String localPath;

  const TelegramFileProgressEvent({
    required this.tdFileId,
    required this.expectedSize,
    required this.uploadedSize,
    required this.downloadedSize,
    required this.isUploadComplete,
    required this.isDownloadComplete,
    required this.localPath,
  });
}

class TelegramTopicInfo {
  final int topicId;
  final String title;
  final int iconColor;

  const TelegramTopicInfo({
    required this.topicId,
    required this.title,
    required this.iconColor,
  });
}

/// Core Telegram MTProto / TDLib client layer.
/// Every user operates exclusively on their own Telegram account and own API credentials.
abstract class TelegramService {
  Stream<TelegramAuthState> get authStateStream;
  Stream<TelegramFileProgressEvent> get fileProgressStream;
  Stream<int> get floodWaitSecondsStream;
  TelegramAuthState get currentAuthState;

  Future<void> initialize({required ApiCredentials credentials});
  Future<TelegramAuthState> refreshAuthState();
  Future<void> resetAuthSession();
  Future<void> sendPhoneNumber(String phoneNumber);
  Future<void> verifyCode(String code);
  Future<void> verifyPassword(String password);
  Future<TelegramAccountInfo> getCurrentUser();

  /// Finds or creates the private owner-only "Tank Drive" category channels,
  /// or returns the user's Saved Messages chat ID if selected in settings.
  Future<int> ensureVaultChat({required VaultStorageTarget target});

  /// Finds or creates a dedicated private Telegram channel for EVERY file category
  /// (`Tank Drive - الصور`, `Tank Drive - الفيديو`, `Tank Drive - الصوت`,
  ///  `Tank Drive - المستندات`, `Tank Drive - أخرى`), or maps all to Saved Messages.
  Future<Map<FileCategory, int>> ensureCategoryChannels({required VaultStorageTarget target});

  Future<List<TelegramTopicInfo>> listForumTopics(int chatId);
  Future<TelegramTopicInfo> createTopicFolder(int chatId, String title, {int iconColor = 0x6FB9F0});
  Future<void> renameTopicFolder(int chatId, int topicId, String newTitle);
  Future<void> deleteTopicFolder(int chatId, int topicId);

  /// Sends any file strictly as an uncompressed Document with a clean caption.
  /// When [waitForSendComplete] is true, waits for TDLib's `updateMessageSendSucceeded`
  /// (or throws on `updateMessageSendFailed`) so large videos finish uploading before returning.
  Future<Map<String, dynamic>> sendDocument({
    required int chatId,
    required int topicId,
    required String localPath,
    required String captionJson,
    bool waitForSendComplete = true,
    void Function(int tdFileId)? onTdFileIdAssigned,
  });

  Future<void> cancelUpload(int tdFileId);

  /// Downloads a full file or byte range (supports direct streaming preview).
  Future<String> downloadFile({
    required int tdFileId,
    int priority = 16,
    int offset = 0,
    int limit = 0,
    bool synchronous = true,
  });

  Future<void> cancelDownload(int tdFileId);
  Future<List<Map<String, dynamic>>> getChatHistory(int chatId, {int fromMessageId = 0, int limit = 100});
  Future<Map<String, dynamic>?> getPinnedMessage(int chatId);
  Future<void> pinMessage(int chatId, int messageId);
  Future<void> deleteMessages(int chatId, List<int> messageIds);
  Future<void> logoutAndWipeSession();
}

class TdlibTelegramService implements TelegramService {
  static const String defaultVaultGroupName = 'Tank Drive';

  final TdlibFfiClient _client;
  final SecureCredentialStore _credentials;
  final FloodWaitGuard _floodGuard;

  final _authController = StreamController<TelegramAuthState>.broadcast();
  final _fileProgressController = StreamController<TelegramFileProgressEvent>.broadcast();
  final _pendingSends = <int, Completer<Map<String, dynamic>>>{};

  StreamSubscription<Map<String, dynamic>>? _updateSub;
  TelegramAuthState _authState = TelegramAuthState.uninitialized;
  ApiCredentials? _activeCreds;
  String? _twoFaHint;
  bool _applyingParams = false;
  bool _paramsApplied = false;
  String _lastRawAuthState = 'unknown';
  Future<Map<FileCategory, int>>? _ensuringChannelsFuture;
  VaultStorageTarget? _ensuringChannelsTarget;
  final Map<FileCategory, int> _cachedCategoryChats = {};
  final Set<int> _knownChannelChatIds = {};

  TdlibTelegramService({
    TdlibFfiClient? client,
    required SecureCredentialStore credentials,
    FloodWaitGuard? floodGuard,
  })  : _client = client ?? TdlibFfiClient(),
        _credentials = credentials,
        _floodGuard = floodGuard ?? FloodWaitGuard();

  @override
  Stream<TelegramAuthState> get authStateStream => _authController.stream;

  @override
  Stream<TelegramFileProgressEvent> get fileProgressStream =>
      _fileProgressController.stream;

  @override
  Stream<int> get floodWaitSecondsStream => _floodGuard.remainingSecondsStream;

  @override
  TelegramAuthState get currentAuthState => _authState;

  String? get twoFaHint => _twoFaHint;
  String get lastRawAuthState => _lastRawAuthState;

  @override
  Future<void> initialize({required ApiCredentials credentials}) async {
    final formatError = ApiCredentials.validate(
      apiIdRaw: credentials.apiId.toString(),
      apiHashRaw: credentials.apiHash,
    );
    if (formatError != null) {
      throw TankException(
        TankErrorCode.invalidApiCredentials,
        technicalDetail: formatError,
      );
    }

    _activeCreds = credentials;
    await _credentials.saveApiCredentials(credentials);

    if (_authState == TelegramAuthState.closed) {
      await _client.dispose();
      _paramsApplied = false;
      _applyingParams = false;
      _authState = TelegramAuthState.uninitialized;
    }

    await _client.start();

    _updateSub?.cancel();
    _updateSub = _client.updates.listen(_handleUpdate);

    // Query TDLib's actual current authorization state first to avoid duplicate/racy setTdlibParameters calls.
    final current = await refreshAuthState();

    if (current == TelegramAuthState.waitingParameters ||
        current == TelegramAuthState.uninitialized) {
      await _applyTdlibParametersOnce(credentials);
      await _waitForStableAuthState();
    }
  }

  @override
  Future<TelegramAuthState> refreshAuthState() async {
    if (!_client.isInitialized) return _authState;
    try {
      final res = await _client.send({'@type': 'getAuthorizationState'});
      _applyAuthorizationStateObject(res);
    } catch (_) {
      // Keep last known state if query fails momentarily
    }
    return _authState;
  }

  @override
  Future<void> resetAuthSession() async {
    try {
      if (_client.isInitialized) {
        await _client.send({'@type': 'logOut'});
      }
    } catch (_) {
      // Continue with clean local restart
    }

    await _updateSub?.cancel();
    _updateSub = null;
    for (final c in _pendingSends.values) {
      if (!c.isCompleted) {
        c.completeError(const TankException(TankErrorCode.sessionExpired));
      }
    }
    _pendingSends.clear();
    _cachedCategoryChats.clear();
    _knownChannelChatIds.clear();
    await _credentials.saveSessionReady(false);
    await _client.dispose();
    _paramsApplied = false;
    _applyingParams = false;
    _authState = TelegramAuthState.uninitialized;

    final appDir = await getApplicationDocumentsDirectory();
    final tdDir = Directory(p.join(appDir.path, 'tank_drive_tdlib'));
    if (await tdDir.exists()) {
      await tdDir.delete(recursive: true);
    }

    final creds = _activeCreds ?? await _credentials.readApiCredentials();
    if (creds != null) {
      await initialize(credentials: creds);
    }
  }

  Future<void> _applyTdlibParametersOnce(ApiCredentials creds) async {
    if (_paramsApplied || _applyingParams) return;
    _applyingParams = true;
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final dbDir = p.join(appDir.path, 'tank_drive_tdlib', 'db');
      final filesDir = p.join(appDir.path, 'tank_drive_tdlib', 'files');
      await Directory(dbDir).create(recursive: true);
      await Directory(filesDir).create(recursive: true);

      final dbKey = await _credentials.getOrCreateTdlibDbKey();

      await _floodGuard.run(() => _client.send({
            '@type': 'setTdlibParameters',
            'use_test_dc': false,
            'database_directory': dbDir,
            'files_directory': filesDir,
            'database_encryption_key': dbKey,
            'use_file_database': true,
            'use_chat_info_database': true,
            'use_message_database': true,
            'use_secret_chats': false,
            'api_id': creds.apiId,
            'api_hash': creds.apiHash,
            'system_language_code': 'ar',
            'device_model': 'Android',
            'system_version': 'Android',
            'application_version': '1.0',
          }));
      _paramsApplied = true;
    } on TankException catch (e) {
      // If TDLib already transitioned past WaitTdlibParameters, treat as applied.
      if (e.code == TankErrorCode.unexpectedAuthState) {
        _paramsApplied = true;
        await refreshAuthState();
        return;
      }
      rethrow;
    } finally {
      _applyingParams = false;
    }
  }

  Future<TelegramAuthState> _waitForStableAuthState({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    bool isStable(TelegramAuthState st) =>
        st == TelegramAuthState.waitingPhone ||
        st == TelegramAuthState.waitingCode ||
        st == TelegramAuthState.waitingPassword ||
        st == TelegramAuthState.ready;

    if (isStable(_authState)) return _authState;

    try {
      return await authStateStream.firstWhere(isStable).timeout(timeout);
    } on TimeoutException {
      return refreshAuthState();
    }
  }

  void _applyAuthorizationStateObject(Map<String, dynamic>? stateObj) {
    final stateType = stateObj?['@type'] as String?;
    if (stateType == null || stateType.isEmpty) return;
    _lastRawAuthState = stateType;

    switch (stateType) {
      case 'authorizationStateWaitTdlibParameters':
        _emitAuth(TelegramAuthState.waitingParameters);
        break;
      case 'authorizationStateWaitPhoneNumber':
        _paramsApplied = true;
        _emitAuth(TelegramAuthState.waitingPhone);
        break;
      case 'authorizationStateWaitCode':
        _paramsApplied = true;
        _emitAuth(TelegramAuthState.waitingCode);
        break;
      case 'authorizationStateWaitPassword':
        _paramsApplied = true;
        _twoFaHint = stateObj?['password_hint'] as String?;
        _emitAuth(TelegramAuthState.waitingPassword);
        break;
      case 'authorizationStateReady':
        _paramsApplied = true;
        unawaited(_credentials.saveSessionReady(true));
        _emitAuth(TelegramAuthState.ready);
        break;
      case 'authorizationStateLoggingOut':
        unawaited(_credentials.saveSessionReady(false));
        _emitAuth(TelegramAuthState.loggingOut);
        break;
      case 'authorizationStateClosed':
        _paramsApplied = false;
        _emitAuth(TelegramAuthState.closed);
        break;
    }
  }

  void _handleUpdate(Map<String, dynamic> update) {
    final type = update['@type'] as String?;

    if (type == 'updateAuthorizationState') {
      final stateObj = update['authorization_state'] as Map<String, dynamic>?;
      _applyAuthorizationStateObject(stateObj);
    } else if (type == 'updateFile') {
      final file = update['file'] as Map<String, dynamic>?;
      if (file == null) return;
      final local = file['local'] as Map<String, dynamic>? ?? const {};
      final remote = file['remote'] as Map<String, dynamic>? ?? const {};

      _fileProgressController.add(
        TelegramFileProgressEvent(
          tdFileId: (file['id'] as num?)?.toInt() ?? 0,
          expectedSize: (file['expected_size'] as num?)?.toInt() ?? 0,
          uploadedSize: (remote['uploaded_size'] as num?)?.toInt() ?? 0,
          downloadedSize: (local['downloaded_size'] as num?)?.toInt() ?? 0,
          isUploadComplete: (remote['is_uploading_completed'] as bool?) ?? false,
          isDownloadComplete: (local['is_downloading_completed'] as bool?) ?? false,
          localPath: (local['path'] as String?) ?? '',
        ),
      );
    } else if (type == 'updateMessageSendSucceeded') {
      final oldId = (update['old_message_id'] as num?)?.toInt();
      final msg = update['message'] as Map<String, dynamic>?;
      if (oldId != null && msg != null) {
        final completer = _pendingSends.remove(oldId);
        if (completer != null && !completer.isCompleted) {
          completer.complete(msg);
        }
      }
    } else if (type == 'updateMessageSendFailed') {
      final oldId = (update['old_message_id'] as num?)?.toInt();
      final err = update['error'] as Map<String, dynamic>?;
      if (oldId != null) {
        final completer = _pendingSends.remove(oldId);
        if (completer != null && !completer.isCompleted) {
          final code = (err?['code'] as num?)?.toInt() ?? 500;
          final msg = (err?['message'] as String?) ?? 'Message send failed';
          completer.completeError(TankException.fromTdError(code, msg));
        }
      }
    }
  }

  void _emitAuth(TelegramAuthState next) {
    _authState = next;
    _authController.add(next);
  }

  @override
  Future<void> sendPhoneNumber(String phoneNumber) async {
    // Ensure TDLib is initialized and actually in authorizationStateWaitPhoneNumber before sending.
    var st = await refreshAuthState();

    if (st == TelegramAuthState.closed || st == TelegramAuthState.uninitialized) {
      final creds = _activeCreds ?? await _credentials.readApiCredentials();
      if (creds == null) {
        throw const TankException(TankErrorCode.invalidApiCredentials);
      }
      await initialize(credentials: creds);
      st = await refreshAuthState();
    }

    if (st == TelegramAuthState.waitingParameters) {
      final creds = _activeCreds ?? await _credentials.readApiCredentials();
      if (creds != null) {
        await _applyTdlibParametersOnce(creds);
        st = await _waitForStableAuthState();
      }
    }

    // If TDLib is already past WaitPhoneNumber, let the authStateStream listener sync the UI cleanly.
    if (st == TelegramAuthState.waitingCode ||
        st == TelegramAuthState.waitingPassword ||
        st == TelegramAuthState.ready) {
      return;
    }

    if (st != TelegramAuthState.waitingPhone) {
      throw TankException(
        TankErrorCode.unexpectedAuthState,
        technicalDetail: _lastRawAuthState,
      );
    }

    await _floodGuard.run(() => _client.send({
          '@type': 'setAuthenticationPhoneNumber',
          'phone_number': phoneNumber.trim(),
          'settings': {
            '@type': 'phoneNumberAuthenticationSettings',
            'allow_flash_call': false,
            'allow_missed_call': false,
            'is_current_phone_number': false,
            'allow_sms_retriever_api': false,
          },
        }));
  }

  @override
  Future<void> verifyCode(String code) async {
    await _floodGuard.run(() => _client.send({
          '@type': 'checkAuthenticationCode',
          'code': code.trim(),
        }));
  }

  @override
  Future<void> verifyPassword(String password) async {
    await _floodGuard.run(() => _client.send({
          '@type': 'checkAuthenticationPassword',
          'password': password,
        }));
  }

  @override
  Future<TelegramAccountInfo> getCurrentUser() async {
    final me = await _floodGuard.run(() => _client.send({'@type': 'getMe'}));
    final first = (me['first_name'] as String?) ?? '';
    final last = (me['last_name'] as String?) ?? '';
    return TelegramAccountInfo(
      userId: (me['id'] as num).toInt(),
      displayName: '$first $last'.trim(),
      phoneNumber: '+${me['phone_number'] ?? ''}',
      isPremium: (me['is_premium'] as bool?) ?? false,
    );
  }

  @override
  Future<int> ensureVaultChat({required VaultStorageTarget target}) async {
    final map = await ensureCategoryChannels(target: target);
    return map[FileCategory.docs] ?? map.values.first;
  }

  /// Determines if a TDLib error explicitly means the chat is gone/inaccessible
  /// (as opposed to a transient network timeout or offline state).
  bool _isPermanentChatGoneError(Object e) {
    final raw = e is TankException ? e.technicalDetail.toUpperCase() : e.toString().toUpperCase();
    return raw.contains('CHAT_ID_INVALID') ||
        raw.contains('CHAT_NOT_FOUND') ||
        raw.contains('CHANNEL_PRIVATE') ||
        raw.contains('CHANNEL_INVALID') ||
        raw.contains('USER_NOT_PARTICIPANT') ||
        raw.contains('PEER_ID_INVALID');
  }

  @override
  Future<Map<FileCategory, int>> ensureCategoryChannels({
    required VaultStorageTarget target,
  }) async {
    // Coalesce concurrent callers so we NEVER create duplicate channels.
    final inFlight = _ensuringChannelsFuture;
    if (inFlight != null && _ensuringChannelsTarget == target) {
      return inFlight;
    }

    final future = _ensureCategoryChannelsImpl(target);
    _ensuringChannelsTarget = target;
    _ensuringChannelsFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_ensuringChannelsFuture, future)) {
        _ensuringChannelsFuture = null;
        _ensuringChannelsTarget = null;
      }
    }
  }

  Future<Map<FileCategory, int>> _ensureCategoryChannelsImpl(
    VaultStorageTarget target,
  ) async {
    if (target == VaultStorageTarget.savedMessages) {
      final me = await getCurrentUser();
      final chat = await _floodGuard.run(() => _client.send({
            '@type': 'createPrivateChat',
            'user_id': me.userId,
            'force': false,
          }));
      final chatId = (chat['id'] as num).toInt();
      await _credentials.saveStorageTarget('saved_messages');
      return {for (final c in FileCategory.values) c: chatId};
    }

    await _credentials.saveStorageTarget('tank_drive_group');

    // 1. Load cached per-category channel IDs (memory -> encrypted storage)
    final resolved = <FileCategory, int>{};
    final stored = await _credentials.readAllCategoryChatIds();
    for (final cat in FileCategory.values) {
      final cid = _cachedCategoryChats[cat] ?? stored[cat];
      if (cid != null && cid != 0) {
        resolved[cat] = cid;
        _knownChannelChatIds.add(cid);
      }
    }

    // 2. Verify each cached channel ID — KEEP it on transient/network errors!
    final missing = <FileCategory>[];
    bool hadNetworkFailure = false;

    for (final cat in FileCategory.values) {
      final cid = resolved[cat];
      if (cid == null || cid == 0) {
        missing.add(cat);
        continue;
      }
      try {
        final chat = await _floodGuard.run(() => _client.send({
              '@type': 'getChat',
              'chat_id': cid,
            }));
        final type = chat['type'] as Map<String, dynamic>?;
        final sgId = (type?['supergroup_id'] as num?)?.toInt();
        if (type?['@type'] == 'chatTypeSupergroup' && sgId != null) {
          final sg = await _floodGuard.run(() => _client.send({
                '@type': 'getSupergroup',
                'supergroup_id': sgId,
              }));
          final statusType = (sg['status'] as Map<String, dynamic>?)?['@type'];
          if (statusType == 'chatMemberStatusLeft' ||
              statusType == 'chatMemberStatusBanned') {
            resolved.remove(cat);
            missing.add(cat);
          } else {
            _knownChannelChatIds.add(cid);
            // Keep title/description accurate silently if renamed previously
            _cachedCategoryChats[cat] = cid;
          }
        } else {
          // Unexpected non-supergroup chat ID
          resolved.remove(cat);
          missing.add(cat);
        }
      } catch (e) {
        if (_isPermanentChatGoneError(e)) {
          resolved.remove(cat);
          missing.add(cat);
        } else {
          // Network/timeout: NEVER mark missing or duplicate — trust cached ID!
          hadNetworkFailure = true;
          _cachedCategoryChats[cat] = cid;
        }
      }
    }

    // Fast path: all 5 channels already exist and are valid!
    if (missing.isEmpty || hadNetworkFailure) {
      if (resolved.isNotEmpty) {
        await _credentials.saveVaultChatId(
          resolved[FileCategory.docs] ?? resolved.values.first,
        );
      }
      return Map<FileCategory, int>.unmodifiable(resolved);
    }

    // 3. ONE single scan of existing Telegram chats to adopt any already-created category channels.
    try {
      await _floodGuard.run(() => _client.send({
            '@type': 'loadChats',
            'chat_list': {'@type': 'chatListMain'},
            'limit': 50,
          }));
    } catch (_) {
      // Returns 404 when all chats are already loaded
    }

    final existingByTitle = <String, int>{};
    try {
      final chatsRes = await _floodGuard.run(() => _client.send({
            '@type': 'getChats',
            'chat_list': {'@type': 'chatListMain'},
            'limit': 200,
          }));
      final chatIds = ((chatsRes['chat_ids'] as List?) ?? const []).cast<num>();
      final wantedTitles = missing.map((c) => c.channelTitle).toSet();

      for (final rawId in chatIds) {
        final cid = rawId.toInt();
        try {
          final chat = await _floodGuard.run(() => _client.send({
                '@type': 'getChat',
                'chat_id': cid,
              }));
          final type = chat['type'] as Map<String, dynamic>?;
          if (type?['@type'] != 'chatTypeSupergroup') continue;
          final title = ((chat['title'] as String?) ?? '').trim();
          if (!wantedTitles.contains(title)) continue;

          final sgId = (type?['supergroup_id'] as num?)?.toInt();
          if (sgId == null) continue;
          final sg = await _floodGuard.run(() => _client.send({
                '@type': 'getSupergroup',
                'supergroup_id': sgId,
              }));
          final statusType = (sg['status'] as Map<String, dynamic>?)?['@type'];
          if (statusType == 'chatMemberStatusCreator') {
            existingByTitle[title] = cid;
          }
        } catch (_) {
          // Skip individual chat lookup failures cleanly
        }
      }
    } catch (_) {
      // If we can't even read chat list, don't risk creating duplicates!
      return Map<FileCategory, int>.unmodifiable(resolved);
    }

    // Adopt matched channels immediately
    final stillMissing = <FileCategory>[];
    for (final cat in missing) {
      final foundId = existingByTitle[cat.channelTitle];
      if (foundId != null && foundId != 0) {
        resolved[cat] = foundId;
        _cachedCategoryChats[cat] = foundId;
        _knownChannelChatIds.add(foundId);
        await _credentials.saveCategoryChatId(cat, foundId);
      } else {
        stillMissing.add(cat);
      }
    }

    // 4. Create ONLY the genuinely missing private broadcast channels (one per category)
    for (final cat in stillMissing) {
      final created = await _floodGuard.run(() => _client.send({
            '@type': 'createNewSupergroupChat',
            'title': cat.channelTitle,
            'is_forum': false,
            'is_channel': true,
            'description': cat.channelDescription,
          }));
      final newChatId = (created['id'] as num).toInt();
      resolved[cat] = newChatId;
      _cachedCategoryChats[cat] = newChatId;
      _knownChannelChatIds.add(newChatId);
      // Persist immediately after each channel so even an abrupt kill never duplicates it.
      await _credentials.saveCategoryChatId(cat, newChatId);
      await Future.delayed(const Duration(milliseconds: 200));
    }

    if (resolved.isNotEmpty) {
      await _credentials.saveVaultChatId(
        resolved[FileCategory.docs] ?? resolved.values.first,
      );
    }
    return Map<FileCategory, int>.unmodifiable(resolved);
  }

  @override
  Future<List<TelegramTopicInfo>> listForumTopics(int chatId) async {
    try {
      final res = await _floodGuard.run(() => _client.send({
            '@type': 'getForumTopics',
            'chat_id': chatId,
            'query': '',
            'icon_custom_emoji_id': '0',
            'exclude_open': false,
            'exclude_closed': false,
            'offset_date': 0,
            'offset_message_id': 0,
            'offset_forum_topic_id': 0,
            'limit': 100,
          }));
      final rawTopics = (res['topics'] as List?) ?? const [];
      if (rawTopics.isEmpty) {
        return const [
          TelegramTopicInfo(topicId: 1, title: 'General', iconColor: 0xFFC125),
        ];
      }
      return rawTopics.map((item) {
        final info = (item as Map<String, dynamic>)['info'] as Map<String, dynamic>;
        final icon = info['icon'] as Map<String, dynamic>?;
        final tid = ((info['forum_topic_id'] ?? info['message_thread_id']) as num?)?.toInt() ?? 1;
        return TelegramTopicInfo(
          topicId: tid,
          title: (info['name'] as String?) ?? 'General',
          iconColor: (icon?['color'] as num?)?.toInt() ?? 0x2BB8FF,
        );
      }).toList();
    } catch (_) {
      // Saved Messages or non-forum fallback: expose single General root folder.
      return const [
        TelegramTopicInfo(topicId: 1, title: 'General', iconColor: 0xFFC125),
      ];
    }
  }

  @override
  Future<TelegramTopicInfo> createTopicFolder(
    int chatId,
    String title, {
    int iconColor = 0x2BB8FF,
  }) async {
    final res = await _floodGuard.run(() => _client.send({
          '@type': 'createForumTopic',
          'chat_id': chatId,
          'name': title.trim(),
          'is_name_implicit': false,
          'icon': {
            '@type': 'forumTopicIcon',
            'color': iconColor,
            'custom_emoji_id': '0',
          },
        }));
    final tid = ((res['forum_topic_id'] ?? res['message_thread_id']) as num?)?.toInt() ?? 1;
    return TelegramTopicInfo(
      topicId: tid,
      title: (res['name'] as String?) ?? title,
      iconColor: iconColor,
    );
  }

  @override
  Future<void> renameTopicFolder(int chatId, int topicId, String newTitle) async {
    await _floodGuard.run(() => _client.send({
          '@type': 'editForumTopic',
          'chat_id': chatId,
          'forum_topic_id': topicId,
          'name': newTitle.trim(),
          'edit_icon_custom_emoji': false,
          'icon_custom_emoji_id': '0',
        }));
  }

  @override
  Future<void> deleteTopicFolder(int chatId, int topicId) async {
    await _floodGuard.run(() => _client.send({
          '@type': 'deleteForumTopic',
          'chat_id': chatId,
          'forum_topic_id': topicId,
        }));
  }

  @override
  Future<Map<String, dynamic>> sendDocument({
    required int chatId,
    required int topicId,
    required String localPath,
    required String captionJson,
    bool waitForSendComplete = true,
    void Function(int tdFileId)? onTdFileIdAssigned,
  }) async {
    final content = {
      '@type': 'inputMessageDocument',
      'document': {
        '@type': 'inputDocument',
        'document': {
          '@type': 'inputFileLocal',
          'path': localPath,
        },
        'disable_content_type_detection': false,
      },
      'caption': {
        '@type': 'formattedText',
        'text': captionJson,
        'entities': [],
      },
    };

    // Never pass forum topic_id when sending to a broadcast category channel or General root.
    final useTopicId = topicId > 1 && !_knownChannelChatIds.contains(chatId);
    Map<String, dynamic> pendingMsg;
    try {
      pendingMsg = await _floodGuard.run(() => _client.send({
            '@type': 'sendMessage',
            'chat_id': chatId,
            if (useTopicId)
              'topic_id': {
                '@type': 'messageTopicForum',
                'forum_topic_id': topicId,
              },
            'input_message_content': content,
          }));
    } on TankException {
      if (!useTopicId) rethrow;
      // Fallback without forum topic_id (e.g., Saved Messages or broadcast channel)
      pendingMsg = await _floodGuard.run(() => _client.send({
            '@type': 'sendMessage',
            'chat_id': chatId,
            'input_message_content': content,
          }));
    }

    // Extract initial local TDLib file_id so UploadManager can stream real byte progress.
    final initialTdFileId = _extractTdFileId(pendingMsg);
    if (initialTdFileId != 0 && onTdFileIdAssigned != null) {
      onTdFileIdAssigned(initialTdFileId);
    }

    if (!waitForSendComplete) return pendingMsg;

    final sendingState = pendingMsg['sending_state'] as Map<String, dynamic>?;
    final stateType = sendingState?['@type'] as String?;
    final tempMsgId = (pendingMsg['id'] as num?)?.toInt();

    // Already confirmed immediately by server (e.g. cached/instant file)
    if (tempMsgId == null || stateType == null) {
      return pendingMsg;
    }

    if (stateType == 'messageSendingStateFailed') {
      final errCode = (sendingState?['error_code'] as num?)?.toInt() ?? 500;
      final errMsg = (sendingState?['error_message'] as String?) ?? 'Send failed';
      throw TankException.fromTdError(errCode, errMsg);
    }

    // Wait for TDLib's background upload to actually finish (`updateMessageSendSucceeded` / `Failed`).
    final completer = Completer<Map<String, dynamic>>();
    _pendingSends[tempMsgId] = completer;

    try {
      return await completer.future.timeout(
        const Duration(minutes: 60),
        onTimeout: () {
          _pendingSends.remove(tempMsgId);
          throw const TankException(
            TankErrorCode.networkOffline,
            technicalDetail: 'Upload timed out waiting for Telegram confirmation',
          );
        },
      );
    } finally {
      _pendingSends.remove(tempMsgId);
    }
  }

  int _extractTdFileId(Map<String, dynamic> msg) {
    final content = msg['content'] as Map<String, dynamic>?;
    if (content == null) return 0;
    final type = content['@type'] as String?;
    if (type == 'messageDocument') {
      final doc = content['document'] as Map<String, dynamic>?;
      return ((doc?['document'] as Map<String, dynamic>?)?['id'] as num?)?.toInt() ?? 0;
    }
    if (type == 'messageVideo') {
      final video = content['video'] as Map<String, dynamic>?;
      return ((video?['video'] as Map<String, dynamic>?)?['id'] as num?)?.toInt() ?? 0;
    }
    if (type == 'messageAudio') {
      final audio = content['audio'] as Map<String, dynamic>?;
      return ((audio?['audio'] as Map<String, dynamic>?)?['id'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  @override
  Future<void> cancelUpload(int tdFileId) async {
    if (tdFileId == 0) return;
    try {
      await _floodGuard.run(() => _client.send({
            '@type': 'cancelUploadFile',
            'file_id': tdFileId,
            'only_if_pending': false,
          }));
    } catch (_) {
      // Ignore if upload already ended
    }
  }

  @override
  Future<String> downloadFile({
    required int tdFileId,
    int priority = 16,
    int offset = 0,
    int limit = 0,
    bool synchronous = true,
  }) async {
    final res = await _floodGuard.run(() => _client.send(
          {
            '@type': 'downloadFile',
            'file_id': tdFileId,
            'priority': priority,
            'offset': offset,
            'limit': limit,
            'synchronous': synchronous,
          },
          timeout: const Duration(minutes: 10),
        ));
    final local = res['local'] as Map<String, dynamic>? ?? const {};
    return (local['path'] as String?) ?? '';
  }

  @override
  Future<void> cancelDownload(int tdFileId) async {
    await _floodGuard.run(() => _client.send({
          '@type': 'cancelDownloadFile',
          'file_id': tdFileId,
          'only_if_pending': false,
        }));
  }

  @override
  Future<List<Map<String, dynamic>>> getChatHistory(
    int chatId, {
    int fromMessageId = 0,
    int limit = 100,
  }) async {
    final res = await _floodGuard.run(() => _client.send({
          '@type': 'getChatHistory',
          'chat_id': chatId,
          'from_message_id': fromMessageId,
          'offset': 0,
          'limit': limit,
          'only_local': false,
        }));
    return ((res['messages'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  @override
  Future<Map<String, dynamic>?> getPinnedMessage(int chatId) async {
    try {
      final res = await _floodGuard.run(() => _client.send({
            '@type': 'searchChatMessages',
            'chat_id': chatId,
            'query': '',
            'from_message_id': 0,
            'offset': 0,
            'limit': 5,
            'filter': {'@type': 'searchMessagesFilterPinned'},
          }));
      final messages = (res['messages'] as List?) ?? const [];
      if (messages.isEmpty) return null;
      return messages.first as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> pinMessage(int chatId, int messageId) async {
    await _floodGuard.run(() => _client.send({
          '@type': 'pinChatMessage',
          'chat_id': chatId,
          'message_id': messageId,
          'disable_notification': true,
          'only_for_self': false,
        }));
  }

  @override
  Future<void> deleteMessages(int chatId, List<int> messageIds) async {
    if (messageIds.isEmpty) return;
    await _floodGuard.run(() => _client.send({
          '@type': 'deleteMessages',
          'chat_id': chatId,
          'message_ids': messageIds,
          'revoke': true,
        }));
  }

  @override
  Future<void> logoutAndWipeSession() async {
    for (final c in _pendingSends.values) {
      if (!c.isCompleted) {
        c.completeError(const TankException(TankErrorCode.sessionExpired));
      }
    }
    _pendingSends.clear();
    _cachedCategoryChats.clear();
    _knownChannelChatIds.clear();
    try {
      if (_client.isInitialized) {
        await _client.send({'@type': 'logOut'});
      }
    } catch (_) {
      // Proceed with local wipe even if offline
    }
    await _updateSub?.cancel();
    _updateSub = null;
    await _client.dispose();
    await _credentials.wipeAll();
    _paramsApplied = false;
    _applyingParams = false;
    _lastRawAuthState = 'unknown';

    final appDir = await getApplicationDocumentsDirectory();
    final tdDir = Directory(p.join(appDir.path, 'tank_drive_tdlib'));
    if (await tdDir.exists()) {
      await tdDir.delete(recursive: true);
    }
    _emitAuth(TelegramAuthState.closed);
  }
}
