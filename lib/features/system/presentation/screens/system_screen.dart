import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../../core/services/api_service.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/shared_widgets.dart';

class SystemScreen extends StatefulWidget {
  final ApiService api;
  const SystemScreen({super.key, required this.api});

  @override
  State<SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends State<SystemScreen> {
  Map<String, dynamic>? _health;
  Map<String, dynamic>? _root;
  Map<String, dynamic>? _info;
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        widget.api.getRoot(),
        widget.api.getHealth(),
        widget.api.getSystemInfo(),
      ]);
      setState(() {
        _root   = results[0];
        _health = results[1];
        _info   = results[2];
        _loading = false;
      });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('System'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load, tooltip: 'Refresh'),
        ],
      ),
      body: _loading
          ? const LoadingView(message: 'Connecting to API…')
          : _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : _buildBody(),
    );
  }

  Widget _buildBody() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionHeader(title: 'System Overview', subtitle: 'API v${_info?['api_version'] ?? '—'}'),
          const SizedBox(height: 16),

          // Stat cards
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.4,
            children: [
              StatCard(
                label: 'STATUS',
                value: 'Online',
                sub: _health?['timestamp'],
                accentColor: AppColors.online,
                icon: Icons.cloud_done,
              ),
              StatCard(
                label: 'VIDEOS IN DB',
                value: '${_health?['videos_db'] ?? 0}',
                sub: '${_health?['videos_folder'] ?? 0} in folder',
                accentColor: AppColors.primary,
                icon: Icons.video_library,
              ),
              StatCard(
                label: 'COURSES',
                value: '${_health?['courses_db'] ?? 0}',
                sub: '${_info?['courses']?['arabic'] ?? 0} Arabic',
                accentColor: AppColors.accent,
                icon: Icons.school,
              ),
              StatCard(
                label: 'SUPPORTED SIGNS',
                value: '${(_root?['supported_signs'] as List?)?.length ?? 0}',
                sub: 'ASL gestures',
                accentColor: AppColors.accentGreen,
                icon: Icons.sign_language,
              ),
            ],
          ).animate().fadeIn(delay: 100.ms),

          const SizedBox(height: 20),

          // ML Models
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ML Models', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                _modelRow('CNN Model', 'Gesture classification', _health?['cnn_loaded'] == true),
                const SizedBox(height: 10),
                _modelRow('LSTM Model', 'Video sequence prediction', _health?['lstm_loaded'] == true),
              ],
            ),
          ).animate().fadeIn(delay: 150.ms),

          const SizedBox(height: 12),

          // System info
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('System Info', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                InfoRow(label: 'API Version', value: _info?['api_version'] ?? '—'),
                InfoRow(label: 'Python', value: (_info?['python_version'] ?? '').toString().split(' ').first),
                InfoRow(label: 'WebSocket', value: _root?['websocket'] ?? '—'),
                InfoRow(label: 'Docs', value: '${widget.api.baseUrl}/docs', divider: false),
              ],
            ),
          ).animate().fadeIn(delay: 200.ms),

          const SizedBox(height: 12),

          // Supported signs
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Supported Signs', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: ((_root?['supported_signs'] ?? []) as List)
                      .map((s) => Chip(
                            label: Text(s.toString().replaceAll('_', ' ')),
                            backgroundColor: AppColors.primary.withOpacity(0.1),
                            side: BorderSide(color: AppColors.primary.withOpacity(0.3)),
                            labelStyle: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w500),
                          ))
                      .toList(),
                ),
              ],
            ),
          ).animate().fadeIn(delay: 250.ms),
        ],
      ),
    );
  }

  Widget _modelRow(String name, String desc, bool loaded) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(desc, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
          loaded ? StatusChip.loaded() : StatusChip.notLoaded(),
        ],
      ),
    );
  }
}
