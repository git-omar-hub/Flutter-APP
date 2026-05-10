// lib/features/realtime/presentation/screens/realtime_screen.dart
//
// ═══════════════════════════════════════════════════════════════════════════
//  CHANGES vs ORIGINAL
// ═══════════════════════════════════════════════════════════════════════════
//
//  • Import WebSocketService → LocalInferenceService
//  • _boot() calls _ws.connect() via RealtimeNotifier.ws (no direct WS ref)
//  • didUpdateWidget guard checks LocalInferenceService status
//  • _StatusBadge / _GestureLegend now read LocalInferenceService
//  • ALL UI widgets, layout, styling, camera mirror, skeleton painter —
//    COMPLETELY UNCHANGED.
//  • The subtitle label changed from "WEBSOCKET" to "ON-DEVICE" to reflect
//    the new architecture (only cosmetic, no logic change).
// ═══════════════════════════════════════════════════════════════════════════

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';

import '../../../../core/services/local_inference_service.dart'; // ← CHANGED
import '../../../../core/services/ws_types.dart';
import '../../../../core/utils/validators.dart';
import '../../../../shared/theme/R_app_theme.dart';
import '../../../../shared/widgets/app_shell.dart';
import '../widgets/skeleton_painter.dart';
import 'realtime_notifier.dart';
import 'realtime_state.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Screen
// ─────────────────────────────────────────────────────────────────────────────

class RealtimeScreen extends StatefulWidget {
  const RealtimeScreen({super.key});

  @override
  State<RealtimeScreen> createState() => _RealtimeScreenState();
}

