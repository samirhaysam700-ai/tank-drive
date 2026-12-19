import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/errors/app_errors.dart';
import '../../core/models/drive_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../telegram_service/telegram_service.dart';
import '../widgets/common_widgets.dart';

enum _LoginStage { phone, otp, twoFa, settingUpVault }

/// Real TDLib Telegram Login Flow: Country code (+20 default) -> Phone -> OTP -> 2FA -> Auto Tank Drive Vault Setup.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  _LoginStage _stage = _LoginStage.phone;
  String _countryCode = '+20';
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _loading = false;
  String? _errorText;
  StreamSubscription<TelegramAuthState>? _authSub;

  static const _countries = [
    ('+20', 'مصر 🇪🇬'),
    ('+966', 'السعودية 🇸🇦'),
    ('+971', 'الإمارات 🇦🇪'),
    ('+965', 'الكويت 🇰🇼'),
    ('+962', 'الأردن 🇯🇴'),
    ('+212', 'المغرب 🇲🇦'),
    ('+1', 'USA 🇺🇸'),
  ];

  @override
  void initState() {
    super.initState();
    final tg = ref.read(telegramServiceProvider);
    _authSub = tg.authStateStream.listen(_syncStageFromAuth);
    _syncStageFromAuth(tg.currentAuthState);
    unawaited(tg.refreshAuthState().then((st) {
      if (mounted) _syncStageFromAuth(st);
    }));
  }

  void _syncStageFromAuth(TelegramAuthState state) {
    if (!mounted) return;
    if (state == TelegramAuthState.waitingPhone && _stage != _LoginStage.phone) {
      setState(() {
        _loading = false;
        _stage = _LoginStage.phone;
      });
    } else if (state == TelegramAuthState.waitingCode) {
      setState(() {
        _loading = false;
        _errorText = null;
        _stage = _LoginStage.otp;
      });
    } else if (state == TelegramAuthState.waitingPassword) {
      setState(() {
        _loading = false;
        _errorText = null;
        _stage = _LoginStage.twoFa;
      });
    } else if (state == TelegramAuthState.ready) {
      _setupVaultAndSync();
    }
  }

  Future<void> _resetLoginSession() async {
    final s = ref.read(stringsProvider);
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      await ref.read(telegramServiceProvider).resetAuthSession();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _otpController.clear();
        _passwordController.clear();
        _stage = _LoginStage.phone;
      });
    } on TankException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = e.localizedMessage(isAr: s.isAr);
      });
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _phoneController.dispose();
    _otpController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitPhone() async {
    final s = ref.read(stringsProvider);
    final raw = _phoneController.text.trim();
    if (raw.length < 7) {
      setState(() => _errorText = s.t('أدخل رقم هاتف صحيح', 'Enter a valid phone number'));
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      await ref
          .read(telegramServiceProvider)
          .sendPhoneNumber('$_countryCode$raw');
      if (!mounted) return;
      final st = ref.read(telegramServiceProvider).currentAuthState;
      setState(() => _loading = false);
      if (st == TelegramAuthState.waitingCode) {
        setState(() => _stage = _LoginStage.otp);
      } else if (st == TelegramAuthState.waitingPassword) {
        setState(() => _stage = _LoginStage.twoFa);
      } else if (st == TelegramAuthState.ready) {
        _setupVaultAndSync();
      } else if (_stage == _LoginStage.phone) {
        // Wait for authStateStream, fallback immediately if TDLib already sent the code
        setState(() => _stage = _LoginStage.otp);
      }
    } on TankException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = e.localizedMessage(isAr: s.isAr);
      });
    }
  }

  Future<void> _submitOtp() async {
    final s = ref.read(stringsProvider);
    final code = _otpController.text.trim();
    if (code.length < 4) {
      setState(() => _errorText = s.t('أدخل كود التحقق الكامل', 'Enter full verification code'));
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      await ref.read(telegramServiceProvider).verifyCode(code);
    } on TankException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = e.localizedMessage(isAr: s.isAr);
      });
    }
  }

  Future<void> _submitTwoFa() async {
    final s = ref.read(stringsProvider);
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      await ref
          .read(telegramServiceProvider)
          .verifyPassword(_passwordController.text);
    } on TankException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = e.localizedMessage(isAr: s.isAr);
      });
    }
  }

  Future<void> _setupVaultAndSync() async {
    if (_stage == _LoginStage.settingUpVault) return;
    setState(() {
      _stage = _LoginStage.settingUpVault;
      _errorText = null;
    });

    final tg = ref.read(telegramServiceProvider);
    final index = ref.read(storageIndexProvider);
    final settings = ref.read(settingsProvider);

    try {
      final account = await tg.getCurrentUser();
      ref.read(settingsProvider.notifier).updateAccount(account);
      await ref.read(secureStoreProvider).saveSessionReady(true);

      final catChats = await tg.ensureCategoryChannels(
        target: settings.storageTarget == StorageTarget.tankDriveGroup
            ? VaultStorageTarget.tankDriveGroup
            : VaultStorageTarget.savedMessages,
      );
      ref.read(activeCategoryChatIdsProvider.notifier).state = catChats;
      final primaryChatId = catChats[FileCategory.docs] ??
          (catChats.isNotEmpty ? catChats.values.first : null);
      ref.read(activeVaultChatIdProvider.notifier).state = primaryChatId;

      if (catChats.isNotEmpty) {
        await index.syncFromCategoryChannels(catChats);
      }
      if (primaryChatId != null) {
        await index.purgeExpiredTrash(primaryChatId);
      }
      await ref.read(foldersProvider.notifier).reloadFromDb();
      await ref.read(filesProvider.notifier).reloadFromDb();

      if (mounted) context.go('/home');
    } on TankException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _stage = _LoginStage.phone;
        _errorText = e.localizedMessage(isAr: ref.read(stringsProvider).isAr);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _stage = _LoginStage.phone;
        _errorText = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: _stage == _LoginStage.settingUpVault
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () {
                  if (_stage == _LoginStage.phone) {
                    context.go('/onboarding');
                  } else if (_stage == _LoginStage.otp ||
                      _stage == _LoginStage.twoFa) {
                    _resetLoginSession();
                  }
                },
              ),
        title: Text(s.loginTitle),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_errorText != null)
              Container(
                margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.error.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.error_outline_rounded, color: scheme.error),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorText!,
                            style: TextStyle(color: scheme.error, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: _loading ? null : _resetLoginSession,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(
                          s.t('إعادة ضبط جلسة الدخول', 'Reset login session'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: switch (_stage) {
                  _LoginStage.phone => _buildPhoneStage(context, scheme),
                  _LoginStage.otp => _buildOtpStage(context, scheme),
                  _LoginStage.twoFa => _buildTwoFaStage(context, scheme),
                  _LoginStage.settingUpVault => _buildVaultStage(context, scheme),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneStage(BuildContext context, ColorScheme scheme) {
    final s = ref.watch(stringsProvider);
    return ListView(
      key: const ValueKey('phone'),
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 12),
        Center(
          child: CircleAvatar(
            radius: 36,
            backgroundColor: AppColors.telegramBlue.withValues(alpha: 0.14),
            child: const Icon(
              Icons.send_rounded,
              size: 34,
              color: AppColors.telegramBlue,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          s.phoneTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          s.phoneSubtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            color: scheme.onSurface.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 24),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _countryCode,
                    items: [
                      for (final c in _countries)
                        DropdownMenuItem(
                          value: c.$1,
                          child: Text('${c.$1}  ${c.$2}',
                              style: const TextStyle(fontSize: 13.5)),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _countryCode = v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(hintText: '100 123 4567'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const PrivacyReassuranceBanner(),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _loading ? null : _submitPhone,
          child: _loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(s.sendCode),
        ),
      ],
    );
  }

  Widget _buildOtpStage(BuildContext context, ColorScheme scheme) {
    final s = ref.watch(stringsProvider);
    return ListView(
      key: const ValueKey('otp'),
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 12),
        Icon(Icons.mark_chat_read_rounded, size: 56, color: scheme.primary),
        const SizedBox(height: 16),
        Text(
          s.otpTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          s.t(
            'أدخل الكود المرسل إلى تطبيق تليجرام للرقم $_countryCode ${_phoneController.text}',
            'Enter the code sent via Telegram to $_countryCode ${_phoneController.text}',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7)),
        ),
        const SizedBox(height: 24),
        Directionality(
          textDirection: TextDirection.ltr,
          child: TextField(
            controller: _otpController,
            textAlign: TextAlign.center,
            maxLength: 5,
            keyboardType: TextInputType.number,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: 14,
            ),
            decoration: const InputDecoration(
              counterText: '',
              hintText: '•••••',
            ),
          ),
        ),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _loading ? null : _submitOtp,
          child: _loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(s.t('تأكيد الكود', 'Verify Code')),
        ),
      ],
    );
  }

  Widget _buildTwoFaStage(BuildContext context, ColorScheme scheme) {
    final s = ref.watch(stringsProvider);
    return ListView(
      key: const ValueKey('2fa'),
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 12),
        Icon(Icons.shield_rounded, size: 56, color: scheme.secondary),
        const SizedBox(height: 16),
        Text(
          s.twoFaTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          s.twoFaHint,
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7)),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          decoration: InputDecoration(
            hintText: s.t('كلمة المرور السحابية', 'Cloud password'),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility_rounded : Icons.visibility_off_rounded,
              ),
              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
            ),
          ),
        ),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _loading ? null : _submitTwoFa,
          child: _loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(s.t('دخول وتجهيز المخزن', 'Sign in & Setup Vault')),
        ),
      ],
    );
  }

  Widget _buildVaultStage(BuildContext context, ColorScheme scheme) {
    final s = ref.watch(stringsProvider);
    return Center(
      key: const ValueKey('vault'),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const TankLogoMark(size: 76),
            const SizedBox(height: 24),
            const CircularProgressIndicator(),
            const SizedBox(height: 22),
            Text(
              s.settingUpVault,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(
              s.settingUpVaultDesc,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: scheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
