// lib/core/utils/url_storage.dart
//
// Persists the user's custom server URLs using shared_preferences.
// Called by AppShell on start (load) and on save (write).
// Zero logic — only read/write.
 
import 'package:shared_preferences/shared_preferences.dart';
 
class UrlStorage {
  static const _keyBase = 'server_base_url';
  static const _keyWs   = 'server_ws_url';
 
  /// Load persisted URLs.  Returns null for each field if never saved.
  static Future<({String? baseUrl, String? wsUrl})> load() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      baseUrl: prefs.getString(_keyBase),
      wsUrl:   prefs.getString(_keyWs),
    );
  }
 
  /// Persist new URLs.
  static Future<void> save(String baseUrl, String wsUrl) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBase, baseUrl);
    await prefs.setString(_keyWs,   wsUrl);
  }
}
 