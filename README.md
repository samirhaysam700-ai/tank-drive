# Tank Drive (تانك درايف)

تطبيق تخزين سحابي شخصي (Android أولاً) مبني بـ **Flutter + TDLib** ويستخدم حساب المستخدم نفسه على تليجرام كمخزن خاص بالكامل، بدون أي سيرفر أو بوت أو مفاتيح تابعة للمطوّر.

## المعمارية (Clean Architecture + Riverpod)
- `lib/telegram_service/`: عميل TDLib أصلي عبر `dart:ffi` (`libtdjson.so`)، حفظ آمن لمفاتيح API (`flutter_secure_storage`)، حماية ذكية من `FloodWait`، وإنشاء/إدارة جروب خاص `"Tank Drive"` بالـ Topics (أو الرسائل المحفوظة).
- `lib/storage_index/`: فهرس محلي `sqflite`، ترميز metadata كـ JSON مختصر في الـ caption، نسخة احتياطية مثبّتة مضغوطة داخل الجروب، وتقسيم/تجميع تلقائي للملفات الأكبر من حد تليجرام (2GB / 4GB Premium).
- `lib/upload_manager/`: قائمة انتظار خلفية (Foreground Service + إشعار تقدم)، تشفير اختياري **AES-256-GCM** قبل الرفع، كاش للتصغيرات، ورفع تلقائي اختياري للكاميرا.
- `lib/ui/`: واجهات عربي RTL + إنجليزي، Dark/Light mode، قفل بصمة/PIN، تصنيفات، بحث سريع، مفضلة، سلة محذوفات 30 يوم، ومعاينة ملفات.

## خطوات إعداد التوقيع وبناء Release APK عبر GitHub Actions
> **تنبيه أمان**: لا تضف أبداً `api_id` أو `api_hash` في الكود أو GitHub Secrets. كل مستخدم يُدخل مفاتيحه الخاصة داخل التطبيق مرة واحدة فقط.

1. أنشئ مفتاح توقيع دائم مرة واحدة (للحفاظ على إمكانية التحديث فوق النسخ السابقة):
   ```bash
   keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias tankdrive
   base64 -w 0 upload-keystore.jks > keystore.b64
   ```
2. أضف القيم الأربع التالية في **GitHub Repo → Settings → Secrets and variables → Actions**:
   - `KEYSTORE_BASE64`: محتوى `keystore.b64`
   - `KEYSTORE_PASSWORD`: كلمة مرور الـ keystore
   - `KEY_ALIAS`: `tankdrive`
   - `KEY_PASSWORD`: كلمة مرور المفتاح
3. عند كل `push` على فرع `main` يعمل ملف `.github/workflows/build-android.yml` تلقائياً:
   - يجلب مكتبة `libtdjson.so` للأندرويد (`arm64-v8a`, `armeabi-v7a`).
   - يشغّل `flutter analyze` و `flutter test`.
   - يبني `TankDrive-release.apk` موقّعاً ويرفعه في Artifacts (وفي Releases عند دفع tag مثل `v1.0.0`).

## البناء محلياً
```bash
flutter pub get
flutter test
flutter build apk --release
```
