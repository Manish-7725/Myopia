import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/auth/local_auth_service.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/presentation/session_lock_gate.dart';

class _AuthStubAdapter implements HttpClientAdapter {
  bool _closed = false;
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _AuthStubAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (_closed) {
      throw StateError("Can't establish connection after the adapter was closed.");
    }
    return handler(options);
  }

  @override
  void close({bool force = false}) {
    _closed = true;
  }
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
  final store = <String, String>{};
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map?;
      final key = args?['key']?.toString();
      switch (call.method) {
        case 'read':
          return key == null ? null : store[key];
        case 'write':
          if (key != null) store[key] = args?['value']?.toString() ?? '';
          return null;
        case 'delete':
          if (key != null) store.remove(key);
          return null;
        case 'deleteAll':
          store.clear();
          return null;
        case 'containsKey':
          return key != null && store.containsKey(key);
        default:
          return null;
      }
    });
  });

  setUp(() {
    store.clear();
  });

  test('ApiClient preserves tokens on offline refresh failure and clears on 401', () async {
    final client = ApiClient();
    final originalAdapter = client.dio.httpClientAdapter;
    final originalExpired = client.onSessionExpired;
    addTearDown(() {
      client.dio.httpClientAdapter = originalAdapter;
      client.onSessionExpired = originalExpired;
    });

    final storage = SecureStorageService();
    await storage.saveAuthData(
      accessToken: 'expired-access',
      refreshToken: 'valid-refresh',
      role: 'user',
      username: 'dr_field',
    );

    bool sessionExpiredCalled = false;
    client.onSessionExpired = () => sessionExpiredCalled = true;

    String? capturedClientType;
    client.dio.httpClientAdapter = _AuthStubAdapter((options) async {
      capturedClientType = options.headers['X-Client-Type']?.toString();
      if (options.path == ApiEndpoints.refreshToken) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Offline',
        );
      }
      return _json({'detail': 'Token expired'}, 401);
    });

    await expectLater(
      client.dio.get(ApiEndpoints.userOverview),
      throwsA(isA<DioException>()),
    );
    expect(capturedClientType, equals('mobile'));
    expect(await storage.getRefreshToken(), equals('valid-refresh'));
    expect(sessionExpiredCalled, isFalse);

    // Explicit HTTP 401 from /token/refresh/ must clear session and redirect.
    client.dio.httpClientAdapter = _AuthStubAdapter((options) async {
      if (options.path == ApiEndpoints.refreshToken) {
        return _json({'error': 'revoked'}, 401);
      }
      return _json({'detail': 'Token expired'}, 401);
    });

    await expectLater(
      client.dio.get(ApiEndpoints.userOverview),
      throwsA(isA<DioException>()),
    );
    expect(await storage.getRefreshToken(), isNull);
    expect(sessionExpiredCalled, isTrue);
  });

  test('SecureStorageService.hasUsableSession honors session_expires_at', () async {
    final storage = SecureStorageService();
    await storage.saveAuthData(
      accessToken: 'tok',
      refreshToken: 'ref',
      role: 'user',
      username: 'doc',
    );

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await storage.saveSessionExpiresAt(nowSec + 3600);
    expect(await storage.hasUsableSession(), isTrue);

    await storage.saveSessionExpiresAt(nowSec - 10);
    expect(await storage.hasUsableSession(), isFalse);
  });

  testWidgets('SessionLockGate locks after 10 min background without clearing tokens', (
    WidgetTester tester,
  ) async {
    final storage = SecureStorageService();
    await storage.saveAuthData(
      accessToken: 'tok',
      refreshToken: 'ref',
      role: 'user',
      username: 'dr_camp',
    );

    var currentNow = DateTime(2026, 12, 20, 10, 0);
    var bioResult = true;
    final fakeAuth = LocalAuthService(
      supportOverride: () async => true,
      authenticateOverride: (_) async => bioResult,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: SessionLockGate(
          storage: storage,
          localAuthService: fakeAuth,
          nowProvider: () => currentNow,
          child: const Scaffold(body: Text('Active Clinical Screen')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Active Clinical Screen'), findsOneWidget);

    // Background for 5 minutes -> stays unlocked.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    currentNow = currentNow.add(const Duration(minutes: 5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Session Locked'), findsNothing);

    // Background for 10 minutes -> locks while keeping stored tokens intact.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    currentNow = currentNow.add(const Duration(minutes: 10));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Session Locked'), findsOneWidget);
    expect(await storage.getRefreshToken(), equals('ref'));

    // Failed biometric keeps screen locked; success unlocks cleanly.
    bioResult = false;
    await tester.tap(find.text('Unlock with Fingerprint / Face ID'));
    await tester.pumpAndSettle();
    expect(find.text('Session Locked'), findsOneWidget);

    bioResult = true;
    await tester.tap(find.text('Unlock with Fingerprint / Face ID'));
    await tester.pumpAndSettle();
    expect(find.text('Session Locked'), findsNothing);
    expect(find.text('Active Clinical Screen'), findsOneWidget);
  });

  test('ApiClient keeps shared adapter open across token refresh and handles missing refresh', () async {
    final client = ApiClient();
    final originalAdapter = client.dio.httpClientAdapter;
    final originalExpired = client.onSessionExpired;
    addTearDown(() {
      client.dio.httpClientAdapter = originalAdapter;
      client.onSessionExpired = originalExpired;
    });

    final storage = SecureStorageService();
    await storage.saveAuthData(
      accessToken: 'stale-access',
      refreshToken: 'valid-refresh',
      role: 'user',
      username: 'dr_camp',
    );

    int overviewCalls = 0;
    client.dio.httpClientAdapter = _AuthStubAdapter((options) async {
      if (options.path == ApiEndpoints.refreshToken) {
        return _json({'access': 'fresh-access', 'refresh': 'fresh-refresh'}, 200);
      }
      overviewCalls++;
      if (overviewCalls == 1) {
        return _json({'detail': 'Expired'}, 401);
      }
      return _json({'total_students': 4}, 200);
    });

    final firstResp = await client.dio.get(ApiEndpoints.userOverview);
    expect(firstResp.statusCode, 200);
    expect(await storage.getAccessToken(), 'fresh-access');

    // A subsequent request must reuse the open shared adapter without StateError.
    final secondResp = await client.dio.get(ApiEndpoints.userOverview);
    expect(secondResp.statusCode, 200);

    // 401 without a stored refresh token must clear credentials and fire onSessionExpired.
    await storage.saveAuthData(
      accessToken: 'stale-access-no-refresh',
      refreshToken: '',
      role: 'user',
      username: 'dr_camp',
    );
    bool expiredFired = false;
    client.onSessionExpired = () => expiredFired = true;
    client.dio.httpClientAdapter = _AuthStubAdapter(
      (_) async => _json({'detail': 'Unauthorized'}, 401),
    );

    await expectLater(
      client.dio.get(ApiEndpoints.userOverview),
      throwsA(isA<DioException>()),
    );
    expect(expiredFired, isTrue);
    expect(await storage.getAccessToken(), isNull);
  });

  testWidgets('SessionLockGate keeps child state across lock/unlock and logs out expired session', (
    WidgetTester tester,
  ) async {
    final storage = SecureStorageService();
    await storage.saveAuthData(
      accessToken: 'tok',
      refreshToken: 'ref',
      role: 'user',
      username: 'dr_camp',
    );
    final futureExp = (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 3600;
    await storage.saveSessionExpiresAt(futureExp);

    var currentNow = DateTime(2026, 12, 27, 10, 0);
    var passwordFallbackCount = 0;
    final fakeAuth = LocalAuthService(
      supportOverride: () async => true,
      authenticateOverride: (_) async => true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: SessionLockGate(
          storage: storage,
          localAuthService: fakeAuth,
          nowProvider: () => currentNow,
          onSignInWithPassword: () => passwordFallbackCount++,
          child: const _StatefulFormCounter(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Increment'));
    await tester.pump();
    expect(find.text('Form Count: 1'), findsOneWidget);

    // Lock for 10 min then unlock -> child StatefulWidget state must remain intact.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    currentNow = currentNow.add(const Duration(minutes: 10));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Session Locked'), findsOneWidget);

    await tester.tap(find.text('Unlock with Fingerprint / Face ID'));
    await tester.pumpAndSettle();
    expect(find.text('Session Locked'), findsNothing);
    expect(find.text('Form Count: 1'), findsOneWidget);

    // Lock first while session is valid, then expire it before biometric unlock triggers.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    currentNow = currentNow.add(const Duration(minutes: 10));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Unlock with Fingerprint / Face ID'), findsOneWidget);

    final pastExp = (DateTime.now().millisecondsSinceEpoch ~/ 1000) - 30;
    await storage.saveSessionExpiresAt(pastExp);
    await tester.tap(find.text('Unlock with Fingerprint / Face ID'));
    await tester.pumpAndSettle();

    expect(passwordFallbackCount, 1);
    expect(await storage.getAccessToken(), isNull);
    expect(await storage.getRefreshToken(), isNull);
  });

  test('ApiEndpoints enforces HTTPS --dart-define=API_BASE_URL in release builds', () {
    // Missing or cleartext HTTP API_BASE_URL must fail fast in release mode.
    expect(
      () => ApiEndpoints.resolveInitialBaseUrl(
        isReleaseMode: true,
        envBaseUrl: '',
      ),
      throwsStateError,
    );
    expect(
      () => ApiEndpoints.resolveInitialBaseUrl(
        isReleaseMode: true,
        envBaseUrl: 'http://10.0.2.2:8000',
      ),
      throwsStateError,
    );
    expect(
      () => ApiEndpoints.setBaseUrl(
        'http://api.myopiastudy.org',
        isReleaseMode: true,
      ),
      throwsArgumentError,
    );

    // Valid HTTPS URL succeeds and strips trailing slashes.
    final resolved = ApiEndpoints.resolveInitialBaseUrl(
      isReleaseMode: true,
      envBaseUrl: 'https://api.myopiastudy.org///',
    );
    expect(resolved, 'https://api.myopiastudy.org');

    // Debug builds still default cleanly to emulator/loopback when unset.
    expect(
      ApiEndpoints.resolveInitialBaseUrl(
        isReleaseMode: false,
        envBaseUrl: '',
        isAndroidOverride: true,
      ),
      ApiEndpoints.emulatorAndroidBaseUrl,
    );
    expect(
      ApiEndpoints.resolveInitialBaseUrl(
        isReleaseMode: false,
        envBaseUrl: '',
        isAndroidOverride: false,
      ),
      ApiEndpoints.loopbackBaseUrl,
    );
  });
}

class _StatefulFormCounter extends StatefulWidget {
  const _StatefulFormCounter();

  @override
  State<_StatefulFormCounter> createState() => _StatefulFormCounterState();
}

class _StatefulFormCounterState extends State<_StatefulFormCounter> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('Form Count: $_count'),
          ElevatedButton(
            onPressed: () => setState(() => _count++),
            child: const Text('Increment'),
          ),
        ],
      ),
    );
  }
}
