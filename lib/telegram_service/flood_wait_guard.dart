import 'dart:async';
import '../core/errors/app_errors.dart';

/// Smart Telegram FloodWait and rate-limit guard.
/// Enforces polite spacing between API calls and automatically pauses + retries on HTTP 429 / FLOOD_WAIT.
class FloodWaitGuard {
  final Duration minSpacing;
  final int maxRetries;

  DateTime _lastCallAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _blockedUntil;
  Timer? _countdownTimer;

  final _countdownController = StreamController<int>.broadcast();

  FloodWaitGuard({
    this.minSpacing = const Duration(milliseconds: 220),
    this.maxRetries = 4,
  });

  /// Emits remaining FloodWait seconds (0 when clear).
  Stream<int> get remainingSecondsStream => _countdownController.stream;

  int get currentWaitSeconds {
    final until = _blockedUntil;
    if (until == null) return 0;
    final diff = until.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  Future<T> run<T>(Future<T> Function() action) async {
    int attempt = 0;
    while (true) {
      await _waitIfNeeded();
      _lastCallAt = DateTime.now();

      try {
        return await action();
      } on TankException catch (e) {
        if (e.code == TankErrorCode.floodWait && attempt < maxRetries) {
          attempt++;
          final waitSec = (e.floodWaitSeconds ?? 15) + 1;
          _scheduleBlock(waitSec);
          await Future.delayed(Duration(seconds: waitSec));
          continue;
        }
        rethrow;
      }
    }
  }

  Future<void> _waitIfNeeded() async {
    final blockRemaining = currentWaitSeconds;
    if (blockRemaining > 0) {
      await Future.delayed(Duration(seconds: blockRemaining));
    }

    final elapsed = DateTime.now().difference(_lastCallAt);
    if (elapsed < minSpacing) {
      await Future.delayed(minSpacing - elapsed);
    }
  }

  void _scheduleBlock(int seconds) {
    final target = DateTime.now().add(Duration(seconds: seconds));
    if (_blockedUntil == null || target.isAfter(_blockedUntil!)) {
      _blockedUntil = target;
    }
    _countdownTimer?.cancel();
    _countdownController.add(currentWaitSeconds);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final rem = currentWaitSeconds;
      _countdownController.add(rem);
      if (rem <= 0) {
        _blockedUntil = null;
        timer.cancel();
      }
    });
  }

  void dispose() {
    _countdownTimer?.cancel();
    _countdownController.close();
  }
}
