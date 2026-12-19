import 'package:flutter/material.dart';

/// Brand and semantic color tokens for Tank Drive.
/// Derived directly from the Tank Drive icon: Electric Telegram Azure Blue,
/// Glowing Cyan Swirl, Golden-Amber TD Folder, and 4 Vivid Media Category Tiles.
class AppColors {
  AppColors._();

  // Brand Primary (Electric Telegram Azure / Royal Blue from Icon)
  static const Color azureLight = Color(0xFF0066E6);
  static const Color azureDark = Color(0xFF2BB8FF);
  static const Color azureSoftLight = Color(0xFFE3F1FF);
  static const Color azureSoftDark = Color(0xFF0E294D);

  // Brand Secondary (Golden-Amber TD Folder Accent from Icon)
  static const Color goldLight = Color(0xFFD98A00);
  static const Color goldDark = Color(0xFFFFC125);
  static const Color goldSoftLight = Color(0xFFFFF4D1);
  static const Color goldSoftDark = Color(0xFF312409);

  // Cyan Glow / Trust Accent (Icon Energy Swirl)
  static const Color tealLight = Color(0xFF0095D9);
  static const Color tealDark = Color(0xFF28E0FF);
  static const Color tealSoftLight = Color(0xFFE2F7FF);
  static const Color tealSoftDark = Color(0xFF0B2E42);

  // Light Surfaces (Crisp Ice-Blue Cloud Tint)
  static const Color lightBg = Color(0xFFF4F8FF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceVariant = Color(0xFFEAF2FE);
  static const Color lightBorder = Color(0xFFD6E4FA);
  static const Color lightTextPrimary = Color(0xFF0B172A);
  static const Color lightTextSecondary = Color(0xFF536580);

  // Dark Surfaces (Deep Midnight Azure from Icon Glow)
  static const Color darkBg = Color(0xFF070E1C);
  static const Color darkSurface = Color(0xFF0F1B30);
  static const Color darkSurfaceVariant = Color(0xFF162540);
  static const Color darkBorder = Color(0xFF22375C);
  static const Color darkTextPrimary = Color(0xFFF2F7FF);
  static const Color darkTextSecondary = Color(0xFF93AAC9);

  // Category Colors — matched 1-to-1 to the 4 media tiles inside the TD icon
  static const Color catPhotos = Color(0xFF1A8CFF); // Sky Blue photo tile
  static const Color catVideos = Color(0xFFEF233C); // Vibrant Red video tile
  static const Color catAudio = Color(0xFF22C55E);  // Emerald Green music tile
  static const Color catDocs = Color(0xFF8B5CF6);   // Electric Purple doc tile
  static const Color catOther = Color(0xFFF59E0B);  // Golden TD folder accent

  // Status Colors
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color telegramBlue = Color(0xFF0088CC);
}
