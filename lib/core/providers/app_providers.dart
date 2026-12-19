import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../storage_index/storage_database.dart';
import '../../storage_index/storage_index.dart';
import '../../telegram_service/secure_credential_store.dart';
import '../../telegram_service/telegram_service.dart';
import '../../upload_manager/auto_backup_service.dart';
import '../../upload_manager/thumbnail_cache_service.dart';
import '../../upload_manager/upload_manager.dart';
import '../l10n/app_strings.dart';
import '../models/drive_models.dart';
import '../theme/app_colors.dart';

enum StorageTarget { tankDriveGroup, savedMessages }

enum FileViewMode { grid, list }

enum SortOption { newest, oldest, nameAsc, sizeDesc }

// --- Core Clean Architecture Service Providers ---

final secureStoreProvider = Provider<SecureCredentialStore>(
  (ref) => SecureCredentialStore(),
);

final telegramServiceProvider = Provider<TelegramService>((ref) {
  return TdlibTelegramService(credentials: ref.watch(secureStoreProvider));
});

final storageDbProvider = Provider<StorageDatabase>((ref) => StorageDatabase());

final storageIndexProvider = Provider<StorageIndexService>((ref) {
  return StorageIndexService(
    db: ref.watch(storageDbProvider),
    telegram: ref.watch(telegramServiceProvider),
  );
});

final thumbnailCacheProvider = Provider<ThumbnailCacheService>(
  (ref) => ThumbnailCacheService(),
);

final uploadManagerProvider = Provider<UploadManagerService>((ref) {
  final svc = UploadManagerService(
    telegram: ref.watch(telegramServiceProvider),
    indexService: ref.watch(storageIndexProvider),
    onIndexChanged: () {
      ref.read(foldersProvider.notifier).reloadFromDb();
      ref.read(filesProvider.notifier).reloadFromDb();
    },
  );
  ref.onDispose(svc.dispose);
  return svc;
});

final autoBackupProvider = Provider<AutoBackupService>((ref) {
  return AutoBackupService(uploadManager: ref.watch(uploadManagerProvider));
});

final floodWaitSecondsProvider = StreamProvider<int>((ref) {
  return ref.watch(telegramServiceProvider).floodWaitSecondsStream;
});

final activeVaultChatIdProvider = StateProvider<int?>((ref) => null);
final activeCategoryChatIdsProvider = StateProvider<Map<FileCategory, int>>((ref) => const {});

// --- App Settings State ---

class AppSettingsState {
  final ThemeMode themeMode;
  final Locale locale;
  final StorageTarget storageTarget;
  final bool autoBackupEnabled;
  final bool autoBackupWifiOnly;
  final bool encryptionEnabled;
  final bool appLockEnabled;
  final bool biometricEnabled;
  final bool isPremiumTelegram;
  final String connectedPhone;
  final String connectedName;
  final int localCacheBytes;

  const AppSettingsState({
    this.themeMode = ThemeMode.dark,
    this.locale = const Locale('ar'),
    this.storageTarget = StorageTarget.tankDriveGroup,
    this.autoBackupEnabled = true,
    this.autoBackupWifiOnly = true,
    this.encryptionEnabled = false,
    this.appLockEnabled = false,
    this.biometricEnabled = true,
    this.isPremiumTelegram = false,
    this.connectedPhone = '+20 100 123 4567',
    this.connectedName = 'حسابك على تليجرام',
    this.localCacheBytes = 0,
  });

  AppSettingsState copyWith({
    ThemeMode? themeMode,
    Locale? locale,
    StorageTarget? storageTarget,
    bool? autoBackupEnabled,
    bool? autoBackupWifiOnly,
    bool? encryptionEnabled,
    bool? appLockEnabled,
    bool? biometricEnabled,
    bool? isPremiumTelegram,
    String? connectedPhone,
    String? connectedName,
    int? localCacheBytes,
  }) {
    return AppSettingsState(
      themeMode: themeMode ?? this.themeMode,
      locale: locale ?? this.locale,
      storageTarget: storageTarget ?? this.storageTarget,
      autoBackupEnabled: autoBackupEnabled ?? this.autoBackupEnabled,
      autoBackupWifiOnly: autoBackupWifiOnly ?? this.autoBackupWifiOnly,
      encryptionEnabled: encryptionEnabled ?? this.encryptionEnabled,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      isPremiumTelegram: isPremiumTelegram ?? this.isPremiumTelegram,
      connectedPhone: connectedPhone ?? this.connectedPhone,
      connectedName: connectedName ?? this.connectedName,
      localCacheBytes: localCacheBytes ?? this.localCacheBytes,
    );
  }
}

