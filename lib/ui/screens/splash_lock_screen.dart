import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/common_widgets.dart';

/// Biometric (Fingerprint/Face) & salted-SHA256 PIN Lock Screen for Tank Drive.
class SplashLockScreen extends ConsumerStatefulWidget {
  const SplashLockScreen({super.key});

  @override
  ConsumerState<SplashLockScreen> createState() => _SplashLockScreenState();
}

class _SplashLockScreenState extends ConsumerState<SplashLockScreen> {
  final LocalAuthentication _localAuth = LocalAuthentication();
  String _pin = '';
  bool _error = false;

  Future<void> _authenticateBiometric() async {
    final s = ref.read(stringsProvider);
    try {
      final supported = await _localAuth.isDeviceSupported();
      if (!supported) return;
      final ok = await _localAuth.authenticate(
        localizedReason: s.t(
          'استخدم البصمة لفتح تانك درايف',
          'Authenticate to unlock Tank Drive',
        ),
        options: const AuthenticationOptions(biometricOnly: true),
      );
      if (ok && mounted) {
        context.go('/home');
      }
    } catch (_) {
      // Fall back to PIN pad
    }
  }

  Future<void> _onDigit(String digit) async {
    if (_pin.length >= 4) return;
    setState(() {
      _error = false;
      _pin += digit;
    });
    if (_pin.length == 4) {
      final ok = await ref.read(secureStoreProvider).verifyAppPin(_pin);
      if (!mounted) return;
      if (ok) {
        context.go('/home');
      } else {
        setState(() {
          _error = true;
          _pin = '';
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

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            children: [
              const Spacer(),
              const TankLogoMark(size: 72),
              const SizedBox(height: 16),
              Text(
                s.appName,
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                _error
                    ? s.t('رمز PIN غير صحيح، حاول مرة أخرى', 'Incorrect PIN, try again')
                    : s.t('أدخل رمز القفل أو استخدم البصمة', 'Enter PIN or use biometric unlock'),
                style: TextStyle(
                  color: _error
                      ? scheme.error
                      : scheme.onSurface.withValues(alpha: 0.65),
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 28),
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
              const Spacer(),
              _buildPad(context, scheme),
            ],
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
                                  size: 32, color: scheme.primary)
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
