import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/update/app_update_dialog.dart';
import 'package:mobile/core/update/app_update_service.dart';

class _FakeBridge implements AppUpdatePlatformBridge {
  InstalledAppVersion installedVersion;
  String cacheDirPath;
  String computedSha256;
  ApkInstallOutcome installOutcome;
  final List<String> installedPaths = [];

  _FakeBridge({
    required this.installedVersion,
    required this.cacheDirPath,
    required this.computedSha256,
    this.installOutcome = ApkInstallOutcome.launched,
  });

  @override
  Future<InstalledAppVersion> getAppVersion() async => installedVersion;

  @override
  Future<String> getUpdateCacheDir() async => cacheDirPath;

  @override
  Future<String> computeFileSha256(String path) async => computedSha256;

  @override
  Future<ApkInstallOutcome> installApk(String path) async {
    installedPaths.add(path);
    return installOutcome;
  }
}

class _StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _StubAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeDialogUpdateService extends AppUpdateService {
  int downloadCount = 0;
  int installCount = 0;
  final List<ApkInstallOutcome> installOutcomes;

  _FakeDialogUpdateService({
    required this.installOutcomes,
  }) : super(isAndroidOverride: true);

  @override
  Future<String> downloadAndVerifyApk(
    AppUpdateRelease release, {
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    downloadCount++;
    onProgress?.call(0.5);
    await Future<void>.delayed(Duration.zero);
    onProgress?.call(1.0);
    return '/tmp/updates/myopia-update-${release.versionCode}.apk';
  }

  @override
  Future<ApkInstallOutcome> installVerifiedApk(String apkPath) async {
    final index = installCount < installOutcomes.length
        ? installCount
        : installOutcomes.length - 1;
    installCount++;
    return installOutcomes[index];
  }
}

void main() {
  const validSha =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const manifestUrl =
      'https://github.com/Manish-7725/Myopia/releases/latest/download/version.json';
  const apkUrl =
      'https://github.com/Manish-7725/Myopia/releases/download/mobile-v1.0.1-b2/myopia-study-v1.0.1-b2.apk';

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('myopia_update_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Dio createStubDio(
    Future<ResponseBody> Function(RequestOptions options) handler,
  ) {
    final dio = Dio();
    dio.httpClientAdapter = _StubAdapter(handler);
    return dio;
  }

  group('AppUpdateService', () {
    test('detects newer version_code from manifest JSON string', () async {
      final dio = createStubDio((options) async {
        expect(options.uri.toString(), manifestUrl);
        return ResponseBody.fromString(
          jsonEncode({
            'version_name': '1.0.1',
            'version_code': 2,
            'apk_url': apkUrl,
            'sha256': validSha,
            'release_notes': 'Improved face scanner speed.',
            'force_update': false,
          }),
          200,
        );
      });

      final service = AppUpdateService(
        dio: dio,
        bridge: _FakeBridge(
          installedVersion: const InstalledAppVersion(
            versionName: '1.0.0',
            versionCode: 1,
          ),
          cacheDirPath: tempDir.path,
          computedSha256: validSha,
        ),
        manifestUrl: manifestUrl,
        isAndroidOverride: true,
      );

      final result = await service.checkForUpdate(silent: false);
      expect(result, isNotNull);
      expect(result!.hasUpdate, isTrue);
      expect(result.availableRelease!.versionName, '1.0.1');
      expect(result.availableRelease!.versionCode, 2);
      expect(result.availableRelease!.releaseNotes, 'Improved face scanner speed.');
    });

    test('returns no update when installed versionCode is up to date', () async {
      final dio = createStubDio((options) async {
        return ResponseBody.fromString(
          jsonEncode({
            'version_name': '1.0.1',
            'version_code': 2,
            'apk_url': apkUrl,
            'sha256': validSha,
          }),
          200,
        );
      });

      final service = AppUpdateService(
        dio: dio,
        bridge: _FakeBridge(
          installedVersion: const InstalledAppVersion(
            versionName: '1.0.1',
            versionCode: 2,
          ),
          cacheDirPath: tempDir.path,
          computedSha256: validSha,
        ),
        manifestUrl: manifestUrl,
        isAndroidOverride: true,
      );

      final result = await service.checkForUpdate(silent: false);
      expect(result, isNotNull);
      expect(result!.hasUpdate, isFalse);
      expect(result.availableRelease, isNull);
    });

    test('rejects insecure HTTP apk_url or malformed SHA-256', () {
      expect(
        () => AppUpdateRelease.fromJson({
          'version_name': '1.0.2',
          'version_code': 3,
          'apk_url': 'http://insecure.example.com/app.apk',
          'sha256': validSha,
        }),
        throwsA(isA<AppUpdateException>()),
      );

      expect(
        () => AppUpdateRelease.fromJson({
          'version_name': '1.0.2',
          'version_code': 3,
          'apk_url': apkUrl,
          'sha256': 'not-a-valid-sha256',
        }),
        throwsA(isA<AppUpdateException>()),
      );
    });

    test('downloads APK, verifies SHA-256 match, and invokes installer', () async {
      final apkBytes = utf8.encode('fake-signed-apk-binary-payload');
      final dio = createStubDio((options) async {
        expect(options.uri.toString(), apkUrl);
        return ResponseBody.fromBytes(
          apkBytes,
          200,
          headers: {
            Headers.contentLengthHeader: [apkBytes.length.toString()],
          },
        );
      });

      final bridge = _FakeBridge(
        installedVersion: const InstalledAppVersion(
          versionName: '1.0.0',
          versionCode: 1,
        ),
        cacheDirPath: tempDir.path,
        computedSha256: validSha,
      );

      final service = AppUpdateService(
        dio: dio,
        bridge: bridge,
        manifestUrl: manifestUrl,
        isAndroidOverride: true,
      );

      const release = AppUpdateRelease(
        versionName: '1.0.1',
        versionCode: 2,
        apkUrl: apkUrl,
        sha256: validSha,
        releaseNotes: 'Fixes',
      );

      final progressEvents = <double?>[];
      final savedPath = await service.downloadAndVerifyApk(
        release,
        onProgress: progressEvents.add,
      );

      expect(File(savedPath).existsSync(), isTrue);
      expect(progressEvents, isNotEmpty);

      final outcome = await service.installVerifiedApk(savedPath);
      expect(outcome, ApkInstallOutcome.launched);
      expect(bridge.installedPaths, [savedPath]);
    });

    test('deletes APK and aborts install on SHA-256 mismatch', () async {
      final apkBytes = utf8.encode('corrupted-apk-bytes');
      final dio = createStubDio((options) async {
        return ResponseBody.fromBytes(apkBytes, 200);
      });

      final bridge = _FakeBridge(
        installedVersion: const InstalledAppVersion(
          versionName: '1.0.0',
          versionCode: 1,
        ),
        cacheDirPath: tempDir.path,
        computedSha256:
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      );

      final service = AppUpdateService(
        dio: dio,
        bridge: bridge,
        manifestUrl: manifestUrl,
        isAndroidOverride: true,
      );

      const release = AppUpdateRelease(
        versionName: '1.0.1',
        versionCode: 2,
        apkUrl: apkUrl,
        sha256: validSha,
        releaseNotes: 'Fixes',
      );

      await expectLater(
        () => service.downloadAndVerifyApk(release),
        throwsA(isA<AppUpdateException>()),
      );

      final targetFile = File(
        '${tempDir.path}${Platform.pathSeparator}myopia-update-2.apk',
      );
      expect(targetFile.existsSync(), isFalse);
      expect(bridge.installedPaths, isEmpty);
    });
  });

  group('AppUpdateDialog', () {
    testWidgets(
      'shows version diff, downloads once, prompts for Android permission, and installs on retry',
      (tester) async {
        final service = _FakeDialogUpdateService(
          installOutcomes: const [
            ApkInstallOutcome.permissionRequired,
            ApkInstallOutcome.launched,
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AppUpdateDialog(
                updateService: service,
                installed: const InstalledAppVersion(
                  versionName: '1.0.0',
                  versionCode: 1,
                ),
                release: const AppUpdateRelease(
                  versionName: '1.0.1',
                  versionCode: 2,
                  apkUrl: apkUrl,
                  sha256: validSha,
                  releaseNotes: 'Faster offline sync.',
                ),
              ),
            ),
          ),
        );

        expect(find.text('Update Available'), findsOneWidget);
        expect(find.textContaining('v1.0.0 (build 1)'), findsOneWidget);
        expect(find.textContaining('v1.0.1 (build 2)'), findsOneWidget);
        expect(find.text('Faster offline sync.'), findsOneWidget);

        await tester.tap(find.text('Update Now'));
        await tester.pumpAndSettle();

        expect(service.downloadCount, 1);
        expect(service.installCount, 1);
        expect(
          find.textContaining('Allow from this source'),
          findsOneWidget,
        );
        expect(find.text('Install Update'), findsOneWidget);

        // Second tap launches installer directly without re-downloading APK.
        await tester.tap(find.text('Install Update'));
        await tester.pumpAndSettle();

        expect(service.downloadCount, 1);
        expect(service.installCount, 2);
      },
    );
  });
}
