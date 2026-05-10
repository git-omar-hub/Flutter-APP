// lib/shared/theme/app_theme.dart
//
// Every colour, radius, shadow, and font value is taken directly from
// SignLanguageApp.css — nothing invented.

import 'package:flutter/material.dart';

// ── Palette (from :root in SignLanguageApp.css) ───────────────────────────────
class C {
  C._();

  // Primary — deep sage green  #2C6E49
  static const primary      = Color(0xFF2C6E49);
  static const primaryLight = Color(0xFF4A9668);
  static const primaryBg    = Color(0xFFEAF4EE);

  // Secondary — muted teal-blue  #4A90A4
  static const secondary    = Color(0xFF4A90A4);
  static const secondaryBg  = Color(0xFFE8F4F8);

  // Accent — warm amber  #E8A838
  static const accent       = Color(0xFFE8A838);
  static const accentBg     = Color(0xFFFEF4E1);
  static const accentDark   = Color(0xFFB57D1E);

  // Surfaces
  static const surface       = Color(0xFFF7F9F8);
  static const panel         = Color(0xFFFFFFFF);
  static const panelElevated = Color(0xFFFAFBFA);

  // Text
  static const text1        = Color(0xFF1A2B22);
  static const text2        = Color(0xFF4A5C52);
  static const text3        = Color(0xFF8FA49A);
  static const textInverse  = Color(0xFFFFFFFF);

  // Borders
  static const border       = Color(0xFFD8E5DF);
  static const borderStrong = Color(0xFFB8CFC5);

  // Status
  static const online       = Color(0xFF2C6E49);
  static const warn         = Color(0xFFC87A1A);
  static const warnBg       = Color(0xFFFEF4E1);
  static const error        = Color(0xFFD94040);
  static const errorBg      = Color(0xFFFFDEAEA); // fallback
}

// Exact error/warn bg from CSS
const Color kErrorBg = Color(0xFFFDEAEA);
const Color kWarnBg  = Color(0xFFFEF4E1);

// ── Radii (from CSS) ──────────────────────────────────────────────────────────
const double rSm   = 6;
const double rMd   = 10;
const double rLg   = 16;
const double rXl   = 22;
const double rFull = 999;

// ── Spacing (from CSS --sp-*) ─────────────────────────────────────────────────
const double sp1 = 4;
const double sp2 = 8;
const double sp3 = 12;
const double sp4 = 16;
const double sp5 = 20;
const double sp6 = 24;
const double sp8 = 32;

// ── Shadows (approximate Flutter BoxShadow from CSS --sh-*) ──────────────────
const List<BoxShadow> shXs = [
  BoxShadow(color: Color(0x0F1A2B22), blurRadius: 2, offset: Offset(0, 1)),
];
const List<BoxShadow> shSm = [
  BoxShadow(color: Color(0x141A2B22), blurRadius: 8,  offset: Offset(0, 2)),
  BoxShadow(color: Color(0x0A1A2B22), blurRadius: 2,  offset: Offset(0, 1)),
];
const List<BoxShadow> shMd = [
  BoxShadow(color: Color(0x1A1A2B22), blurRadius: 16, offset: Offset(0, 4)),
  BoxShadow(color: Color(0x0F1A2B22), blurRadius: 4,  offset: Offset(0, 2)),
];

// ── Theme ─────────────────────────────────────────────────────────────────────
ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.primary,
      surface: C.surface,
      brightness: Brightness.light,
    ),
    scaffoldBackgroundColor: C.surface,
    fontFamily: 'PlusJakartaSans',
  );
}
