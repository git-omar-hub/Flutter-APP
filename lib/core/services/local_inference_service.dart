// lib/core/services/local_inference_service.dart
//
// Flutter-side bridge to the Kotlin InferencePipeline via MethodChannel.
// Drop-in replacement for WebSocketService — same public API.
// Works on Android only; shows a clear error on other platforms.

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ws_types.dart';

class LocalInferenceService extends ChangeNotifier {

  // ── Public API (identical to WebSocketService) ────────────────────────────

  WsStatus _status = WsStatus.disconnected;
  WsStatus get status => _status;

  final List<WsError> _errors = [];
  List<WsError> get errors => List.unmodifiable(_errors);

  /// Called for every successful inference frame result.
  void Function(WsFrame)? onFrame;

  /// Called for soft per-frame warnings (e.g. NO_HAND).
  void Function(WsError)? onError;

  // ── Internal ──────────────────────────────────────────────────────────────

  static const _channel = MethodChannel('sign_language/inference');

  /// Back-pressure guard — drop frames while a previous one is in flight.
  bool _inflight = false;
  bool _disposed = false;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Initialise the inference pipeline (loads TFLite models).
  Future<void> connect() async {
    if (_status == WsStatus.connected || _status == WsStatus.connecting) return;

    if (!_isAndroid) {
      _pushError(WsError(
        code:      'ANDROID_ONLY',
        message:   'On-device inference only works on a real Android device. '
                   'Run: flutter run -d android',
        isWarning: false,
      ));
      _setStatus(WsStatus.disconnected);
      return;
    }

    _setStatus(WsStatus.connecting);
    await _doInitialize();
  }

  void disconnect() {
    if (_isAndroid) {
      _channel.invokeMethod<void>('dispose').catchError((_) {});
    }
    _setStatus(WsStatus.disconnected);
  }

  // ── Initialization ────────────────────────────────────────────────────────

  Future<void> _doInitialize() async {
    try {
      debugPrint('[LIS] calling initialize()…');
      final ok = await _channel.invokeMethod<bool>('initialize') ?? false;
      if (_disposed) return;

      if (ok) {
        debugPrint('[LIS] ✅ models loaded');
        _errors.removeWhere((e) => e.code == 'INIT_FAILED');
        _setStatus(WsStatus.connected);
      } else {
        _pushError(WsError(
          code: 'INIT_FAILED', message: 'initialize() returned false',
          isWarning: false,
        ));
        _setStatus(WsStatus.disconnected);
      }
    } on MissingPluginException {
      if (_disposed) return;
      _pushError(WsError(
        code:      'ANDROID_ONLY',
        message:   'MethodChannel not registered. Run on a real Android device.',
        isWarning: false,
      ));
      _setStatus(WsStatus.disconnected);
    } on PlatformException catch (e) {
      if (_disposed) return;
      debugPrint('[LIS] PlatformException ${e.code}: ${e.message}');
      _pushError(WsError(
        code:      'INIT_FAILED',
        message:   '[${e.code}] ${e.message ?? "Unknown error"}',
        isWarning: false,
      ));
      _setStatus(WsStatus.disconnected);
    } catch (e) {
      if (_disposed) return;
      debugPrint('[LIS] unexpected error: $e');
      _pushError(WsError(
        code: 'INIT_FAILED', message: e.toString(), isWarning: false,
      ));
      _setStatus(WsStatus.disconnected);
    }
  }

  // ── Frame pipeline ────────────────────────────────────────────────────────

  /// Submit a Base64-encoded JPEG for inference.
  /// Returns false immediately if not connected or a frame is already in flight.
  bool sendFrame(String base64Image) {
    if (_status != WsStatus.connected) return false;
    if (_inflight) return false;
    _inflight = true;
    _processFrame(base64Image).whenComplete(() => _inflight = false);
    return true;
  }

  Future<void> _processFrame(String b64) async {
    try {
      final raw = await _channel.invokeMethod<String>('processFrame', {'image': b64});
      if (raw == null || _disposed) return;
      _handleJson(raw);
    } on PlatformException catch (e) {
      if (_disposed) return;
      _pushError(WsError(
        code: 'INFERENCE_ERROR', message: e.message ?? 'Unknown', isWarning: false,
      ));
    } catch (_) {}
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  void sendSuggest(String word) async {
    if (!_isAndroid) return;
    try {
      final raw = await _channel.invokeMethod<String>('applySuggestion', {'word': word});
      if (raw != null && !_disposed) _handleJson(raw);
    } catch (_) {}
  }

  void sendClear() async {
    if (!_isAndroid) return;
    try {
      final raw = await _channel.invokeMethod<String>('clear');
      if (raw != null && !_disposed) _handleJson(raw);
    } catch (_) {}
  }

  void dismissError(int index) {
    if (index >= 0 && index < _errors.length) {
      _errors.removeAt(index);
      notifyListeners();
    }
  }

  // ── JSON parsing ──────────────────────────────────────────────────────────

  void _handleJson(String raw) {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final type = (data['type'] as String?) ?? 'ok';

      switch (type) {
        case 'error':
          _pushError(WsError(
            code:      (data['code']    as String?) ?? 'ERR',
            message:   (data['message'] as String?) ?? '',
            isWarning: false,
          ));

        case 'warning':
          if (data['code'] == 'NO_HAND') {
            onError?.call(WsError(code: 'NO_HAND', message: '', isWarning: true));
          } else {
            _pushError(WsError(
              code:      (data['code']    as String?) ?? 'WARN',
              message:   (data['message'] as String?) ?? '',
              isWarning: true,
            ));
          }

        default:
          onFrame?.call(WsFrame.fromMap(data));
          notifyListeners();
      }
    } catch (e) {
      _pushError(WsError(
        code: 'PARSE_ERROR', message: 'JSON parse error: $e', isWarning: false,
      ));
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  void _setStatus(WsStatus s) {
    if (_status == s) return;
    _status = s;
    if (!_disposed) notifyListeners();
  }

  void _pushError(WsError e) {
    _errors.add(e);
    if (_errors.length > 4) _errors.removeAt(0);
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    disconnect();
    super.dispose();
  }
}
