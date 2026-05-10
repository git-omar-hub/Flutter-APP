// lib/features/realtime/presentation/screens/realtime_notifier.dart
//
// ═══════════════════════════════════════════════════════════════════════════
//  CHANGES vs ORIGINAL
// ═══════════════════════════════════════════════════════════════════════════
//
//  • Dependency type changed from WebSocketService → LocalInferenceService
//    (LocalInferenceService is a drop-in replacement with identical API)
//  • All camera, state, skeleton, and recognition logic is UNCHANGED.
//  • Import path updated to point at local_inference_service.dart.
// ═══════════════════════════════════════════════════════════════════════════

import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/services/local_inference_service.dart'; // ← CHANGED
import '../../../../core/services/ws_types.dart';
import '../../../../core/utils/validators.dart';
import 'realtime_state.dart';

class RealtimeNotifier extends ChangeNotifier {
  final LocalInferenceService _ws;          // ← type changed, name kept

  RealtimeNotifier(this._ws) {
    _ws.onFrame = _onWsFrame;
    _ws.onError = _onWsError;
  }

  void stopFrameLoop() {
    _stopStream();
  }

  // ── Fine-grained notifiers ─────────────────────────────────────────────────
  final ValueNotifier<SkeletonState>    skelNotifier  = ValueNotifier(SkeletonState.empty);
  final ValueNotifier<RecognitionState> recogNotifier = ValueNotifier(RecognitionState.empty);

  // ── Camera state ───────────────────────────────────────────────────────────
  CameraController? controller;
  bool cameraActive = false;

  // ── Frame pipeline ─────────────────────────────────────────────────────────
  bool _isSending  = false;
  int  _lastSendMs = 0;

  // Convenience accessor — callers that type-check against LocalInferenceService
  // or WebSocketService both work because LocalInferenceService exposes the same
  // interface fields (status, errors, etc.)
  LocalInferenceService get ws => _ws;

  // ── Camera lifecycle ───────────────────────────────────────────────────────

  Future<void> initCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      debugPrint('[CAM] no cameras available');
      return;
    }

    final desc = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );

    debugPrint('[CAM] using ${desc.name} (${desc.lensDirection.name})');

    controller = CameraController(
      desc,
      ResolutionPreset.low,
      enableAudio: false,
    );

    await controller!.initialize();
    debugPrint('[CAM] initialized ${controller!.value.previewSize}');

    try { await controller!.setFlashMode(FlashMode.off);        } catch (_) {}
    try { await controller!.setExposureMode(ExposureMode.auto); } catch (_) {}
    try { await controller!.setFocusMode(FocusMode.auto);       } catch (_) {}

    await _startStream();
    cameraActive = true;
    notifyListeners();
  }

  Future<void> stopCamera() async {
    await _stopStream();
    await controller?.dispose();
    controller    = null;
    cameraActive  = false;
    _isSending    = false;
    skelNotifier.value = SkeletonState.empty;
    notifyListeners();
    debugPrint('[CAM] stopped');
  }

  Future<void> pauseStream() async {
    if (!cameraActive) return;
    await _stopStream();
  }

  Future<void> resumeStream() async {
    if (!cameraActive) return;
    final ctrl = controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (ctrl.value.isStreamingImages) return;
    await _startStream();
  }

  Future<void> _startStream() async {
    if (controller!.value.isStreamingImages) return;
    await controller!.startImageStream(_onCameraImage);
    debugPrint('[CAM] imageStream started');
  }

  Future<void> _stopStream() async {
    final ctrl = controller;
    if (ctrl == null || !ctrl.value.isStreamingImages) return;
    try { await ctrl.stopImageStream(); } catch (_) {}
  }

  // ── Frame pipeline (UNCHANGED) ─────────────────────────────────────────────

  void _onCameraImage(CameraImage image) {
    if (_ws.status != WsStatus.connected) return;
    if (_isSending) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSendMs < AppConfig.minSendMs) return;

    final params = _buildParams(image);
    if (params == null) return;

    _isSending = true;
    _encodeAndSend(params).whenComplete(() => _isSending = false);
  }

  EncodeParams? _buildParams(CameraImage img) {
    try {
      final fmt = img.format.group;
      final String fmtName;
      if      (fmt == ImageFormatGroup.yuv420)   fmtName = 'yuv420';
      else if (fmt == ImageFormatGroup.bgra8888) fmtName = 'bgra8888';
      else if (fmt == ImageFormatGroup.jpeg)     fmtName = 'jpeg';
      else                                       fmtName = 'yuv420';

      return EncodeParams(
        srcWidth:     img.width,
        srcHeight:    img.height,
        dstWidth:     AppConfig.captureWidth,
        dstHeight:    AppConfig.captureHeight,
        quality:      AppConfig.jpegQuality,
        format:       fmtName,
        plane0:       Uint8List.fromList(img.planes[0].bytes),
        plane1:       img.planes.length > 1 ? Uint8List.fromList(img.planes[1].bytes) : null,
        plane2:       img.planes.length > 2 ? Uint8List.fromList(img.planes[2].bytes) : null,
        p0RowStride:  img.planes[0].bytesPerRow,
        p1RowStride:  img.planes.length > 1 ? img.planes[1].bytesPerRow : 0,
        uvPixelStride: img.planes.length > 1 ? (img.planes[1].bytesPerPixel ?? 1) : 1,
      );
    } catch (e) {
      debugPrint('[CAM] _buildParams error: $e');
      return null;
    }
  }

  Future<void> _encodeAndSend(EncodeParams params) async {
    try {
      final b64 = await compute(encodeFrame, params);
      if (b64 == null) return;

      final sent = _ws.sendFrame(b64);
      if (sent) {
        _lastSendMs = DateTime.now().millisecondsSinceEpoch;
        debugPrint('[SEND] ${b64.length} B64 chars → on-device inference');
      }
    } catch (e) {
      debugPrint('[ERR] encode: $e');
    }
  }

  // ── WS callbacks (UNCHANGED) ───────────────────────────────────────────────

  void _onWsFrame(WsFrame frame) {
    debugPrint('[ACK] char="${frame.char}" raw="${frame.rawChar}" hand=${frame.handDetected}');

    final newRecog = RecognitionState(
      char:        frame.char,
      rawChar:     frame.rawChar,
      sentence:    frame.sentence,
      suggestions: frame.suggestions,
    );
    if (newRecog.differs(recogNotifier.value)) {
      recogNotifier.value = newRecog;
    }

    final newSkel = SkeletonState.compute(
      landmarks:    frame.landmarks,
      bbox:         frame.bbox,
      handDetected: frame.handDetected,
      char:         frame.char,
      rawChar:      frame.rawChar,
    );
    skelNotifier.value = newSkel;
  }

  void _onWsError(WsError err) {
    if (err.code == 'NO_HAND') {
      skelNotifier.value  = SkeletonState.empty;
      final cur = recogNotifier.value;
      recogNotifier.value = RecognitionState(
        char:        cur.char,
        rawChar:     '',
        sentence:    cur.sentence,
        suggestions: cur.suggestions,
      );
    }
  }

  // ── Actions (UNCHANGED) ────────────────────────────────────────────────────

  void applySuggestion(String word) => _ws.sendSuggest(word);

  void clearAll() {
    _ws.sendClear();
    recogNotifier.value = RecognitionState.empty;
    skelNotifier.value  = SkeletonState.empty;
    notifyListeners();
  }

  @override
  void dispose() {
    stopCamera();
    skelNotifier.dispose();
    recogNotifier.dispose();
    super.dispose();
  }
}
