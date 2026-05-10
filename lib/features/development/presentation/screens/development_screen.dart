import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../../core/services/api_service.dart';
import '../../../../core/utils/validators.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/shared_widgets.dart';

class DevelopmentScreen extends StatelessWidget {
  final ApiService api;
  const DevelopmentScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Development Tools'),
          bottom: TabBar(
            tabs: const [
              Tab(icon: Icon(Icons.upload_file), text: 'Upload Test'),
              Tab(icon: Icon(Icons.psychology), text: 'Prediction Test'),
            ],
            indicatorColor: AppColors.primary,
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textSecondary,
          ),
        ),
        body: TabBarView(children: [
          _UploadTestTab(api: api),
          _PredictionTestTab(api: api),
        ]),
      ),
    );
  }
}

// ── Upload Test ───────────────────────────────────────────────────
class _UploadTestTab extends StatefulWidget {
  final ApiService api;
  const _UploadTestTab({required this.api});
  @override State<_UploadTestTab> createState() => _UploadTestTabState();
}

class _UploadTestTabState extends State<_UploadTestTab> {
  File?   _file;
  bool    _loading = false;
  Map<String, dynamic>? _result;
  String? _error;
  bool    _dragOver = false;

  Future<void> _pickFile() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    if (r == null) return;
    setState(() { _file = File(r.files.single.path!); _error = null; _result = null; });
  }

  Future<void> _runTest() async {
    if (_file == null) { setState(() => _error = 'Select a video file first'); return; }
    setState(() { _loading = true; _error = null; _result = null; });
    try {
      final data = await widget.api.uploadTestVideo(_file!);
      setState(() { _result = data; });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); });
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Upload Test', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          const Text('Validate a video file and inspect its metadata',
              style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 20),

          // Dropzone
          GestureDetector(
            onTap: _pickFile,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 36),
              decoration: BoxDecoration(
                color: _file != null ? AppColors.onlineBg : AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _file != null ? AppColors.online : AppColors.border,
                  width: 1.5,
                  style: _file == null ? BorderStyle.solid : BorderStyle.solid,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _file != null ? Icons.check_circle_outline : Icons.upload,
                    size: 44,
                    color: _file != null ? AppColors.online : AppColors.textHint,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _file != null ? _file!.path.split('/').last : 'Tap to select a video file',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _file != null ? AppColors.online : AppColors.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _file != null
                        ? '${(_file!.lengthSync() / 1024 / 1024).toStringAsFixed(2)} MB  ·  Tap to change'
                        : 'Any video format accepted',
                    style: const TextStyle(fontSize: 12, color: AppColors.textHint),
                  ),
                ],
              ),
            ),
          ).animate().fadeIn(delay: 50.ms),

          const SizedBox(height: 16),

          GradientButton(
            text: 'Run Analysis',
            onPressed: _runTest,
            loading: _loading,
            icon: Icons.science,
          ).animate().fadeIn(delay: 100.ms),

          if (_error != null) ...[
            const SizedBox(height: 14),
            _ErrorBox(message: _error!),
          ],

          if (_result != null) ...[
            const SizedBox(height: 16),
            _UploadResultCard(result: _result!),
          ],
        ],
      ),
    );
  }
}

class _UploadResultCard extends StatelessWidget {
  final Map<String, dynamic> result;
  const _UploadResultCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final success = result['success'] == true;
    final info    = result['file_info'] as Map<String, dynamic>? ?? {};

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(
              success ? Icons.check_circle : Icons.error_outline,
              color: success ? AppColors.online : AppColors.error,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              success ? 'File analyzed successfully' : 'Analysis failed',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: success ? AppColors.online : AppColors.error,
              ),
            ),
          ]),
          if (result['message'] != null) ...[
            const SizedBox(height: 8),
            Text(result['message'].toString(),
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
          ],
          if (info.isNotEmpty) ...[
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10, mainAxisSpacing: 10,
              childAspectRatio: 1.8,
              children: info.entries.map((e) => _InfoTile(
                label: e.key.replaceAll('_', ' ').toUpperCase(),
                value: e.value.toString(),
              )).toList(),
            ),
          ],
        ],
      ),
    ).animate().fadeIn().slideY(begin: 0.1, end: 0);
  }
}

class _InfoTile extends StatelessWidget {
  final String label;
  final String value;
  const _InfoTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: const TextStyle(
            fontSize: 9, fontWeight: FontWeight.w700,
            color: AppColors.textHint, letterSpacing: 0.5,
          )),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(
            fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary,
          ), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

// ── Prediction Test ───────────────────────────────────────────────
class _PredictionTestTab extends StatefulWidget {
  final ApiService api;
  const _PredictionTestTab({required this.api});
  @override State<_PredictionTestTab> createState() => _PredictionTestTabState();
}

class _PredictionTestTabState extends State<_PredictionTestTab> {
  bool _loading = false;
  Map<String, dynamic>? _result;
  String? _error;
  final List<Map<String, dynamic>> _history = [];