class AppSettingsNotifier extends StateNotifier<AppSettingsState> {
  final ThumbnailCacheService _cache;
  final SecureCredentialStore _store;
  AppSettingsNotifier(this._cache, this._store) : super(const AppSettingsState()) {
    refreshCacheSize();
    _loadPersistedLockSettings();
  }

  Future<void> _loadPersistedLockSettings() async {
    try {
      final lockOn = await _store.readAppLockEnabled();
      final bioOn = await _store.readBiometricEnabled();
      final targetStr = await _store.readStorageTarget();
      if (mounted) {
        state = state.copyWith(
          appLockEnabled: lockOn,
          biometricEnabled: bioOn,
          storageTarget: targetStr == 'saved_messages'
              ? StorageTarget.savedMessages
              : StorageTarget.tankDriveGroup,
        );
      }
    } catch (_) {}
  }

  void setThemeMode(ThemeMode mode) => state = state.copyWith(themeMode: mode);
  void setLocale(Locale locale) => state = state.copyWith(locale: locale);
  void setStorageTarget(StorageTarget target) =>
      state = state.copyWith(storageTarget: target);
  void toggleAutoBackup(bool v) => state = state.copyWith(autoBackupEnabled: v);
  void toggleAutoBackupWifi(bool v) =>
      state = state.copyWith(autoBackupWifiOnly: v);
  void toggleEncryption(bool v) => state = state.copyWith(encryptionEnabled: v);
  void toggleAppLock(bool v) {
    state = state.copyWith(appLockEnabled: v);
    _store.saveAppLockEnabled(v);
  }
  void toggleBiometric(bool v) {
    state = state.copyWith(biometricEnabled: v);
    _store.saveBiometricEnabled(v);
  }

  void updateAccount(TelegramAccountInfo info) {
    state = state.copyWith(
      connectedName: info.displayName,
      connectedPhone: info.phoneNumber,
      isPremiumTelegram: info.isPremium,
    );
  }

  Future<void> refreshCacheSize() async {
    try {
      final bytes = await _cache.getCacheSizeBytes();
      state = state.copyWith(localCacheBytes: bytes);
    } catch (_) {
      // Ignore in widget test environments without platform channels
    }
  }

  Future<void> clearCache() async {
    await _cache.clearCache();
    state = state.copyWith(localCacheBytes: 0);
  }
}

final settingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettingsState>(
  (ref) => AppSettingsNotifier(
    ref.watch(thumbnailCacheProvider),
    ref.watch(secureStoreProvider),
  ),
);

final stringsProvider = Provider<AppStrings>((ref) {
  final locale = ref.watch(settingsProvider.select((s) => s.locale));
  return AppStrings(locale);
});

final viewModeProvider = StateProvider<FileViewMode>((ref) => FileViewMode.grid);
final sortOptionProvider = StateProvider<SortOption>((ref) => SortOption.newest);
final selectedFileIdsProvider = StateProvider<Set<String>>((ref) => <String>{});

// --- Folders, Files, and Transfers State Notifiers (Backed by SQLite + UploadManager) ---

final _initialFolders = <DriveFolder>[
  const DriveFolder(
    topicId: 1,
    name: 'General',
    icon: Icons.home_work_rounded,
    color: AppColors.goldDark,
    itemCount: 0,
    totalBytes: 0,
    isGeneral: true,
  ),
  const DriveFolder(
    topicId: 2,
    name: 'نسخ الكاميرا التلقائي',
    icon: Icons.photo_camera_back_rounded,
    color: AppColors.catPhotos,
    itemCount: 0,
    totalBytes: 0,
    isAutoBackup: true,
  ),
];

class FoldersNotifier extends StateNotifier<List<DriveFolder>> {
  final StorageDatabase _db;
  final TelegramService _tg;
  final Ref _ref;

  FoldersNotifier(this._db, this._tg, this._ref) : super(_initialFolders);

  Future<void> reloadFromDb() async {
    final rows = await _db.getFoldersWithStats();
    if (rows.isNotEmpty) state = rows;
  }

  Future<void> createFolder(String name, Color color, IconData icon) async {
    final chatId = _ref.read(activeVaultChatIdProvider);
    int topicId =
        (state.map((f) => f.topicId).fold(1, (a, b) => a > b ? a : b)) + 1;

    if (chatId != null && _tg.currentAuthState == TelegramAuthState.ready) {
      try {
        final created = await _tg.createTopicFolder(
          chatId,
          name,
          iconColor: color.toARGB32() & 0x00FFFFFF,
        );
        topicId = created.topicId;
      } catch (_) {
        // Dedicated broadcast channels don't support forum topics; keep virtual folder locally.
      }
    }

    final folder = DriveFolder(
      topicId: topicId,
      name: name,
      icon: icon,
      color: color,
      itemCount: 0,
      totalBytes: 0,
    );
    await _db.upsertFolder(folder);
    state = [...state, folder];
  }

