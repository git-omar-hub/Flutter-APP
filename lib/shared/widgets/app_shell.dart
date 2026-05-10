// lib/shared/widgets/app_shell.dart
//
// ═══════════════════════════════════════════════════════════════════════════
//  CHANGES vs ORIGINAL
// ═══════════════════════════════════════════════════════════════════════════
//
//  • Import websocket_service.dart  → local_inference_service.dart
//  • Field type  WebSocketService   → LocalInferenceService  (name: _ws kept
//    so that downstream callsites (_ws.disconnect etc.) compile unchanged)
//  • _buildServices(): WebSocketService(wsUrl:…) → LocalInferenceService()
//    (no URL arg — inference is on-device)
//  • _onSettingsSaved(): _ws.disconnect() still works (same method exists on
//    LocalInferenceService via its dispose/disconnect API)
//  • MultiProvider: ChangeNotifierProvider.value(value: _ws) kept — the type
//    is now LocalInferenceService, which is what realtime_screen.dart reads
//  • SettingsScreen still receives baseUrl/wsUrl for the REST API settings;
//    the WS URL field in settings now has no effect on inference but is kept
//    for backward-compat with the UI (user can still save it, it persists,
//    ApiService still uses baseUrl)
//  • RealtimeConfig InheritedWidget now shows "on-device" instead of a live
//    WS URL string — wsUrl field type/name kept for API compatibility
//  • ALL other screens (System, Info, Translation, Videos, Courses, Admin,
//    Dev), navigation, FAB, bottom bar — COMPLETELY UNCHANGED
// ═══════════════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/validators.dart';
import '../../core/utils/url_storage.dart';
import '../../core/services/api_service.dart';
import '../../core/services/local_inference_service.dart';   // ← CHANGED
import '../../features/admin/presentation/screens/admin_screen.dart';
import '../../features/courses/presentation/screens/courses_screen.dart';
import '../../features/development/presentation/screens/development_screen.dart';
import '../../features/info/presentation/screens/info_screen.dart';
import '../../features/realtime/presentation/screens/realtime_notifier.dart';
import '../../features/realtime/presentation/screens/realtime_screen.dart';
import '../../features/system/presentation/screens/settings_screen.dart';
import '../../features/system/presentation/screens/system_screen.dart';
import '../../features/translation/presentation/screens/translation_screen.dart';
import '../../features/videos/presentation/screens/videos_screen.dart';
import '../theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  RealtimeConfig InheritedWidget
//  Passes a display string down to realtime_screen.dart for the legend footer.
//  wsUrl field is kept so existing callsites (RealtimeConfig.of(ctx)?.wsUrl)
//  compile without change; the value is now a static label, not a live URL.
// ─────────────────────────────────────────────────────────────────────────────

class RealtimeConfig extends InheritedWidget {
  final String wsUrl;   // kept for API compat — now contains "on-device" label
  const RealtimeConfig({super.key, required this.wsUrl, required super.child});

  static RealtimeConfig? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RealtimeConfig>();

  @override
  bool updateShouldNotify(RealtimeConfig old) => old.wsUrl != wsUrl;
}

// ─────────────────────────────────────────────────────────────────────────────
//  AppShell
// ─────────────────────────────────────────────────────────────────────────────

class AppShell extends StatefulWidget {
  final String initialBaseUrl;
  final String initialWsUrl;

