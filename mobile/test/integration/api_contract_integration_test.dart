import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/sync/sync_service.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/dashboard/data/dashboard.dart';
import 'package:mobile/features/students/data/student.dart';
import 'package:mobile/features/clinical_entry/data/clinical_entry_repository.dart';
import 'package:mobile/features/biometrics/data/biometric_repository.dart';

class MockContractAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  MockContractAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final client = ApiClient();
  final Map<String, String> secureStore = {};

  setUpAll(() {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      final args = methodCall.arguments as Map?;
      final key = args?['key']?.toString();
      switch (methodCall.method) {
        case 'read':
          return key != null ? secureStore[key] : null;
        case 'write':
          final value = args?['value']?.toString();
          if (key != null && value != null) {
            secureStore[key] = value;
          } else if (key != null) {
            secureStore.remove(key);
          }
          return null;
        case 'delete':
          if (key != null) secureStore.remove(key);
          return null;
        case 'deleteAll':
          secureStore.clear();
          return null;
        case 'containsKey':
          return key != null && secureStore.containsKey(key);
        default:
          return null;
      }
    });
  });

  setUp(() {
    secureStore
      ..clear()
      ..['myopia_access_token'] = 'mock_jwt_token_for_tests'
      ..['myopia_refresh_token'] = 'mock_refresh_token'
      ..['myopia_username'] = 'dr_contract';
  });

  group('Tier 3: API Contract & Backend Integration Tests', () {
    test('1. Dashboard Overview Contract maps DRF statistics correctly', () async {
      final mockData = {
        'total_visits': 142,
        'total_students': 98,
        'today_entries': 12,
        'followup_count': 44,
        'pending_count': 7,
        'overdue_count': 3,
      };

      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.userOverview);
        expect(options.method, 'GET');
        return ResponseBody.fromString(
          jsonEncode(mockData),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = DashboardRepository();
      final overview = await repo.fetchOverview();

      expect(overview.totalVisits, 142);
      expect(overview.totalStudents, 98);
      expect(overview.todayEntries, 12);
      expect(overview.followupCount, 44);
      expect(overview.pendingCount, 7);
      expect(overview.overdueCount, 3);
    });

    test('2. Student Cohort Directory Contract maps paginated results correctly', () async {
      final mockData = {
        'count': 1,
        'next': null,
        'previous': null,
        'results': [
          {
            'student_id': 'STU-2026-0001',
            'name': 'Aarav Sharma',
            'school_name': 'Delhi Public School',
            'age': 10,
            'gender': 'Male',
            'status': 'active',
            'last_visit': '2026-11-20',
          }
        ],
      };

      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.userStudents);
        expect(options.method, 'GET');
        expect(options.queryParameters['page'], 1);
        expect(options.queryParameters['search'], 'Aarav');
        return ResponseBody.fromString(
          jsonEncode(mockData),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = StudentRepository();
      final res = await repo.fetchStudents(page: 1, search: 'Aarav');

      expect(res.count, 1);
      expect(res.results.length, 1);
      expect(res.results.first.name, 'Aarav Sharma');
      expect(res.results.first.schoolName, 'Delhi Public School');
      expect(res.results.first.gender, 'Male');
    });

    test('3. Student Detail & Visit Timeline Contract deserialization', () async {
      final mockData = {
        'student_id': 'STU-2026-0001',
        'name': 'Aarav Sharma',
        'age': 10,
        'gender': 'Male',
        'school_name': 'DPS RK Puram',
        'parental_myopia': 'None',
        'status': 'active',
        'timeline': [
          {
            'id': 1,
            'visit_date': '2026-11-20',
            'visit_type': 'BASELINE',
            'ocular': {
              'spherical_power_right_eye': '-1.25',
              'spherical_power_left_eye': '-1.00',
              'axial_length_right_eye': '23.45',
            },
          }
        ],
      };

      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.studentDetails('STU-2026-0001'));
        expect(options.method, 'GET');
        return ResponseBody.fromString(
          jsonEncode(mockData),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = StudentRepository();
      final detail = await repo.fetchStudentDetail('STU-2026-0001');

      expect(detail.studentId, 'STU-2026-0001');
      expect(detail.name, 'Aarav Sharma');
      expect(detail.timeline.length, 1);
      expect(detail.timeline.first.visitType, 'BASELINE');
      expect(detail.timeline.first.ocular?['spherical_power_right_eye'], '-1.25');
    });

    test('4. Baseline Clinical Intake Contract verifies 5-stage schema submission', () async {
      final payload = {
        'name': 'Riya Patel',
        'age': 9,
        'gender': 'Female',
        'school_name': 'St. Xavier School',
        'ocular': {
          'uncorrectedvisual_acuity_right_eye': '6/12',
          'uncorrectedvisual_acuity_left_eye': '6/9',
          'spherical_power_right_eye': '-1.50',
          'spherical_power_left_eye': '-1.25',
          'axial_length_right_eye': '23.80',
          'axial_length_left_eye': '23.65',
        },
        'lifestyle': {
          'outdoor_duration': '1-2 hrs',
          'screen_time': '3-4 hrs',
        },
        'environment': {'lighting': 'Good', 'school_type': 'Private'},
        'history': {'diagnosed_earlier': true, 'compliance': 'Full-time'},
        'awareness': {'aware_eye_strain': true},
      };

      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.submitStudent);
        expect(options.method, 'POST');
        final data = options.data as Map<String, dynamic>;
        expect(data['name'], 'Riya Patel');
        expect(data['ocular']['spherical_power_right_eye'], '-1.50');
        expect(data['lifestyle']['screen_time'], '3-4 hrs');

        return ResponseBody.fromString(
          jsonEncode({
            'status': 'success',
            'student_id': 'STU-2026-0099',
            'message': 'Baseline submitted successfully',
          }),
          201,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = ClinicalEntryRepository();
      final res = await repo.submitBaselineIntake(payload);

      expect(res['status'], 'success');
      expect(res['student_id'], 'STU-2026-0099');
      expect(res['message'], 'Baseline submitted successfully');
    });

    test('5. Follow-up Visit Submission Contract verifies delta submission', () async {
      final payload = {
        'student_id': 'STU-2026-0099',
        'ocular': {
          'uncorrectedvisual_acuity_right_eye': '6/9',
          'uncorrectedvisual_acuity_left_eye': '6/6',
        },
        'lifestyle': {'outdoor_duration': '2-3 hrs'},
      };

      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.submitFollowup);
        expect(options.method, 'POST');
        final data = options.data as Map<String, dynamic>;
        expect(data['student_id'], 'STU-2026-0099');

        return ResponseBody.fromString(
          jsonEncode({
            'status': 'success',
            'student_id': 'STU-2026-0099',
            'message': 'Follow-up submitted successfully',
          }),
          201,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = ClinicalEntryRepository();
      final res = await repo.submitFollowupVisit(payload);

      expect(res['status'], 'success');
      expect(res['student_id'], 'STU-2026-0099');
    });

    test('6. Biometric AI Re-ID Contract formats base64 and parses match result', () async {
      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.faceIdentify);
        expect(options.method, 'POST');
        final data = options.data as Map<String, dynamic>;
        expect((data['image'] as String).startsWith('data:image/jpeg;base64,'), true);

        return ResponseBody.fromString(
          jsonEncode({
            'status': 'success',
            'message': 'Match found.',
            'student': {
              'student_id': 'STU-2026-0001',
              'name': 'Aarav Sharma',
              'status': 'active',
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = BiometricRepository();
      final match = await repo.identifyFace('iVBORw0KGgoAAAANSUhEUgAA...');

      expect(match.isMatch, true);
      expect(match.studentId, 'STU-2026-0001');
      expect(match.name, 'Aarav Sharma');
      expect(match.message, 'Match found.');
    });

    test('7. Concurrent 401 responses coalesce single-flight token refresh and store rotated refresh token', () async {
      int refreshCalls = 0;

      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        if (options.path == ApiEndpoints.refreshToken) {
          refreshCalls++;
          final body = options.data as Map;
          expect(body['refresh'], 'mock_refresh_token');
          return ResponseBody.fromString(
            jsonEncode({
              'access': 'rotated_access_token',
              'refresh': 'rotated_refresh_token',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }

        if (options.headers['Authorization'] != 'Bearer rotated_access_token') {
          return ResponseBody.fromString(
            jsonEncode({'detail': 'Given token not valid for any token type'}),
            401,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }

        if (options.path == ApiEndpoints.userOverview) {
          return ResponseBody.fromString(
            jsonEncode({
              'total_visits': 10,
              'total_students': 5,
              'today_entries': 1,
              'followup_count': 2,
              'pending_count': 1,
              'overdue_count': 0,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }

        return ResponseBody.fromString(
          jsonEncode({'count': 0, 'next': null, 'previous': null, 'results': []}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final responses = await Future.wait([
        client.dio.get(ApiEndpoints.userOverview),
        client.dio.get(ApiEndpoints.userStudents),
      ]);

      expect(responses[0].statusCode, 200);
      expect(responses[1].statusCode, 200);
      expect(refreshCalls, 1);
      expect(secureStore['myopia_access_token'], 'rotated_access_token');
      expect(secureStore['myopia_refresh_token'], 'rotated_refresh_token');
    });

    test('8. SyncService drops permanent 4xx items while retaining transient network failures', () async {
      final syncService = SyncService(dio: client.dio);
      await syncService.enqueue(SyncItemType.baseline, {'name': 'Bad Validation'});
      await syncService.enqueue(SyncItemType.followup, {'student_id': 'STU-1'});
      expect(await syncService.getPendingCount(), 2);

      int callIndex = 0;
      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        callIndex++;
        if (callIndex == 1) {
          return ResponseBody.fromString(
            jsonEncode({'age': ['Must be positive']}),
            400,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Simulated offline connection',
        );
      });

      final result = await syncService.syncAll();

      expect(result['synced'], 0);
      expect(result['failed'], 2);
      expect(await syncService.getPendingCount(), 1);
      final remaining = await syncService.getQueue();
      expect(remaining.first.type, SyncItemType.followup);
    });

    test('9. AuthRepository logout sends refresh token to /api/logout/ and clears local storage', () async {
      String? blacklistedRefresh;
      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.logout);
        expect(options.method, 'POST');
        blacklistedRefresh = (options.data as Map)['refresh']?.toString();
        return ResponseBody.fromString(
          jsonEncode({'message': 'Logged out successfully.'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final authRepo = AuthRepository(dio: client.dio);
      await authRepo.logout();

      expect(blacklistedRefresh, 'mock_refresh_token');
      expect(secureStore.containsKey('myopia_access_token'), false);
      expect(secureStore.containsKey('myopia_refresh_token'), false);
    });

    test('10. AuthRepository getProfile fetches /api/user/profile/ and syncs username', () async {
      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.userProfile);
        expect(options.method, 'GET');
        return ResponseBody.fromString(
          jsonEncode({
            'id': 14,
            'username': 'dr_kavya',
            'email': 'kavya@hospital.org',
            'role': 'user',
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final authRepo = AuthRepository(dio: client.dio);
      final profile = await authRepo.getProfile();

      expect(profile.id, 14);
      expect(profile.username, 'dr_kavya');
      expect(profile.email, 'kavya@hospital.org');
      expect(profile.role, 'user');
      expect(secureStore['myopia_username'], 'dr_kavya');
    });

    test('11. AuthRepository updateProfile updates username, requires currentPassword for password changes, and surfaces 400 errors', () async {
      final authRepo = AuthRepository(dio: client.dio);

      // Missing current password throws locally before network call
      await expectLater(
        () => authRepo.updateProfile(
          username: 'dr_kavya',
          newPassword: 'NewStrongPassword1!',
        ),
        throwsA(
          predicate<Exception>(
            (e) => e.toString().contains('Current password is required'),
          ),
        ),
      );

      // Username update -> 200 without reauth
      dynamic capturedPayload;
      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.userProfile);
        expect(options.method, 'PUT');
        capturedPayload = options.data;
        return ResponseBody.fromString(
          jsonEncode({
            'message': 'Profile updated successfully.',
            'user': {
              'id': 14,
              'username': 'dr_kavya_md',
              'email': 'kavya@hospital.org',
              'role': 'user',
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final usernameRes = await authRepo.updateProfile(username: ' dr_kavya_md ');
      expect(capturedPayload, {'username': 'dr_kavya_md'});
      expect(usernameRes.requiresReauth, false);
      expect(usernameRes.user.username, 'dr_kavya_md');
      expect(secureStore['myopia_username'], 'dr_kavya_md');

      // Password update -> 200 with requires_reauth: true
      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        capturedPayload = options.data;
        return ResponseBody.fromString(
          jsonEncode({
            'message': 'Profile and password updated successfully. Please sign in again.',
            'user': {
              'id': 14,
              'username': 'dr_kavya_md',
              'email': 'kavya@hospital.org',
              'role': 'user',
            },
            'requires_reauth': true,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final pwdRes = await authRepo.updateProfile(
        username: 'dr_kavya_md',
        currentPassword: 'OldPassword1!',
        newPassword: 'NewStrongPassword1!',
      );
      expect(capturedPayload, {
        'username': 'dr_kavya_md',
        'current_password': 'OldPassword1!',
        'password': 'NewStrongPassword1!',
      });
      expect(pwdRes.requiresReauth, true);

      // Server 400 validation error extracted accurately
      client.dio.httpClientAdapter = MockContractAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({'error': 'Current password is incorrect.'}),
          400,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      await expectLater(
        () => authRepo.updateProfile(
          username: 'dr_kavya_md',
          currentPassword: 'WrongPassword',
          newPassword: 'NewStrongPassword1!',
        ),
        throwsA(
          predicate<Exception>(
            (e) => e.toString().contains('Current password is incorrect.'),
          ),
        ),
      );
    });

    test('12. ClinicalEntryRepository fetchDynamicQuestions fetches, filters, and sorts /api/forms/questions/', () async {
      client.dio.httpClientAdapter = MockContractAdapter((options) async {
        expect(options.path, ApiEndpoints.formQuestions);
        expect(options.method, 'GET');
        return ResponseBody.fromString(
          jsonEncode([
            {
              'id': 20,
              'section': 'b',
              'label': 'Wears Blue-Light Glasses?',
              'input_type': 'boolean',
              'order': 2,
              'is_active': true,
            },
            {
              'id': 19,
              'section': 'A',
              'label': 'Inactive Deprecated Question',
              'input_type': 'text',
              'order': 0,
              'is_active': false,
            },
            {
              'id': 10,
              'section': 'A',
              'label': 'Parent Occupation',
              'input_type': 'text',
              'order': 1,
              'is_active': true,
            },
          ]),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final repo = ClinicalEntryRepository();
      final questions = await repo.fetchDynamicQuestions();

      expect(questions.length, 2);
      expect(questions[0].id, 10);
      expect(questions[0].section, 'A');
      expect(questions[0].label, 'Parent Occupation');
      expect(questions[1].id, 20);
      expect(questions[1].section, 'B');
      expect(questions[1].inputType, 'boolean');
    });
  });
}
