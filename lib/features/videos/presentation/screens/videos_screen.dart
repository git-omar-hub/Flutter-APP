import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:video_player/video_player.dart';
import '../../../../core/services/api_service.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import 'package:sign_language/core/utils/validators.dart';
class VideosScreen extends StatefulWidget {
  final ApiService api;
  const VideosScreen({super.key, required this.api});

  @override
  State<VideosScreen> createState() => _VideosScreenState();
}

class _VideosScreenState extends State<VideosScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Videos'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.video_library), text: 'Library'),
            Tab(icon: Icon(Icons.storage), text: 'Database'),
            Tab(icon: Icon(Icons.search), text: 'Look Up'),
          ],
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _LibraryTab(api: widget.api),
          _DatabaseTab(api: widget.api),
          _LookupTab(api: widget.api),
        ],
      ),
    );
  }
}

// ── Library tab ───────────────────────────────────────────────────
class _LibraryTab extends StatefulWidget {
  final ApiService api;
  const _LibraryTab({required this.api});
  @override State<_LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<_LibraryTab> {
  List<dynamic> _videos = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.api.getVideosList();
      setState(() { _videos = data['videos'] ?? []; _loading = false; });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(message: 'Loading videos…');
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    if (_videos.isEmpty) return const EmptyView(title: 'No videos found', icon: Icons.videocam_off);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${_videos.length} video${_videos.length != 1 ? "s" : ""} found',
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.85,
            ),
            itemCount: _videos.length,
            itemBuilder: (ctx, i) => _VideoCard(
              video: _videos[i] as Map<String, dynamic>,
              api: widget.api,
            ).animate().fadeIn(delay: Duration(milliseconds: 60 * i)),
          ),
        ],
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  final Map<String, dynamic> video;
  final ApiService api;
  const _VideoCard({required this.video, required this.api});

  @override
  Widget build(BuildContext context) {
    final word    = video['word'] ?? video['sign_name'] ?? '';
    final name    = video['display_name'] ?? word.toString().replaceAll('_', ' ');
    final sizeMb  = video['size_mb'];
    final isSupp  = video['is_supported'] == true;
    final emoji   = (video['meaning'] as Map<String, dynamic>?)?['emoji'] ?? '✋';

    return AppCard(
      padding: EdgeInsets.zero,
      onTap: () => _showVideoModal(context, word.toString()),
      child: Column(
        children: [
          // Thumbnail area
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppColors.primary.withOpacity(0.08), AppColors.accent.withOpacity(0.06)],
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                ),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(child: Text(emoji, style: const TextStyle(fontSize: 40))),
                  if (isSupp)
                    Positioned(
                      top: 8, right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.online,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text('Supported',
                            style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  Positioned(
                    bottom: 8, right: 8,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: AppColors.primary.withOpacity(0.3), blurRadius: 8)],
                      ),
                      child: const Icon(Icons.play_arrow, color: Colors.white, size: 16),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Info area
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                if (sizeMb != null)
                  Text(Helpers.formatSize((sizeMb as num).toDouble()),
                      style: const TextStyle(fontSize: 11, color: AppColors.textHint)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showVideoModal(BuildContext context, String word) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _VideoPlayerModal(word: word, api: api),
    );
  }
}

class _VideoPlayerModal extends StatefulWidget {
  final String word;
  final ApiService api;
  const _VideoPlayerModal({required this.word, required this.api});
  @override State<_VideoPlayerModal> createState() => _VideoPlayerModalState();
}

