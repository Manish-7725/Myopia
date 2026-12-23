import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/students/data/student.dart';
import 'package:mobile/features/students/presentation/screens/students_screen.dart';

class _StudentsStubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _StudentsStubAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, int status) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
  });

  test('StudentRepository.fetchStudents sends visit_from and visit_to as YYYY-MM-DD', () async {
    final client = ApiClient();
    final previousAdapter = client.dio.httpClientAdapter;
    addTearDown(() => client.dio.httpClientAdapter = previousAdapter);

    Map<String, dynamic>? capturedQuery;
    client.dio.httpClientAdapter = _StudentsStubAdapter((options) async {
      capturedQuery = Map<String, dynamic>.from(options.queryParameters);
      return _json({
        'count': 1,
        'next': null,
        'previous': null,
        'results': [
          {
            'student_id': 'STU-DATE-1',
            'name': 'Riya Patel',
            'school_name': 'Green Park',
            'age': 9,
            'gender': 'Female',
            'status': 'active',
            'last_visit': '2026-11-20',
          },
        ],
      }, 200);
    });

    final repo = StudentRepository();
    final result = await repo.fetchStudents(
      search: 'Riya',
      gender: 'Female',
      visitFrom: DateTime(2026, 11, 5),
      visitTo: DateTime(2026, 11, 20),
    );

    expect(result.count, equals(1));
    expect(capturedQuery?['search'], equals('Riya'));
    expect(capturedQuery?['gender'], equals('Female'));
    expect(capturedQuery?['visit_from'], equals('2026-11-05'));
    expect(capturedQuery?['visit_to'], equals('2026-11-20'));
  });

  testWidgets('StudentsScreen renders Visit Date chip cleanly at 320x568 @ 1.4x', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = ApiClient();
    final previousAdapter = client.dio.httpClientAdapter;
    addTearDown(() => client.dio.httpClientAdapter = previousAdapter);

    client.dio.httpClientAdapter = _StudentsStubAdapter((options) async {
      if (options.path == ApiEndpoints.userStudents) {
        return _json({
          'count': 0,
          'next': null,
          'previous': null,
          'results': const [],
        }, 200);
      }
      return _json({}, 200);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: StudentsScreen(onStartScreening: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Visit Date'), findsOneWidget);
    expect(find.text('Search by student name, ID or school...'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
