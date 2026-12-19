import 'package:flutter/material.dart';

/// Bilingual AR (RTL-first) & EN (LTR) strings for Tank Drive.
class AppStrings {
  final Locale locale;
  const AppStrings(this.locale);

  bool get isAr => locale.languageCode == 'ar';

  String t(String ar, String en) => isAr ? ar : en;

  // App Identity & Trust
  String get appName => t('تانك درايف', 'Tank Drive');
  String get groupDefaultName => 'Tank Drive';
  String get appTagline => t(
        'تخزين سحابي شخصي مشفّر على حسابك في تليجرام',
        'Personal cloud vault on your own Telegram account',
      );
  String get privacyReassurance => t(
        'ملفاتك بتتحفظ على حسابك أنت في تليجرام فقط، ولا أحد غيرك يقدر يوصلها',
        'Your files are stored strictly on your own Telegram account — nobody else can access them.',
      );

  // Navigation Tabs
  String get navHome => t('الرئيسية', 'Home');
  String get navFiles => t('ملفاتي', 'Files');
  String get navCategories => t('التصنيفات', 'Categories');
  String get navTransfers => t('التحويلات', 'Transfers');

  // Onboarding (3 steps)
  String get onboardingTitle => t('الإعداد الأولي لـ Telegram API', 'Telegram API Setup');
  String get step1Title => t('افتح موقع تليجرام الرسمي', 'Open Telegram Portal');
  String get step1Desc => t(
        'كل مستخدم بيستخدم مفاتيح API الخاصة بيه فقط، عشان بياناتك تفضل ملكك 100% بدون أي سيرفر خارجي.',
        'Every user brings their own API keys so your data stays 100% yours with zero developer servers.',
      );
  String get openTelegramSite => t('افتح موقع تليجرام', 'Open my.telegram.org');
  String get step2Title => t('خطوات الحصول على المفاتيح', 'How to get your keys');
  String get step2StepA => t('سجّل الدخول برقم هاتفك على my.telegram.org', 'Sign in with your phone number on my.telegram.org');
  String get step2StepB => t('اختر "API development tools"', 'Tap "API development tools"');
  String get step2StepC => t('اكتب اسم التطبيق (مثلاً Tank Drive) والـ Short name', 'Fill App title (e.g. Tank Drive) and Short name');
  String get step2StepD => t('انسخ قيمتي api_id و api_hash الظاهرتين', 'Copy your api_id and api_hash values');
  String get step3Title => t('أدخل بيانات الـ API', 'Enter API Credentials');
  String get apiIdLabel => 'api_id';
  String get apiIdHint => t('أرقام فقط (مثال: 12345678)', 'Digits only (e.g. 12345678)');
  String get apiHashLabel => 'api_hash';
  String get apiHashHint => t('32 حرف ورقم (hex)', '32-character hex string');
  String get paste => t('لصق', 'Paste');
  String get verifyAndContinue => t('تحقق ومتابعة', 'Verify & Continue');
  String get next => t('التالي', 'Next');
  String get back => t('السابق', 'Back');

  // Login
  String get loginTitle => t('تسجيل الدخول بتليجرام', 'Sign in to Telegram');
  String get phoneTitle => t('أدخل رقم هاتفك', 'Enter your phone number');
  String get phoneSubtitle => t(
        'سيصلك كود تحقق داخل تطبيق تليجرام لتأكيد الجلسة على جهازك فقط.',
        'You will receive a verification code inside Telegram to authorize this device.',
      );
  String get sendCode => t('إرسال كود التحقق', 'Send Verification Code');
  String get otpTitle => t('أدخل كود التحقق', 'Enter Verification Code');
  String get twoFaTitle => t('التحقق بخطوتين', 'Two-Step Verification');
  String get twoFaHint => t('أدخل كلمة المرور السحابية لحسابك', 'Enter your cloud password');
  String get settingUpVault => t('جاري تجهيز مخزنك الشخصي...', 'Setting up your private vault...');
  String get settingUpVaultDesc => t(
        'جاري البحث عن جروب "Tank Drive" أو إنشائه وتفعيل الـ Topics ومزامنة الفهرس.',
        'Finding or creating your private "Tank Drive" supergroup, enabling Topics, and syncing index.',
      );

  // Categories
  String get catPhotos => t('صور', 'Photos');
  String get catVideos => t('فيديو', 'Videos');
  String get catAudio => t('صوت', 'Audio');
  String get catDocs => t('مستندات', 'Documents');
  String get catOther => t('أخرى', 'Other');

  // Common Actions
  String get searchHint => t('ابحث في ملفاتك ومجلداتك...', 'Search files & folders...');
  String get upload => t('رفع', 'Upload');
  String get newFolder => t('مجلد جديد', 'New Folder');
  String get favorites => t('المفضلة', 'Favorites');
  String get trash => t('سلة المحذوفات', 'Trash');
  String get settings => t('الإعدادات', 'Settings');
  String get storageUsage => t('المساحة المستخدمة', 'Storage Usage');
  String get recentFiles => t('الملفات الأخيرة', 'Recent Files');
  String get folders => t('المجلدات', 'Folders');
  String get viewAll => t('عرض الكل', 'View all');
  String get share => t('مشاركة', 'Share');
  String get download => t('تحميل', 'Download');
  String get rename => t('إعادة تسمية', 'Rename');
  String get move => t('نقل', 'Move');
  String get delete => t('حذف', 'Delete');
  String get restore => t('استعادة', 'Restore');
  String get deleteForever => t('حذف نهائي', 'Delete forever');
  String get cancel => t('إلغاء', 'Cancel');
  String get save => t('حفظ', 'Save');
}
