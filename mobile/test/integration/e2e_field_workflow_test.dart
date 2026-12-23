import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/dashboard/presentation/screens/clinician_profile_screen.dart';
import 'package:mobile/main.dart';

class _StatefulFakeClinicalServer implements HttpClientAdapter {
  final List<Map<String, dynamic>> students = [];
  int totalVisits = 0;
  int followupCount = 0;
  bool loggedOutOnServer = false;
  String clinicianUsername = 'field_doctor';
  String clinicianEmail = 'field_doctor@clinic.org';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == ApiEndpoints.login && options.method == 'POST') {
      final body = options.data as Map;
      clinicianUsername = body['username']?.toString() ?? 'clinician';
      return _json({
        'access': 'e2e_access_token',
        'refresh': 'e2e_refresh_token',
        'role': 'user',
        'user': {'username': clinicianUsername},
      }, 200);
    }

    if (options.path == ApiEndpoints.logout && options.method == 'POST') {
      loggedOutOnServer = true;
      return _json({'message': 'Logged out successfully.'}, 200);
    }

    if (options.headers['Authorization'] != 'Bearer e2e_access_token') {
      return _json({'detail': 'Authentication credentials were not provided.'}, 401);
    }

    if (options.path == ApiEndpoints.userOverview && options.method == 'GET') {
      return _json({
        'total_visits': totalVisits,
        'total_students': students.length,
        'today_entries': totalVisits,
        'followup_count': followupCount,
        'pending_count': students.length,
        'overdue_count': 0,
      }, 200);
    }

    if (options.path == ApiEndpoints.userProfile && options.method == 'GET') {
      return _json({
        'id': 7,
        'username': clinicianUsername,
        'email': clinicianEmail,
        'role': 'user',
      }, 200);
    }

    if (options.path == ApiEndpoints.userProfile && options.method == 'PUT') {
      final data = Map<String, dynamic>.from(options.data as Map);
      final requestedUsername =
          (data['username']?.toString() ?? clinicianUsername).trim();
      final password = data['password']?.toString();
      clinicianUsername = requestedUsername;
      if (password != null && password.isNotEmpty) {
        if ((data['current_password']?.toString() ?? '') != 'StrongPass123!') {
          return _json({'error': 'Current password is incorrect.'}, 400);
        }
        return _json({
          'message':
              'Profile and password updated successfully. Please sign in again.',
          'user': {
            'id': 7,
            'username': clinicianUsername,
            'email': clinicianEmail,
            'role': 'user',
          },
          'requires_reauth': true,
        }, 200);
      }
      return _json({
        'message': 'Profile updated successfully.',
        'user': {
          'id': 7,
          'username': clinicianUsername,
          'email': clinicianEmail,
          'role': 'user',
        },
      }, 200);
    }

    if (options.path == ApiEndpoints.submitStudent && options.method == 'POST') {
      final data = Map<String, dynamic>.from(options.data as Map);
      final studentId = 'STU-2026-000${students.length + 1}';
      totalVisits++;
      students.add({
        'student_id': studentId,
        'name': data['name'],
        'age': data['age'],
        'gender': data['gender'] ?? 'Male',
        'school_name': data['school_name'] ?? '',
        'height': data['height'],
        'weight': data['weight'],
        'parental_myopia': data['parental_myopia'] ?? 'None',
        'status': 'active',
        'last_visit': '2026-11-26',
        'next_follow_up_date': '2027-05-25',
        'timeline': [
          {
            'id': totalVisits,
            'visit_date': '2026-11-26',
            'visit_type': 'BASELINE',
            'ocular': data['ocular'] ?? const {},
            'lifestyle': data['lifestyle'] ?? const {},
            'environment': data['environment'] ?? const {},
          },
        ],
      });
      return _json({
        'status': 'success',
        'student_id': studentId,
        'message': 'Baseline submitted successfully',
      }, 201);
    }

    if (options.path == ApiEndpoints.userStudents && options.method == 'GET') {
      final q = (options.queryParameters['search']?.toString() ?? '').toLowerCase();
      final filtered = q.isEmpty
          ? students
          : students
              .where((s) => s['name'].toString().toLowerCase().contains(q))
              .toList();
      return _json({
        'count': filtered.length,
        'next': null,
        'previous': null,
        'results': filtered
            .map(
              (s) => {
                'student_id': s['student_id'],
                'name': s['name'],
                'school_name': s['school_name'],
                'age': s['age'],
                'gender': s['gender'],
                'status': s['status'],
                'last_visit': s['last_visit'],
              },
            )
            .toList(),
      }, 200);
    }

    if (options.path.contains('/api/user/student/') && options.method == 'GET') {
      final student = students.firstWhere(
        (s) => options.path.contains(s['student_id'].toString()),
        orElse: () => <String, dynamic>{},
      );
      if (student.isEmpty) {
        return _json({'detail': 'Not found.'}, 404);
      }
      return _json(student, 200);
    }

    if (options.path == ApiEndpoints.submitFollowup && options.method == 'POST') {
      final data = Map<String, dynamic>.from(options.data as Map);
      final target = students.firstWhere(
        (s) => s['student_id'] == data['student_id'],
      );
      totalVisits++;
      followupCount++;
      final timeline = target['timeline'] as List;
      timeline.add({
        'id': totalVisits,
        'visit_date': '2026-11-26',
        'visit_type': 'FOLLOW_UP',
        'ocular': data['ocular'] ?? const {},
        'lifestyle': data['lifestyle'] ?? const {},
        'environment': data['environment'] ?? const {},
      });
      return _json({
        'status': 'success',
        'student_id': data['student_id'],
        'message': 'Follow-up submitted successfully',
      }, 201);
    }

    return _json({'error': 'Unhandled route: ${options.method} ${options.path}'}, 404);
  }

  ResponseBody _json(Map<String, dynamic> body, int statusCode) {
    return ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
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
    secureStore.clear();
  });

  testWidgets(
    'Tier 6: Full E2E Field Screening Workflow from Login through Follow-up & Logout',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeServer = _StatefulFakeClinicalServer();
      client.dio.httpClientAdapter = fakeServer;

      // 1. Boot into LoginScreen and sign in
      await tester.pumpWidget(const ProviderScope(child: MyopiaApp()));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Username or Email'),
        'field_doctor',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'StrongPass123!',
      );
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Sign In'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Welcome, Dr. field_doctor'), findsOneWidget);
      expect(find.text('Enrolled Students'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'After Login');

      // 2. Start New Baseline Screening
      await tester.ensureVisible(find.text('New Screening'));
      await tester.tap(find.text('New Screening'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'After opening New Screening');

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Student Full Name *'),
        'Aarav Sharma',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Age (Years) *'),
        '10',
      );

      for (int step = 0; step < 4; step++) {
        final continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
        await tester.ensureVisible(continueBtn);
        await tester.tap(continueBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'After Baseline Step $step Continue');
      }

      final summaryName = find.descendant(
        of: find.byType(Card),
        matching: find.text('Aarav Sharma'),
      );
      await tester.ensureVisible(summaryName);
      expect(summaryName, findsOneWidget);
      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit Examination').first;
      await tester.dragUntilVisible(
        submitBtn,
        find.byType(Scrollable).last,
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'After Baseline Submit');

      expect(find.text('Examination Submitted'), findsOneWidget);
      expect(find.textContaining('STU-2026-0001'), findsOneWidget);

      await tester.tap(find.text('Return to Overview'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'After Return to Overview');
      expect(find.text('Welcome, Dr. field_doctor'), findsOneWidget);

      // 3. Navigate to Cohort Directory & open StudentDetailScreen
      await tester.ensureVisible(find.text('View Cohort'));
      await tester.tap(find.text('View Cohort'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'At Cohort Directory');

      expect(find.text('Student Cohort Directory'), findsOneWidget);
      expect(find.text('Aarav Sharma').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Aarav Sharma'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'After tapping Aarav Sharma');

      await tester.tap(find.text('View Clinical Profile & Timeline'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'At StudentDetailScreen');

      expect(find.text('1 Recorded Visits'), findsOneWidget);
      expect(find.text('Baseline Intake'), findsOneWidget);

      // 4. Launch FollowupEntryWizard from FAB and verify updated timeline
      await tester.tap(find.text('Record Follow-up'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'At FollowupEntryWizard');
      expect(find.text('Aarav Sharma • STU-2026-0001'), findsOneWidget);

      for (int step = 0; step < 3; step++) {
        final continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
        await tester.dragUntilVisible(
          continueBtn,
          find.byType(Scrollable).last,
          const Offset(0, -250),
        );
        await tester.pumpAndSettle();
        await tester.tap(continueBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'After Followup Step $step Continue');
      }

      final saveFollowupBtn = find.widgetWithText(ElevatedButton, 'Save Follow-up').first;
      await tester.dragUntilVisible(
        saveFollowupBtn,
        find.byType(Scrollable).last,
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      await tester.tap(saveFollowupBtn);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'After Followup Submit');

      expect(find.text('Follow-up Visit Recorded'), findsOneWidget);
      await tester.tap(find.text('Return to Profile'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'After Return to Profile');

      expect(find.text('2 Recorded Visits'), findsOneWidget);
      expect(find.text('Follow-up Visit'), findsOneWidget);

      // 5. Open Profile tab, update clinician username, verify updated Dashboard greeting, and log out cleanly
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'On Clinician Profile tab');
      expect(find.text('Dr. field_doctor'), findsOneWidget);
      expect(find.text('field_doctor@clinic.org'), findsNWidgets(2));

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Username'),
        'dr_ananya',
      );
      final saveProfileBtn = find.widgetWithText(ElevatedButton, 'Save Profile');
      await tester.ensureVisible(saveProfileBtn);
      await tester.tap(saveProfileBtn);
      await tester.pumpAndSettle();
      expect(find.text('Profile updated successfully.'), findsOneWidget);
      expect(find.text('Dr. dr_ananya'), findsOneWidget);

      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Returned to Overview');
      expect(find.text('Welcome, Dr. dr_ananya'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.logout));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Log Out'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'After Logout');

      expect(fakeServer.loggedOutOnServer, true);
      expect(secureStore.containsKey('myopia_access_token'), false);
      expect(find.text('Sign In'), findsOneWidget);
    },
  );

  testWidgets(
    'ClinicianProfileScreen password change forces re-authentication on 320x568 with 1.4x scale',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeServer = _StatefulFakeClinicalServer();
      client.dio.httpClientAdapter = fakeServer;
      secureStore['myopia_access_token'] = 'e2e_access_token';
      secureStore['myopia_refresh_token'] = 'e2e_refresh_token';
      secureStore['myopia_username'] = 'field_doctor';

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.4)),
              child: child!,
            ),
            home: const ClinicianProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Dr. field_doctor'), findsOneWidget);

      final changePwdSwitch = find.widgetWithText(
        SwitchListTile,
        'Change Password',
      );
      await tester.dragUntilVisible(
        changePwdSwitch,
        find.byType(SingleChildScrollView),
        const Offset(0, -150),
      );
      await tester.pumpAndSettle();
      await tester.tap(changePwdSwitch);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Current Password'),
        'StrongPass123!',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'New Password'),
        'UpdatedPass987!',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm New Password'),
        'UpdatedPass987!',
      );

      final saveProfileBtn = find.widgetWithText(ElevatedButton, 'Save Profile');
      await tester.dragUntilVisible(
        saveProfileBtn,
        find.byType(SingleChildScrollView),
        const Offset(0, -150),
      );
      await tester.pumpAndSettle();
      await tester.tap(saveProfileBtn);
      await tester.pumpAndSettle();

      expect(fakeServer.loggedOutOnServer, true);
      expect(secureStore.containsKey('myopia_access_token'), false);
      expect(find.widgetWithText(ElevatedButton, 'Sign In'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