  Future<void> renameFolder(int topicId, String newName) async {
    final chatId = _ref.read(activeVaultChatIdProvider);
    if (chatId != null && _tg.currentAuthState == TelegramAuthState.ready) {
      try {
        await _tg.renameTopicFolder(chatId, topicId, newName);
      } catch (_) {}
    }
    state = [
      for (final f in state)
        if (f.topicId == topicId) f.copyWith(name: newName) else f,
    ];
    final updated = state.where((f) => f.topicId == topicId).firstOrNull;
    if (updated != null) await _db.upsertFolder(updated);
  }

  Future<void> deleteFolder(int topicId) async {
    final chatId = _ref.read(activeVaultChatIdProvider);
    if (chatId != null && _tg.currentAuthState == TelegramAuthState.ready) {
      try {
        await _tg.deleteTopicFolder(chatId, topicId);
      } catch (_) {}
    }
    await _db.deleteFolder(topicId);
    state = state.where((f) => f.topicId != topicId || f.isGeneral).toList();
  }
}

class FilesNotifier extends StateNotifier<List<DriveFile>> {
  final StorageDatabase _db;
  final StorageIndexService _index;
  final Ref _ref;

  FilesNotifier(this._db, this._index, this._ref) : super(const []);

  Future<void> reloadFromDb({int limit = 200, int offset = 0}) async {
    final active = await _db.queryFiles(limit: limit, offset: offset);
    final trashed = await _db.queryFiles(onlyTrashed: true, limit: 200);
    state = [...active, ...trashed];
  }

  Future<void> toggleFavorite(String id) async {
    final current = state.where((f) => f.id == id).firstOrNull;
    if (current == null) return;
    final nextVal = !current.isFavorite;
    await _db.setFavorite(id, nextVal);
    state = [
      for (final f in state)
        if (f.id == id) f.copyWith(isFavorite: nextVal) else f,
    ];
  }

  Future<void> renameFile(String id, String newName) async {
    await _db.renameFile(id, newName);
    state = [
      for (final f in state)
        if (f.id == id) f.copyWith(name: newName) else f,
    ];
  }

  Future<void> moveFile(String id, DriveFolder target) async {
    await _db.moveFile(id, target.topicId, target.name);
    state = [
      for (final f in state)
        if (f.id == id)
          f.copyWith(topicId: target.topicId, folderName: target.name)
        else
          f,
    ];
  }

  Future<void> moveToTrash(String id) async {
    await _db.softDeleteFile(id);
    state = [
      for (final f in state)
        if (f.id == id) f.copyWith(deletedAt: DateTime.now()) else f,
    ];
  }

  Future<void> restoreFromTrash(String id) async {
    await _db.restoreFile(id);
    state = [
      for (final f in state)
        if (f.id == id) f.copyWith(clearDeletedAt: true) else f,
    ];
  }

  Future<void> deletePermanently(String id) async {
    final chatId = _ref.read(activeVaultChatIdProvider);
    if (chatId != null) {
      await _index.deletePermanently(chatId, id);
    } else {
      await _db.removeFilePermanently(id);
    }
    state = state.where((f) => f.id != id).toList();
  }

  Future<void> emptyTrash() async {
    final trashedIds = state.where((f) => f.isTrashed).map((f) => f.id).toList();
    for (final id in trashedIds) {
      await deletePermanently(id);
    }
  }
}

class TransfersNotifier extends StateNotifier<List<TransferTask>> {
  final UploadManagerService _manager;

  TransfersNotifier(this._manager) : super(_manager.currentTasks) {
    _manager.tasksStream.listen((tasks) {
      if (mounted) state = tasks;
    });
  }

  void togglePause(String id) {
    final t = state.where((e) => e.id == id).firstOrNull;
    if (t == null) return;
    if (t.status == TransferStatus.paused) {
      _manager.resumeTask(id);
    } else {
      _manager.pauseTask(id);
    }
  }

  void cancel(String id) => _manager.cancelTask(id);

  void retry(String id) => _manager.resumeTask(id);
}

final foldersProvider =
    StateNotifierProvider<FoldersNotifier, List<DriveFolder>>(
  (ref) => FoldersNotifier(
    ref.watch(storageDbProvider),
    ref.watch(telegramServiceProvider),
    ref,
  ),
);

final filesProvider = StateNotifierProvider<FilesNotifier, List<DriveFile>>(
  (ref) => FilesNotifier(
    ref.watch(storageDbProvider),
    ref.watch(storageIndexProvider),
    ref,
  ),
);

final transfersProvider =
    StateNotifierProvider<TransfersNotifier, List<TransferTask>>(
  (ref) => TransfersNotifier(ref.watch(uploadManagerProvider)),
);
