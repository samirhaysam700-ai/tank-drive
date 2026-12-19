import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/errors/app_errors.dart';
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

  /// Finds or creates the private owner-only "Tank Drive" supergroup with Topics enabled,
  /// or returns the user's Saved Messages chat ID if selected in settings.
  Future<int> ensureVaultChat({required VaultStorageTarget target});

  Future<List<TelegramTopicInfo>> listForumTopics(int chatId);
  Future<TelegramTopicInfo> createTopicFolder(int chatId, String title, {int iconColor = 0x6FB9F0});
  Future<void> renameTopicFolder(int chatId, int topicId, String newTitle);
  Future<void> deleteTopicFolder(int chatId, int topicId);

  /// Sends any file strictly as an uncompressed Document with compact JSON metadata caption.
  Future<Map<String, dynamic>> sendDocument({
    required int chatId,
    required int topicId,
    required String localPath,
    required String captionJson,
  });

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

  StreamSubscription<Map<String, dynamic>>? _updateSub;
  TelegramAuthState _authState = TelegramAuthState.uninitialized;
  ApiCredentials? _activeCreds;
  String? _twoFaHint;
  bool _applyingParams = false;
  bool _paramsApplied = false;
  String _lastRawAuthState = 'unknown';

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
        _emitAuth(TelegramAuthState.ready);
        break;
      case 'authorizationStateLoggingOut':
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
    if (target == VaultStorageTarget.savedMessages) {
      final me = await getCurrentUser();
      final chat = await _floodGuard.run(() => _client.send({
            '@type': 'createPrivateChat',
            'user_id': me.userId,
            'force': false,
          }));
      final chatId = (chat['id'] as num).toInt();
      await _credentials.saveStorageTarget('saved_messages');
      return chatId;
    }

    // 1. Check cached vault chat ID and verify it still exists & is not a channel
    final cachedId = await _credentials.readVaultChatId();
    if (cachedId != null) {
      try {
        final chat = await _floodGuard.run(() => _client.send({
              '@type': 'getChat',
              'chat_id': cachedId,
            }));
        final type = chat['type'] as Map<String, dynamic>?;
        final sgId = (type?['supergroup_id'] as num?)?.toInt();
        if ((chat['title'] as String?) == defaultVaultGroupName &&
            type?['@type'] == 'chatTypeSupergroup' &&
            sgId != null) {
          final sg = await _floodGuard.run(() => _client.send({
                '@type': 'getSupergroup',
                'supergroup_id': sgId,
              }));
          if ((sg['is_channel'] as bool?) != true &&
              (sg['is_broadcast_group'] as bool?) != true) {
            await _ensureForumEnabled(chat);
            return cachedId;
          }
        }
      } catch (_) {
        // Fallback to scanning chats
      }
    }

    // 2. Scan existing chats for a private non-channel supergroup named "Tank Drive"
    try {
      await _floodGuard.run(() => _client.send({
            '@type': 'loadChats',
            'chat_list': {'@type': 'chatListMain'},
            'limit': 100,
          }));
    } catch (_) {
      // loadChats returns 404 when all chats are already loaded
    }

    final chatsRes = await _floodGuard.run(() => _client.send({
          '@type': 'getChats',
          'chat_list': {'@type': 'chatListMain'},
          'limit': 200,
        }));
    final chatIds = ((chatsRes['chat_ids'] as List?) ?? const []).cast<num>();

    for (final rawId in chatIds) {
      final cid = rawId.toInt();
      final chat = await _floodGuard.run(() => _client.send({
            '@type': 'getChat',
            'chat_id': cid,
          }));
      final type = chat['type'] as Map<String, dynamic>?;
      if (type?['@type'] == 'chatTypeSupergroup' &&
          (chat['title'] as String?) == defaultVaultGroupName) {
        final sgId = (type?['supergroup_id'] as num?)?.toInt();
        if (sgId != null) {
          final sg = await _floodGuard.run(() => _client.send({
                '@type': 'getSupergroup',
                'supergroup_id': sgId,
              }));
          final statusType = (sg['status'] as Map<String, dynamic>?)?['@type'];
          final memberCount = (sg['member_count'] as num?)?.toInt() ?? 0;
          final isChannel = (sg['is_channel'] as bool?) == true;
          final isBroadcast = (sg['is_broadcast_group'] as bool?) == true;
          if (!isChannel &&
              !isBroadcast &&
              statusType == 'chatMemberStatusCreator' &&
              memberCount <= 1) {
            await _ensureForumEnabled(chat);
            await _credentials.saveVaultChatId(cid);
            await _credentials.saveStorageTarget('tank_drive_group');
            return cid;
          }
        }
      }
    }

    // 3. Not found — create a brand-new private owner-only Supergroup with Topics enabled
    final created = await _floodGuard.run(() => _client.send({
          '@type': 'createNewSupergroupChat',
          'title': defaultVaultGroupName,
          'is_forum': true,
          'is_channel': false,
          'description': 'Tank Drive — Personal Cloud Storage Vault (Private)',
        }));

    final newChatId = (created['id'] as num).toInt();
    await _ensureForumEnabled(created);
    await _credentials.saveVaultChatId(newChatId);
    await _credentials.saveStorageTarget('tank_drive_group');
    return newChatId;
  }

  Future<void> _ensureForumEnabled(Map<String, dynamic> chat) async {
    final type = chat['type'] as Map<String, dynamic>?;
    if (type?['@type'] != 'chatTypeSupergroup') return;
    final sgId = (type?['supergroup_id'] as num?)?.toInt();
    if (sgId == null) return;
    try {
      final sg = await _floodGuard.run(() => _client.send({
            '@type': 'getSupergroup',
            'supergroup_id': sgId,
          }));
      if ((sg['is_channel'] as bool?) == true ||
          (sg['is_broadcast_group'] as bool?) == true) {
        return;
      }
      if ((sg['is_forum'] as bool?) != true) {
        await _floodGuard.run(() => _client.send({
              '@type': 'toggleSupergroupIsForum',
              'supergroup_id': sgId,
              'is_forum': true,
              'has_forum_tabs': false,
              'has_forum_sidebar': false,
            }));
      }
    } catch (_) {
      // Never block vault entry if Telegram temporarily disallows toggling forum mode.
    }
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
    try {
      return await _floodGuard.run(() => _client.send({
            '@type': 'sendMessage',
            'chat_id': chatId,
            if (topicId > 0)
              'topic_id': {
                '@type': 'messageTopicForum',
                'forum_topic_id': topicId,
              },
            'input_message_content': content,
          }));
    } on TankException {
      // Fallback without forum topic_id (e.g., Saved Messages or non-forum group)
      return _floodGuard.run(() => _client.send({
            '@type': 'sendMessage',
            'chat_id': chatId,
            'input_message_content': content,
          }));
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