  Future<void> _run() async {
    setState(() { _loading = true; _error = null; _result = null; });
    try {
      final data = await widget.api.testPrediction();
      final entry = {...data, 'time': TimeOfDay.now().format(context)};
      setState(() {
        _result  = data;
        _history.insert(0, entry);
        if (_history.length > 10) _history.removeLast();
      });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); });
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('LSTM Prediction Test', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          const Text('Run the model on a random sequence to verify it works',
              style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 16),

          // Info box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.primary.withOpacity(0.18)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: AppColors.primary, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Generates a random 30-frame sequence (1×30×126) and runs LSTM prediction.',
                    style: TextStyle(fontSize: 12, color: AppColors.primary.withOpacity(0.8)),
                  ),
                ),
              ],
            ),
          ).animate().fadeIn(delay: 50.ms),

          const SizedBox(height: 16),

          GradientButton(
            text: 'Run Prediction',
            onPressed: _run,
            loading: _loading,
            icon: Icons.play_arrow,
          ).animate().fadeIn(delay: 100.ms),

          if (_error != null) ...[
            const SizedBox(height: 14),
            _ErrorBox(message: _error!),
          ],

          if (_result != null) ...[
            const SizedBox(height: 16),
            _PredictionResultCard(result: _result!),
          ],

          if (_history.isNotEmpty) ...[
            const SizedBox(height: 24),
            Row(children: [
              Text('Recent Tests', style: Theme.of(context).textTheme.headlineSmall),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() => _history.clear()),
                child: const Text('Clear'),
              ),
            ]),
            const SizedBox(height: 8),
            ..._history.asMap().entries.map((e) => _HistoryRow(
              entry: e.value,
              index: e.key,
            ).animate().fadeIn(delay: Duration(milliseconds: 40 * e.key))),
          ],
        ],
      ),
    );
  }
}

class _PredictionResultCard extends StatelessWidget {
  final Map<String, dynamic> result;
  const _PredictionResultCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final success = result['success'] == true;
    final conf    = (result['confidence'] ?? 0.0) as num;
    final word    = result['detected_word'] ?? '';
    final isSupp  = result['is_supported'] == true;
    final meaning = result['meaning'] as Map<String, dynamic>? ?? {};

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  word.toString().replaceAll('_', ' '),
                  style: Theme.of(context).textTheme.displayLarge?.copyWith(fontSize: 26),
                ),
              ),
              StatusChip(
                label: isSupp ? 'Supported' : 'Not Supported',
                color: isSupp ? AppColors.online : AppColors.warn,
                backgroundColor: isSupp ? AppColors.onlineBg : AppColors.warnBg,
                icon: isSupp ? Icons.check_circle : Icons.circle_outlined,
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Confidence
          Row(children: [
            const Text('Confidence', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const Spacer(),
            Text(Helpers.formatConfidence(conf.toDouble()),
                style: TextStyle(fontWeight: FontWeight.w700,
                    color: conf > 0.5 ? AppColors.online : AppColors.warn)),
          ]),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: conf.toDouble(),
              backgroundColor: AppColors.borderLight,
              color: conf > 0.5 ? AppColors.online : AppColors.warn,
              minHeight: 8,
            ),
          ),

          // Meaning
          if (meaning.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: Row(
                children: [
                  if (meaning['emoji'] != null)
                    Text(meaning['emoji'].toString(), style: const TextStyle(fontSize: 28)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (meaning['english'] != null)
                          Text(meaning['english'].toString(),
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (meaning['arabic'] != null)
                          Text(meaning['arabic'].toString(),
                              style: const TextStyle(color: AppColors.textSecondary),
                              textDirection: TextDirection.rtl),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    ).animate().fadeIn().slideY(begin: 0.1, end: 0);
  }
}

class _HistoryRow extends StatelessWidget {
  final Map<String, dynamic> entry;
  final int index;
  const _HistoryRow({required this.entry, required this.index});

  @override
  Widget build(BuildContext context) {
    final conf   = (entry['confidence'] ?? 0.0) as num;
    final word   = entry['detected_word'] ?? '';
    final isSupp = entry['is_supported'] == true;
    final time   = entry['time']?.toString() ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Text(time, style: const TextStyle(
              fontSize: 11, color: AppColors.textHint, fontFamily: 'monospace',
            ), textAlign: TextAlign.right),
            const SizedBox(width: 12),
            Expanded(
              child: Text(word.toString().replaceAll('_', ' '),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            SizedBox(
              width: 80,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: conf.toDouble(),
                  backgroundColor: AppColors.borderLight,
                  color: AppColors.primary,
                  minHeight: 5,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(Helpers.formatConfidence(conf.toDouble()),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Icon(
              isSupp ? Icons.check_circle : Icons.circle_outlined,
              size: 14,
              color: isSupp ? AppColors.online : AppColors.textHint,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Shared error box ──────────────────────────────────────────────
class _ErrorBox extends StatelessWidget {
  final String message;
  const _ErrorBox({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.errorBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.error, size: 16),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: const TextStyle(color: AppColors.error, fontSize: 13))),
        ],
      ),
    ).animate().fadeIn().slideY(begin: 0.1, end: 0);
  }
}
