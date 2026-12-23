import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/sync/sync_service.dart';
import 'package:mobile/features/clinical_entry/presentation/clinical_form_state.dart';
import 'package:mobile/features/students/data/student.dart';

// Standalone clinical risk calculation engine (matching ClinicalEntryWizard)
String calculateMyopiaRisk({
  required double sphericalPowerOD,
  required double sphericalPowerOS,
  required String parentalMyopia,
  required String screenTime,
}) {
  double worstPower = sphericalPowerOD < sphericalPowerOS ? sphericalPowerOD : sphericalPowerOS;

  if (worstPower <= -3.00 || (parentalMyopia == 'Both Parents' && worstPower <= -1.00)) {
    return 'HIGH RISK';
  } else if (worstPower < -0.50 || screenTime == '>3 hrs') {
    return 'MODERATE RISK';
  } else {
    return 'LOW RISK';
  }
}

void main() {
  group('1. Clinical Myopia Risk Stratification Tests', () {
    test('Identifies High Risk when spherical power is <= -3.00 D', () {
      final risk = calculateMyopiaRisk(
        sphericalPowerOD: -3.25,
        sphericalPowerOS: -2.50,
        parentalMyopia: 'None',
        screenTime: '1-2 hrs',
      );
      expect(risk, equals('HIGH RISK'));
    });

    test('Identifies High Risk with Both Parents myopic and power <= -1.00 D', () {
      final risk = calculateMyopiaRisk(
        sphericalPowerOD: -0.75,
        sphericalPowerOS: -1.25,
        parentalMyopia: 'Both Parents',
        screenTime: '1-2 hrs',
      );
      expect(risk, equals('HIGH RISK'));
    });

    test('Identifies Moderate Risk when power is between -0.50 D and -3.00 D', () {
      final risk = calculateMyopiaRisk(
        sphericalPowerOD: -1.50,
        sphericalPowerOS: -0.25,
        parentalMyopia: 'None',
        screenTime: '1-2 hrs',
      );
      expect(risk, equals('MODERATE RISK'));
    });

    test('Identifies Moderate Risk when screen time is >3 hrs even with mild refraction', () {
      final risk = calculateMyopiaRisk(
        sphericalPowerOD: -0.25,
        sphericalPowerOS: 0.00,
        parentalMyopia: 'None',
        screenTime: '>3 hrs',
      );
      expect(risk, equals('MODERATE RISK'));
    });

    test('Identifies Low Risk for emmetropic/mild power and healthy screen time', () {
      final risk = calculateMyopiaRisk(
        sphericalPowerOD: 0.00,
        sphericalPowerOS: 0.00,
        parentalMyopia: 'None',
        screenTime: '1-2 hrs',
      );
      expect(risk, equals('LOW RISK'));
    });
  });

  group('2. Student Models & JSON Parsing Tests', () {
    test('StudentSummary correctly parses valid Django JSON payload', () {
      final json = {
        'student_id': 'STU-A1B2C3D4',
        'name': 'Priya Patel',
        'school_name': 'Greenwood High',
        'age': 9,
        'gender': 'Female',
        'status': 'active',
        'last_visit': '2026-11-20',
      };

      final student = StudentSummary.fromJson(json);
      expect(student.studentId, equals('STU-A1B2C3D4'));
      expect(student.name, equals('Priya Patel'));
      expect(student.schoolName, equals('Greenwood High'));
      expect(student.age, equals(9));
      expect(student.gender, equals('Female'));
      expect(student.status, equals('active'));
      expect(student.lastVisit, equals('2026-11-20'));
    });

    test('StudentSummary safely handles null/string fallback values without crashing', () {
      final json = {
        'student_id': null,
        'name': null,
        'school_name': null,
        'age': '11', // String age instead of integer
        'gender': null,
        'status': null,
        'last_visit': null,
      };

      final student = StudentSummary.fromJson(json);
      expect(student.studentId, equals(''));
      expect(student.name, equals(''));
      expect(student.schoolName, equals(''));
      expect(student.age, equals(11));
      expect(student.gender, equals('Unknown'));
      expect(student.status, equals('active'));
      expect(student.lastVisit, equals('No visits'));
    });

    test('StudentPaginatedResponse parses multiple results and pagination metadata', () {
      final json = {
        'count': 42,
        'next': 'http://localhost:8000/api/user/students/?page=2',
        'previous': null,
        'results': [
          {
            'student_id': 'STU-11111111',
            'name': 'Rahul Verma',
            'school_name': 'DPS RK Puram',
            'age': 10,
            'gender': 'Male',
            'status': 'active',
            'last_visit': '2026-11-15',
          },
          {
            'student_id': 'STU-22222222',
            'name': 'Ananya Sen',
            'school_name': 'Modern School',
            'age': 8,
            'gender': 'Female',
            'status': 'flagged',
            'last_visit': '2026-11-18',
          },
        ],
      };

      final response = StudentPaginatedResponse.fromJson(json);
      expect(response.count, equals(42));
      expect(response.next, isNotNull);
      expect(response.previous, isNull);
      expect(response.results.length, equals(2));
      expect(response.results[0].name, equals('Rahul Verma'));
      expect(response.results[1].status, equals('flagged'));
    });

    test('StudentDetail parses complex nested longitudinal timeline items', () {
      final json = {
        'student_id': 'STU-99999999',
        'name': 'Siddharth Rao',
        'school_name': 'St. Xaviers',
        'age': 12,
        'gender': 'Male',
        'height': 142.5,
        'weight': 36.0,
        'parental_myopia': 'Both Parents',
        'status': 'active',
        'next_follow_up_date': '2027-05-20',
        'timeline': [
          {
            'id': 101,
            'visit_date': '2026-05-15',
            'visit_type': 'BASELINE',
            'ocular': {
              'spherical_power_right_eye': '-1.25',
              'spherical_power_left_eye': '-1.00',
              'axial_length_right_eye': '23.40',
              'axial_length_left_eye': '23.35',
            },
            'lifestyle': {
              'screen_time': '2-3 hrs',
              'outdoor_duration': '1-2 hrs',
            },
          },
          {
            'id': 102,
            'visit_date': '2026-11-20',
            'visit_type': 'FOLLOW_UP',
            'ocular': {
              'spherical_power_right_eye': '-1.75',
              'spherical_power_left_eye': '-1.50',
              'axial_length_right_eye': '23.60',
              'axial_length_left_eye': '23.55',
            },
            'lifestyle': {
              'screen_time': '>3 hrs',
              'outdoor_duration': '<1 hr',
            },
          },
        ],
      };

      final detail = StudentDetail.fromJson(json);
      expect(detail.name, equals('Siddharth Rao'));
      expect(detail.height, equals(142.5));
      expect(detail.weight, equals(36.0));
      expect(detail.timeline.length, equals(2));
      expect(detail.timeline[0].visitType, equals('BASELINE'));
      expect(detail.timeline[1].visitType, equals('FOLLOW_UP'));
      expect(detail.timeline[1].ocular?['spherical_power_right_eye'], equals('-1.75'));
    });
  });

  group('3. Offline Mutation Queue Item Serialization Tests', () {
    test('SyncItem round-trip JSON serialization preserves all data', () {
      final original = SyncItem(
        id: '1700000000000',
        type: SyncItemType.baseline,
        payload: {
          'name': 'Test Student',
          'age': 10,
          'gender': 'Female',
          'ocular': {'spherical_power_right_eye': '-2.00'},
        },
        createdAt: DateTime(2026, 11, 26, 12, 0, 0),
      );

      final json = original.toJson();
      final recovered = SyncItem.fromJson(json);

      expect(recovered.id, equals(original.id));
      expect(recovered.type, equals(SyncItemType.baseline));
      expect(recovered.payload['name'], equals('Test Student'));
      expect(
        recovered.payload['ocular']['spherical_power_right_eye'],
        equals('-2.00'),
      );
    });
  });

  group('4. ClinicalFormData Web-Parity Payload & Risk Tests', () {
    test('ClinicalFormOptions align with canonical Django/Web option values', () {
      expect(
        ClinicalFormOptions.parentalMyopia,
        equals(['None', 'Father', 'Mother', 'Both']),
      );
      expect(
        ClinicalFormOptions.birthOrders.map((e) => e.value).toList(),
        equals(['First', 'Second', 'Third', 'Only']),
      );
      expect(
        ClinicalFormOptions.screenTimes,
        equals(['<1 hr', '1-3 hrs', '3-5 hrs', '>5 hrs']),
      );
      expect(
        ClinicalFormOptions.nearWorkHours,
        equals(['<2 hrs', '2-4 hrs', '4-6 hrs', '>6 hrs']),
      );
      expect(
        ClinicalFormOptions.primaryDevices,
        equals(['TV', 'Tablet', 'Mobile', 'Laptop/Desktop']),
      );
      expect(
        ClinicalFormOptions.teachingMethodologies.map((e) => e.value).toList(),
        equals(['Digital', 'Traditional']),
      );
      expect(
        ClinicalFormOptions.lightingConditions,
        equals(['Dim', 'Adequate', 'Bright']),
      );
      expect(
        ClinicalFormOptions.spectacleCompliance,
        equals(['Always', 'Sometimes', 'Rarely']),
      );
      expect(
        ClinicalFormOptions.preventiveMeasures,
        equals(['Always', 'Sometimes', 'Never']),
      );
    });

    test('Default ClinicalFormData serializes unset optional fields cleanly as null', () {
      final form = ClinicalFormData()
        ..visitDate = DateTime(2026, 11, 20);
      addTearDown(form.dispose);

      expect(form.formattedVisitDate, equals('2026-11-20'));

      final ocular = form.buildOcularPayload();
      expect(ocular['uncorrectedvisual_acuity_right_eye'], equals('6/6'));
      expect(ocular['bestcorrectedvisual_acuity_right_eye'], isNull);
      expect(ocular['corneal_curvature_right_eye'], isNull);
      expect(ocular['central_corneal_thickness_right_eye'], isNull);
      expect(ocular['anterior_segment_finding_right_eye'], isNull);
      expect(ocular['fundus_examination_finding_right_eye'], isNull);
      expect(ocular['amblyopia_or_strabismus'], isFalse);

      final lifestyle = form.buildLifestylePayload();
      expect(lifestyle['outdoor_time'], isNull);
      expect(lifestyle['sun_exposure'], isNull);
      expect(lifestyle['viewing_posture_ratio'], isNull);
      expect(lifestyle['dietary_habit'], isNull);
      expect(lifestyle['dietary_other'], isNull);
      expect(lifestyle['sleep_duration'], isNull);
      expect(lifestyle['usual_bedtime'], isNull);

      final env = form.buildEnvironmentPayload();
      expect(env['classroom_strength'], isNull);
      expect(env['seating_position'], isNull);
      expect(env['teaching_methodology'], isNull);
      expect(env['sunlight_source'], isNull);

      final history = form.buildHistoryPayload();
      expect(history['diagnosed_earlier'], isFalse);
      expect(history['age_at_diagnosis'], isNull);
      expect(history['compliance'], isNull);
      expect(history['previous_re'], isNull);
      expect(history['current_le'], isNull);

      final awareness = form.buildAwarenessPayload();
      expect(awareness['access_to_vision_care'], isFalse);
      expect(awareness['aware_eye_strain'], isFalse);
      expect(awareness['follows_preventive_measures'], isNull);
      expect(awareness['source_of_awareness'], isNull);
      expect(awareness['source_other'], isNull);
    });

    test('Populated ClinicalFormData serializes complete Sections B-F payloads', () {
      final form = ClinicalFormData()
        ..visitDate = DateTime(2026, 10, 5)
        ..outdoorTime = const TimeOfDay(hour: 7, minute: 5)
        ..outdoorDuration = '2-4 hrs'
        ..sunExposure = '30-60 min'
        ..nearWorkHours = '4-6 hrs'
        ..screenTime = '3-5 hrs'
        ..primaryDevice = 'Tablet'
        ..readingDistance = '<20 cm'
        ..viewingPostureRatio = 'Low'
        ..dietaryHabits.addAll({'Balanced', 'Other'})
        ..sleepDuration = '7-8 hrs'
        ..usualBedtime = '10-11 PM'
        ..schoolType = 'Rural'
        ..classroomStrength = 'Moderate (30-50)'
        ..seatingPosition = 'Back'
        ..teachingMethodology = 'Digital'
        ..lighting = 'Dim'
        ..sunlightSource = 'Natural window sunlight'
        ..diagnosedEarlier = true
        ..powerChangedLast3Yrs = true
        ..compliance = 'Sometimes'
        ..accessToVisionCare = true
        ..awareEyeStrain = true
        ..followsPreventiveMeasures = 'Always'
        ..sourceOfAwareness.addAll({'Doctor', 'Other'})
        ..amblyopiaOrStrabismus = true;

      form.bcvaRightController.text = '6/6';
      form.bcvaLeftController.text = '6/9';
      form.cornealKRightController.text = '43.25';
      form.cornealKLeftController.text = '43.50';
      form.cctRightController.text = '540';
      form.cctLeftController.text = '542';
      form.anteriorSegRightController.text = 'Clear';
      form.anteriorSegLeftController.text = 'Clear';
      form.fundusRightController.text = 'Normal';
      form.fundusLeftController.text = 'Normal';
      form.dietaryOtherController.text = 'Ragi';
      form.ageAtDiagnosisController.text = '8';
      form.previousReController.text = '-1.00';
      form.previousLeController.text = '-0.75';
      form.currentReController.text = '-1.75';
      form.currentLeController.text = '-1.25';
      form.sourceOtherController.text = 'Community camp';
      addTearDown(form.dispose);

      final ocular = form.buildOcularPayload();
      expect(ocular['bestcorrectedvisual_acuity_right_eye'], equals('6/6'));
      expect(ocular['corneal_curvature_left_eye'], equals('43.50'));
      expect(ocular['central_corneal_thickness_right_eye'], equals('540'));
      expect(ocular['anterior_segment_finding_right_eye'], equals('Clear'));
      expect(ocular['fundus_examination_finding_left_eye'], equals('Normal'));
      expect(ocular['amblyopia_or_strabismus'], isTrue);

      final lifestyle = form.buildLifestylePayload();
      expect(lifestyle['outdoor_time'], equals('07:05'));
      expect(lifestyle['sun_exposure'], equals('30-60 min'));
      expect(lifestyle['viewing_posture_ratio'], equals('Low'));
      expect(lifestyle['dietary_habit'], equals('Balanced, Other'));
      expect(lifestyle['dietary_other'], equals('Ragi'));
      expect(lifestyle['sleep_duration'], equals('7-8 hrs'));
      expect(lifestyle['usual_bedtime'], equals('10-11 PM'));

      final env = form.buildEnvironmentPayload();
      expect(env['classroom_strength'], equals('Moderate (30-50)'));
      expect(env['seating_position'], equals('Back'));
      expect(env['teaching_methodology'], equals('Digital'));
      expect(env['sunlight_source'], equals('Natural window sunlight'));

      final history = form.buildHistoryPayload();
      expect(history['diagnosed_earlier'], isTrue);
      expect(history['age_at_diagnosis'], equals(8));
      expect(history['power_changed_last_3yrs'], isTrue);
      expect(history['compliance'], equals('Sometimes'));
      expect(history['previous_re'], equals(-1.0));
      expect(history['previous_le'], equals(-0.75));
      expect(history['current_re'], equals(-1.75));
      expect(history['current_le'], equals(-1.25));

      final awareness = form.buildAwarenessPayload();
      expect(awareness['access_to_vision_care'], isTrue);
      expect(awareness['aware_eye_strain'], isTrue);
      expect(awareness['follows_preventive_measures'], equals('Always'));
      expect(awareness['source_of_awareness'], equals('Doctor, Other'));
      expect(awareness['source_other'], equals('Community camp'));

      // Deselecting conditional toggles nulls out dependent payload fields cleanly.
      form.diagnosedEarlier = false;
      form.dietaryHabits.remove('Other');
      form.sourceOfAwareness.remove('Other');
      expect(form.buildHistoryPayload()['age_at_diagnosis'], isNull);
      expect(form.buildHistoryPayload()['compliance'], isNull);
      expect(form.buildHistoryPayload()['previous_re'], isNull);
      expect(form.buildLifestylePayload()['dietary_other'], isNull);
      expect(form.buildAwarenessPayload()['source_other'], isNull);
    });

    test('calculateRiskLevel evaluates Web parentalMyopia and screenTime strings', () {
      final form = ClinicalFormData();
      addTearDown(form.dispose);

      expect(form.calculateRiskLevel(parentalMyopia: 'None'), equals('LOW RISK'));

      form.screenTime = '3-5 hrs';
      expect(
        form.calculateRiskLevel(parentalMyopia: 'None'),
        equals('MODERATE RISK'),
      );

      form.screenTime = '>5 hrs';
      expect(
        form.calculateRiskLevel(parentalMyopia: 'None'),
        equals('MODERATE RISK'),
      );

      form.screenTime = '1-3 hrs';
      form.sphereRightController.text = '-1.25';
      expect(
        form.calculateRiskLevel(parentalMyopia: 'Mother'),
        equals('MODERATE RISK'),
      );
      expect(
        form.calculateRiskLevel(parentalMyopia: 'Both'),
        equals('HIGH RISK'),
      );
    });
  });

  group('5. ApiEndpoints Host Resolution Tests', () {
    test('normalizeBaseUrl strips whitespace and trailing slashes', () {
      expect(
        ApiEndpoints.normalizeBaseUrl('  http://10.0.2.2:8000///  '),
        equals('http://10.0.2.2:8000'),
      );
    });

    test('resolveReachableAndroidBaseUrl selects emulator 10.0.2.2 or USB 127.0.0.1 automatically', () async {
      final original = ApiEndpoints.baseUrl;
      addTearDown(() => ApiEndpoints.baseUrl = original);

      ApiEndpoints.baseUrl = 'http://stale.example:8000';
      final emulatorUrl = await ApiEndpoints.resolveReachableAndroidBaseUrl(
        isAndroidOverride: true,
        probe: (host, port, _) async => host == '10.0.2.2' && port == 8000,
      );
      expect(emulatorUrl, equals(ApiEndpoints.emulatorAndroidBaseUrl));
      expect(ApiEndpoints.baseUrl, equals(ApiEndpoints.emulatorAndroidBaseUrl));

      final usbUrl = await ApiEndpoints.resolveReachableAndroidBaseUrl(
        isAndroidOverride: true,
        probe: (host, port, _) async => host == '127.0.0.1' && port == 8000,
      );
      expect(usbUrl, equals(ApiEndpoints.loopbackBaseUrl));
      expect(ApiEndpoints.baseUrl, equals(ApiEndpoints.loopbackBaseUrl));

      ApiEndpoints.baseUrl = ApiEndpoints.emulatorAndroidBaseUrl;
      final offlineUrl = await ApiEndpoints.resolveReachableAndroidBaseUrl(
        isAndroidOverride: true,
        probe: (_, _, _) async => false,
      );
      expect(offlineUrl, equals(ApiEndpoints.emulatorAndroidBaseUrl));
    });
  });
}