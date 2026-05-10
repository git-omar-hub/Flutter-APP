import 'dart:io';
import 'package:dio/dio.dart';

class ApiService {
  static const String _defaultBase = 'http://192.168.1.1:5000';

  final Dio _dio;
  final String baseUrl;

  ApiService({String? baseUrl})
      : baseUrl = baseUrl ?? _defaultBase,
        _dio = Dio(BaseOptions(
          baseUrl: baseUrl ?? _defaultBase,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 30),
          headers: {'Content-Type': 'application/json'},
        )) {
    _dio.interceptors.add(LogInterceptor(
      requestBody: true,
      responseBody: true,
      logPrint: (o) => debugPrint('[API] $o'),
    ));
  }

  // ── System ────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> getRoot() async {
    final r = await _dio.get('/');
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getHealth() async {
    final r = await _dio.get('/health');
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getSystemInfo() async {
    final r = await _dio.get('/api/system/info');
    return r.data as Map<String, dynamic>;
  }

  // ── Info ──────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> getWords() async {
    final r = await _dio.get('/api/words');
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getSignsDetails() async {
    final r = await _dio.get('/api/signs/details');
    return r.data as Map<String, dynamic>;
  }

  // ── Translation ───────────────────────────────────────────────────
  Future<Map<String, dynamic>> textToVideo(String text) async {
    final r = await _dio.post('/api/text-to-video', data: {'text': text});
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> detectSign(
    File videoFile, {
    double confidenceThreshold = 0.5,
  }) async {
    final formData = FormData.fromMap({
      'video': await MultipartFile.fromFile(
        videoFile.path,
        filename: 'video.mp4',
      ),
    });
    final r = await _dio.post(
      '/api/detect-sign',
      data: formData,
      queryParameters: {'confidence_threshold': confidenceThreshold},
      options: Options(contentType: 'multipart/form-data'),
    );
    return r.data as Map<String, dynamic>;
  }

  // ── Videos ────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> getVideosList() async {
    final r = await _dio.get('/api/videos/list');
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getVideosDatabase({
    int skip = 0,
    int limit = 100,
  }) async {
    final r = await _dio.get(
      '/api/videos/database',
      queryParameters: {'skip': skip, 'limit': limit},
    );
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getVideoInfo(String signName) async {
    final r = await _dio.get('/api/videos/$signName');
    return r.data as Map<String, dynamic>;
  }

  String videoStreamUrl(String word) => '$baseUrl/api/stream/$word';
  String videoDownloadUrl(String word) => '$baseUrl/api/video/$word';

  // ── Courses ───────────────────────────────────────────────────────
  Future<Map<String, dynamic>> getCourses({
    String? category,
    String? language,
    bool? free,
    String? platform,
    int skip = 0,
    int limit = 20,
  }) async {
    final params = <String, dynamic>{'skip': skip, 'limit': limit};
    if (category != null) params['category'] = category;
    if (language != null) params['language'] = language;
    if (free != null) params['free'] = free;
    if (platform != null) params['platform'] = platform;
    final r = await _dio.get('/api/courses', queryParameters: params);
    return r.data as Map<String, dynamic>;
  }

  Future<List<String>> getCourseCategories() async {
    final r = await _dio.get('/api/courses/categories');
    final data = r.data as Map<String, dynamic>;
    return List<String>.from(data['categories'] ?? []);
  }

  Future<List<String>> getCoursePlatforms() async {
    final r = await _dio.get('/api/courses/platforms');
    final data = r.data as Map<String, dynamic>;
    return List<String>.from(data['platforms'] ?? []);
  }

  Future<List<String>> getCourseLanguages() async {
    final r = await _dio.get('/api/courses/languages');
    final data = r.data as Map<String, dynamic>;
    return List<String>.from(data['languages'] ?? []);
  }

  Future<Map<String, dynamic>> getArabicCourses() async {
    final r = await _dio.get('/api/courses/arabic');
    return r.data as Map<String, dynamic>;
  }

  // ── Admin ─────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> getAdminStats() async {
    final r = await _dio.get('/api/admin/stats');
    return r.data as Map<String, dynamic>;
  }

  // ── Development ───────────────────────────────────────────────────
  Future<Map<String, dynamic>> uploadTestVideo(File videoFile) async {
    final formData = FormData.fromMap({
      'video': await MultipartFile.fromFile(videoFile.path),
    });
    final r = await _dio.post(
      '/api/upload-test',
      data: formData,
      options: Options(contentType: 'multipart/form-data'),
    );
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> testPrediction() async {
    final r = await _dio.get('/api/test/prediction');
    return r.data as Map<String, dynamic>;
  }
}

// ── Error helpers ─────────────────────────────────────────────────
String apiErrorMessage(dynamic error) {
  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Connection timed out. Check your network.';
      case DioExceptionType.connectionError:
        return 'Could not reach server. Check the base URL.';
      case DioExceptionType.badResponse:
        final data = error.response?.data;
        if (data is Map && data['detail'] != null) return data['detail'].toString();
        return 'Server error ${error.response?.statusCode}';
      default:
        return 'Network error: ${error.message}';
    }
  }
  return error.toString();
}

void debugPrint(String msg) {
  // ignore: avoid_print
  print(msg);
}
