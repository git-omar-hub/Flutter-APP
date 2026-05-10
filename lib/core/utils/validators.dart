
import 'dart:convert';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
// import 'package:sign_language/core/utils/validators.dart';

class AppConfig {
   AppConfig._();
  static const String baseUrl   = 'http://192.168.0.102:5000';
  static const String wsUrl     = 'ws://192.168.0.102:5000/ws';

  // Frame capture (MUST match React implementation)
  // static const int captureWidth  = 320;
  // static const int captureHeight = 240;
  // static const int jpegQuality   = 85; // ~0.5 JPEG quality in Flutter (0-100)
// التعديل المقترح لزيادة الدقة
static const int captureWidth  = 480; // العرض
static const int captureHeight = 640; // الطول (عشان إحنا Portrait)
static const int jpegQuality   = 85;  // جودة JPEG (80 كافية جداً وبتوفر مساحة)
  // WebSocket (MUST match React constants)
  static const int minSendMs      = 60;    // ≥60 ms between frames (16 fps cap)
  static const int maxReconnectMs = 16000; // max backoff

  // Supported signs
  static const List<String> supportedSigns = [
    'again', 'hello', 'i_love_you', 'me', 'thank_you',
  ];

static const List<List<int>> connections = [
  [0, 1], [1, 2], [2, 3], [3, 4],
  [0, 5], [5, 6], [6, 7], [7, 8],
  [5, 9], [9, 10], [10, 11], [11, 12],
  [9, 13], [13, 14], [14, 15], [15, 16],
  [13, 17], [17, 18], [18, 19], [19, 20],
  [0, 17],
];

}

/// Parameter bundle passed to the background isolate encode function.
/// All fields must be primitive / Uint8List so they are SendPort-safe.
class EncodeParams {
  final int       srcWidth;
  final int       srcHeight;
  final int       dstWidth;      // CaptureWidth  = 320
  final int       dstHeight;     // CaptureHeight = 240
  final int       quality;       // JpegQuality   = 85
  final String    format;        // 'yuv420' | 'bgra8888' | 'jpeg'
  final Uint8List plane0;
  final Uint8List? plane1;
  final Uint8List? plane2;
  final int       p0RowStride;
  final int       p1RowStride;
  final int       uvPixelStride;

  const EncodeParams({
    required this.srcWidth,
    required this.srcHeight,
    required this.dstWidth,
    required this.dstHeight,
    required this.quality,
    required this.format,
    required this.plane0,
    this.plane1,
    this.plane2,
    required this.p0RowStride,
    this.p1RowStride   = 0,
    this.uvPixelStride = 1,
  });
}



class Validators {
  static String? required(String? value) {
    if (value == null || value.trim().isEmpty) return 'This field is required';
    return null;
  }

  static String? signWord(String? value) {
    if (value == null || value.trim().isEmpty) return 'Enter a word';
    final clean = value.trim().toLowerCase().replaceAll(' ', '_');
    if (!AppConfig.supportedSigns.contains(clean)) {
      return 'Supported: ${AppConfig.supportedSigns.join(", ")}';
    }
    return null;
  }

  static bool isValidVideoFile(String path) {
    final ext = path.split('.').last.toLowerCase();
    return ['mp4', 'avi', 'mov', 'webm', 'mkv', 'flv'].contains(ext);
  }
}

class Helpers {
  static String charLabel(String c) {
    if (c == ' ')          return '␣';
    if (c == 'Backspace')  return '⌫';
    if (c == 'next')       return '→';
    return c;
  }

  static String formatConfidence(double c) => '${(c * 100).toStringAsFixed(1)}%';

  static String formatDuration(double seconds) {
    final s = seconds.round();
    if (s < 60) return '${s}s';
    return '${s ~/ 60}m ${s % 60}s';
  }

  static String formatSize(double mb) => '${mb.toStringAsFixed(1)} MB';
}

/// Entry point called by compute().
String? encodeFrame(EncodeParams p) {
  try {
    img.Image? source = _decode(p);
    if (source == null) return null;
    source = img.copyRotate(source, angle: -90);
    final resized = img.copyResize(
      source,
      width:         p.dstWidth,
      height:        p.dstHeight,
      interpolation: img.Interpolation.linear,
    );

    return base64Encode(Uint8List.fromList(img.encodeJpg(resized, quality: p.quality)));
  } catch (_) {
    return null;
  }
}

img.Image? _decode(EncodeParams p) {
  switch (p.format) {
    case 'jpeg':
      return img.decodeJpg(p.plane0);

    case 'bgra8888':
      return img.Image.fromBytes(
        width:       p.srcWidth,
        height:      p.srcHeight,
        bytes:       p.plane0.buffer,
        format:      img.Format.uint8,
        numChannels: 4,
        order:       img.ChannelOrder.bgra,
      );

    default: // yuv420 (Android default) and unknown formats
      if (p.plane1 == null || p.plane2 == null) return null;
      return _yuv420ToRgb(
        p.plane0, p.plane1!, p.plane2!,
        p.srcWidth, p.srcHeight,
        p.p0RowStride, p.p1RowStride, p.uvPixelStride,
      );
  }
}

/// Fast YUV420→RGB: single-pass Uint8List build.
img.Image _yuv420ToRgb(
  Uint8List y, Uint8List u, Uint8List v,
  int w, int h,
  int yStride, int uvStride, int uvPixelStride,
) {
  final rgb = Uint8List(w * h * 3);
  int out = 0;
  for (int row = 0; row < h; row++) {
    for (int col = 0; col < w; col++) {
      final yv  = (y[row * yStride + col] & 0xFF).toDouble();
      final uvi = (row ~/ 2) * uvStride + (col ~/ 2) * uvPixelStride;
      final uv  = ((u[uvi] & 0xFF) - 128).toDouble();
      final vv  = ((v[uvi] & 0xFF) - 128).toDouble();
      rgb[out++] = (yv + 1.370705 * vv).clamp(0, 255).toInt();
      rgb[out++] = (yv - 0.337633 * uv - 0.698001 * vv).clamp(0, 255).toInt();
      rgb[out++] = (yv + 1.732446 * uv).clamp(0, 255).toInt();
    }
  }
  return img.Image.fromBytes(
    width: w, height: h,
    bytes: rgb.buffer,
    format: img.Format.uint8,
    numChannels: 3,
    order: img.ChannelOrder.rgb,
  );
}

