import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/biometrics/data/biometric_repository.dart';
import 'package:mobile/features/biometrics/presentation/screens/face_scanner_screen.dart';
import 'package:mobile/features/students/presentation/screens/student_detail_screen.dart';

class _MockBiometricAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _MockBiometricAdapter(this.handler);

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

ResponseBody _jsonResponse(Map<String, dynamic> body, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final client = ApiClient();

  setUpAll(() {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      if (methodCall.method == 'read') {
        return 'biometric_test_token';
      }
      return null;
    });
  });

  group('Tier 5: Biometric AI Stress & Edge-Case Tests', () {
    test('1. Rejects blank base64 locally without issuing an API call', () async {
      bool called = false;
      client.dio.httpClientAdapter = _MockBiometricAdapter((options) async {
        called = true;
        return _jsonResponse({'error': 'Should not be called'}, 400);
      });

      final repo = BiometricRepository(dio: client.dio);
      final res = await repo.identifyFace('   ');

      expect(called, false);
      expect(res.isMatch, false);
      expect(res.message, 'No image data captured.');
    });

    test('2. Avoids double data-URI prefixing and parses known student match', () async {
      const prefixed = 'data:image/jpeg;base64,/9j/4AAQSkZJRg==';
      String? sentImage;

      client.dio.httpClientAdapter = _MockBiometricAdapter((options) async {
        expect(options.path, ApiEndpoints.faceIdentify);
        sentImage = (options.data as Map)['image']?.toString();
        return _jsonResponse({
          'message': 'Match found.',
          'student': {
            'student_id': 'STU-2026-0777',
            'name': 'Kavya Menon',
            'status': 'active',
          },
        }, 200);
      });

      final repo = BiometricRepository(dio: client.dio);
      final res = await repo.identifyFace(prefixed);

      expect(sentImage, prefixed);
      expect(res.isMatch, true);
      expect(res.studentId, 'STU-2026-0777');
      expect(res.name, 'Kavya Menon');
    });

    test('3. Surfaces multi-face, no-face, anti-spoof, and unregistered responses accurately', () async {
      final scenarios = <Map<String, dynamic>>[
        {
          'status': 400,
          'body': {
            'error': 'Multiple faces detected. Please ensure only one face is in the frame.',
          },
        },
        {
          'status': 400,
          'body': {'error': 'No face detected in the image.'},
        },
        {
          'status': 400,
          'body': {
            'error': 'Excessive glare detected. If using a screen or photo, presentation attacks are prohibited.',
          },
        },
        {
          'status': 404,
          'body': {'error': 'No match found.'},
        },
      ];

      final repo = BiometricRepository(dio: client.dio);

      for (final scenario in scenarios) {
        final expectedStatus = scenario['status'] as int;
        final expectedBody = scenario['body'] as Map<String, dynamic>;

        client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
          return _jsonResponse(expectedBody, expectedStatus);
        });

        final res = await repo.identifyFace('/9j/4AAQSkZJRg==');
        expect(res.isMatch, false);
        expect(res.message, expectedBody['error']);
      }
    });

    test('4. Surfaces DRF throttle detail (429), 503 outage, and rejects incomplete 200 payloads', () async {
      final repo = BiometricRepository(dio: client.dio);

      // 429 Too Many Requests uses DRF 'detail' key
      client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
        return _jsonResponse({
          'detail': 'Request was throttled. Expected available in 59 seconds.',
        }, 429);
      });
      final throttled = await repo.identifyFace('/9j/4AAQSkZJRg==');
      expect(throttled.isMatch, false);
      expect(throttled.message, contains('throttled'));

      // 503 Service Unavailable
      client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
        return _jsonResponse({
          'error': 'Face recognition service is temporarily unavailable. Please try again later.',
        }, 503);
      });
      final unavailable = await repo.identifyFace('/9j/4AAQSkZJRg==');
      expect(unavailable.isMatch, false);
      expect(unavailable.message, contains('temporarily unavailable'));

      // Malformed 200 payload missing student_id must NOT claim isMatch == true
      client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
        return _jsonResponse({'message': 'Match found.', 'student': {}}, 200);
      });
      final malformed = await repo.identifyFace('/9j/4AAQSkZJRg==');
      expect(malformed.isMatch, false);
      expect(malformed.studentId, isNull);
    });

    test(
      '5. registerFace rejects blank studentId or base64 locally without API call',
      () async {
        bool called = false;
        client.dio.httpClientAdapter = _MockBiometricAdapter((options) async {
          called = true;
          return _jsonResponse({'error': 'Should not be called'}, 400);
        });

        final repo = BiometricRepository(dio: client.dio);
        final blankIdResult = await repo.registerFace(
          studentId: '   ',
          base64Image: '/9j/4AAQSkZJRg==',
        );
        final blankImgResult = await repo.registerFace(
          studentId: 'STU-9001',
          base64Image: ' \n ',
        );

        expect(called, false);
        expect(blankIdResult.success, false);
        expect(blankIdResult.message, contains('Student ID'));
        expect(blankImgResult.success, false);
        expect(blankImgResult.message, contains('No image data captured'));
      },
    );

    test(
      '6. registerFace posts student_id and deduplicated data URI to faceRegister',
      () async {
        String? capturedPath;
        dynamic capturedBody;
        client.dio.httpClientAdapter = _MockBiometricAdapter((options) async {
          capturedPath = options.path;
          capturedBody = options.data;
          return _jsonResponse({
            'message': 'Face registered successfully.',
          }, 200);
        });

        final repo = BiometricRepository(dio: client.dio);
        final rawRes = await repo.registerFace(
          studentId: ' STU-9001 ',
          base64Image: '/9j/4AAQSkZJRg==',
        );
        expect(capturedPath, ApiEndpoints.faceRegister);
        expect(capturedBody['student_id'], 'STU-9001');
        expect(capturedBody['image'], 'data:image/jpeg;base64,/9j/4AAQSkZJRg==');
        expect(rawRes.success, true);
        expect(rawRes.message, 'Face registered successfully.');

        await repo.registerFace(
          studentId: 'STU-9001',
          base64Image: 'data:image/png;base64,iVBORw0KGgo=',
        );
        expect(capturedBody['image'], 'data:image/png;base64,iVBORw0KGgo=');
      },
    );

    test(
      '7. registerFace surfaces 400, 404, 429, and 503 error payloads accurately',
      () async {
        final repo = BiometricRepository(dio: client.dio);

        client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
          return _jsonResponse({
            'error': 'Image resolution is too low for registration.',
          }, 400);
        });
        final badQuality = await repo.registerFace(
          studentId: 'STU-9001',
          base64Image: '/9j/4AAQSkZJRg==',
        );
        expect(badQuality.success, false);
        expect(badQuality.message, contains('too low'));

        client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
          return _jsonResponse({'error': 'Student not found.'}, 404);
        });
        final notFound = await repo.registerFace(
          studentId: 'STU-MISSING',
          base64Image: '/9j/4AAQSkZJRg==',
        );
        expect(notFound.success, false);
        expect(notFound.message, 'Student not found.');

        client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
          return _jsonResponse({
            'detail': 'Request was throttled. Expected available in 45 seconds.',
          }, 429);
        });
        final throttled = await repo.registerFace(
          studentId: 'STU-9001',
          base64Image: '/9j/4AAQSkZJRg==',
        );
        expect(throttled.success, false);
        expect(throttled.message, contains('throttled'));

        client.dio.httpClientAdapter = _MockBiometricAdapter((_) async {
          return _jsonResponse({
            'error': 'Face recognition service is temporarily unavailable.',
          }, 503);
        });
        final unavailable = await repo.registerFace(
          studentId: 'STU-9001',
          base64Image: '/9j/4AAQSkZJRg==',
        );
        expect(unavailable.success, false);
        expect(unavailable.message, contains('temporarily unavailable'));
      },
    );

    testWidgets(
      '8. StudentDetailScreen exposes Register / Update Face ID and opens FaceScannerScreen in registration mode',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        client.dio.httpClientAdapter = _MockBiometricAdapter((options) async {
          return _jsonResponse({
            'student_id': 'STU-777',
            'name': 'Aarav Sharma',
            'school_name': 'Green Valley School',
            'age': 11,
            'gender': 'Male',
            'height': 142.5,
            'weight': 36.0,
            'parental_myopia': 'One Parent',
            'status': 'active',
            'next_follow_up_date': '2026-12-01',
            'timeline': [],
          }, 200);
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
            home: const StudentDetailScreen(studentId: 'STU-777'),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final registerButton = find.widgetWithText(
          OutlinedButton,
          'Register / Update Face ID',
        );
        expect(registerButton, findsOneWidget);
        expect(
          find.byTooltip('Register / Update Face ID'),
          findsOneWidget,
        );

        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        await tester.tap(registerButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(FaceScannerScreen), findsOneWidget);
        expect(find.text('Register Student Face'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
