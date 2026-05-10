import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../../core/services/api_service.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/shared_widgets.dart';

class AdminScreen extends StatefulWidget {
  final ApiService api;
  const AdminScreen({super.key, required this.api});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  Map<String, dynamic>? _stats;
  bool _loading = true;
  String? _error;
  DateTime? _lastFetch;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.api.getAdminStats();
      setState(() {
        _stats     = data['stats'];
        _loading   = false;
        _lastFetch = DateTime.now();
      });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Analytics'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _load,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _loading
          ? const LoadingView(message: 'Loading analytics…')
          : _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : _buildBody(),
    );
  }

  Widget _buildBody() {
    final v = (_stats?['videos']  as Map<String, dynamic>?) ?? {};
    final c = (_stats?['courses'] as Map<String, dynamic>?) ?? {};
    final bp = (c['by_platform']  as Map<String, dynamic>?) ?? {};

    final videoTotal = (v['total'] ?? 0) as int;
    final courseTotal = (c['total'] ?? 0) as int;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Analytics Dashboard', style: Theme.of(context).textTheme.headlineMedium),
                  if (_lastFetch != null)
                    Text(
                      'Refreshed ${_lastFetch!.hour.toString().padLeft(2,"0")}:${_lastFetch!.minute.toString().padLeft(2,"0")}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textHint),
                    ),
                ]),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Top stats
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12, mainAxisSpacing: 12,
            childAspectRatio: 1.35,
            children: [
              StatCard(
                label: 'TOTAL VIDEOS',
                value: '${v['total'] ?? 0}',
                sub: '${v['supported'] ?? 0} supported',
                accentColor: AppColors.primary,
                icon: Icons.video_library,
              ),
              StatCard(
                label: 'TOTAL COURSES',
                value: '${c['total'] ?? 0}',
                sub: '${c['arabic'] ?? 0} Arabic',
                accentColor: AppColors.accent,
                icon: Icons.school,
              ),
              StatCard(
                label: 'FREE COURSES',
                value: '${c['free'] ?? 0}',
                sub: '${c['paid'] ?? 0} paid',
                accentColor: AppColors.accentGreen,
                icon: Icons.money_off,
              ),
              StatCard(
                label: 'UNSUPPORTED',
                value: '${v['unsupported'] ?? 0}',
                sub: 'Videos need training',
                accentColor: AppColors.error,
                icon: Icons.warning_amber,
              ),
            ],
          ).animate().fadeIn(delay: 100.ms),

          const SizedBox(height: 20),

          // Video coverage
          if (videoTotal > 0) ...[
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Video Coverage', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 16),
                  _ProgressRow(
                    label: 'Supported',
                    value: (v['supported'] ?? 0) as int,
                    total: videoTotal,
                    color: AppColors.online,
                  ),
                  const SizedBox(height: 10),
                  _ProgressRow(
                    label: 'Unsupported',
                    value: (v['unsupported'] ?? 0) as int,
                    total: videoTotal,
                    color: AppColors.error,
                  ),
                ],
              ),
            ).animate().fadeIn(delay: 150.ms),
            const SizedBox(height: 12),
          ],

          // Course breakdown
          if (courseTotal > 0) ...[
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Course Breakdown', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 16),
                  _ProgressRow(label: 'Arabic',  value: (c['arabic']  ?? 0) as int, total: courseTotal, color: AppColors.accent),
                  const SizedBox(height: 8),
                  _ProgressRow(label: 'English', value: (c['english'] ?? 0) as int, total: courseTotal, color: AppColors.primary),
                  const SizedBox(height: 8),
                  _ProgressRow(label: 'Free',    value: (c['free']    ?? 0) as int, total: courseTotal, color: AppColors.accentGreen),
                  const SizedBox(height: 8),
                  _ProgressRow(label: 'Paid',    value: (c['paid']    ?? 0) as int, total: courseTotal, color: AppColors.warn),
                ],
              ),
            ).animate().fadeIn(delay: 200.ms),
            const SizedBox(height: 12),
          ],

          // Platform distribution
          if (bp.isNotEmpty) ...[
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Platform Distribution', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 16),
                  ...bp.entries.map((e) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _ProgressRow(
                      label: e.key,
                      value: e.value as int,
                      total: courseTotal,
                      color: _platformColor(e.key),
                    ),
                  )),
                ],
              ),
            ).animate().fadeIn(delay: 250.ms),
            const SizedBox(height: 12),
          ],

          // Detail tables
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _StatsTable(title: 'Video Stats', data: v)),
              const SizedBox(width: 12),
              Expanded(child: _StatsTable(
                title: 'Course Stats',
                data: Map.fromEntries(c.entries.where((e) => e.key != 'by_platform')),
              )),
            ],
          ).animate().fadeIn(delay: 300.ms),
        ],
      ),
    );
  }

  Color _platformColor(String? p) {
    switch (p) {
      case 'youtube': return const Color(0xFFFF0000);
      case 'udemy':   return const Color(0xFFA435F0);
      default:        return AppColors.textSecondary;
    }
  }
}

class _ProgressRow extends StatelessWidget {
  final String label;
  final int    value;
  final int    total;
  final Color  color;

  const _ProgressRow({
    required this.label,
    required this.value,
    required this.total,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final pct = total > 0 ? value / total : 0.0;
    return Column(
      children: [
        Row(children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
          ),
          Text('$value', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
          Text(' / $total', style: const TextStyle(fontSize: 12, color: AppColors.textHint)),
        ]),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct.clamp(0.0, 1.0),
            backgroundColor: AppColors.borderLight,
            color: color,
            minHeight: 7,
          ),
        ),
      ],
    );
  }
}

class _StatsTable extends StatelessWidget {
  final String title;
  final Map<String, dynamic> data;
  const _StatsTable({required this.title, required this.data});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          ...data.entries.map((e) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    e.key.replaceAll('_', ' '),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
                Text(
                  e.value.toString(),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }
}
