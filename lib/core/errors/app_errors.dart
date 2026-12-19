/// Structured domain exceptions with clear Arabic & English user-facing messages.
enum TankErrorCode {
  networkOffline,
  invalidApiCredentials,
  sessionExpired,
  unexpectedAuthState,
  floodWait,
  invalidPhoneNumber,
  invalidOtpCode,
  invalidTwoFaPassword,
  tdlibLibraryMissing,
  encryptionPasswordRequired,
  decryptionFailed,
  storagePermissionDenied,
  fileTooLarge,
  unknown,
}

class TankException implements Exception {
  final TankErrorCode code;
  final String technicalDetail;
  final int? floodWaitSeconds;

  const TankException(
    this.code, {
    this.technicalDetail = '',
    this.floodWaitSeconds,
  });

  String localizedMessage({bool isAr = true}) {
    switch (code) {
      case TankErrorCode.networkOffline:
        return isAr
            ? 'لا يوجد اتصال بالإنترنت. سيتم إعادة المحاولة تلقائياً عند عودة الشبكة.'
            : 'No internet connection. Transfers will resume automatically when online.';
      case TankErrorCode.invalidApiCredentials:
        return isAr
            ? 'بيانات api_id أو api_hash غير صحيحة. تأكد من نسخها بدقة من my.telegram.org.'
            : 'Invalid api_id or api_hash. Please verify the values from my.telegram.org.';
      case TankErrorCode.sessionExpired:
        return isAr
            ? 'انتهت صلاحية جلسة تليجرام. يرجى تسجيل الدخول مرة أخرى.'
            : 'Your Telegram session expired. Please sign in again.';
      case TankErrorCode.unexpectedAuthState:
        return isAr
            ? 'حالة جلسة تسجيل الدخول غير متزامنة ($technicalDetail). اضغط إعادة ضبط الجلسة وحاول مجدداً.'
            : 'Login session state out of sync ($technicalDetail). Reset session and try again.';
      case TankErrorCode.floodWait:
        final sec = floodWaitSeconds ?? 30;
        return isAr
            ? 'تم تجاوز حد الطلبات المؤقت من تليجرام (FloodWait). سيتم الاستئناف تلقائياً بعد $sec ثانية.'
            : 'Telegram rate limit reached (FloodWait). Resuming automatically in ${sec}s.';
      case TankErrorCode.invalidPhoneNumber:
        return isAr
            ? 'رقم الهاتف غير صالح. تأكد من كود الدولة والرقم وحاول مرة أخرى.'
            : 'Invalid phone number. Please check country code and digits.';
      case TankErrorCode.invalidOtpCode:
        return isAr
            ? 'كود التحقق غير صحيح أو منتهي الصلاحية.'
            : 'The verification code is invalid or expired.';
      case TankErrorCode.invalidTwoFaPassword:
        return isAr
            ? 'كلمة مرور التحقق بخطوتين غير صحيحة.'
            : 'Incorrect two-step verification password.';
      case TankErrorCode.tdlibLibraryMissing:
        return isAr
            ? 'مكتبة TDLib الأصلية (libtdjson.so) غير مدمجة في هذه النسخة.'
            : 'Native TDLib library (libtdjson.so) is not bundled in this build.';
      case TankErrorCode.encryptionPasswordRequired:
        return isAr
            ? 'يرجى تعيين أو إدخال كلمة مرور التشفير AES-256 أولاً.'
            : 'Please enter your AES-256 encryption passphrase first.';
      case TankErrorCode.decryptionFailed:
        return isAr
            ? 'تعذّر فك تشفير الملف. تأكد من كلمة مرور التشفير الصحيحة.'
            : 'Failed to decrypt file. Verify your encryption passphrase.';
      case TankErrorCode.storagePermissionDenied:
        return isAr
            ? 'تم رفض صلاحية الوصول للملفات أو الصور. يرجى السماح بها من الإعدادات.'
            : 'Storage or media permission denied. Please enable it in Android Settings.';
      case TankErrorCode.fileTooLarge:
        return isAr
            ? 'حجم الملف غير صالح أو تعذر قراءته من الجهاز.'
            : 'File cannot be read or exceeds available temporary storage.';
      case TankErrorCode.unknown:
        return isAr
            ? 'حدث خطأ غير متوقع: $technicalDetail'
            : 'Unexpected error: $technicalDetail';
    }
  }

  /// Parses raw TDLib error message (e.g. `Too Many Requests: retry after 42` or `API_ID_INVALID`).
  static TankException fromTdError(int httpCode, String message) {
    final upper = message.toUpperCase();

    final floodMatch = RegExp(
      r'(?:FLOOD_WAIT_|RETRY AFTER\s+)(\d+)',
      caseSensitive: false,
    ).firstMatch(message);
    if (httpCode == 429 || floodMatch != null) {
      final seconds = int.tryParse(floodMatch?.group(1) ?? '') ?? 30;
      return TankException(
        TankErrorCode.floodWait,
        technicalDetail: message,
        floodWaitSeconds: seconds,
      );
    }

    if (upper.contains('API_ID') || upper.contains('API_HASH')) {
      return TankException(TankErrorCode.invalidApiCredentials, technicalDetail: message);
    }
    if (upper.contains('PHONE_NUMBER')) {
      return TankException(TankErrorCode.invalidPhoneNumber, technicalDetail: message);
    }
    if (upper.contains('PHONE_CODE')) {
      return TankException(TankErrorCode.invalidOtpCode, technicalDetail: message);
    }
    if (upper.contains('PASSWORD_HASH_INVALID')) {
      return TankException(TankErrorCode.invalidTwoFaPassword, technicalDetail: message);
    }
    if (upper.contains('UNEXPECTED') &&
        (upper.contains('SETAUTHENTICATION') ||
            upper.contains('CHECKAUTHENTICATION') ||
            upper.contains('SETTDLIBPARAMETERS'))) {
      return TankException(TankErrorCode.unexpectedAuthState, technicalDetail: message);
    }
    if (upper.contains('AUTH_KEY') || upper.contains('SESSION_REVOKED') || httpCode == 401) {
      return TankException(TankErrorCode.sessionExpired, technicalDetail: message);
    }
    if (upper.contains('NETWORK') || upper.contains('TIMEOUT') || upper.contains('UNREACHABLE')) {
      return TankException(TankErrorCode.networkOffline, technicalDetail: message);
    }

    return TankException(TankErrorCode.unknown, technicalDetail: message);
  }

  @override
  String toString() => 'TankException($code, detail=$technicalDetail)';
}
