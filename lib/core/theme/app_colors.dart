import 'package:flutter/material.dart';

/// Brand and semantic color tokens for Tank Drive.
/// Industrial warm gold & tactical Nile teal accents on crisp Material 3 surfaces.
class AppColors {
  AppColors._();

  // Brand Primary (Pyramid Gold / Warm Amber)
  static const Color goldLight = Color(0xFFB88114);
  static const Color goldDark = Color(0xFFE9B949);
  static const Color goldSoftLight = Color(0xFFFFF4D6);
  static const Color goldSoftDark = Color(0xFF2B2312);

  // Secondary Trust Accent (Nile Teal — Security, Telegram, Encryption)
  static const Color tealLight = Color(0xFF0F766E);
  static const Color tealDark = Color(0xFF2DD4BF);
  static const Color tealSoftLight = Color(0xFFE6F7F5);
  static const Color tealSoftDark = Color(0xFF102A28);

  // Light Surfaces
  static const Color lightBg = Color(0xFFF8F7F3);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceVariant = Color(0xFFF1EFE8);
  static const Color lightBorder = Color(0xFFE6E2D8);
  static const Color lightTextPrimary = Color(0xFF171A1F);
  static const Color lightTextSecondary = Color(0xFF5D6572);

  // Dark Surfaces
  static const Color darkBg = Color(0xFF0D1117);
  static const Color darkSurface = Color(0xFF161B22);
  static const Color darkSurfaceVariant = Color(0xFF1F2630);
  static const Color darkBorder = Color(0xFF2A323F);
  static const Color darkTextPrimary = Color(0xFFF3F5F8);
  static const Color darkTextSecondary = Color(0xFF9AA4B2);

  // Category Colors
  static const Color catPhotos = Color(0xFFE11D48);
  static const Color catVideos = Color(0xFF7C3AED);
  static const Color catAudio = Color(0xFF0891B2);
  static const Color catDocs = Color(0xFF2563EB);
  static const Color catOther = Color(0xFFD97706);

  // Status Colors
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFDC2626);
  static const Color telegramBlue = Color(0xFF2AABEE);
}
