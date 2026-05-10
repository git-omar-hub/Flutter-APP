import 'package:flutter/material.dart';
import '../../../../core/services/ws_types.dart';
import '../../../../core/utils/validators.dart';

class SkeletonPainter extends CustomPainter {
  final List<LandmarkPoint>? landmarks;
  final HandBbox?           bbox;
  final bool                 pending;
  final bool                 isMirrored; 

  const SkeletonPainter({
    this.landmarks, 
    this.bbox, 
    this.pending = false, 
    this.isMirrored = true, 
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (landmarks == null || landmarks!.length < 21 || bbox == null) {
      final tp = TextPainter(
        text: TextSpan(
          text: 'no hand detected',
          style: TextStyle(
            color: const Color(0xFF8FA49A).withOpacity(0.55),
            fontSize: 13,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      
      tp.paint(canvas, Offset(
        (size.width  - tp.width)  / 2,
        (size.height - tp.height) / 2,
      ));
      return;
    }

    final bw = bbox!.w * size.width;
    final bh = bbox!.h * size.height;
    final bx = bbox!.x * size.width;
    final by = bbox!.y * size.height;

    Offset toLm(int i) {
      final lm = landmarks![i];
      return Offset(bx + lm.x * bw, by + lm.y * bh);
    }
    final linePaint = Paint()
      ..color       = pending ? const Color(0xD9FFDC32) : const Color(0xD900FF88)
      ..strokeWidth = 2
      ..style       = PaintingStyle.stroke
      ..strokeJoin  = StrokeJoin.round;

    for (final conn in AppConfig.connections) {
      canvas.drawLine(toLm(conn[0]), toLm(conn[1]), linePaint);
    }
    final dotPaint = Paint()
      ..color       = pending ? const Color(0xE6FFA01E) : const Color(0xE6FF5050)
      ..style       = PaintingStyle.fill;

    for (int i = 0; i < 21; i++) {
      canvas.drawCircle(toLm(i), 3.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(SkeletonPainter old) =>
      old.landmarks != landmarks || old.bbox != bbox || old.pending != pending || old.isMirrored != isMirrored;
}


