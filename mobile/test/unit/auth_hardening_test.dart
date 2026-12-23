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
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _AuthStubAdapter(this.handler);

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
}
