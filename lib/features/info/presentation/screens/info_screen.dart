import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../../core/services/api_service.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/shared_widgets.dart';

class InfoScreen extends StatefulWidget {
  final ApiService api;
  const InfoScreen({super.key, required this.api});

  @override
  State<InfoScreen> createState() => _InfoScreenState();
}

class _InfoScreenState extends State<InfoScreen> {
  Map<String, dynamic>? _words;
  Map<String, dynamic>? _signs;
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([widget.api.getWords(), widget.api.getSignsDetails()]);
      setState(() { _words = results[0]; _signs = results[1]; _loading = false; });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Signs & Info')),
      body: _loading
          ? const LoadingView(message: 'Loading sign data…')
          : _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : _buildBody(),
    );
  }

  Widget _buildBody() {
    final signList = ((_signs?['signs'] ?? []) as List);
    final words    = _words;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionHeader(title: 'Signs & Words', subtitle: 'Available vocabulary and sign meanings'),
          const SizedBox(height: 16),

          // Summary stats
          Row(children: [
            Expanded(child: StatCard(label: 'TOTAL SIGNS', value: '${_words?['total_words'] ?? 0}', icon: Icons.sign_language, accentColor: AppColors.primary)),
            const SizedBox(width: 12),
            Expanded(child: StatCard(label: 'TEXT→VIDEO', value: '${(words?['text_to_video'] as List?)?.length ?? 0}', icon: Icons.video_collection, accentColor: AppColors.accent)),
          ]).animate().fadeIn(delay: 100.ms),

          const SizedBox(height: 20),

          Text('Sign Details', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),

          ...signList.asMap().entries.map((e) => _SignCard(
            sign: e.value as Map<String, dynamic>,
            index: e.key,
          )),

          if (words != null) ...[
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _WordsCard(title: 'Recognition Words', words: List<String>.from(words['sign_to_text'] ?? []), color: AppColors.primary)),
                const SizedBox(width: 12),
                Expanded(child: _WordsCard(title: 'Text-to-Video', words: List<String>.from(words['text_to_video'] ?? []), color: AppColors.accentGreen)),
              ],
            ).animate().fadeIn(delay: 300.ms),
          ],
        ],
      ),
    );
  }
}

class _SignCard extends StatelessWidget {
  final Map<String, dynamic> sign;
  final int index;
  const _SignCard({required this.sign, required this.index});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52, height: 52,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(sign['emoji'] ?? '✋', style: const TextStyle(fontSize: 26)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        (sign['sign_name'] ?? '').toString().replaceAll('_', ' '),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      sign['video_available'] == true
                          ? StatusChip(label: 'Video', color: AppColors.online, backgroundColor: AppColors.onlineBg, icon: Icons.videocam)
                          : StatusChip(label: 'No Video', color: AppColors.textHint, backgroundColor: AppColors.surface),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(children: [
                    _langTag('EN'), const SizedBox(width: 6),
                    Text(sign['english'] ?? '', style: Theme.of(context).textTheme.bodyMedium),
                  ]),
                  const SizedBox(height: 2),
                  Row(children: [
                    _langTag('AR'), const SizedBox(width: 6),
                    Text(sign['arabic'] ?? '', style: Theme.of(context).textTheme.bodyMedium, textDirection: TextDirection.rtl),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ).animate().fadeIn(delay: Duration(milliseconds: 120 + index * 60)).slideX(begin: 0.05, end: 0),
    );
  }

  Widget _langTag(String tag) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: AppColors.border),
    ),
    child: Text(tag, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.textHint, letterSpacing: 0.5)),
  );
}

class _WordsCard extends StatelessWidget {
  final String title;
  final List<String> words;
  final Color color;
  const _WordsCard({required this.title, required this.words, required this.color});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          if (words.isEmpty)
            const Text('None available', style: TextStyle(color: AppColors.textHint, fontSize: 12))
          else
            Wrap(
              spacing: 6, runSpacing: 6,
              children: words.map((w) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withOpacity(0.25)),
                ),
                child: Text(w.replaceAll('_', ' '),
                    style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w500)),
              )).toList(),
            ),
        ],
      ),
    );
  }
}
