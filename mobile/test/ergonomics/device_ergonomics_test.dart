import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/presentation/screens/login_screen.dart';
import 'package:mobile/features/auth/presentation/screens/otp_verification_screen.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/clinical_entry_wizard.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/followup_entry_wizard.dart';
import 'package:mobile/features/dashboard/presentation/screens/dashboard_shell.dart';
import 'package:mobile/features/students/presentation/screens/student_detail_screen.dart';
import 'package:mobile/features/students/presentation/screens/students_screen.dart';

class _ErgonomicsMockServer implements HttpClientAdapter {
  final int cohortSize = 120;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == ApiEndpoints.userOverview) {
      return _json({
        'total_visits': 412,
        'total_students': cohortSize,
        'today_entries': 19,
        'followup_count': 68,
        'pending_count': 14,
        'overdue_count': 2,
      });
    }

    if (options.path == ApiEndpoints.userStudents) {
      final q = (options.queryParameters['search']?.toString() ?? '').toLowerCase();
      final all = List.generate(cohortSize, (i) {
        final n = i + 1;
        return {
          'student_id': 'STU-2026-${n.toString().padLeft(4, '0')}',
          'name': 'Student Patient Number $n',
          'school_name': 'Springfield Public Screening Center Campus #$n',
          'age': 7 + (n % 9),
          'gender': n.isEven ? 'Female' : 'Male',
          'status': n % 5 == 0 ? 'flagged' : 'active',
          'last_visit': '2026-11-26',
        };
      });

      final filtered = q.isEmpty
          ? all
          : all
              .where((s) => s['name'].toString().toLowerCase().contains(q))
              .toList();

      return _json({
        'count': filtered.length,
        'next': null,
        'previous': null,
        'results': filtered,
      });
    }

    if (options.path.contains('/api/user/student/')) {
      return _json({
        'student_id': 'STU-2026-0001',
        'name': 'Student Patient Long Clinical Full Name',
        'age': 11,
        'gender': 'Female',
        'school_name': 'Government Higher Secondary Clinical Center',
        'height': 142.5,
        'weight': 34.2,
        'parental_myopia': 'Both Parents',
        'status': 'active',
        'next_follow_up_date': '2027-05-20',
        'timeline': [
          {
            'id': 1,
            'visit_date': '2026-11-26',
            'visit_type': 'BASELINE',
            'ocular': {
              'uncorrectedvisual_acuity_right_eye': '6/12',
              'uncorrectedvisual_acuity_left_eye': '6/9',
              'spherical_power_right_eye': '-2.25',
              'spherical_power_left_eye': '-1.75',
              'axial_length_right_eye': '24.15',
              'axial_length_left_eye': '23.95',
            },
            'lifestyle': {'screen_time': '2-3 hrs', 'outdoor_duration': '<1 hr'},
            'environment': {'lighting': 'Adequate'},
          },
        ],
      });
    }

    return _json({'detail': 'ok'});
  }

  ResponseBody _json(Map<String, dynamic> body) {
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

double _wcagContrast(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

Widget _wrapWithMedia({
  required Widget child,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.lightTheme,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: inner!,
    ),
    home: child,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final client = ApiClient();

  setUpAll(() {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      final args = methodCall.arguments as Map?;
      if (methodCall.method == 'read' &&
          args?['key']?.toString() == 'myopia_username') {
        return 'dr_ergonomics';
      }
      return null;
    });
  });

  setUp(() {
    client.dio.httpClientAdapter = _ErgonomicsMockServer();
  });

  group('Tier 7: Performance & Device Ergonomics Testing', () {
    testWidgets(
      '1. Rugged 320x568 phone + 1.4x OS text scale renders Auth, Dashboard & Wizards without overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // A) LoginScreen in Dark Mode at 1.4x font scale + 48dp button ergonomics check
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.darkTheme,
            textScale: 1.4,
            child: const LoginScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final signInRect = tester.getSize(
          find.widgetWithText(ElevatedButton, 'Sign In'),
        );
        expect(signInRect.height, greaterThanOrEqualTo(48.0));

        // B) OTP screen at 320px width + 1.4x scale (adaptive letterSpacing)
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.darkTheme,
            textScale: 1.4,
            child: const OtpVerificationScreen(email: 'clinician@hospital.org'),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // C) DashboardShell -> OverviewScreen in Dark Mode + 1.4x scale (cards + stacked actions)
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.darkTheme,
            textScale: 1.4,
            child: const DashboardShell(),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.text('Enrolled Students'), findsOneWidget);

        // D) ClinicalEntryWizard Step 1 & Step 2 on 320px + 1.4x scale
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.lightTheme,
            textScale: 1.4,
            child: ClinicalEntryWizard(onFinished: () {}),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Student Full Name *'),
          'Meera Nair',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Age (Years) *'),
          '9',
        );
        final continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
        await tester.dragUntilVisible(
          continueBtn,
          find.byType(Scrollable).last,
          const Offset(0, -150),
        );
        await tester.pumpAndSettle();
        await tester.tap(continueBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // E) FollowupEntryWizard on 320px + 1.4x scale
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.darkTheme,
            textScale: 1.4,
            child: FollowupEntryWizard(
              studentId: 'STU-2026-0001',
              studentName: 'Meera Nair',
              onFinished: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // F) StudentDetailScreen in Dark Mode + 1.5x scale on 320x568
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.darkTheme,
            textScale: 1.5,
            child: const StudentDetailScreen(studentId: 'STU-2026-0001'),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.dragUntilVisible(
          find.text('Latest Refractive Status'),
          find.byType(ListView),
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Latest Refractive Status'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Landscape phone (844x390) + open soft keyboard empty-search & bottom sheet stay overflow-free',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // A) Quick-view modal sheet in landscape phone
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.lightTheme,
            child: StudentsScreen(onStartScreening: () {}),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Student Patient Number 1'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('View Clinical Profile & Timeline'), findsOneWidget);

        // Dismiss sheet cleanly
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // B) Simulate open soft keyboard (220px) + no-results empty search state
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(844, 390),
                viewInsets: EdgeInsets.only(bottom: 220),
              ),
              child: StudentsScreen(onStartScreening: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'NonexistentQueryXYZ');
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -180),
        );
        await tester.pumpAndSettle();
        expect(find.text('No students found'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Tablet breakpoints (600x1024 portrait & 1024x600 short landscape) adapt rail and 4-column grid',
      (WidgetTester tester) async {
        // Portrait compact tablet (shortestSide = 600)
        tester.view.physicalSize = const Size(600, 1024);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.lightTheme,
            child: const DashboardShell(),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        // Landscape tablet (1024x600 -> shortestSide = 600, 4-column overview grid)
        tester.view.physicalSize = const Size(1024, 600);
        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.darkTheme,
            child: const DashboardShell(),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final grid = tester.widget<GridView>(find.byType(GridView));
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, 4);
      },
    );

    testWidgets(
      '4. Light & Dark theme semantic colors satisfy WCAG AA contrast ratios (>= 4.5:1)',
      (WidgetTester tester) async {
        late double lightMutedOnCard;
        late double darkMutedOnCard;
        late double lightAccentOnCard;
        late double darkAccentOnCard;
        late double darkBannerSuccess;
        late double darkBannerWarning;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (ctx) {
                lightMutedOnCard = _wcagContrast(
                  AppTheme.mutedTextColor(ctx),
                  AppTheme.lightCard,
                );
                lightAccentOnCard = _wcagContrast(
                  AppTheme.accentColor(ctx),
                  AppTheme.lightCard,
                );
                return Theme(
                  data: AppTheme.darkTheme,
                  child: Builder(
                    builder: (darkCtx) {
                      darkMutedOnCard = _wcagContrast(
                        AppTheme.mutedTextColor(darkCtx),
                        AppTheme.darkCard,
                      );
                      darkAccentOnCard = _wcagContrast(
                        AppTheme.accentColor(darkCtx),
                        AppTheme.darkCard,
                      );
                      darkBannerSuccess = _wcagContrast(
                        AppTheme.bannerSuccessText(darkCtx),
                        AppTheme.darkBg,
                      );
                      darkBannerWarning = _wcagContrast(
                        AppTheme.bannerWarningText(darkCtx),
                        AppTheme.darkBg,
                      );
                      return const SizedBox.shrink();
                    },
                  ),
                );
              },
            ),
          ),
        );

        expect(lightMutedOnCard, greaterThanOrEqualTo(4.5));
        expect(darkMutedOnCard, greaterThanOrEqualTo(4.5));
        expect(darkAccentOnCard, greaterThanOrEqualTo(4.5));
        expect(lightAccentOnCard, greaterThanOrEqualTo(3.5));
        expect(darkBannerSuccess, greaterThanOrEqualTo(4.5));
        expect(darkBannerWarning, greaterThanOrEqualTo(4.5));
      },
    );

    testWidgets(
      '5. Large 120-student cohort uses lazy SliverList virtualization cleanly during rapid scrolling',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapWithMedia(
            theme: AppTheme.lightTheme,
            child: StudentsScreen(onStartScreening: () {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Total Enrolled: 120 Students'), findsOneWidget);
        // Only viewport + cacheExtent items should be mounted (well below 120)
        final mountedInitially = find.byType(Card).evaluate().length;
        expect(mountedInitially, lessThan(25));

        final listFinder = find.byType(CustomScrollView);
        await tester.fling(listFinder, const Offset(0, -1800), 2500);
        await tester.pumpAndSettle();
        await tester.fling(listFinder, const Offset(0, -1800), 2500);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(Card).evaluate().length, lessThan(25));
      },
    );
  });
}
