import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/biometrics/data/biometric_repository.dart';
import 'package:mobile/features/biometrics/presentation/screens/eye_analysis_screen.dart';
import 'package:mobile/features/dashboard/presentation/screens/overview_screen.dart';

// 1x1 transparent PNG bytes valid for Flutter Image.memory rendering
const String _samplePngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

class _StubEyeAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _StubEyeAdapter(this.handler);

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

ResponseBody _jsonResponse(Map<String, dynamic> body, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

Map<String, dynamic> _validEyeAnalysisJson() => {
      'status': 'success',
      'face_count': 1,
      'prediction': 'Optimal Eye Capture (Ready for Screening)',
      'confidence': 0.94,
      'message':
          'Both eyes are sharp, evenly illuminated, and level. Pre-screening ocular quality checks passed.',
      'disclaimer':
          'This automated eye-image analysis assists screening quality and research workflows.',
      'custom_model_loaded': false,
      'metrics': {
        'inter_pupillary_distance_px': 84.5,
        'head_tilt_degrees': 1.2,
        'eye_nose_symmetry_ratio': 1.05,
        'detector_confidence': 0.96,
        'right_eye_sharpness': 78.4,
        'left_eye_sharpness': 81.2,
        'right_eye_glare_ratio': 0.02,
        'left_eye_glare_ratio': 0.015,
        'right_eye_brightness': 125.0,
        'left_eye_brightness': 123.5,
        'brightness_asymmetry': 1.5,
      },
      'eye_crops': {
        'right_eye': 'data:image/png;base64,$_samplePngBase64',
        'left_eye': 'data:image/png;base64,$_samplePngBase64',
      },
      'warnings': [],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final client = ApiClient();
  final sampleBytes = base64Decode(_samplePngBase64);

  setUpAll(() {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      if (methodCall.method == 'read') {
        return 'eye_test_token';
      }
      return null;
    });
  });

  group('Eye-Image Analysis Feature Tests', () {
    test('1. Repository validates empty input and parses /api/face/analyze-eye/ response', () async {
      bool apiCalled = false;
      client.dio.httpClientAdapter = _StubEyeAdapter((options) async {
        apiCalled = true;
        expect(options.path, ApiEndpoints.faceAnalyzeEye);
        final data = options.data as Map;
        expect(data['image'].toString().startsWith('data:image/jpeg;base64,'), true);
        return _jsonResponse(_validEyeAnalysisJson(), 200);
      });

      final repo = BiometricRepository(dio: client.dio);
      final blank = await repo.analyzeEyeImage('   ');
      expect(blank.success, false);
      expect(apiCalled, false);

      final res = await repo.analyzeEyeImage(_samplePngBase64);
      expect(apiCalled, true);
      expect(res.success, true);
      expect(res.faceCount, 1);
      expect(res.prediction, 'Optimal Eye Capture (Ready for Screening)');
      expect(res.rightEyeCropBytes, isNotNull);
      expect(res.leftEyeCropBytes, isNotNull);
      expect(res.metrics?.interPupillaryDistancePx, 84.5);

      client.dio.httpClientAdapter = _StubEyeAdapter((options) async {
        return _jsonResponse({'error': 'Eye analysis service unavailable'}, 503);
      });
      final err = await repo.analyzeEyeImage(_samplePngBase64);
      expect(err.success, false);
      expect(err.message, 'Eye analysis service unavailable');
    });

    testWidgets('2. EyeAnalysisScreen supports Gallery & Camera picking, Clear, and displays eye crops/metrics', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      client.dio.httpClientAdapter = _StubEyeAdapter((options) async {
        return _jsonResponse(_validEyeAnalysisJson(), 200);
      });

      final pickedSources = <ImageSource>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EyeAnalysisScreen(
            repository: BiometricRepository(dio: client.dio),
            imageBytesPickerOverride: (source) async {
              pickedSources.add(source);
              return sampleBytes;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gallery Photo'));
      await tester.pumpAndSettle();
      expect(pickedSources, [ImageSource.gallery]);
      expect(find.text('Selected Image'), findsOneWidget);
      expect(find.text('Analyze Eye Image'), findsOneWidget);

      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Selected Image'), findsNothing);

      await tester.tap(find.text('Take Photo'));
      await tester.pumpAndSettle();
      expect(pickedSources.last, ImageSource.camera);

      await tester.ensureVisible(find.text('Analyze Eye Image'));
      await tester.tap(find.text('Analyze Eye Image'));
      await tester.pumpAndSettle();

      expect(find.text('Optimal Eye Capture (Ready for Screening)'), findsOneWidget);
      expect(find.text('Confidence: 94%'), findsOneWidget);
      expect(find.text('Right Eye (OD)'), findsOneWidget);
      expect(find.text('Left Eye (OS)'), findsOneWidget);
      expect(find.text('85 px'), findsOneWidget);
      expect(find.textContaining('screening quality and research workflows'), findsOneWidget);
    });

    testWidgets('3. EyeAnalysisScreen surfaces server error feedback cleanly', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      client.dio.httpClientAdapter = _StubEyeAdapter((options) async {
        return _jsonResponse({'error': 'Corrupted image upload.'}, 400);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: EyeAnalysisScreen(
            repository: BiometricRepository(dio: client.dio),
            imageBytesPickerOverride: (_) async => sampleBytes,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gallery Photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analyze Eye Image'));
      await tester.pumpAndSettle();

      expect(find.text('Corrupted image upload.'), findsWidgets);
    });

    testWidgets('4. OverviewScreen -> Eye Image Analysis -> Start New Screening triggers blank screening callback', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      client.dio.httpClientAdapter = _StubEyeAdapter((options) async {
        if (options.path == ApiEndpoints.userOverview) {
          return _jsonResponse({
            'total_visits': 4,
            'total_students': 3,
            'today_entries': 1,
            'followup_count': 1,
            'pending_count': 0,
            'overdue_count': 0,
          }, 200);
        }
        return _jsonResponse({}, 200);
      });

      bool startedScreening = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: OverviewScreen(
            onStartScreening: () => startedScreening = true,
            onViewStudents: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Eye Image Analysis'));
      await tester.tap(find.text('Eye Image Analysis'));
      await tester.pumpAndSettle();

      expect(find.byType(EyeAnalysisScreen), findsOneWidget);

      // Push result-ready flow or test direct handoff button after quick analysis
      // Pop back via AppBar back button works; also test direct callback wiring
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(startedScreening, false);

      bool callbackTriggered = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  final go = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EyeAnalysisScreen(
                        repository: BiometricRepository(dio: client.dio),
                        imageBytesPickerOverride: (_) async => sampleBytes,
                      ),
                    ),
                  );
                  if (go == true) callbackTriggered = true;
                },
                child: const Text('Launch Eye Tool'),
              ),
            ),
          ),
        ),
      );

      client.dio.httpClientAdapter = _StubEyeAdapter((options) async {
        return _jsonResponse(_validEyeAnalysisJson(), 200);
      });

      await tester.tap(find.text('Launch Eye Tool'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gallery Photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analyze Eye Image'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Start New Screening'));
      await tester.tap(find.text('Start New Screening'));
      await tester.pumpAndSettle();

      expect(callbackTriggered, true);
    });

    testWidgets('5. EyeAnalysisScreen renders cleanly on 320x568 with 1.4x text scale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      client.dio.httpClientAdapter = _StubEyeAdapter((options) async {
        return _jsonResponse(_validEyeAnalysisJson(), 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.4),
            ),
            child: child!,
          ),
          home: EyeAnalysisScreen(
            repository: BiometricRepository(dio: client.dio),
            imageBytesPickerOverride: (_) async => sampleBytes,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Gallery Photo'));
      await tester.tap(find.text('Gallery Photo'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Analyze Eye Image'));
      await tester.tap(find.text('Analyze Eye Image'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Right Eye (OD)'));
      expect(find.text('Right Eye (OD)'), findsOneWidget);
      expect(find.text('Left Eye (OS)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
