import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/errors/app_errors.dart';
import 'upload_manager.dart';

/// Optional Camera Auto Backup scanner that uploads new camera photos & videos
/// to the dedicated "نسخ الكاميرا التلقائي" Telegram Topic.
class AutoBackupService {
  static const backupFolderName = 'نسخ الكاميرا التلقائي';
  static const _kBackedUpIds = 'tank_auto_backed_up_asset_ids';

  final UploadManagerService uploadManager;

  AutoBackupService({required this.uploadManager});

  Future<int> runCameraBackupScan({
    required int chatId,
    required int autoBackupTopicId,
    required bool wifiOnly,
    required bool encrypt,
    String? encryptionPassphrase,
  }) async {
    final connectivity = await Connectivity().checkConnectivity();
    if (connectivity.contains(ConnectivityResult.none)) {
      throw const TankException(TankErrorCode.networkOffline);
    }
    if (wifiOnly && !connectivity.contains(ConnectivityResult.wifi)) {
      return 0;
    }

    final perm = await PhotoManager.requestPermissionExtend();
    if (!perm.isAuth) {
      throw const TankException(TankErrorCode.storagePermissionDenied);
    }

    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: true,
    );
    if (albums.isEmpty) return 0;

    final prefs = await SharedPreferences.getInstance();
    final backedUp = (prefs.getStringList(_kBackedUpIds) ?? const []).toSet();

    final recentAssets = await albums.first.getAssetListPaged(page: 0, size: 50);
    int queued = 0;

    for (final asset in recentAssets) {
      if (backedUp.contains(asset.id)) continue;
      final file = await asset.file;
      if (file == null || !await file.exists()) continue;

      await uploadManager.enqueueUpload(
        chatId: chatId,
        topicId: autoBackupTopicId,
        folderName: backupFolderName,
        localPath: file.path,
        encrypt: encrypt,
        encryptionPassphrase: encryptionPassphrase,
        tags: const ['auto-backup', 'camera'],
      );
      backedUp.add(asset.id);
      queued++;
    }

    await prefs.setStringList(_kBackedUpIds, backedUp.toList());
    return queued;
  }
}
