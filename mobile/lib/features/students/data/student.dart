import 'package:dio/dio.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';

class StudentSummary {
  final String studentId;
  final String name;
  final String schoolName;
  final int age;
  final String gender;
  final String status;
  final String lastVisit;

  StudentSummary({
    required this.studentId,
    required this.name,
    required this.schoolName,
    required this.age,
    required this.gender,
    required this.status,
    required this.lastVisit,
  });

  factory StudentSummary.fromJson(Map<String, dynamic> json) {
    return StudentSummary(
      studentId: json['student_id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      schoolName: json['school_name']?.toString() ?? '',
      age: json['age'] is int ? json['age'] : (int.tryParse(json['age']?.toString() ?? '0') ?? 0),
      gender: json['gender']?.toString() ?? 'Unknown',
      status: json['status']?.toString() ?? 'active',
      lastVisit: json['last_visit']?.toString() ?? 'No visits',
    );
  }
}

class StudentPaginatedResponse {
  final int count;
  final String? next;
  final String? previous;
  final List<StudentSummary> results;

  StudentPaginatedResponse({
    required this.count,
    this.next,
    this.previous,
    required this.results,
  });

  factory StudentPaginatedResponse.fromJson(Map<String, dynamic> json) {
    final list = json['results'] as List? ?? [];
    return StudentPaginatedResponse(
      count: json['count'] as int? ?? 0,
      next: json['next'] as String?,
      previous: json['previous'] as String?,
      results: list.map((item) => StudentSummary.fromJson(item as Map<String, dynamic>)).toList(),
    );
  }
}

class VisitTimelineItem {
  final int id;
  final String visitDate;
  final String visitType;
  final Map<String, dynamic>? ocular;
  final Map<String, dynamic>? lifestyle;
  final Map<String, dynamic>? environment;
  final Map<String, dynamic>? history;
  final Map<String, dynamic>? awareness;

  VisitTimelineItem({
    required this.id,
    required this.visitDate,
    required this.visitType,
    this.ocular,
    this.lifestyle,
    this.environment,
    this.history,
    this.awareness,
  });

  factory VisitTimelineItem.fromJson(Map<String, dynamic> json) {
    return VisitTimelineItem(
      id: json['id'] is int ? json['id'] : 0,
      visitDate: json['visit_date']?.toString() ?? '',
      visitType: json['visit_type']?.toString() ?? 'BASELINE',
      ocular: json['ocular'] is Map<String, dynamic> ? json['ocular'] : null,
      lifestyle: json['lifestyle'] is Map<String, dynamic> ? json['lifestyle'] : null,
      environment: json['environment'] is Map<String, dynamic> ? json['environment'] : null,
      history: json['history'] is Map<String, dynamic> ? json['history'] : null,
      awareness: json['awareness'] is Map<String, dynamic> ? json['awareness'] : null,
    );
  }
}

class StudentDetail {
  final String studentId;
  final String name;
  final String schoolName;
  final int age;
  final String gender;
  final double? height;
  final double? weight;
  final String parentalMyopia;
  final String status;
  final String? nextFollowUpDate;
  final List<VisitTimelineItem> timeline;

  StudentDetail({
    required this.studentId,
    required this.name,
    required this.schoolName,
    required this.age,
    required this.gender,
    this.height,
    this.weight,
    required this.parentalMyopia,
    required this.status,
    this.nextFollowUpDate,
    required this.timeline,
  });

  factory StudentDetail.fromJson(Map<String, dynamic> json) {
    final rawTimeline = json['timeline'] as List? ?? [];
    return StudentDetail(
      studentId: json['student_id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      schoolName: json['school_name']?.toString() ?? '',
      age: json['age'] is int ? json['age'] : (int.tryParse(json['age']?.toString() ?? '0') ?? 0),
      gender: json['gender']?.toString() ?? 'Unknown',
      height: json['height'] != null ? double.tryParse(json['height'].toString()) : null,
      weight: json['weight'] != null ? double.tryParse(json['weight'].toString()) : null,
      parentalMyopia: json['parental_myopia']?.toString() ?? 'None',
      status: json['status']?.toString() ?? 'active',
      nextFollowUpDate: json['next_follow_up_date']?.toString(),
      timeline: rawTimeline
          .map((v) => VisitTimelineItem.fromJson(v as Map<String, dynamic>))
          .toList(),
    );
  }
}

class StudentRepository {
  final _client = ApiClient();

  String _extractDioError(DioException e) {
    final raw = e.response?.data;
    if (raw is Map) {
      final msg = raw['detail'] ?? raw['error'] ?? raw['message'];
      if (msg != null) return msg.toString();
    }
    return e.message ?? 'Network error';
  }

  static String _formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  // 1. Fetch paginated students for Directory & Search
  Future<StudentPaginatedResponse> fetchStudents({
    String? search,
    String? gender,
    DateTime? visitFrom,
    DateTime? visitTo,
    int page = 1,
  }) async {
    try {
      final queryParams = <String, dynamic>{
        'page': page,
      };

      if (search != null && search.trim().isNotEmpty) {
        queryParams['search'] = search.trim();
      }

      if (gender != null && gender != 'All') {
        queryParams['gender'] = gender;
      }

      if (visitFrom != null) {
        queryParams['visit_from'] = _formatIsoDate(visitFrom);
      }

      if (visitTo != null) {
        queryParams['visit_to'] = _formatIsoDate(visitTo);
      }

      final response = await _client.dio.get(
        ApiEndpoints.userStudents,
        queryParameters: queryParams,
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return StudentPaginatedResponse.fromJson(response.data as Map<String, dynamic>);
      }

      throw Exception('Failed to load students: ${response.statusCode}');
    } on DioException catch (e) {
      throw Exception(_extractDioError(e));
    }
  }

  // 2. Fetch complete detail & longitudinal timeline for a specific student
  Future<StudentDetail> fetchStudentDetail(String studentId) async {
    try {
      final response = await _client.dio.get(
        ApiEndpoints.studentDetails(studentId),
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return StudentDetail.fromJson(response.data as Map<String, dynamic>);
      }

      throw Exception('Failed to load student details: ${response.statusCode}');
    } on DioException catch (e) {
      throw Exception(_extractDioError(e));
    }
  }
}