  const AppShell({
    super.key,
    required this.initialBaseUrl,
    required this.initialWsUrl,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  late String _baseUrl;
  late String _wsUrl;

  late ApiService            _api;
  late LocalInferenceService _ws;       // ← type changed; name kept
  late RealtimeNotifier      _realtime;

  // Incrementing this forces a fresh RealtimeScreen state after URL change
  int _realtimeKey = 0;

  @override
  void initState() {
    super.initState();
    _baseUrl = widget.initialBaseUrl;
    _wsUrl   = widget.initialWsUrl;
    _buildServices();
  }

  // ── Service lifecycle ──────────────────────────────────────────────────────

  void _buildServices() {
    _api      = ApiService(baseUrl: _baseUrl);
    _ws       = LocalInferenceService();          // ← no URL needed
    _realtime = RealtimeNotifier(_ws);
  }

  // Tear down old services, persist baseUrl (for REST), rebuild
  Future<void> _onSettingsSaved(String baseUrl, String wsUrl) async {
    // 1. Stop old instances cleanly
    _ws.disconnect();
    _realtime.stopFrameLoop();
    _realtime.dispose();

    // 2. Persist to local storage (baseUrl still used by ApiService / REST)
    await UrlStorage.save(baseUrl, wsUrl);

    // 3. Rebuild with new base URL; increment key so RealtimeScreen resets
    setState(() {
      _baseUrl = baseUrl;
      _wsUrl   = wsUrl;
      _realtimeKey++;
      _buildServices();
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('API server updated → $baseUrl'),
          backgroundColor: AppColors.online,
          behavior:        SnackBarBehavior.floating,
          duration:        const Duration(seconds: 3),
        ),
      );
    }
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          currentBaseUrl: _baseUrl,
          currentWsUrl:   _wsUrl,
          onSave:         _onSettingsSaved,
        ),
      ),
    );
  }

  // ── Nav items (UNCHANGED) ──────────────────────────────────────────────────

  static const _navItems = [
    _NavItem(icon: Icons.sign_language, label: 'Live'),
    _NavItem(icon: Icons.cloud_done,    label: 'System'),
    _NavItem(icon: Icons.info_outline,  label: 'Info'),
    _NavItem(icon: Icons.translate,     label: 'Translate'),
    _NavItem(icon: Icons.video_library, label: 'Videos'),
    _NavItem(icon: Icons.school,        label: 'Courses'),
    _NavItem(icon: Icons.bar_chart,     label: 'Admin'),
    _NavItem(icon: Icons.science,       label: 'Dev'),
  ];

  Widget _buildScreen(int index) {
    switch (index) {
      case 0:  return RealtimeScreen(key: ValueKey(_realtimeKey));
      case 1:  return SystemScreen(api: _api);
      case 2:  return InfoScreen(api: _api);
      case 3:  return TranslationScreen(api: _api);
      case 4:  return VideosScreen(api: _api);
      case 5:  return CoursesScreen(api: _api);
      case 6:  return AdminScreen(api: _api);
      case 7:  return DevelopmentScreen(api: _api);
      default: return RealtimeScreen(key: ValueKey(_realtimeKey));
    }
  }

  static const double _navBarHeight = 60;

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return MultiProvider(
      providers: [
        // Expose LocalInferenceService under its own type AND under the alias
        // that realtime_screen.dart reads via context.read<LocalInferenceService>()
        ChangeNotifierProvider.value(value: _ws),
        ChangeNotifierProvider.value(value: _realtime),
      ],
      // Pass display label down to _GestureLegend in realtime_screen
      child: RealtimeConfig(
        wsUrl: 'on-device · MediaPipe + TFLite',   // ← static label, not URL
        child: Scaffold(
          body: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (child, animation) =>
                          FadeTransition(opacity: animation, child: child),
                      child: KeyedSubtree(
                        key:   ValueKey(_selectedIndex),
                        child: _buildScreen(_selectedIndex),
                      ),
                    ),
                  ),
                  _BottomBar(
                    items:         _navItems,
                    selectedIndex: _selectedIndex,
                    onTap:         (i) => setState(() => _selectedIndex = i),
                  ),
                ],
              ),

              // Settings FAB — bottom-right, above nav bar (UNCHANGED position)
              Positioned(
                right:  16,
                bottom: bottomInset + _navBarHeight,
                child: FloatingActionButton.small(
                  heroTag:         'settings_fab',
                  onPressed:       _openSettings,
                  backgroundColor: AppColors.primary,
                  elevation:       4,
                  tooltip:         'Settings — change server URL',
                  child: const Icon(Icons.settings, color: Colors.white, size: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _ws.disconnect();
    _realtime.dispose();
    super.dispose();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Bottom navigation bar  (UNCHANGED)
// ─────────────────────────────────────────────────────────────────────────────

class _NavItem {
  final IconData icon;
  final String   label;
  const _NavItem({required this.icon, required this.label});
}

class _BottomBar extends StatelessWidget {
  final List<_NavItem>    items;
  final int               selectedIndex;
  final ValueChanged<int> onTap;

  const _BottomBar({
    required this.items,
    required this.selectedIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border(top: BorderSide(color: AppColors.borderLight)),
        boxShadow: [
          BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, -2)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: items.asMap().entries.map((e) {
                final i        = e.key;
                final item     = e.value;
                final selected = i == selectedIndex;

                return GestureDetector(
                  onTap:    () => onTap(i),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width:   80,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? AppColors.primary.withOpacity(0.12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Icon(
                            item.icon,
                            size:  22,
                            color: selected ? AppColors.primary : AppColors.textHint,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.label,
                          style: TextStyle(
                            fontSize:   10,
                            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected ? AppColors.primary : AppColors.textHint,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}
