import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/auth/local_auth_service.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:mobile/features/auth/presentation/screens/login_screen.dart';
import 'package:mobile/features/auth/presentation/screens/signup_screen.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/clinical_entry_wizard.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/followup_entry_wizard.dart';
import 'package:mobile/features/dashboard/presentation/screens/clinician_profile_screen.dart';
import 'package:mobile/features/dashboard/presentation/screens/dashboard_shell.dart';
import 'package:mobile/main.dart';

class _StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _StubAdapter(this.handler);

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

  group('GoRouter Navigation, LocalAuth & Dynamic FormQuestions Integration', () {
    test('1. AppRoutes helper constructs valid deep route paths', () {
      expect(AppRoutes.studentDetailPath('STU-2026-01'), '/students/STU-2026-01');
      expect(
        AppRoutes.scannerPath(studentId: 'STU 1', studentName: 'Aarav'),
        '/scanner?studentId=STU+1&studentName=Aarav',
      );
      expect(AppRoutes.scannerPath(), '/scanner');
    });

    test('2. LocalAuthService handles success, cancellation, and plugin exceptions cleanly', () async {
      final supportedService = LocalAuthService(
        supportOverride: () async => true,
        authenticateOverride: (reason) async {
          expect(reason, contains('unlock'));
          return true;
        },
      );
      expect(await supportedService.isDeviceSupported(), true);
      final ok = await supportedService.authenticateSession();
      expect(ok.authenticated, true);
      expect(ok.errorMessage, isNull);

      final cancelledService = LocalAuthService(
        supportOverride: () async => throw MissingPluginException('headless'),
        authenticateOverride: (_) async => false,
      );
      expect(await cancelledService.isDeviceSupported(), false);
      final cancelled = await cancelledService.authenticateSession();
      expect(cancelled.authenticated, false);
      expect(cancelled.errorMessage, contains('cancelled'));

      final errorService = LocalAuthService(
        authenticateOverride: (_) async => throw const LocalAuthException(
          code: LocalAuthExceptionCode.noBiometricsEnrolled,
          description: 'No biometrics enrolled.',
        ),
      );
      final failed = await errorService.authenticateSession();
      expect(failed.authenticated, false);
      expect(failed.errorMessage, 'No biometrics enrolled.');
    });

    testWidgets(
      '3. MyopiaApp routes declaratively via GoRouter between Login, Signup, Forgot Password, and Dashboard',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        client.dio.httpClientAdapter = _StubAdapter((options) async {
          if (options.path == ApiEndpoints.userOverview) {
            return _json({
              'total_visits': 3,
              'total_students': 2,
              'today_entries': 1,
              'followup_count': 1,
              'pending_count': 0,
              'overdue_count': 0,
            }, 200);
          }
          return _json({'detail': 'ok'}, 200);
        });

        final router = createAppRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(ProviderScope(child: MyopiaApp(router: router)));
        await tester.pumpAndSettle();

        expect(find.byType(LoginScreen), findsOneWidget);
        expect(GoRouter.of(tester.element(find.byType(LoginScreen))), same(router));

        await tester.tap(find.text('Forgot Password?'));
        await tester.pumpAndSettle();
        expect(find.byType(ForgotPasswordScreen), findsOneWidget);
        expect(
          GoRouterState.of(
            tester.element(find.byType(ForgotPasswordScreen)),
          ).uri.path,
          AppRoutes.forgotPassword,
        );

        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sign Up'));
        await tester.pumpAndSettle();
        expect(find.byType(SignupScreen), findsOneWidget);
        expect(
          GoRouterState.of(tester.element(find.byType(SignupScreen))).uri.path,
          AppRoutes.signup,
        );

        AppRouter.goToDashboard(tester.element(find.byType(SignupScreen)));
        await tester.pumpAndSettle();
        expect(find.byType(DashboardShell), findsOneWidget);
        expect(
          GoRouterState.of(
            tester.element(find.byType(DashboardShell)),
          ).uri.path,
          AppRoutes.dashboard,
        );

        AppRouter.goToLogin(tester.element(find.byType(DashboardShell)));
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(
          GoRouterState.of(tester.element(find.byType(LoginScreen))).uri.path,
          AppRoutes.login,
        );
      },
    );

    testWidgets(
      '4. LoginScreen biometric unlock & ClinicianProfileScreen Biometric Quick Unlock toggle work with LocalAuthService',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        secureStore['myopia_access_token'] = 'saved_access';
        secureStore['myopia_refresh_token'] = 'saved_refresh';
        secureStore['myopia_username'] = 'dr_meera';

        client.dio.httpClientAdapter = _StubAdapter((options) async {
          if (options.path == ApiEndpoints.userProfile) {
            return _json({
              'id': 3,
              'username': 'dr_meera',
              'email': 'meera@clinic.org',
              'role': 'user',
            }, 200);
          }
          if (options.path == ApiEndpoints.userOverview) {
            return _json({
              'total_visits': 1,
              'total_students': 1,
              'today_entries': 0,
              'followup_count': 0,
              'pending_count': 0,
              'overdue_count': 0,
            }, 200);
          }
          return _json({}, 200);
        });

        final fakeAuth = LocalAuthService(
          supportOverride: () async => true,
          authenticateOverride: (_) async => true,
        );

        // Toggle Biometric Quick Unlock OFF then ON on ClinicianProfileScreen
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: ClinicianProfileScreen(localAuthService: fakeAuth),
          ),
        );
        await tester.pumpAndSettle();

        final bioSwitch = find.widgetWithText(
          SwitchListTile,
          'Biometric Quick Unlock',
        );
        expect(bioSwitch, findsOneWidget);
        await tester.tap(bioSwitch);
        await tester.pumpAndSettle();
        expect(secureStore['myopia_biometric_lock'], 'false');
        await tester.tap(bioSwitch);
        await tester.pumpAndSettle();
        expect(secureStore['myopia_biometric_lock'], 'true');

        // LoginScreen shows biometric quick unlock and routes into DashboardShell
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: LoginScreen(localAuthService: fakeAuth),
          ),
        );
        await tester.pumpAndSettle();

        final bioBtn = find.widgetWithText(
          OutlinedButton,
          'Unlock as Dr. dr_meera with Biometrics',
        );
        expect(bioBtn, findsOneWidget);
        await tester.ensureVisible(bioBtn);
        await tester.tap(bioBtn);
        await tester.pumpAndSettle();

        expect(find.byType(DashboardShell), findsOneWidget);
      },
    );

    testWidgets(
      '5. Baseline and Follow-up wizards fetch /api/forms/questions/, render dynamic fields on 320x568 @ 1.4x, and submit dynamic_responses',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Map<String, dynamic>? submittedBaseline;
        Map<String, dynamic>? submittedFollowup;

        client.dio.httpClientAdapter = _StubAdapter((options) async {
          if (options.path == ApiEndpoints.formQuestions &&
              options.method == 'GET') {
            return _json([
              {
                'id': 101,
                'section': 'A',
                'label': 'Parent Contact Note',
                'input_type': 'text',
                'order': 1,
                'is_active': true,
              },
              {
                'id': 102,
                'section': 'B',
                'label': 'Outdoors >2h Daily',
                'input_type': 'boolean',
                'order': 1,
                'is_active': true,
              },
            ], 200);
          }
          if (options.path == ApiEndpoints.submitStudent &&
              options.method == 'POST') {
            submittedBaseline = Map<String, dynamic>.from(options.data as Map);
            return _json({
              'status': 'success',
              'student_id': 'STU-DYN-1',
              'message': 'ok',
            }, 201);
          }
          if (options.path == ApiEndpoints.submitFollowup &&
              options.method == 'POST') {
            submittedFollowup = Map<String, dynamic>.from(options.data as Map);
            return _json({
              'status': 'success',
              'student_id': 'STU-DYN-1',
              'message': 'ok',
            }, 201);
          }
          return _json({}, 200);
        });

        // Baseline Wizard: Step 1 (Section A text) + Step 3 (Section B boolean)
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.4)),
              child: child!,
            ),
            home: ClinicalEntryWizard(onFinished: () {}),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(find.text('Additional Study Questions'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Student Full Name *'),
          'Kiran Rao',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Age (Years) *'),
          '11',
        );
        final contactField = find.widgetWithText(
          TextFormField,
          'Parent Contact Note',
        );
        await tester.dragUntilVisible(
          contactField,
          find.byType(Scrollable).last,
          const Offset(0, -150),
        );
        await tester.pumpAndSettle();
        await tester.enterText(contactField, 'Call after 5 PM');

        for (int i = 0; i < 2; i++) {
          final btn = find.widgetWithText(ElevatedButton, 'Continue').first;
          await tester.dragUntilVisible(
            btn,
            find.byType(Scrollable).last,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();
          await tester.tap(btn);
          await tester.pumpAndSettle();
        }

        // Now on Lifestyle step (Section B boolean)
        expect(find.text('Outdoors >2h Daily'), findsOneWidget);
        final yesChip = find.widgetWithText(ChoiceChip, 'Yes');
        await tester.dragUntilVisible(
          yesChip,
          find.byType(Scrollable).last,
          const Offset(0, -150),
        );
        await tester.pumpAndSettle();
        await tester.tap(yesChip);
        await tester.pumpAndSettle();

        for (int i = 0; i < 2; i++) {
          final btn = find.widgetWithText(ElevatedButton, 'Continue').first;
          await tester.dragUntilVisible(
            btn,
            find.byType(Scrollable).last,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();
          await tester.tap(btn);
          await tester.pumpAndSettle();
        }

        final submitBaselineBtn = find.widgetWithText(
          ElevatedButton,
          'Submit Examination',
        );
        await tester.dragUntilVisible(
          submitBaselineBtn,
          find.byType(Scrollable).last,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tester.tap(submitBaselineBtn);
        await tester.pumpAndSettle();

        expect(submittedBaseline?['dynamic_responses'], {
          'Parent Contact Note': 'Call after 5 PM',
          'Outdoors >2h Daily': 'Yes',
        });
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Return to Overview'));
        await tester.pumpAndSettle();

        // Followup Wizard: Step 2 (Section B boolean) -> submit dynamic_responses
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.lightTheme,
            home: FollowupEntryWizard(
              studentId: 'STU-DYN-1',
              studentName: 'Kiran Rao',
              onFinished: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final verticalStepperScroll = find.byType(ListView).first;

        final nextFollowup = find.widgetWithText(ElevatedButton, 'Continue').first;
        await tester.dragUntilVisible(
          nextFollowup,
          verticalStepperScroll,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tester.tap(nextFollowup);
        await tester.pumpAndSettle();

        final noChip = find.widgetWithText(ChoiceChip, 'No');
        await tester.dragUntilVisible(
          noChip,
          verticalStepperScroll,
          const Offset(0, -150),
        );
        await tester.pumpAndSettle();
        await tester.tap(noChip);
        await tester.pumpAndSettle();

        for (int i = 0; i < 2; i++) {
          final btn = find.widgetWithText(ElevatedButton, 'Continue').first;
          await tester.dragUntilVisible(
            btn,
            verticalStepperScroll,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();
          await tester.tap(btn);
          await tester.pumpAndSettle();
        }

        final saveFollowup = find.widgetWithText(
          ElevatedButton,
          'Save Follow-up',
        );
        await tester.dragUntilVisible(
          saveFollowup,
          verticalStepperScroll,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tester.tap(saveFollowup);
        await tester.pumpAndSettle();

        expect(submittedFollowup?['dynamic_responses'], {
          'Outdoors >2h Daily': 'No',
        });
        expect(tester.takeException(), isNull);
      },
    );
  });
}
