# Tank Drive — مواصفات الواجهات والمعمارية

- **الاسم**: Tank Drive (تانك درايف)
- **الحزمة (Android Application ID)**: `com.tankdrive.app`
- **الجروب الافتراضي**: جروب خاص `"Tank Drive"` (المالك فقط، Topics مفعّلة) أو الرسائل المحفوظة.
- **الطبقات**:
  1. `lib/telegram_service/`: `tdlib_ffi_client.dart`, `telegram_service.dart`, `secure_credential_store.dart`, `flood_wait_guard.dart`
  2. `lib/storage_index/`: `storage_database.dart`, `storage_index.dart`, `file_metadata_codec.dart`, `chunk_engine.dart`
  3. `lib/upload_manager/`: `upload_manager.dart`, `aes_encryption_service.dart`, `foreground_transfer_service.dart`, `auto_backup_service.dart`, `thumbnail_cache_service.dart`
  4. `lib/ui/`: جميع الشاشات الـ 12 + عناصر التصميم المشتركة
  5. `test/`: اختبارات وحدة للتشفير AES-256، التقسيم والتجميع، فك وترميز الـ metadata، التحقق من مفاتيح API، ومعالجة FloodWait.
  6. `.github/workflows/build-android.yml`: بناء APK موقّع تلقائياً عند كل push.
