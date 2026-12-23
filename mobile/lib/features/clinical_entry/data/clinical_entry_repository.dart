import 'package:dio/dio.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/sync/sync_service.dart';

class DynamicFormQuestion {
  final int id;
  final String section;
  final String label;
  final String inputType;
  final int order;
  final bool isActive;

  const DynamicFormQuestion({
    required this.id,
    required this.section,
    required this.label,
    required this.inputType,
    this.order = 0,
    this.isActive = true,
  });

  factory DynamicFormQuestion.fromJson(Map<String, dynamic> json) {
    return DynamicFormQuestion(
      id: json['id'] is int
          ? json['id'] as int
          : (int.tryParse(json['id']?.toString() ?? '') ?? 0),
      section: (json['section'] ?? 'A').toString().toUpperCase(),
      label: (json['label'] ?? '').toString(),
      inputType: (json['input_type'] ?? 'text').toString().toLowerCase(),
      order: json['order'] is int
          ? json['order'] as int
          : (int.tryParse(json['order']?.toString() ?? '') ?? 0),
      isActive: json['is_active'] != false,
    );
  }
}

class ClinicalEntryRepository {
  final _client = ApiClient();
  final _syncService = SyncService();

  Future<List<DynamicFormQuestion>> fetchDynamicQuestions() async {
    try {
      final response = await _client.dio.get(ApiEndpoints.formQuestions);
      if (response.statusCode == 200 && response.data is List) {
        final questions = (response.data as List)
            .whereType<Map>()
            .map(
              (item) => DynamicFormQuestion.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .where((q) => q.isActive && q.label.trim().isNotEmpty)
            .toList()
          ..sort((a, b) {
            final byOrder = a.order.compareTo(b.order);
            return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
          });
        return questions;
      }
      throw Exception('Failed to load dynamic questions: ${response.statusCode}');
    } on DioException catch (e) {
      final serverError = _extractServerError(e);
      if (serverError != null) {
        throw Exception(serverError);
      }
      throw Exception('Network error fetching form questions: ${e.message}');
    }
  }

  Future<Map<String, dynamic>> submitBaselineIntake(
    Map<String, dynamic> payload,
  ) async {
    try {
      final response = await _client.dio.post(
        ApiEndpoints.submitStudent,
        data: payload,
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        if (response.data is Map) {
          return Map<String, dynamic>.from(response.data as Map);
        }
        return {'status': 'success'};
      }

      throw Exception('Submission failed with status: ${response.statusCode}');
    } on DioException catch (e) {
      // If network is disconnected or server unreachable, queue offline:
      if (_isNetworkError(e)) {
        await _syncService.enqueue(SyncItemType.baseline, payload);
        return {
          'status': 'offline_queued',
          'student_id': 'QUEUED-OFFLINE',
          'message': 'Saved locally in offline queue',
        };
      }

      final serverError = _extractServerError(e);
      if (serverError != null) {
        throw Exception(serverError);
      }

      throw Exception('Network error during clinical submission: ${e.message}');
    }
  }

  Future<Map<String, dynamic>> submitFollowupVisit(
    Map<String, dynamic> payload,
  ) async {
    try {
      final response = await _client.dio.post(
        ApiEndpoints.submitFollowup,
        data: payload,
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        if (response.data is Map) {
          return Map<String, dynamic>.from(response.data as Map);
        }
        return {'status': 'success'};
      }

      throw Exception('Follow-up submission failed with status: ${response.statusCode}');
    } on DioException catch (e) {
      // If network is disconnected or server unreachable, queue offline:
      if (_isNetworkError(e)) {
        await _syncService.enqueue(SyncItemType.followup, payload);
        return {
          'status': 'offline_queued',
          'student_id': payload['student_id'],
          'message': 'Follow-up saved locally in offline queue',
        };
      }

      final serverError = _extractServerError(e);
      if (serverError != null) {
        throw Exception(serverError);
      }

      throw Exception('Network error during follow-up submission: ${e.message}');
    }
  }

  String? _extractServerError(DioException e) {
    final raw = e.response?.data;
    if (raw is! Map || raw.isEmpty) return null;
    if (raw['detail'] != null) return raw['detail'].toString();
    if (raw['error'] != null) return raw['error'].toString();
    final firstError = raw.values.first;
    if (firstError is List && firstError.isNotEmpty) {
      return firstError.first.toString();
    }
    return firstError?.toString();
  }

  bool _isNetworkError(DioException e) {
    return e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionError ||
        e.error.toString().contains('SocketException') ||
        e.error.toString().contains('Failed host lookup');
  }
}