import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/errors/app_errors.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../telegram_service/secure_credential_store.dart';
import '../widgets/common_widgets.dart';

/// 3-step Arabic RTL Onboarding & personal Telegram API setup screen.
/// Zero hardcoded API keys — every user enters their own api_id & api_hash.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  final _apiIdController = TextEditingController();
  final _apiHashController = TextEditingController();

  int _step = 0;
  bool _verifying = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _prefillExistingCredentials();
  }

  Future<void> _prefillExistingCredentials() async {
    final saved = await ref.read(secureStoreProvider).readApiCredentials();
    if (saved != null && mounted) {
      _apiIdController.text = saved.apiId.toString();
      _apiHashController.text = saved.apiHash;
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _apiIdController.dispose();
    _apiHashController.dispose();
    super.dispose();
  }

  void _goToStep(int index) {
    setState(() {
      _step = index;
      _errorMessage = null;
    });
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _openTelegramPortal() async {
    final uri = Uri.parse('https://my.telegram.org');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _pasteInto(TextEditingController controller, {bool digitsOnly = false}) async {
    final data = await Clipboard.getData('text/plain');
    final raw = (data?.text ?? '').trim();
    if (raw.isEmpty) return;
    controller.text = digitsOnly ? raw.replaceAll(RegExp(r'[^0-9]'), '') : raw;
    setState(() => _errorMessage = null);
  }

  Future<void> _verifyCredentials() async {
    final s = ref.read(stringsProvider);
    final idText = _apiIdController.text.trim();
    final hashText = _apiHashController.text.trim();

    final validationErr = ApiCredentials.validate(
      apiIdRaw: idText,
      apiHashRaw: hashText,
      isAr: s.isAr,
    );
    if (validationErr != null) {
      setState(() => _errorMessage = validationErr);
      return;
    }

    setState(() {
      _verifying = true;
      _errorMessage = null;
    });

    final creds = ApiCredentials(apiId: int.parse(idText), apiHash: hashText);
    try {
      await ref.read(telegramServiceProvider).initialize(credentials: creds);
      if (!mounted) return;
      setState(() => _verifying = false);
      context.go('/login');
    } on TankException catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _errorMessage = e.localizedMessage(isAr: s.isAr);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _errorMessage = s.t(
          'فشل التحقق من جلسة TDLib: $e',
          'TDLib initialization failed: $e',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const TankLogoMark(size: 32),
            const SizedBox(width: 10),
            Text(s.appName),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'AR / EN',
            icon: const Icon(Icons.translate_rounded),
            onPressed: () {
              ref.read(settingsProvider.notifier).setLocale(
                    settings.locale.languageCode == 'ar'
                        ? const Locale('en')
                        : const Locale('ar'),
                  );
            },
          ),
          IconButton(
            tooltip: s.t('تبديل المظهر', 'Toggle Theme'),
            icon: Icon(
              settings.themeMode == ThemeMode.dark
                  ? Icons.light_mode_rounded
                  : Icons.dark_mode_rounded,
            ),
            onPressed: () {
              ref.read(settingsProvider.notifier).setThemeMode(
                    settings.themeMode == ThemeMode.dark
                        ? ThemeMode.light
                        : ThemeMode.dark,
                  );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _StepProgressHeader(currentStep: _step, isAr: s.isAr),
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildStep1(context, scheme),
                  _buildStep2(context, scheme),
                  _buildStep3(context, scheme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1(BuildContext context, ColorScheme scheme) {
    final s = ref.watch(stringsProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                scheme.primaryContainer,
                scheme.secondaryContainer.withValues(alpha: 0.7),
              ],
            ),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            children: [
              const TankLogoMark(size: 74),
              const SizedBox(height: 16),
              Text(
                s.step1Title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                s.step1Desc,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.55,
                  color: scheme.onSurface.withValues(alpha: 0.78),
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _FeaturePill(
                    icon: Icons.cloud_upload_rounded,
                    label: s.t('حتى 2GB–4GB للملف', 'Up to 2GB–4GB/file'),
                  ),
                  _FeaturePill(
                    icon: Icons.no_accounts_rounded,
                    label: s.t('بدون سيرفر مطوّر', 'Zero dev servers'),
                  ),
                  _FeaturePill(
                    icon: Icons.enhanced_encryption_rounded,
                    label: s.t('تشفير اختياري AES-256', 'Optional AES-256'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const PrivacyReassuranceBanner(),
        const SizedBox(height: 22),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.telegramBlue),
          onPressed: _openTelegramPortal,
          icon: const Icon(Icons.open_in_new_rounded, color: Colors.white),
          label: Text(s.openTelegramSite, style: const TextStyle(color: Colors.white)),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _goToStep(1),
          icon: const Icon(Icons.arrow_forward_rounded),
          label: Text(s.t('التالي: شرح الحصول على المفاتيح', 'Next: How to get keys')),
        ),
      ],
    );
  }

  Widget _buildStep2(BuildContext context, ColorScheme scheme) {
    final s = ref.watch(stringsProvider);
    final steps = [
      (
        Icons.phone_android_rounded,
        s.step2StepA,
        s.t('ستصلك رسالة بكود تأكيد داخل تطبيق تليجرام نفسه.', 'A confirmation code arrives inside Telegram.'),
      ),
      (
        Icons.developer_mode_rounded,
        s.step2StepB,
        s.t('من الصفحة الرئيسية للموقع اضغط على خيار المطورين.', 'Tap API development tools on the portal menu.'),
      ),
      (
        Icons.edit_note_rounded,
        s.step2StepC,
        s.t('مثال: App title = Tank Drive و Short name = tankdrive ثم Create.', 'Example: App title = Tank Drive, Short name = tankdrive.'),
      ),
      (
        Icons.key_rounded,
        s.step2StepD,
        s.t('انسخ App api_id (أرقام) و App api_hash (32 حرف).', 'Copy App api_id (digits) and App api_hash (32 chars).'),
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Text(
          s.step2Title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          s.t('اتبع 4 خطوات سريعة تستغرق دقيقة واحدة فقط:', 'Follow 4 quick steps (~1 minute):'),
          style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7)),
        ),
        const SizedBox(height: 16),
        for (int i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(steps[i].$1, color: scheme.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}. ${steps[i].$2}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            steps[i].$3,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: scheme.onSurface.withValues(alpha: 0.68),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _goToStep(0),
                child: Text(s.back),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: () => _goToStep(2),
                child: Text(s.t('جاهز لإدخال المفاتيح', 'Ready to enter keys')),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep3(BuildContext context, ColorScheme scheme) {
    final s = ref.watch(stringsProvider);
    final idValid = RegExp(r'^\d{5,12}$').hasMatch(_apiIdController.text.trim());
    final hashValid =
        RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(_apiHashController.text.trim());

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Text(
          s.step3Title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          s.t(
            'تُحفظ القيمتان في التخزين الآمن المشفّر على جهازك فقط ولا تُرسلان لأي خادم.',
            'Saved only in encrypted secure storage on your device — never sent anywhere else.',
          ),
          style: TextStyle(
            fontSize: 13,
            color: scheme.onSurface.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      s.apiIdLabel,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    if (idValid)
                      const Icon(Icons.check_circle_rounded,
                          size: 18, color: AppColors.success),
                  ],
                ),
                const SizedBox(height: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _apiIdController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() => _errorMessage = null),
                    decoration: InputDecoration(
                      hintText: s.apiIdHint,
                      suffixIcon: TextButton.icon(
                        onPressed: () => _pasteInto(_apiIdController, digitsOnly: true),
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: Text(s.paste),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      s.apiHashLabel,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    Text(
                      '${_apiHashController.text.trim().length}/32',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: hashValid
                            ? AppColors.success
                            : scheme.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _apiHashController,
                    maxLength: 32,
                    onChanged: (_) => setState(() => _errorMessage = null),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: s.apiHashHint,
                      suffixIcon: TextButton.icon(
                        onPressed: () => _pasteInto(_apiHashController),
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: Text(s.paste),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.error.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, color: scheme.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _errorMessage!,
                    style: TextStyle(color: scheme.error, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        const PrivacyReassuranceBanner(),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _verifying ? null : () => _goToStep(1),
                child: Text(s.back),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _verifying ? null : _verifyCredentials,
                child: _verifying
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(s.verifyAndContinue),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepProgressHeader extends StatelessWidget {
  final int currentStep;
  final bool isAr;

  const _StepProgressHeader({required this.currentStep, required this.isAr});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labels = isAr
        ? ['1. الموقع', '2. الشرح', '3. المفاتيح']
        : ['1. Portal', '2. Guide', '3. Keys'];
    return Row(
      children: List.generate(3, (i) {
        final active = i <= currentStep;
        return Expanded(
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: i < 2 ? 8 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  height: 6,
                  decoration: BoxDecoration(
                    color: active ? scheme.primary : scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: i == currentStep ? FontWeight.w700 : FontWeight.w500,
                    color: active
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class _FeaturePill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _FeaturePill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: scheme.primary),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