class _RealtimeScreenState extends State<RealtimeScreen>
    with WidgetsBindingObserver {
  final _tts    = FlutterTts();
  bool  _booted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  @override
  void didUpdateWidget(RealtimeScreen old) {
    super.didUpdateWidget(old);
    final newNotifier = context.read<RealtimeNotifier>();
    if (_booted && newNotifier.ws.status == WsStatus.disconnected) {
      _booted = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
    }
  }

  Future<void> _boot() async {
    if (_booted) return;
    _booted = true;
    if (!mounted) return;
    // connect() on LocalInferenceService loads the on-device model
    await context.read<LocalInferenceService>().connect();
    await context.read<RealtimeNotifier>().initCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (!mounted) return;
    final n = context.read<RealtimeNotifier>();
    if (s == AppLifecycleState.paused)  n.pauseStream();
    if (s == AppLifecycleState.resumed) n.resumeStream();
  }

  Future<void> _speak(String text) async {
    if (text.trim().isEmpty) return;
    await _tts.stop();
    await _tts.speak(text);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            final w        = constraints.maxWidth;
            final isMobile = w <= 480;
            final isNarrow = w <= 900;
            return _AppBody(
              isMobile: isMobile,
              isNarrow: isNarrow,
              onSpeak: () => _speak(
                context.read<RealtimeNotifier>().recogNotifier.value.sentence,
              ),
            );
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  App body  (UNCHANGED)
// ─────────────────────────────────────────────────────────────────────────────

class _AppBody extends StatelessWidget {
  final bool isMobile;
  final bool isNarrow;
  final VoidCallback onSpeak;

  const _AppBody({
    required this.isMobile,
    required this.isNarrow,
    required this.onSpeak,
  });

  @override
  Widget build(BuildContext context) {
    final hPad = isMobile ? sp3 : isNarrow ? sp4 : sp5;
    final vPad = isMobile ? sp3 : sp8;
    final gap  = isMobile ? sp4 : sp5;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Header(),
          SizedBox(height: gap),
          // ── Error banner now reads LocalInferenceService ───────────────
          Selector<LocalInferenceService, List<WsError>>(
            selector: (_, svc) => svc.errors,
            builder: (_, errors, __) => errors.isEmpty
                ? const SizedBox.shrink()
                : _ErrorBanner(
                    errors:    errors,
                    onDismiss: (i) =>
                        context.read<LocalInferenceService>().dismissError(i),
                  ),
          ),
          SizedBox(height: gap),
          isNarrow
              ? Column(children: [
                  _CameraPanel(),
                  SizedBox(height: sp3),
                  _SkeletonPanelWidget(),
                ])
              : Row(children: [
                  Expanded(child: _CameraPanel()),
                  SizedBox(width: sp4),
                  Expanded(child: _SkeletonPanelWidget()),
                ]),
          SizedBox(height: gap),
          _ControlsRow(isMobile: isMobile, isNarrow: isNarrow, onSpeak: onSpeak),
          SizedBox(height: gap),
          const _GestureLegend(),
        ],
      ),
    ).animate().fadeIn(duration: 400.ms, curve: Curves.easeOut);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Header  (label updated: WEBSOCKET → ON-DEVICE)
// ─────────────────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    text: const TextSpan(
                      style: TextStyle(
                        fontSize:     26,
                        fontWeight:   FontWeight.w800,
                        letterSpacing: -0.5,
                        color:        C.text1,
                        fontFamily:   'PlusJakartaSans',
                      ),
                      children: [
                        TextSpan(text: 'Hand'),
                        TextSpan(
                          text:  'Sign',
                          style: TextStyle(color: C.primary),
                        ),
                        TextSpan(
                          text:  ' → TEXT',
                          style: TextStyle(
                            color:      C.text3,
                            fontSize:   14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'REAL-TIME ASL · ON-DEVICE · OMAR ELBASTY', // ← label only
                    style: TextStyle(
                      fontSize:     10,
                      color:        C.text3,
                      letterSpacing: 1.4,
                      fontWeight:   FontWeight.w500,
                      fontFamily:   'DMMonoRegular',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: sp3),
            Selector<LocalInferenceService, WsStatus>(
              selector: (_, svc) => svc.status,
              builder:  (_, status, __) => _StatusBadge(status: status),
            ),
          ],
        ),
        const SizedBox(height: sp5),
        const Divider(height: 1, thickness: 1.5, color: C.border),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Status badge  (UNCHANGED logic, reads LocalInferenceService.status)
// ─────────────────────────────────────────────────────────────────────────────

class _StatusBadge extends StatelessWidget {
  final WsStatus status;
  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color  colour;
    final Color  bg;
    final Color  borderCol;

    switch (status) {
      case WsStatus.reconnecting:
        label     = 'LOADING';
        colour    = const Color(0xFFC87A1A);
        bg        = const Color(0xFFFEF4E1);
        borderCol = const Color(0x4DC87A1A);
      case WsStatus.connected:
        label     = 'LIVE';
        colour    = const Color(0xFF2C6E49);
        bg        = const Color(0xFFEAF4EE);
        borderCol = const Color(0x472C6E49);
      case WsStatus.connecting:
        label     = 'INIT…';
        colour    = const Color(0xFFC87A1A);
        bg        = const Color(0xFFFEF4E1);
        borderCol = const Color(0x4DC87A1A);
      default:
        label     = 'OFFLINE';
        colour    = const Color(0xFFD94040);
        bg        = const Color(0xFFFDEAEA);
        borderCol = const Color(0x47D94040);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color:        bg,
        borderRadius: BorderRadius.circular(rFull),
        border:       Border.all(color: borderCol, width: 1.5),
        boxShadow:    shXs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PulseDot(
            color:   colour,
            animate: status == WsStatus.connected || status == WsStatus.connecting,
          ),
          const SizedBox(width: sp2),
          Text(
            label,
            style: TextStyle(
              fontSize:     11.5,
              color:        colour,
              fontWeight:   FontWeight.w500,
              letterSpacing: 0.7,
              fontFamily:   'DMMonoRegular',
            ),
          ),
        ],
      ),
    );
  }
}

