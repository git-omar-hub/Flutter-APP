import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/services/api_service.dart';
import '../../../../shared/theme/app_theme.dart';
import '../../../../shared/widgets/shared_widgets.dart';

class CoursesScreen extends StatefulWidget {
  final ApiService api;
  const CoursesScreen({super.key, required this.api});

  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen> {
  // Data
  List<dynamic>  _courses    = [];
  int            _total      = 0;
  List<String>   _categories = [];
  List<String>   _platforms  = [];
  List<String>   _languages  = [];

  // Filters
  String? _selectedCategory;
  String? _selectedLanguage;
  String? _selectedPlatform;
  bool?   _freeOnly;
  int     _skip  = 0;
  final   _limit = 12;

  bool    _loading     = true;
  bool    _filtersReady = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFilters().then((_) => _loadCourses());
  }

  Future<void> _loadFilters() async {
    try {
      final results = await Future.wait([
        widget.api.getCourseCategories(),
        widget.api.getCoursePlatforms(),
        widget.api.getCourseLanguages(),
      ]);
      setState(() {
        _categories   = results[0];
        _platforms    = results[1];
        _languages    = results[2];
        _filtersReady = true;
      });
    } catch (_) {
      setState(() => _filtersReady = true);
    }
  }

  Future<void> _loadCourses({bool reset = false}) async {
    if (reset) _skip = 0;
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.api.getCourses(
        category: _selectedCategory,
        language: _selectedLanguage,
        platform: _selectedPlatform,
        free:     _freeOnly,
        skip:     _skip,
        limit:    _limit,
      );
      setState(() {
        _courses = data['courses'] ?? [];
        _total   = data['total'] ?? 0;
        _loading = false;
      });
    } catch (e) {
      setState(() { _error = apiErrorMessage(e); _loading = false; });
    }
  }

  void _applyFilter() => _loadCourses(reset: true);

  bool get _hasFilters =>
      _selectedCategory != null || _selectedLanguage != null ||
      _selectedPlatform != null || _freeOnly != null;

  int get _totalPages => (_total / _limit).ceil();
  int get _currentPage => (_skip ~/ _limit) + 1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Courses${_total > 0 ? " · $_total" : ""}'),
        actions: [
          if (_hasFilters)
            TextButton.icon(
              icon: const Icon(Icons.filter_alt_off, size: 16),
              label: const Text('Clear'),
              onPressed: () {
                setState(() {
                  _selectedCategory = null;
                  _selectedLanguage = null;
                  _selectedPlatform = null;
                  _freeOnly         = null;
                });
                _loadCourses(reset: true);
              },
            ),
        ],
      ),
      body: Column(
        children: [
          if (_filtersReady) _buildFilterBar(),
          Expanded(
            child: _loading
                ? const LoadingView(message: 'Loading courses…')
                : _error != null
                ? ErrorView(message: _error!, onRetry: _loadCourses)
                : _courses.isEmpty
                ? const EmptyView(title: 'No courses match filters', icon: Icons.school)
                : _buildList(),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      color: AppColors.surfaceCard,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // Category
            _filterDropdown(
              label: 'Category',
              value: _selectedCategory,
              items: _categories,
              onChanged: (v) { setState(() => _selectedCategory = v); _applyFilter(); },
            ),
            const SizedBox(width: 8),
            // Language
            _filterDropdown(
              label: 'Language',
              value: _selectedLanguage,
              items: _languages,
              onChanged: (v) { setState(() => _selectedLanguage = v); _applyFilter(); },
            ),
            const SizedBox(width: 8),
            // Platform
            _filterDropdown(
              label: 'Platform',
              value: _selectedPlatform,
              items: _platforms,
              onChanged: (v) { setState(() => _selectedPlatform = v); _applyFilter(); },
            ),
            const SizedBox(width: 8),
            // Price
            _filterDropdown(
              label: 'Price',
              value: _freeOnly == null ? null : (_freeOnly! ? 'free' : 'paid'),
              items: const ['free', 'paid'],
              onChanged: (v) {
                setState(() => _freeOnly = v == null ? null : v == 'free');
                _applyFilter();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterDropdown({
    required String label,
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    final isActive = value != null;
    return GestureDetector(
      onTap: () => _showFilterSheet(label, value, items, onChanged),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primary.withOpacity(0.1) : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isActive ? AppColors.primary.withOpacity(0.4) : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value ?? label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: isActive ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down, size: 16,
                color: isActive ? AppColors.primary : AppColors.textHint),
          ],
        ),
      ),
    );
  }

  void _showFilterSheet(
    String label,
    String? current,
    List<String> items,
    ValueChanged<String?> onChanged,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Row(
            children: [
              Text(label, style: Theme.of(context).textTheme.headlineSmall),
              const Spacer(),
              if (current != null)
                TextButton(
                  onPressed: () { onChanged(null); Navigator.pop(context); },
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ListTile(
            title: const Text('All'),
            trailing: current == null ? const Icon(Icons.check, color: AppColors.primary) : null,
            onTap: () { onChanged(null); Navigator.pop(context); },
          ),
          ...items.map((item) => ListTile(
            title: Text(item),
            trailing: current == item ? const Icon(Icons.check, color: AppColors.primary) : null,
            onTap: () { onChanged(item); Navigator.pop(context); },
          )),
        ],
      ),
    );
  }

  Widget _buildList() {
    return Column(
      children: [
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: _courses.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (ctx, i) => _CourseCard(
              course: _courses[i] as Map<String, dynamic>,
            ).animate().fadeIn(delay: Duration(milliseconds: 60 * i))
                .slideY(begin: 0.08, end: 0),
          ),
        ),
        if (_totalPages > 1) _buildPagination(),
      ],
    );
  }

  Widget _buildPagination() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: const Border(top: BorderSide(color: AppColors.borderLight)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: _currentPage > 1
                ? () { setState(() => _skip -= _limit); _loadCourses(); }
                : null,
            color: AppColors.primary,
          ),
          Text(
            'Page $_currentPage of $_totalPages',
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: _currentPage < _totalPages
                ? () { setState(() => _skip += _limit); _loadCourses(); }
                : null,
            color: AppColors.primary,
          ),
        ],
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  final Map<String, dynamic> course;
  const _CourseCard({required this.course});

  Color _platformColor(String? p) {
    switch (p) {
      case 'YouTube':  return const Color(0xFFFF0000);
      case 'Udemy':    return const Color(0xFFA435F0);
      case 'Coursera': return const Color(0xFF0056D2);
      default: return AppColors.textSecondary;
    }
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final title    = course['title'] ?? course['name'] ?? 'Untitled';
    final desc     = course['description'] ?? '';
    final platform = course['platform'] as String?;
    final language = course['language'] as String?;
    final category = course['category'] as String?;
    final isFree   = course['free'] as bool?;
    final url      = course['url'] as String?;

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 10),
              if (isFree != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: isFree ? AppColors.onlineBg : AppColors.warnBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isFree ? 'Free' : 'Paid',
                    style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w600,
                      color: isFree ? AppColors.online : AppColors.warn,
                    ),
                  ),
                ),
            ],
          ),

          // Description
          if (desc.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(desc,
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                maxLines: 2, overflow: TextOverflow.ellipsis),
          ],

          const SizedBox(height: 10),

          // Tags
          Wrap(
            spacing: 6, runSpacing: 4,
            children: [
              if (platform != null)
                _tag(platform, color: _platformColor(platform)),
              if (language != null) _tag(language),
              if (category != null) _tag(category),
              if (course['rating'] != null) _tag('⭐ ${course['rating']}'),
              if (course['duration'] != null) _tag('⏱ ${course['duration']}'),
            ],
          ),

          // CTA
          if (url != null && url.isNotEmpty) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('View Course'),
                onPressed: () => _open(url),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary, width: 1.2),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tag(String label, {Color? color}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: (color ?? AppColors.primary).withOpacity(0.08),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: (color ?? AppColors.primary).withOpacity(0.2)),
    ),
    child: Text(label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: color ?? AppColors.textSecondary,
        )),
  );
}
