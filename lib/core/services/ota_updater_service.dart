import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class OtaReleaseInfo {
  final String tagName;
  final int buildNumber;
  final String notes;
  final String apkDownloadUrl;
  final int apkSizeBytes;

  const OtaReleaseInfo({
    required this.tagName,
    required this.buildNumber,
    required this.notes,
    required this.apkDownloadUrl,
    required this.apkSizeBytes,
  });
}

/// Checks GitHub Releases for newer signed Tank Drive APKs and triggers Android in-place OTA install.
class OtaUpdaterService {
  static const String repoOwner = 'samirhaysam700-ai';
  static const String repoName = 'tank-drive';

  static const String currentVersion =
      String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');
  static const int currentBuildNumber =
      int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 1);

  /// Fetches latest GitHub release and returns [OtaReleaseInfo] if a newer build exists.
  Future<OtaReleaseInfo?> checkForUpdate({String? githubToken}) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/$repoOwner/$repoName/releases/latest',
      );
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'TankDrive-Android/$currentVersion');
      if (githubToken != null && githubToken.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $githubToken');
      }

      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;

      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final tag = (json['tag_name'] as String?) ?? '';
      final notes = (json['body'] as String?) ?? '';
      final assets = (json['assets'] as List?) ?? const [];

      final preferredAbi = _preferredAbiToken();
      Map<String, dynamic>? apkAsset;
      Map<String, dynamic>? fallbackApkAsset;
      for (final item in assets) {
        final map = item as Map<String, dynamic>;
        final name = ((map['name'] as String?) ?? '').toLowerCase();
        if (!name.endsWith('.apk')) continue;
        fallbackApkAsset ??= map;
        if (preferredAbi != null && name.contains(preferredAbi)) {
          apkAsset = map;
          break;
        }
      }
      apkAsset ??= fallbackApkAsset;
      if (apkAsset == null) return null;

      final remoteBuild = _extractBuildNumber(tag);
      if (remoteBuild <= currentBuildNumber) return null;

      return OtaReleaseInfo(
        tagName: tag,
        buildNumber: remoteBuild,
        notes: notes.isEmpty ? 'تحديث جديد متاح لتطبيق Tank Drive.' : notes,
        apkDownloadUrl: (apkAsset['browser_download_url'] as String?) ?? '',
        apkSizeBytes: (apkAsset['size'] as num?)?.toInt() ?? 0,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the signed APK with progress callback (0.0 .. 1.0) and opens Android's installer.
  Future<void> downloadAndInstall(
    OtaReleaseInfo release, {
    required void Function(double progress) onProgress,
  }) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(release.apkDownloadUrl));
      req.headers.set('User-Agent', 'TankDrive-Android/$currentVersion');
      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('APK download failed (${res.statusCode})');
      }

      final dir = await getTemporaryDirectory();
      final apkFile = File(p.join(dir.path, 'TankDrive-${release.tagName}.apk'));
      final sink = apkFile.openWrite();

      final total = res.contentLength > 0 ? res.contentLength : release.apkSizeBytes;
      int received = 0;

      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      onProgress(1.0);
      await OpenFilex.open(
        apkFile.path,
        type: 'application/vnd.android.package-archive',
      );
    } finally {
      client.close(force: true);
    }
  }

  static String? _preferredAbiToken() {
    switch (Abi.current()) {
      case Abi.androidArm64:
        return 'arm64-v8a';
      case Abi.androidArm:
        return 'armeabi-v7a';
      default:
        return null;
    }
  }

  static int _extractBuildNumber(String tag) {
    // Supports tags like v1.0.12 or v1.2.3+15
    final plus = RegExp(r'\+(\d+)').firstMatch(tag);
    if (plus != null) return int.tryParse(plus.group(1)!) ?? 0;
    final parts = RegExp(r'(\d+)').allMatches(tag).map((m) => int.parse(m.group(1)!)).toList();
    if (parts.isEmpty) return 0;
    return parts.last;
  }
}