class _PulseDot extends StatelessWidget {
  final Color color;
  final bool  animate;
  const _PulseDot({required this.color, required this.animate});

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 7, height: 7,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    if (!animate) return dot;
    return dot
        .animate(onPlay: (c) => c.repeat())
        .custom(
          duration: 1500.ms,
          builder: (ctx, value, child) => Opacity(
            opacity: value < 0.5 ? 1.0 - value : value,
            child:   Transform.scale(
              scale: value < 0.5 ? 1.0 - 0.15 * value : 0.85 + 0.15 * value,
              child: child,
            ),
          ),
        );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Error banner  (UNCHANGED)
// ─────────────────────────────────────────────────────────────────────────────

class _ErrorBanner extends StatelessWidget {
  final List<WsError>      errors;
  final void Function(int) onDismiss;

  const _ErrorBanner({required this.errors, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: errors.asMap().entries.map((e) {
        final err  = e.value;
        final bg   = err.isWarning ? kWarnBg  : kErrorBg;
        final col  = err.isWarning ? C.warn   : C.error;
        final bord = err.isWarning
            ? const Color(0x4DC87A1A)
            : const Color(0x4DD94040);
        return Dismissible(
          key:         Key('${err.code}_${e.key}'),
          onDismissed: (_) => onDismiss(e.key),
          child: Container(
            margin:  const EdgeInsets.only(bottom: sp2),
            padding: const EdgeInsets.symmetric(horizontal: sp4, vertical: 10),
            decoration: BoxDecoration(
              color:        bg,
              borderRadius: BorderRadius.circular(rMd),
              border:       Border.all(color: bord, width: 1.5),
              boxShadow:    shXs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: TextStyle(
                        fontSize:   13,
                        color:      col,
                        fontFamily: 'DMMonoRegular',
                        height:     1.5,
                      ),
                      children: [
                        TextSpan(
                          text:  '[${err.code}] ',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: err.message),
                      ],
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => onDismiss(e.key),
                  child: Padding(
                    padding: const EdgeInsets.only(left: sp2),
                    child: Text(
                      '✕',
                      style: TextStyle(
                        fontSize: 16, color: col.withOpacity(0.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ).animate().fadeIn(duration: 200.ms).slideY(begin: 0.1),
        );
      }).toList(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Camera panel  (UNCHANGED)
// ─────────────────────────────────────────────────────────────────────────────

class _CameraPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Consumer<RealtimeNotifier>(
      builder: (_, n, __) => _Panel(
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (n.controller != null && n.controller!.value.isInitialized)
                RepaintBoundary(
                  child: _MirroredCameraPreview(controller: n.controller!),
                )
              else
                _CameraInactive(starting: n.cameraActive),

              const Positioned(top: 12, left: 14, child: _PanelLabel('CAMERA')),

              if (n.cameraActive)
                Positioned(top: 12, right: 12, child: _LiveBadge()),
            ],
          ),
        ),
      ),
    );
  }
}

class _MirroredCameraPreview extends StatelessWidget {
  final CameraController controller;
  const _MirroredCameraPreview({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()..scale(1.0, 1.0, 1.0),
      child: CameraPreview(controller),
    );
  }
}

class _CameraInactive extends StatelessWidget {
  final bool starting;
  const _CameraInactive({required this.starting});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end:   Alignment.bottomRight,
          colors: [Color(0xFFEEF5F1), Color(0xFFE2EDE7)],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '◫',
            style: TextStyle(fontSize: 40, color: C.text3.withOpacity(0.18)),
          ),
          const SizedBox(height: sp3),
          Text(
            starting ? 'STARTING…' : 'CAMERA INACTIVE',
            style: const TextStyle(
              color:        C.text3,
              fontSize:     11,
              letterSpacing: 1.4,
              fontWeight:   FontWeight.w500,
              fontFamily:   'DMMonoRegular',
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color:        const Color(0xE62C6E49),
        borderRadius: BorderRadius.circular(rFull),
        boxShadow: const [
          BoxShadow(color: Color(0x662C6E49), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: const Text(
        '● LIVE',
        style: TextStyle(
          color:        Colors.white,
          fontSize:     10,
          fontWeight:   FontWeight.w500,
          letterSpacing: 0.8,
          fontFamily:   'DMMonoRegular',
        ),
      ),
    ).animate().fadeIn(duration: 250.ms).slideY(begin: 0.1);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Skeleton panel  (UNCHANGED)
// ─────────────────────────────────────────────────────────────────────────────

class _SkeletonPanelWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final notifier = context.read<RealtimeNotifier>();
    return _Panel(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end:   Alignment.bottomRight,
        colors: [Color(0xFFF0F6F3), Color(0xFFE6EFEA)],
      ),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: ValueListenableBuilder<SkeletonState>(
          valueListenable: notifier.skelNotifier,
          builder: (_, skel, __) => Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: SkeletonPainter(
                    landmarks: skel.landmarks,
                    bbox:      skel.bbox,
                    pending:   skel.pendingGesture,
                  ),
                ),
              ),
              const Positioned(top: 12, left: 14, child: _PanelLabel('SKELETON')),
              if (skel.pendingGesture)
                Positioned(
                  bottom: 14, left: 0, right: 0,
                  child: Center(child: _PendingHint(label: skel.badgeLabel)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PendingHint extends StatelessWidget {
  final String label;
  const _PendingHint({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color:        Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(rFull),
        border:       Border.all(color: const Color(0x72E8A838), width: 1.5),
        boxShadow: const [
          BoxShadow(color: Color(0x33E8A838), blurRadius: 12, offset: Offset(0, 2)),
        ],
      ),
      child: Text(
        'HOLD: $label',
        style: const TextStyle(
          fontSize:     11,
          fontWeight:   FontWeight.w500,
          color:        C.accentDark,
          letterSpacing: 0.8,
          fontFamily:   'DMMonoRegular',
        ),
      ),
    )
        .animate(onPlay: (c) => c.repeat(reverse: true))
        .custom(
          duration: 900.ms,
          builder:  (_, v, child) =>
              Opacity(opacity: 0.55 + 0.45 * v, child: child),
        );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Controls row  (UNCHANGED)
// ─────────────────────────────────────────────────────────────────────────────

class _ControlsRow extends StatelessWidget {
  final bool         isMobile;
  final bool         isNarrow;
  final VoidCallback onSpeak;

  const _ControlsRow({
    required this.isMobile,
    required this.isNarrow,
    required this.onSpeak,
  });

  @override
  Widget build(BuildContext context) {
    final notifier  = context.read<RealtimeNotifier>();
    final badgeSize = isMobile ? 72.0 : isNarrow ? 80.0 : 88.0;

    if (isNarrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueListenableBuilder<SkeletonState>(
                valueListenable: notifier.skelNotifier,
                builder: (_, skel, __) =>
                    _CharBadge(state: skel, size: badgeSize),
              ),
              const SizedBox(width: sp3),
              Expanded(
                child: ValueListenableBuilder<RecognitionState>(
                  valueListenable: notifier.recogNotifier,
                  builder: (_, recog, __) => _CenterColumn(
                    state:     recog,
                    isMobile:  isMobile,
                    onSuggest: notifier.applySuggestion,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: sp3),
          _ActionsRow(notifier: notifier, onSpeak: onSpeak, fullWidth: true),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ValueListenableBuilder<SkeletonState>(
          valueListenable: notifier.skelNotifier,
          builder: (_, skel, __) => _CharBadge(state: skel, size: badgeSize),
        ),
        const SizedBox(width: sp4),
        Expanded(
          child: ValueListenableBuilder<RecognitionState>(
            valueListenable: notifier.recogNotifier,
            builder: (_, recog, __) => _CenterColumn(
              state:     recog,
              isMobile:  false,
              onSuggest: notifier.applySuggestion,
            ),
          ),
        ),
        const SizedBox(width: sp4),
        _ActionsColumn(notifier: notifier, onSpeak: onSpeak),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Char badge, Center column, Actions — ALL UNCHANGED
// ─────────────────────────────────────────────────────────────────────────────

class _CharBadge extends StatelessWidget {
  final SkeletonState state;
  final double        size;

  const _CharBadge({required this.state, required this.size});

  @override
  Widget build(BuildContext context) {
    final Color           borderColor;
    final List<BoxShadow> shadow;

    switch (state.badgeState) {
      case BadgeState.stable:
        borderColor = C.primary;
        shadow      = [...shSm, BoxShadow(color: C.primaryBg, spreadRadius: 4, blurRadius: 0)];
      case BadgeState.pending:
        borderColor = C.accent;
        shadow      = [...shSm, BoxShadow(color: C.accentBg, spreadRadius: 4, blurRadius: 0)];
      case BadgeState.idle:
        borderColor = C.border;
        shadow      = shSm;
    }

    final label  = state.badgeLabel;
    final double symSize =
        label.length > 1 ? 18 : label == '·' ? 26 : 38;
    final scale  = size / 88;

    final Color symColor;
    switch (state.badgeState) {
      case BadgeState.stable:  symColor = C.primary;
      case BadgeState.pending: symColor = C.accentDark;
      case BadgeState.idle:    symColor = C.borderStrong;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: size, height: size,
      decoration: BoxDecoration(
        color:        C.panel,
        borderRadius: BorderRadius.circular(rLg),
        border:       Border.all(color: borderColor, width: 2),
        boxShadow:    shadow,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: CurvedAnimation(parent: anim, curve: Curves.easeOut),
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: Text(
              label,
              key:   ValueKey(label),
              style: TextStyle(
                fontSize:   symSize * scale,
                fontWeight: FontWeight.w700,
                color:      symColor,
                fontFamily: 'DMMonoRegular',
                height:     1,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            state.handDetected
                ? (state.badgeState == BadgeState.stable ? 'STABLE' : 'HOLD…')
                : 'NO HAND',
            style: TextStyle(
              fontSize:     8 * scale,
              color:        C.text3,
              letterSpacing: 1.2,
              fontWeight:   FontWeight.w500,
              fontFamily:   'DMMonoRegular',
            ),
          ),
        ],
      ),
    );
  }
}

class _CenterColumn extends StatelessWidget {
  final RecognitionState      state;
  final bool                  isMobile;
  final void Function(String) onSuggest;

  const _CenterColumn({
    required this.state,
    required this.isMobile,
    required this.onSuggest,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SentenceBox(state: state, isMobile: isMobile),
        const SizedBox(height: sp3),
        _SuggestionsRow(state: state, isMobile: isMobile, onSuggest: onSuggest),
      ],
    );
  }
}

class _SentenceBox extends StatelessWidget {
  final RecognitionState state;
  final bool             isMobile;

  const _SentenceBox({required this.state, required this.isMobile});

  @override
  Widget build(BuildContext context) {
    final isEmpty = state.sentenceIsEmpty;
    return Container(
      padding: const EdgeInsets.all(sp4).copyWith(top: 14, bottom: 14),
      decoration: BoxDecoration(
        color:        C.panel,
        borderRadius: BorderRadius.circular(rLg),
        border:       Border.all(color: C.border, width: 1.5),
        boxShadow:    shXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'SENTENCE',
            style: TextStyle(
              fontSize:     10,
              color:        C.text3,
              letterSpacing: 1.2,
              fontWeight:   FontWeight.w500,
              fontFamily:   'DMMonoRegular',
            ),
          ),
          const SizedBox(height: sp2),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: Text(
              key:   ValueKey(isEmpty ? '_empty_' : state.sentenceDisplay),
              isEmpty ? '· · ·' : state.sentenceDisplay,
              style: TextStyle(
                fontSize:   isMobile ? 15 : 17,
                fontWeight: isEmpty ? FontWeight.w400 : FontWeight.w600,
                color:      isEmpty ? C.borderStrong : C.text1,
                fontFamily: 'PlusJakartaSans',
                height:     1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SuggestionsRow extends StatelessWidget {
  final RecognitionState      state;
  final bool                  isMobile;
  final void Function(String) onSuggest;

  const _SuggestionsRow({
    required this.state,
    required this.isMobile,
    required this.onSuggest,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(4, (i) {
        final word  = i < state.suggestions.length ? state.suggestions[i] : '';
        final empty = word.trim().isEmpty;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i < 3 ? sp2 : 0),
            child: _SuggButton(
              label:   empty ? '·' : word,
              enabled: !empty,
              small:   isMobile,
              onTap:   empty ? null : () => onSuggest(word),
            ),
          ),
        );
      }),
    );
  }
}

class _SuggButton extends StatelessWidget {
  final String        label;
  final bool          enabled;
  final bool          small;
  final VoidCallback? onTap;

  const _SuggButton({
    required this.label,
    required this.enabled,
    required this.small,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity:  enabled ? 1.0 : 0.35,
      duration: const Duration(milliseconds: 200),
      child: Material(
        color:        C.panel,
        borderRadius: BorderRadius.circular(rMd),
        child: InkWell(
          onTap:        onTap,
          borderRadius: BorderRadius.circular(rMd),
          hoverColor:   C.secondaryBg,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: small ? 4 : 6,
              vertical:   small ? 7 : 8,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(rMd),
              border:       Border.all(color: C.border, width: 1.5),
              boxShadow:    shXs,
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines:  1,
              overflow:  TextOverflow.ellipsis,
              style: TextStyle(
                fontSize:   small ? 11 : 12,
                fontWeight: FontWeight.w500,
                color:      C.text2,
                fontFamily: 'PlusJakartaSans',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionsColumn extends StatelessWidget {
  final RealtimeNotifier notifier;
  final VoidCallback     onSpeak;

  const _ActionsColumn({required this.notifier, required this.onSpeak});

  @override
  Widget build(BuildContext context) {
    return Consumer<RealtimeNotifier>(
      builder: (_, n, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ActionBtn(
            label: n.cameraActive ? '■ STOP' : '▶ START',
            style: n.cameraActive ? _BtnStyle.danger : _BtnStyle.primary,
            onTap: () async {
              if (n.cameraActive) { await n.stopCamera(); }
              else                { await n.initCamera(); }
            },
          ),
          const SizedBox(height: sp2),
          _ActionBtn(label: '🔊 SPEAK', style: _BtnStyle.neutral, onTap: onSpeak),
          const SizedBox(height: sp2),
          _ActionBtn(label: '✕ CLEAR', style: _BtnStyle.neutral, onTap: n.clearAll),
        ],
      ),
    );
  }
}

class _ActionsRow extends StatelessWidget {
  final RealtimeNotifier notifier;
  final VoidCallback     onSpeak;
  final bool             fullWidth;

  const _ActionsRow({
    required this.notifier,
    required this.onSpeak,
    required this.fullWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<RealtimeNotifier>(
      builder: (_, n, __) => Wrap(
        spacing: sp2, runSpacing: sp2,
        children: [
          SizedBox(
            width: fullWidth ? null : 120,
            child: _ActionBtn(
              label: n.cameraActive ? '■ STOP' : '▶ START',
              style: n.cameraActive ? _BtnStyle.danger : _BtnStyle.primary,
              onTap: () async {
                if (n.cameraActive) { await n.stopCamera(); }
                else                { await n.initCamera(); }
              },
            ),
          ),
          _ActionBtn(label: '🔊 SPEAK', style: _BtnStyle.neutral, onTap: onSpeak),
          _ActionBtn(label: '✕ CLEAR', style: _BtnStyle.neutral, onTap: n.clearAll),
        ],
      ),
    );
  }
}

enum _BtnStyle { primary, danger, neutral }

class _ActionBtn extends StatelessWidget {
  final String        label;
  final _BtnStyle     style;
  final VoidCallback? onTap;

  const _ActionBtn({required this.label, required this.style, this.onTap});

  @override
  Widget build(BuildContext context) {
    final Color bg, border, textColor;
    List<BoxShadow> shadow = shXs;

    switch (style) {
      case _BtnStyle.primary:
        bg        = C.primary;
        border    = C.primary;
        textColor = C.textInverse;
        shadow    = const [
          BoxShadow(color: Color(0x472C6E49), blurRadius: 10, offset: Offset(0, 2)),
        ];
      case _BtnStyle.danger:
        bg        = kErrorBg;
        border    = const Color(0x52D94040);
        textColor = C.error;
      case _BtnStyle.neutral:
        bg        = C.panel;
        border    = C.border;
        textColor = C.text2;
    }

    return Material(
      color:        bg,
      borderRadius: BorderRadius.circular(rMd),
      child: InkWell(
        onTap:        onTap,
        borderRadius: BorderRadius.circular(rMd),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rMd),
            border:       Border.all(color: border, width: 1.5),
            boxShadow:    shadow,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize:     13,
              fontWeight:   FontWeight.w600,
              color:        textColor,
              letterSpacing: 0.13,
              fontFamily:   'PlusJakartaSans',
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Gesture legend  (UNCHANGED — shows "on-device" instead of WS URL)
// ─────────────────────────────────────────────────────────────────────────────

class _GestureLegend extends StatelessWidget {
  static const _items = [
    ['next →',       'commit pending letter to sentence'],
    ['⌫ Backspace',  'delete last char (one-shot hold)'],
    ['␣ space',      'add space (one-shot hold)'],
  ];

  const _GestureLegend();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: sp4, vertical: sp3),
      decoration: BoxDecoration(
        color:        C.panel,
        borderRadius: BorderRadius.circular(rLg),
        border:       Border.all(color: C.border, width: 1.5),
        boxShadow:    shXs,
      ),
      child: Selector<LocalInferenceService, WsStatus>(
        selector: (_, svc) => svc.status,
        builder:  (_, status, __) => Wrap(
          spacing:            sp5,
          runSpacing:         sp2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ..._items.map((item) => _LegendItem(key_: item[0], desc: item[1])),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '⬤',
                  style: TextStyle(
                    fontSize: 9,
                    color: status == WsStatus.connected ? C.primary : C.error,
                  ),
                ),
                const SizedBox(width: sp1),
                const Text(
                  'on-device · MediaPipe + TFLite',
                  style: TextStyle(
                    fontSize:   11,
                    color:      C.text3,
                    fontFamily: 'DMMonoRegular',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final String key_;
  final String desc;
  const _LegendItem({required this.key_, required this.desc});

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: const TextStyle(
          fontSize:   11.5,
          color:      C.text3,
          fontFamily: 'DMMonoRegular',
        ),
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              margin:  const EdgeInsets.only(right: sp1),
              decoration: BoxDecoration(
                color:        C.primaryBg,
                borderRadius: BorderRadius.circular(rSm),
                border:       Border.all(color: const Color(0x2E2C6E49)),
              ),
              child: Text(
                key_,
                style: const TextStyle(
                  fontSize:   11,
                  color:      C.primary,
                  fontWeight: FontWeight.w500,
                  fontFamily: 'DMMonoRegular',
                ),
              ),
            ),
          ),
          const TextSpan(text: ' — ', style: TextStyle(color: C.borderStrong)),
          TextSpan(text: desc),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Shared panel widgets  (UNCHANGED)
// ─────────────────────────────────────────────────────────────────────────────

class _Panel extends StatelessWidget {
  final Widget    child;
  final Gradient? gradient;

  const _Panel({required this.child, this.gradient});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color:        gradient == null ? C.panel : null,
        gradient:     gradient,
        borderRadius: BorderRadius.circular(rXl),
        border:       Border.all(color: C.border, width: 1.5),
        boxShadow:    shSm,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _PanelLabel extends StatelessWidget {
  final String text;
  const _PanelLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color:        const Color(0x661A2B22),
        borderRadius: BorderRadius.circular(rFull),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize:     10,
          color:        Color(0xCCFFFFFF),
          letterSpacing: 1.4,
          fontWeight:   FontWeight.w500,
          fontFamily:   'DMMonoRegular',
        ),
      ),
    );
  }
}
