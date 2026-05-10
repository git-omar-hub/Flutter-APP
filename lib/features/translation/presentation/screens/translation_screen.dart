import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:video_player/video_player.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/utils/validators.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/shared_widgets.dart';

class TranslationScreen extends StatelessWidget {
  final ApiService api;
  const TranslationScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Translation'),
          bottom: TabBar(
            tabs: const [
              Tab(icon: Icon(Icons.text_fields), text: 'Text → Video'),
              Tab(icon: Icon(Icons.videocam), text: 'Video → Sign'),
            ],
            indicatorColor: AppColors.primary,
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textSecondary,
          ),
        ),
        body: TabBarView(children: [
          _TextToVideoTab(api: api),
          _DetectSignTab(api: api),
        ]),
      ),
    );
  }
}

// ── Text → Video ──────────────────────────────────────────────────
class _TextToVideoTab extends StatefulWidget {
  final ApiService api;
  const _TextToVideoTab({required this.api});
  @override State<_TextToVideoTab> createState() => _TextToVideoTabState();
}

class _TextToVideoTabState extends State<_TextToVideoTab> {
  final _ctrl  = TextEditingController();
  final _form  = GlobalKey<FormState>();
  bool   _loading = false;
  Map<String, dynamic>? _result;
  VideoPlayerController? _video;
  String? _error;

  static const _supported = ['again', 'hello', 'i_love_you', 'me', 'thank_you'];

  @override
  void dispose() { _ctrl.dispose(); _video?.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() { _loading = true; _error = null; _result = null; });
    try {
      final data = await widget.api.textToVideo(_ctrl.text.trim().toLowerCase());
      setState(() { _result = data; });
      if (data['video_available'] == true && data['video_info'] != null) {
        final url = '${widget.api.baseUrl}${data['video_info']['stream_url']}';
        _video?.dispose();
        _video = VideoPlayerController.networkUrl(Uri.parse(url));
        await _video!.initialize();
        await _video!.play();
        setState(() {});
      }
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); });
    } finally {
      setState(() { _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Text to Sign Video', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Enter a word to find its sign video', style: TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 20),

            // Quick-select chips
            Wrap(
              spacing: 8, runSpacing: 8,
              children: _supported.map((s) => ActionChip(
                label: Text(s.replaceAll('_', ' ')),
                onPressed: () { _ctrl.text = s; setState(() {}); },
                backgroundColor: _ctrl.text == s
                    ? AppColors.primary.withOpacity(0.12)
                    : AppColors.surface,
                side: BorderSide(color: _ctrl.text == s
                    ? AppColors.primary : AppColors.border),
                labelStyle: TextStyle(
                  color: _ctrl.text == s ? AppColors.primary : AppColors.textSecondary,
                  fontWeight: _ctrl.text == s ? FontWeight.w600 : FontWeight.w400,
                ),
              )).toList(),
            ).animate().fadeIn(delay: 50.ms),

            const SizedBox(height: 16),

            TextFormField(
              controller: _ctrl,
              decoration: const InputDecoration(
                labelText: 'Word',
                hintText: 'e.g. hello, again…',
                prefixIcon: Icon(Icons.text_fields),
              ),
              validator: Validators.required,
              onFieldSubmitted: (_) => _submit(),
            ),

            const SizedBox(height: 16),

            GradientButton(
              text: 'Find Sign Video',
              onPressed: _submit,
              loading: _loading,
              icon: Icons.search,
            ).animate().fadeIn(delay: 100.ms),

            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.errorBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.error.withOpacity(0.3)),
                ),
                child: Text(_error!, style: const TextStyle(color: AppColors.error)),
              ),
            ],

            if (_result != null) ...[
              const SizedBox(height: 16),
              _ResultCard(result: _result!, video: _video),
            ],
          ],
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final Map<String, dynamic> result;
  final VideoPlayerController? video;
  const _ResultCard({required this.result, this.video});

  @override
  Widget build(BuildContext context) {
    final available = result['video_available'] == true;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(available ? Icons.check_circle : Icons.info_outline,
                color: available ? AppColors.online : AppColors.warn, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(result['message'] ?? '', style: const TextStyle(fontWeight: FontWeight.w500))),
          ]),
          if (available && result['video_info'] != null) ...[
            const SizedBox(height: 12),
            if (result['video_info']['duration_seconds'] != null)
              InfoRow(label: 'Duration', value: Helpers.formatDuration((result['video_info']['duration_seconds'] as num).toDouble())),
            if (result['video_info']['resolution'] != null)
              InfoRow(label: 'Resolution', value: result['video_info']['resolution'].toString()),
            if (video != null && video!.value.isInitialized) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  aspectRatio: video!.value.aspectRatio,
                  child: VideoPlayer(video!),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: IconButton(
                  icon: Icon(video!.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                      size: 40, color: AppColors.primary),
                  onPressed: () {
                    video!.value.isPlaying ? video!.pause() : video!.play();
                  },
                ),
              ),
            ],
          ],
        ],
      ),
    ).animate().fadeIn().slideY(begin: 0.1, end: 0);
  }
}

// ── Detect Sign ───────────────────────────────────────────────────
class _DetectSignTab extends StatefulWidget {
  final ApiService api;
  const _DetectSignTab({required this.api});
  @override State<_DetectSignTab> createState() => _DetectSignTabState();
}

