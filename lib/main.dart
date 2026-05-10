// lib/main.dart
//
// ═══════════════════════════════════════════════════════════════════════════
//  CHANGES vs ORIGINAL
// ═══════════════════════════════════════════════════════════════════════════
//
//  • Removed the MultiProvider wrapper around SignLanguageApp.
//    AppShell (inside SignLanguageApp) already owns and provides
//    LocalInferenceService and RealtimeNotifier via its own MultiProvider.
//    Having a second, outer MultiProvider created stale, disconnected
//    instances that were never used — causing the screen to always read
//    the wrong (outer) provider.
//
//  • Import of local_inference_service.dart removed from main.dart
//    (no longer needed here — AppShell handles service creation).
//
//  • Import of realtime_notifier.dart removed from main.dart for same reason.
//
//  • UrlStorage.load() / AppConfig URL fallback kept — baseUrl is still
//    used by ApiService (REST calls on other screens).
//
//  • SystemChrome orientation + overlay style UNCHANGED.
//
//  • All other screens, navigation, themes UNCHANGED.
// ═══════════════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/utils/url_storage.dart';
import 'core/utils/validators.dart';
import 'shared/theme/R_app_theme.dart';
import 'shared/widgets/app_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load persisted URLs — baseUrl drives ApiService (REST), wsUrl is kept
  // in storage for settings UI backward-compat but no longer drives WS.
  final saved          = await UrlStorage.load();
  final initialBaseUrl = saved.baseUrl ?? AppConfig.baseUrl;
  final initialWsUrl   = saved.wsUrl   ?? AppConfig.wsUrl;

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor:          Colors.transparent,
    statusBarBrightness:     Brightness.light,
    statusBarIconBrightness: Brightness.dark,
  ));

  runApp(SignLanguageApp(
    initialBaseUrl: initialBaseUrl,
    initialWsUrl:   initialWsUrl,
  ));
}

class SignLanguageApp extends StatelessWidget {
  final String initialBaseUrl;
  final String initialWsUrl;

  const SignLanguageApp({
    super.key,
    required this.initialBaseUrl,
    required this.initialWsUrl,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title:                      'HandSign → TEXT',
      debugShowCheckedModeBanner: false,
      theme:                      buildTheme(),
      home: AppShell(
        initialBaseUrl: initialBaseUrl,
        initialWsUrl:   initialWsUrl,
      ),
    );
  }
}
