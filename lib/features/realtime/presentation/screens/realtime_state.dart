// lib/features/realtime/presentation/screens/realtime_state.dart
//
// Value-object state bags.  Immutable snapshots passed to ValueNotifiers
// so each widget subscribes only to the slice it needs.

import '../../../../core/services/ws_types.dart';
import '../../../../core/utils/validators.dart';


// ── BadgeState (mirrors React badgeBorderClass logic) ─────────────────────────
enum BadgeState {
  stable,   // handDetected && char != ""   → char-badge-stable
  pending,  // handDetected && char == ""   → char-badge-pending
  idle,     //                               → char-badge-idle
}

// ── SkeletonState (skeleton panel + char badge) ───────────────────────────────
class SkeletonState {
  final List<LandmarkPoint>? landmarks;
  final HandBbox?            bbox;
  final bool                 handDetected;
  final bool                 pendingGesture; // rawChar != "" && char == "" && handDetected
  final String               badgeLabel;    // charLabel result
  final BadgeState           badgeState;

  const SkeletonState({
    this.landmarks,
    this.bbox,
    this.handDetected   = false,
    this.pendingGesture = false,
    this.badgeLabel     = '·',
    this.badgeState     = BadgeState.idle,
  });

  static SkeletonState get empty => const SkeletonState();

  static SkeletonState compute({
    required List<LandmarkPoint>? landmarks,
    required HandBbox? bbox,
    required bool handDetected,
    required String char,
    required String rawChar,
  }) {
    final pending = rawChar.isNotEmpty && char.isEmpty && handDetected;
    final label   = char.isNotEmpty
        ? Helpers.charLabel(char)
        : (handDetected && rawChar.isNotEmpty ? Helpers.charLabel(rawChar) : '·');
    final state   = handDetected && char.isNotEmpty
        ? BadgeState.stable
        : handDetected
        ? BadgeState.pending
        : BadgeState.idle;
    return SkeletonState(
      landmarks:      handDetected ? landmarks : null,
      bbox:           handDetected ? bbox      : null,
      handDetected:   handDetected,
      pendingGesture: pending,
      badgeLabel:     label,
      badgeState:     state,
    );
  }
}

// ── RecognitionState (sentence box + suggestion row) ─────────────────────────
class RecognitionState {
  final String       char;
  final String       rawChar;
  final String       sentence;
  final List<String> suggestions;

  const RecognitionState({
    this.char        = '',
    this.rawChar     = '',
    this.sentence    = '',
    this.suggestions = const ['', '', '', ''],
  });

  static RecognitionState get empty => const RecognitionState();

  // FIX-2: trim for empty check, preserve raw for display
  bool   get sentenceIsEmpty => sentence.trim().isEmpty;
  String get sentenceDisplay => sentence;

  bool differs(RecognitionState o) =>
      o.char        != char        ||
      o.rawChar     != rawChar     ||
      o.sentence    != sentence    ||
      o.suggestions != suggestions;
}
