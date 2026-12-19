import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';

/// Real in-app File Preview screen for Photos (pinch-to-zoom), Videos (VideoPlayer),
/// Audio (just_audio), and Docs/PDF/Other (Open with & Share directly — zero broken Telegram links).
class FilePreviewScreen extends ConsumerStatefulWidget {
  final String fileId;
  const FilePreviewScreen({super.key, required this.fileId});

  @override
  ConsumerState<FilePreviewScreen> createState() => _FilePreviewScreenState();
}

class _FilePreviewScreenState extends ConsumerState<FilePreviewScreen> {
  File? _localFile;
  bool _loading = true;
  String? _errorText;

  VideoPlayerController? _videoController;
  AudioPlayer? _audioPlayer;
  StreamSubscription<Duration>? _audioPosSub;
  StreamSubscription<PlayerState>? _audioStateSub;
  Duration _audioPos = Duration.zero;
  Duration _audioDuration = Duration.zero;
  bool _audioPlaying = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareFile());
  }

  @override
  void dispose() {
    _videoController?.dispose();
    _audioPosSub?.cancel();
    _audioStateSub?.cancel();
    _audioPlayer?.dispose();
    super.dispose();
  }

  DriveFile? get _file => ref
      .read(filesProvider)
      .where((f) => f.id == widget.fileId)
      .firstOrNull;

  Future<void> _prepareFile() async {
    final file = _file;
    if (file == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorText = 'الملف غير موجود';
        });
      }
      return;
    }

    try {
      File? resolved;
      if (file.localPath != null &&
          file.localPath!.isNotEmpty &&
          await File(file.localPath!).exists()) {
        resolved = File(file.localPath!);
      } else if (file.tdFileId != 0) {
        final path = await ref
            .read(telegramServiceProvider)
            .downloadFile(tdFileId: file.tdFileId, priority: 32);
        if (path.isNotEmpty && await File(path).exists()) {
          resolved = File(path);
          await ref.read(storageDbProvider).updateLocalPath(file.id, path);
          await ref.read(filesProvider.notifier).reloadFromDb();
        }
      }

      if (!mounted) return;

      if (resolved == null) {
        setState(() {
          _loading = false;
          _errorText = ref.read(stringsProvider).t(
                'تعذّر تحميل الملف للمعاينة. تأكد من اتصالك بالإنترنت وحاول مرة أخرى.',
                'Could not download file for preview. Check internet and retry.',
              );
        });
        return;
      }

      _localFile = resolved;

      if (file.category == FileCategory.videos) {
        final vc = VideoPlayerController.file(resolved);
        await vc.initialize();
        vc.addListener(() {
          if (mounted) setState(() {});
        });
        _videoController = vc;
      } else if (file.category == FileCategory.audio) {
        final ap = AudioPlayer();
        final dur = await ap.setFilePath(resolved.path);
        _audioDuration = dur ?? Duration.zero;
        _audioPosSub = ap.positionStream.listen((pos) {
          if (mounted) setState(() => _audioPos = pos);
        });
        _audioStateSub = ap.playerStateStream.listen((st) {
          if (mounted) setState(() => _audioPlaying = st.playing);
        });
        _audioPlayer = ap;
      }

      if (mounted) {
        setState(() {
          _loading = false;
          _errorText = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorText = '$e';
        });
      }
    }
  }

  Future<void> _openExternally() async {
    final f = _localFile;
    if (f == null) return;
    await OpenFilex.open(f.path);
  }

  Future<void> _shareFile(DriveFile file) async {
    final f = _localFile;
    if (f == null) return;
    await Share.shareXFiles([XFile(f.path)], text: file.name);
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) return '${d.inHours}:$m:$s';
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final file = ref
        .watch(filesProvider)
        .where((f) => f.id == widget.fileId)
        .firstOrNull;

    if (file == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(s.t('الملف غير موجود', 'File not found'))),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.72),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              file.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, color: Colors.white),
            ),
            Text(
              '${formatBytes(file.sizeBytes)} • ${file.folderName}',
              style: TextStyle(
                fontSize: 11.5,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(
              file.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              color: file.isFavorite ? AppColors.goldDark : Colors.white,
            ),
            onPressed: () =>
                ref.read(filesProvider.notifier).toggleFavorite(file.id),
          ),
          IconButton(
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => _showMetadataSheet(context, s.isAr, file),
          ),
        ],
      ),
      body: Center(
        child: _loading
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: AppColors.azureDark),
                  const SizedBox(height: 16),
                  Text(
                    s.t('جاري تحميل الملف للعرض...', 'Loading file preview...'),
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              )
            : _errorText != null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            size: 54, color: AppColors.danger),
                        const SizedBox(height: 12),
                        Text(
                          _errorText!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _errorText = null;
                            });
                            _prepareFile();
                          },
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(s.t('إعادة المحاولة', 'Retry')),
                        ),
                      ],
                    ),
                  )
                : _buildPreviewContent(context, file, s.isAr),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: const Color(0xFF0A1324),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _PreviewBottomAction(
                icon: Icons.open_in_new_rounded,
                label: s.t('فتح بـ', 'Open with'),
                onTap: _localFile != null ? _openExternally : null,
              ),
              _PreviewBottomAction(
                icon: Icons.share_rounded,
                label: s.share,
                onTap: _localFile != null ? () => _shareFile(file) : null,
              ),
              _PreviewBottomAction(
                icon: Icons.delete_outline_rounded,
                label: s.delete,
                color: AppColors.danger,
                onTap: () {
                  ref.read(filesProvider.notifier).moveToTrash(file.id);
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewContent(BuildContext context, DriveFile file, bool isAr) {
    final local = _localFile!;

    // 1. REAL Photo Viewer (Pinch-to-zoom full resolution)
    if (file.category == FileCategory.photos) {
      return InteractiveViewer(
        minScale: 0.8,
        maxScale: 5.0,
        child: Image.file(
          local,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _buildFallbackCard(file, isAr),
        ),
      );
    }

    // 2. REAL Video Player
    if (file.category == FileCategory.videos &&
        _videoController != null &&
        _videoController!.value.isInitialized) {
      final vc = _videoController!;
      final pos = vc.value.position;
      final dur = vc.value.duration;
      final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: AspectRatio(
              aspectRatio: vc.value.aspectRatio,
              child: VideoPlayer(vc),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              children: [
                Slider(
                  value: pos.inMilliseconds.toDouble().clamp(0.0, maxMs),
                  max: maxMs,
                  activeColor: AppColors.azureDark,
                  onChanged: (v) =>
                      vc.seekTo(Duration(milliseconds: v.round())),
                ),
                Row(
                  children: [
                    Text(_formatDuration(pos),
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    const Spacer(),
                    Text(_formatDuration(dur),
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.replay_10_rounded,
                          color: Colors.white, size: 30),
                      onPressed: () =>
                          vc.seekTo(pos - const Duration(seconds: 10)),
                    ),
                    const SizedBox(width: 14),
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: AppColors.azureDark,
                      child: IconButton(
                        icon: Icon(
                          vc.value.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: 30,
                        ),
                        onPressed: () =>
                            vc.value.isPlaying ? vc.pause() : vc.play(),
                      ),
                    ),
                    const SizedBox(width: 14),
                    IconButton(
                      icon: const Icon(Icons.forward_10_rounded,
                          color: Colors.white, size: 30),
                      onPressed: () =>
                          vc.seekTo(pos + const Duration(seconds: 10)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    // 3. REAL Audio Player
    if (file.category == FileCategory.audio && _audioPlayer != null) {
      final ap = _audioPlayer!;
      final maxMs = _audioDuration.inMilliseconds > 0
          ? _audioDuration.inMilliseconds.toDouble()
          : 1.0;

      return Container(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: const Color(0xFF0F1B30),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.graphic_eq_rounded,
                size: 72, color: AppColors.catAudio),
            const SizedBox(height: 16),
            Text(
              file.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            Slider(
              value: _audioPos.inMilliseconds.toDouble().clamp(0.0, maxMs),
              max: maxMs,
              activeColor: AppColors.catAudio,
              onChanged: (v) => ap.seek(Duration(milliseconds: v.round())),
            ),
            Row(
              children: [
                Text(_formatDuration(_audioPos),
                    style: const TextStyle(color: Colors.white70, fontSize: 12)),
                const Spacer(),
                Text(_formatDuration(_audioDuration),
                    style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.replay_10_rounded,
                      color: Colors.white, size: 30),
                  onPressed: () =>
                      ap.seek(_audioPos - const Duration(seconds: 10)),
                ),
                const SizedBox(width: 14),
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppColors.catAudio,
                  child: IconButton(
                    icon: Icon(
                      _audioPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.black,
                      size: 30,
                    ),
                    onPressed: () => _audioPlaying ? ap.pause() : ap.play(),
                  ),
                ),
                const SizedBox(width: 14),
                IconButton(
                  icon: const Icon(Icons.forward_10_rounded,
                      color: Colors.white, size: 30),
                  onPressed: () =>
                      ap.seek(_audioPos + const Duration(seconds: 10)),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // 4. Documents / PDF / Archives / Other
    return _buildFallbackCard(file, isAr);
  }

  Widget _buildFallbackCard(DriveFile file, bool isAr) {
    return Container(
      margin: const EdgeInsets.all(24),
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: const Color(0xFF0F1B30),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(file.category.icon, size: 78, color: file.category.color),
          const SizedBox(height: 16),
          Text(
            file.name,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${file.extension} • ${formatBytes(file.sizeBytes)}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.72)),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _localFile != null ? _openExternally : null,
            icon: const Icon(Icons.open_in_new_rounded),
            label: Text(
              isAr ? 'فتح الملف مباشرة' : 'Open File',
            ),
          ),
        ],
      ),
    );
  }

  void _showMetadataSheet(BuildContext context, bool isAr, DriveFile file) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr ? 'بيانات الملف' : 'File Info',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              _MetaRow(isAr ? 'الاسم الأصلي' : 'Original Name', file.name),
              _MetaRow(isAr ? 'المجلد (Topic)' : 'Folder (Topic)',
                  '${file.folderName} (#${file.topicId})'),
              _MetaRow('Message ID', '#${file.messageId}'),
              _MetaRow(isAr ? 'الحجم' : 'Size', formatBytes(file.sizeBytes)),
              _MetaRow(
                isAr ? 'الأجزاء (Chunks)' : 'Chunks',
                '${file.chunkCount}',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewBottomAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _PreviewBottomAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = onTap == null ? color.withValues(alpha: 0.4) : color;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: effectiveColor, size: 22),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(color: effectiveColor, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  const _MetaRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
              fontSize: 13,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
