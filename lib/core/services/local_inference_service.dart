// lib/core/services/local_inference_service.dart
//
// Drop-in replacement for WebSocketService.
// Communicates with LocalInferenceService.kt via MethodChannel on Android.
// On non-Android platforms it surfaces a clear error rather than crashing.

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ws_types.dart';

class LocalInferenceService extends ChangeNotifier {
  // ── Public state (mirrors WebSocketService) ────────────────────────────────
  WsStatus _status = WsStatus.disconnected;
  WsStatus get status => _status;

  final List<WsError> _errors = [];
  List<WsError> get errors => List.unmodifiable(_errors);

  /// Called for every recognised frame result.
  void Function(WsFrame)? onFrame;

  /// Called for soft warnings (e.g. NO_HAND) that don't reach the error list.
  void Function(WsError)? onError;

  // ── Internal ───────────────────────────────────────────────────────────────
  static const _channel = MethodChannel('sign_language/inference');

  /// Back-pressure guard: don't queue a second frame while the first is in flight.
  bool _waitingForAck = false;
  bool _disposed      = false;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  /// Load models. Must be called before [sendFrame].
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
    await _initialize();
  }

  /// Release models and reset state.
  void disconnect() {
    if (_isAndroid) {
      _channel.invokeMethod<void>('dispose').catchError((_) {});
    }
    _setStatus(WsStatus.disconnected);
  }

  // ── Model initialisation ───────────────────────────────────────────────────

  Future<void> _initialize() async {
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
          code:      'INIT_FAILED',
          message:   'Model loading returned false',
          isWarning: false,
        ));
        _setStatus(WsStatus.disconnected);
      }
    } on MissingPluginException catch (e) {
      if (_disposed) return;
      debugPrint('[LIS] MissingPluginException: $e');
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
        code:      'INIT_FAILED',
        message:   e.toString(),
        isWarning: false,
      ));
      _setStatus(WsStatus.disconnected);
    }
  }

  // ── Frame pipeline ─────────────────────────────────────────────────────────

  /// Submit a Base64-encoded JPEG for inference.
  /// Returns false immediately if not connected or a frame is already in flight.
  bool sendFrame(String base64Image) {
    if (_status != WsStatus.connected) return false;
    if (_waitingForAck) return false;
    _waitingForAck = true;
    _invokeFrame(base64Image).whenComplete(() => _waitingForAck = false);
    return true;
  }

  Future<void> _invokeFrame(String b64) async {
    try {
      final raw = await _channel.invokeMethod<String>('processFrame', {'image': b64});
      if (raw == null || _disposed) return;
      _handleJson(raw);
    } on PlatformException catch (e) {
      if (_disposed) return;
      _pushError(WsError(
        code:      'INFERENCE_ERROR',
        message:   e.message ?? 'Unknown',
        isWarning: false,
      ));
    } catch (_) {}
  }

  // ── Actions ────────────────────────────────────────────────────────────────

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

  // ── JSON parsing ───────────────────────────────────────────────────────────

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
        code:      'PARSE_ERROR',
        message:   'Failed to parse response: $e',
        isWarning: false,
      ));
    }
  }

  // ── Internal helpers ───────────────────────────────────────────────────────

  void _setStatus(WsStatus s) {
    if (_status == s) return;
    _status = s;
    if (!_disposed) notifyListeners();
  }

  /// Caps the error list at 4 items (oldest dropped first).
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
