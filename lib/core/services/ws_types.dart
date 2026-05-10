// lib/core/services/ws_types.dart

class LandmarkPoint {
  final double x, y, z;
  const LandmarkPoint(this.x, this.y, this.z);

  factory LandmarkPoint.fromList(List<dynamic> l) =>
      LandmarkPoint(
        (l[0] as num).toDouble(),
        (l[1] as num).toDouble(),
        (l[2] as num).toDouble(),
      );
}

class HandBbox {
  final double x, y, w, h;
  const HandBbox(this.x, this.y, this.w, this.h);

  factory HandBbox.fromMap(Map<String, dynamic> m) => HandBbox(
        (m['x'] as num).toDouble(),
        (m['y'] as num).toDouble(),
        (m['w'] as num).toDouble(),
        (m['h'] as num).toDouble(),
      );
}

/// A successful "ok" frame from the server.
class WsFrame {
  final String               char;
  final String               rawChar;
  final String               sentence;
  final List<String>         suggestions;
  final bool                 handDetected;
  final List<LandmarkPoint>? landmarks;
  final HandBbox?            bbox;

  const WsFrame({
    required this.char,
    required this.rawChar,
    required this.sentence,
    required this.suggestions,
    required this.handDetected,
    this.landmarks,
    this.bbox,
  });

  factory WsFrame.fromMap(Map<String, dynamic> d) {
    List<LandmarkPoint>? lm;
    if (d['landmarks'] != null) {
      lm = (d['landmarks'] as List)
          .map((l) => LandmarkPoint.fromList(l as List))
          .toList();
    }
    return WsFrame(
      char:         d['char']         ?? '',
      rawChar:      d['raw_char']     ?? '',
      sentence:     d['sentence']     ?? '',
      suggestions:  List<String>.from(d['suggestions'] ?? ['', '', '', '']),
      handDetected: d['hand_detected'] ?? false,
      landmarks:    (d['hand_detected'] == true) ? lm : null,
      bbox:         (d['hand_detected'] == true && d['bbox'] != null)
                    ? HandBbox.fromMap(d['bbox'] as Map<String, dynamic>)
                    : null,
    );
  }
}

class WsError {
  final String code;
  final String message;
  final bool   isWarning; // warn vs error
  const WsError({required this.code, required this.message, required this.isWarning});
}

enum WsStatus { disconnected, connecting, connected, reconnecting }