class _DetectSignTabState extends State<_DetectSignTab> {
  File?   _file;
  double  _threshold = 0.5;
  bool    _loading   = false;
  Map<String, dynamic>? _result;
  String? _error;

  Future<void> _pickFile() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    if (r == null) return;
    final path = r.files.single.path!;
    if (!Validators.isValidVideoFile(path)) {
      setState(() => _error = 'Unsupported format. Use MP4, AVI, MOV, WebM, MKV, FLV');
      return;
    }
    setState(() { _file = File(path); _error = null; _result = null; });
  }

  Future<void> _detect() async {
    if (_file == null) { setState(() => _error = 'Select a video first'); return; }
    setState(() { _loading = true; _error = null; _result = null; });
    try {
      final data = await widget.api.detectSign(_file!, confidenceThreshold: _threshold);
      setState(() { _result = data; });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); });
    } finally {
      setState(() { _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Video Sign Detection', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          const Text('Upload a video to detect the sign gesture', style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 20),

          // Dropzone
          GestureDetector(
            onTap: _pickFile,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: double.infinity,
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: _file != null ? AppColors.onlineBg : AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _file != null ? AppColors.online : AppColors.border,
                  width: 1.5,
                  style: _file != null ? BorderStyle.solid : BorderStyle.none,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    _file != null ? Icons.video_file : Icons.upload_file,
                    size: 40,
                    color: _file != null ? AppColors.online : AppColors.textHint,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _file != null ? _file!.path.split('/').last : 'Tap to select video',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _file != null ? AppColors.online : AppColors.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (_file != null)
                    Text(
                      '${(_file!.lengthSync() / 1024 / 1024).toStringAsFixed(2)} MB · Tap to change',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    )
                  else
                    const Text('MP4, AVI, MOV, WebM, MKV, FLV',
                        style: TextStyle(fontSize: 12, color: AppColors.textHint)),
                ],
              ),
            ),
          ).animate().fadeIn(delay: 50.ms),

          const SizedBox(height: 16),

          // Threshold slider
          Row(children: [
            const Text('Confidence threshold:', style: TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(width: 8),
            Text(Helpers.formatConfidence(_threshold),
                style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
          ]),
          Slider(
            value: _threshold,
            min: 0.1, max: 0.99, divisions: 18,
            activeColor: AppColors.primary,
            onChanged: (v) => setState(() => _threshold = v),
          ),

          const SizedBox(height: 8),

          GradientButton(
            text: 'Detect Sign',
            onPressed: _detect,
            loading: _loading,
            icon: Icons.search,
          ).animate().fadeIn(delay: 100.ms),

          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.errorBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.error.withOpacity(0.3)),
              ),
              child: Text(_error!, style: const TextStyle(color: AppColors.error)),
            ),
          ],

          if (_result != null) ...[
            const SizedBox(height: 16),
            _DetectResultCard(result: _result!),
          ],
        ],
      ),
    );
  }
}

class _DetectResultCard extends StatelessWidget {
  final Map<String, dynamic> result;
  const _DetectResultCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final success = result['success'] == true;
    final conf    = (result['confidence'] ?? 0.0) as num;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (result['detected_word'] ?? '').toString().replaceAll('_', ' '),
                  style: Theme.of(context).textTheme.displayLarge?.copyWith(fontSize: 28),
                ),
              ),
              StatusChip(
                label: success ? 'Detected' : 'Low Confidence',
                color: success ? AppColors.online : AppColors.warn,
                backgroundColor: success ? AppColors.onlineBg : AppColors.warnBg,
                icon: success ? Icons.check_circle : Icons.warning,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(children: [
            _langChip('EN'), const SizedBox(width: 6),
            Text(result['english_meaning'] ?? '', style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(width: 12),
            _langChip('AR'), const SizedBox(width: 6),
            Text(result['arabic_meaning'] ?? '', style: Theme.of(context).textTheme.bodyLarge, textDirection: TextDirection.rtl),
          ]),
          const SizedBox(height: 12),

          // Confidence bar
          Row(children: [
            const Text('Confidence', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const Spacer(),
            Text(Helpers.formatConfidence(conf.toDouble()),
                style: TextStyle(fontWeight: FontWeight.w700,
                    color: success ? AppColors.online : AppColors.warn)),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: conf.toDouble(),
              backgroundColor: AppColors.borderLight,
              color: success ? AppColors.online : AppColors.warn,
              minHeight: 8,
            ),
          ),

          if (result['processing_time'] != null) ...[
            const SizedBox(height: 10),
            Text('⏱ ${(result['processing_time'] as num).toStringAsFixed(2)}s',
                style: const TextStyle(fontSize: 12, color: AppColors.textHint)),
          ],

          const SizedBox(height: 8),
          Text(result['message'] ?? '',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, fontStyle: FontStyle.italic)),
        ],
      ),
    ).animate().fadeIn().slideY(begin: 0.1, end: 0);
  }

  Widget _langChip(String tag) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: AppColors.border),
    ),
    child: Text(tag, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
        color: AppColors.textHint, letterSpacing: 0.5)),
  );
}
