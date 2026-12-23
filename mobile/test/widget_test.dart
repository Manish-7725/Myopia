import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/main.dart';

void main() {
  testWidgets('App boots into LoginScreen with authentication inputs', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 1. Build app inside Riverpod's ProviderScope
    await tester.pumpWidget(const ProviderScope(child: MyopiaApp()));
    await tester.pumpAndSettle();

    // 2. Verify Login screen branding & input controls render
    expect(find.text('Username or Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Sign In'), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
  });

  testWidgets('LoginScreen allows switching Server URL between Emulator and USB without overflow', (
    WidgetTester tester,
  ) async {
    final originalUrl = ApiEndpoints.baseUrl;
    addTearDown(() => ApiEndpoints.baseUrl = originalUrl);

    const channel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    final store = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map?;
      final key = args?['key']?.toString();
      if (call.method == 'read' && key != null) return store[key];
      if (call.method == 'write' && key != null) {
        store[key] = args?['value']?.toString() ?? '';
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const ProviderScope(child: MyopiaApp()));
    await tester.pumpAndSettle();

    final serverBtn = find.textContaining('Server: ');
    await tester.ensureVisible(serverBtn);
    await tester.pumpAndSettle();
    await tester.tap(serverBtn);
    await tester.pumpAndSettle();

    expect(find.text('Backend Server URL'), findsOneWidget);
    await tester.tap(find.text('Emulator (10.0.2.2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(ApiEndpoints.baseUrl, equals('http://10.0.2.2:8000'));
    expect(store['myopia_server_url'], equals('http://10.0.2.2:8000'));
    expect(find.text('Server: http://10.0.2.2:8000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
