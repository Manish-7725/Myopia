import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/clinical_entry_wizard.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/followup_entry_wizard.dart';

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
  Widget createTestWidget() {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: ClinicalEntryWizard(onFinished: () {})),
    );
  }

  void configureViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    '1. Wizard blocks progression and shows warning if Name/Age are empty',
    (WidgetTester tester) async {
      configureViewport(tester);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Verify we are on Step 1: Demographics
      expect(find.text('Demographics'), findsWidgets);
      expect(find.text('Student Full Name *'), findsOneWidget);

      // Scroll to and tap "Continue" button with empty fields
      final continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pump(); // Render SnackBar

      // Verify warning SnackBar appears
      expect(
        find.text('Please enter Student Full Name and Age'),
        findsOneWidget,
      );

      // Verify it did NOT advance to Step 2 (Ocular Exam controls are not visible yet)
      expect(find.text('Spherical Power (Diopters: e.g. -1.25)').hitTestable(), findsNothing);
      expect(find.text('Student Full Name *'), findsOneWidget);
    },
  );

  testWidgets(
    '2. Wizard advances to Step 2 (Ocular Exam) when valid demographics are entered',
    (WidgetTester tester) async {
      configureViewport(tester);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Fill Student Name and Age
      final nameField = find.widgetWithText(
        TextFormField,
        'Student Full Name *',
      );
      final ageField = find.widgetWithText(TextFormField, 'Age (Years) *');

      await tester.enterText(nameField, 'Aarav Sharma');
      await tester.enterText(ageField, '10');
      await tester.pump();

      // Scroll to and tap Continue
      final continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();

      // Verify it advanced to Step 2: Ocular Exam
      expect(find.text('Visual Acuity (Uncorrected Snellen)'), findsOneWidget);
      expect(
        find.text('Spherical Power (Diopters: e.g. -1.25)'),
        findsOneWidget,
      );
      expect(find.text('Axial Length (Optical Biometry - mm)'), findsOneWidget);
    },
  );

  testWidgets('3. Back button navigates from Step 2 back to Step 1', (
    WidgetTester tester,
  ) async {
    configureViewport(tester);

    await tester.pumpWidget(createTestWidget());
    await tester.pumpAndSettle();

    // Enter name & age and advance to Step 2
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Student Full Name *'),
      'Aarav Sharma',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Age (Years) *'),
      '10',
    );
    final continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
    await tester.ensureVisible(continueBtn);
    await tester.tap(continueBtn);
    await tester.pumpAndSettle();

    // Verify on Step 2
    expect(find.text('Visual Acuity (Uncorrected Snellen)'), findsOneWidget);

    // Tap Back button
    final backBtn = find.widgetWithText(OutlinedButton, 'Back').first;
    await tester.ensureVisible(backBtn);
    await tester.tap(backBtn);
    await tester.pumpAndSettle();

    // Verify we are back on Step 1 (Student Full Name field visible)
    expect(find.text('Student Full Name *'), findsOneWidget);
  });

  testWidgets(
    '4. Stepper allows navigating through Lifestyle and Environment steps',
    (WidgetTester tester) async {
      configureViewport(tester);

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // Step 1 -> Step 2
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Student Full Name *'),
        'Ananya Sen',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Age (Years) *'),
        '9',
      );
      var continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();

      // Step 2 -> Step 3 (Lifestyle)
      continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();
      expect(find.text('Daily Digital Screen Time'), findsOneWidget);
      expect(find.text('Daily Outdoor Activity'), findsOneWidget);

      // Step 3 -> Step 4 (Environment & History)
      continueBtn = find.widgetWithText(ElevatedButton, 'Continue').first;
      await tester.ensureVisible(continueBtn);
      await tester.tap(continueBtn);
      await tester.pumpAndSettle();
      expect(find.text('Study Environment Lighting'), findsOneWidget);
      expect(
        find.text('Diagnosed with Refractive Error Earlier?'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    '5. Baseline Wizard submits complete Web-parity Sections A-F payload on 320x568 @ 1.4x without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final client = ApiClient();
      final previousAdapter = client.dio.httpClientAdapter;
      addTearDown(() => client.dio.httpClientAdapter = previousAdapter);

      Map<String, dynamic>? submittedPayload;
      client.dio.httpClientAdapter = _StubAdapter((options) async {
        if (options.path == ApiEndpoints.formQuestions) {
          return _json(const [], 200);
        }
        if (options.path == ApiEndpoints.submitStudent &&
            options.method == 'POST') {
          submittedPayload = Map<String, dynamic>.from(options.data as Map);
          return _json({
            'status': 'success',
            'student_id': 'STU-WEB-01',
            'message': 'ok',
          }, 201);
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
          home: Scaffold(body: ClinicalEntryWizard(onFinished: () {})),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Step 1: Section A fields
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Student Full Name *'),
        'Rohan Kulkarni',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Age (Years) *'),
        '12',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Siblings (Count)'),
        '2',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Siblings with Myopia'),
        '1',
      );

      // Step 2: Section F Ocular Exam
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Best Corrected Visual Acuity (BCVA)'), findsOneWidget);
      expect(find.text('Corneal Curvature (K Readings)'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'K Reading OD'),
        '43.10',
      );
      await tester.pumpAndSettle();
      final amblyopiaSwitch = find.widgetWithText(
        SwitchListTile,
        'Presence of Amblyopia / Strabismus',
      );
      await tester.ensureVisible(amblyopiaSwitch);
      await tester.pumpAndSettle();
      await tester.tap(amblyopiaSwitch);
      await tester.pumpAndSettle();

      // Step 3: Section B Lifestyle (select Dietary Other + text)
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final otherDietChip = find.widgetWithText(FilterChip, 'Other').first;
      await tester.ensureVisible(otherDietChip);
      await tester.pumpAndSettle();
      await tester.tap(otherDietChip);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Specify other dietary habit'),
        'Millet-rich',
      );

      // Step 4: Section C & D Environment & History (toggle diagnosedEarlier)
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Classroom Strength'), findsOneWidget);
      final diagnosedToggle = find.widgetWithText(
        SwitchListTile,
        'Diagnosed with Refractive Error Earlier?',
      );
      await tester.ensureVisible(diagnosedToggle);
      await tester.pumpAndSettle();
      await tester.tap(diagnosedToggle);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Age at First Diagnosis (Years)'),
        '9',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Current RE'),
        '-1.50',
      );

      // Step 5: Section E Awareness & Submit
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final visionCareSwitch = find.widgetWithText(
        SwitchListTile,
        'Access to Vision Care in Your Area?',
      );
      await tester.ensureVisible(visionCareSwitch);
      await tester.pumpAndSettle();
      await tester.tap(visionCareSwitch);
      await tester.pumpAndSettle();

      final doctorChip = find.widgetWithText(FilterChip, 'Doctor').first;
      await tester.ensureVisible(doctorChip);
      await tester.pumpAndSettle();
      await tester.tap(doctorChip);
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Submit Examination').first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(submittedPayload, isNotNull);
      expect(submittedPayload!['visit_date'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
      expect(submittedPayload!['parental_myopia'], equals('None'));
      expect(submittedPayload!['num_siblings'], equals(2));
      expect(submittedPayload!['siblings_myopia'], equals(1));
      expect(
        submittedPayload!['ocular']['corneal_curvature_right_eye'],
        equals('43.10'),
      );
      expect(submittedPayload!['ocular']['amblyopia_or_strabismus'], isTrue);
      expect(submittedPayload!['lifestyle']['dietary_habit'], equals('Other'));
      expect(
        submittedPayload!['lifestyle']['dietary_other'],
        equals('Millet-rich'),
      );
      expect(submittedPayload!['history']['diagnosed_earlier'], isTrue);
      expect(submittedPayload!['history']['age_at_diagnosis'], equals(9));
      expect(submittedPayload!['history']['current_re'], equals(-1.5));
      expect(submittedPayload!['awareness']['access_to_vision_care'], isTrue);
      expect(
        submittedPayload!['awareness']['source_of_awareness'],
        equals('Doctor'),
      );
    },
  );

  testWidgets(
    '6. FollowupEntryWizard renders all Web-parity sections & submits follow-up payload on 320x568 @ 1.4x',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final client = ApiClient();
      final previousAdapter = client.dio.httpClientAdapter;
      addTearDown(() => client.dio.httpClientAdapter = previousAdapter);

      Map<String, dynamic>? submittedFollowup;
      client.dio.httpClientAdapter = _StubAdapter((options) async {
        if (options.path == ApiEndpoints.formQuestions) {
          return _json(const [], 200);
        }
        if (options.path == ApiEndpoints.submitFollowup &&
            options.method == 'POST') {
          submittedFollowup = Map<String, dynamic>.from(options.data as Map);
          return _json({
            'status': 'success',
            'student_id': 'STU-FU-1',
            'message': 'ok',
          }, 201);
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
          home: FollowupEntryWizard(
            studentId: 'STU-FU-1',
            studentName: 'Meera Nair',
            onFinished: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('Best Corrected Visual Acuity (BCVA)'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'CCT OD (μm)'),
        '535',
      );

      // Step 2: Lifestyle
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Average Daily Sun Exposure'), findsOneWidget);

      // Step 3: Environment, History & Awareness
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Source of Sunlight in Study Area'), findsOneWidget);
      expect(
        find.text('Aware of Digital Eye Strain Symptoms?'),
        findsOneWidget,
      );

      // Step 4: Review & Save
      await tester.tap(find.widgetWithText(ElevatedButton, 'Continue').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Save Follow-up').first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(submittedFollowup, isNotNull);
      expect(submittedFollowup!['student_id'], equals('STU-FU-1'));
      expect(
        submittedFollowup!['visit_date'],
        matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
      );
      expect(
        submittedFollowup!['ocular']['central_corneal_thickness_right_eye'],
        equals('535'),
      );
      expect(submittedFollowup!['lifestyle'], isA<Map>());
      expect(submittedFollowup!['environment'], isA<Map>());
      expect(submittedFollowup!['history'], isA<Map>());
      expect(submittedFollowup!['awareness'], isA<Map>());
    },
  );
}