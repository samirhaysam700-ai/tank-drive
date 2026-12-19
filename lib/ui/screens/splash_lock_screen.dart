import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/common_widgets.dart';

/// Real hardware Biometric (Fingerprint/Face) & salted-SHA256 PIN Lock Screen for Tank Drive.
class SplashLockScreen extends ConsumerStatefulWidget {
  const SplashLockScreen({super.key});

  @override
  ConsumerState<SplashLockScreen> createState() => _SplashLockScreenState();
}

class _SplashLockScreenState extends ConsumerState<SplashLockScreen> {
  final LocalAuthentication _localAuth = LocalAuthentication();
  String _pin = '';
  bool _error = false;
  bool _authenticating = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = ref.read(settingsProvider);
      if (settings.biometricEnabled) {
        _authenticateBiometric();
      }
    });
  }

  void _unlock() {
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  Future<void> _authenticateBiometric() async {
    if (_authenticating) return;
    final s = ref.read(stringsProvider);
    setState(() {
      _authenticating = true;
      _error = false;
      _statusMessage = null;
    });

    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      final available = await _localAuth.getAvailableBiometrics();

      if (!supported) {
        if (!mounted) return;
        setState(() {
          _authenticating = false;
          _error = true;
          _statusMessage = s.t(
            'جهازك لا يدعم القفل البيومتري، استخدم رمز PIN.',
            'Device does not support biometrics. Use PIN instead.',
          );
        });
        return;
      }

      if (!canCheck || available.isEmpty) {
        // Fallback to Android screen lock (fingerprint/pattern/PIN) if biometric list is empty
        final okFallback = await _localAuth.authenticate(
          localizedReason: s.t(
            'تحقق بهويتك لفتح تانك درايف',
            'Authenticate to unlock Tank Drive',
          ),
          options: const AuthenticationOptions(
            biometricOnly: false,
            stickyAuth: true,
            useErrorDialogs: true,
          ),
        );
        if (!mounted) return;
        setState(() => _authenticating = false);
        if (okFallback) _unlock();
        return;
      }

      final ok = await _localAuth.authenticate(
        localizedReason: s.t(
          'ضع إصبعك على مستشعر البصمة لفتح تانك درايف',
          'Scan your fingerprint to unlock Tank Drive',
        ),
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );

      if (!mounted) return;
      setState(() => _authenticating = false);
      if (ok) {
        _unlock();
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      String msg;
      switch (e.code) {
        case 'NotEnrolled':
          msg = s.t(
            'لا توجد بصمة مسجلة في إعدادات الهاتف. سجّل بصمتك أو استخدم رمز PIN.',
            'No fingerprint enrolled on this device. Enroll one or use PIN.',
          );
          break;
        case 'LockedOut':
        case 'PermanentlyLockedOut':
          msg = s.t(
            'تم إيقاف البصمة مؤقتاً بسبب محاولات خاطئة. استخدم رمز PIN.',
            'Biometric sensor locked out. Please use your PIN.',
          );
          break;
        case 'PasscodeNotSet':
          msg = s.t(
            'فعّل قفل الشاشة في إعدادات Android أولاً لاستخدام البصمة.',
            'Set up a screen lock in Android Settings to use biometrics.',
          );
          break;
        default:
          msg = s.t(
            'تعذّر التحقق بالبصمة (${e.code}). جرّب مرة أخرى أو استخدم PIN.',
            'Biometric error (${e.code}). Retry or use PIN.',
          );
      }
      setState(() {
        _authenticating = false;
        _error = true;
        _statusMessage = msg;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _authenticating = false;
        _error = true;
        _statusMessage = s.t(
          'تعذّر تشغيل مستشعر البصمة. استخدم رمز PIN.',
          'Could not start fingerprint sensor. Use PIN.',
        );
      });
    }
  }

  Future<void> _onDigit(String digit) async {
    if (_pin.length >= 4) return;
    final s = ref.read(stringsProvider);
    setState(() {
      _error = false;
      _statusMessage = null;
      _pin += digit;
    });
    if (_pin.length == 4) {
      final ok = await ref.read(secureStoreProvider).verifyAppPin(_pin);
      if (!mounted) return;
      if (ok) {
        _unlock();
      } else {
        setState(() {
          _error = true;
          _pin = '';
          _statusMessage = s.t(
            'رمز PIN غير صحيح، حاول مرة أخرى',
            'Incorrect PIN, try again',
          );
        });
      }
    }
  }

  void _onBackspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
            child: Column(
              children: [
                const Spacer(),
                const TankLogoMark(size: 72),
                const SizedBox(height: 16),
                Text(
                  s.appName,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  _statusMessage ??
                      s.t(
                        'أدخل رمز PIN أو افتح ببصمة الإصبع الحقيقية',
                        'Enter PIN or unlock with your fingerprint',
                      ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _error
                        ? scheme.error
                        : scheme.onSurface.withValues(alpha: 0.68),
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(4, (index) {
                    final filled = index < _pin.length;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: filled ? scheme.primary : Colors.transparent,
                        border: Border.all(
                          color: _error ? scheme.error : scheme.primary,
                          width: 2,
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 18),
                FilledButton.tonalIcon(
                  onPressed: _authenticating ? null : _authenticateBiometric,
                  icon: const Icon(Icons.fingerprint_rounded),
                  label: Text(
                    s.t('فتح ببصمة الإصبع', 'Unlock with Fingerprint'),
                  ),
                ),
                const Spacer(),
                _buildPad(context, scheme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPad(BuildContext context, ColorScheme scheme) {
    const keys = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['bio', '0', 'del'],
    ];

    return Column(
      children: [
        for (final row in keys)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final k in row)
                  SizedBox(
                    width: 74,
                    height: 74,
                    child: Material(
                      color: k == 'bio' || k == 'del'
                          ? Colors.transparent
                          : scheme.surface,
                      shape: CircleBorder(
                        side: k == 'bio' || k == 'del'
                            ? BorderSide.none
                            : BorderSide(color: scheme.outlineVariant),
                      ),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          if (k == 'bio') {
                            _authenticateBiometric();
                          } else if (k == 'del') {
                            _onBackspace();
                          } else {
                            _onDigit(k);
                          }
                        },
                        child: Center(
                          child: k == 'bio'
                              ? Icon(Icons.fingerprint_rounded,
                                  size: 34, color: scheme.primary)
                              : k == 'del'
                                  ? const Icon(Icons.backspace_outlined, size: 24)
                                  : Text(
                                      k,
                                      style: const TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