class _VideoPlayerModalState extends State<_VideoPlayerModal> {
  VideoPlayerController? _ctrl;
  bool _init = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final url = widget.api.videoStreamUrl(widget.word);
    _ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
    await _ctrl!.initialize();
    await _ctrl!.play();
    setState(() => _init = true);
  }

  @override
  void dispose() { _ctrl?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10),
              width: 40, height: 4,
              decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Text(widget.word.replaceAll('_', ' '),
                    style: Theme.of(context).textTheme.headlineSmall),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.download),
                  onPressed: () {},
                  color: AppColors.primary,
                  tooltip: 'Download',
                ),
              ],
            ),
          ),
          if (!_init)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: AspectRatio(
                      aspectRatio: _ctrl!.value.aspectRatio,
                      child: VideoPlayer(_ctrl!),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: Icon(
                          _ctrl!.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                          size: 44, color: AppColors.primary,
                        ),
                        onPressed: () => setState(() =>
                            _ctrl!.value.isPlaying ? _ctrl!.pause() : _ctrl!.play()),
                      ),
                      IconButton(
                        icon: const Icon(Icons.replay, size: 28, color: AppColors.textSecondary),
                        onPressed: () { _ctrl!.seekTo(Duration.zero); _ctrl!.play(); },
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ── Database tab ──────────────────────────────────────────────────
class _DatabaseTab extends StatefulWidget {
  final ApiService api;
  const _DatabaseTab({required this.api});
  @override State<_DatabaseTab> createState() => _DatabaseTabState();
}

class _DatabaseTabState extends State<_DatabaseTab> {
  List<dynamic> _records = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.api.getVideosDatabase();
      setState(() { _records = data['videos'] ?? []; _loading = false; });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(message: 'Loading database…');
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    if (_records.isEmpty) return const EmptyView(title: 'No records in database', icon: Icons.storage);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _records.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (ctx, i) {
          final v = _records[i] as Map<String, dynamic>;
          return AppCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.video_file, color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (v['sign_name'] ?? v['word'] ?? '—').toString().replaceAll('_', ' '),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Row(children: [
                        if (v['format'] != null) _tag(v['format'].toString()),
                        if (v['resolution'] != null) _tag(v['resolution'].toString()),
                        if (v['duration_seconds'] != null) _tag('${v['duration_seconds']}s'),
                      ]),
                    ],
                  ),
                ),
                if (v['is_supported'] == true)
                  const Icon(Icons.check_circle, color: AppColors.online, size: 18),
              ],
            ),
          ).animate().fadeIn(delay: Duration(milliseconds: 40 * i));
        },
      ),
    );
  }

  Widget _tag(String label) => Container(
    margin: const EdgeInsets.only(right: 5, top: 4),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.borderLight,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
  );
}

// ── Look up tab ───────────────────────────────────────────────────
class _LookupTab extends StatefulWidget {
  final ApiService api;
  const _LookupTab({required this.api});
  @override State<_LookupTab> createState() => _LookupTabState();
}

class _LookupTabState extends State<_LookupTab> {
  final _ctrl = TextEditingController();
  bool _loading = false;
  Map<String, dynamic>? _result;
  String? _error;

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  Future<void> _lookup() async {
    final name = _ctrl.text.trim();
    if (name.isEmpty) { setState(() => _error = 'Enter a sign name'); return; }
    setState(() { _loading = true; _error = null; _result = null; });
    try {
      final data = await widget.api.getVideoInfo(name);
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
          Text('Look Up Sign Video', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          const Text('Find video info by sign name', style: TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                decoration: const InputDecoration(
                  labelText: 'Sign name',
                  hintText: 'e.g. hello, thank_you…',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (_) => _lookup(),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton(onPressed: _loading ? null : _lookup, child: const Text('Go')),
          ]),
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
          if (_loading)
            const Padding(padding: EdgeInsets.only(top: 24), child: LoadingView()),
          if (_result != null) ...[
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Video Info', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 10),
                  ...(_result!['video'] as Map<String, dynamic>? ?? {}).entries
                      .map((e) => InfoRow(label: e.key.replaceAll('_', ' '), value: e.value.toString())),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Stream'),
                        onPressed: () {
                          final name = (_result!['video'] as Map)['sign_name'] ?? '';
                          if (name.isNotEmpty) {
                            showModalBottomSheet(
                              context: context,
                              backgroundColor: Colors.transparent,
                              isScrollControlled: true,
                              builder: (_) => _VideoPlayerModal(word: name, api: widget.api),
                            );
                          }
                        },
                      ),
                    ),
                  ]),
                ],
              ),
            ).animate().fadeIn().slideY(begin: 0.1, end: 0),
          ],
        ],
      ),
    );
  }
}
