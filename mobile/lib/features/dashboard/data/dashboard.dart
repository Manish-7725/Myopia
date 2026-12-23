import 'package:dio/dio.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';

class DashboardOverview {
  final int totalVisits;
  final int totalStudents;
  final int todayEntries;
  final int followupCount;
  final int pendingCount;
  final int overdueCount;

  DashboardOverview({
    required this.totalVisits,
    required this.totalStudents,
    required this.todayEntries,
    required this.followupCount,
    required this.pendingCount,
    required this.overdueCount,
  });

  factory DashboardOverview.fromJson(Map<String, dynamic> json) {
    int parseCount(dynamic value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    return DashboardOverview(
      totalVisits: parseCount(json['total_visits']),
      totalStudents: parseCount(json['total_students']),
      todayEntries: parseCount(json['today_entries']),
      followupCount: parseCount(json['followup_count']),
      pendingCount: parseCount(json['pending_count']),
      overdueCount: parseCount(json['overdue_count']),
    );
  }
}

class DashboardRepository {
  final _client = ApiClient();
  final _storage = SecureStorageService();

  Future<String?> getClinicianUsername() async {
    return await _storage.getUsername();
  }

  Future<DashboardOverview> fetchOverview() async {
    try {
      final response = await _client.dio.get(ApiEndpoints.userOverview);
      if (response.statusCode == 200 && response.data is Map) {
        return DashboardOverview.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
      }
      throw Exception('Failed to load study statistics');
    } on DioException catch (e) {
      final errData = e.response?.data;
      if (errData is Map) {
        final msg = errData['detail'] ?? errData['error'];
        if (msg != null) {
          throw Exception(msg.toString());
        }
      }
      throw Exception('Could not connect to clinical server: ${e.message}');
    }
  }
}
