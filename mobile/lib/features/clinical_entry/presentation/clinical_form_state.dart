import 'package:material_ui/material_ui.dart';

/// Canonical clinical option lists matching the Django/Web entry forms.
abstract final class ClinicalFormOptions {
  static const List<String> genders = ['Male', 'Female', 'Other'];
  static const List<String> parentalMyopia = ['None', 'Father', 'Mother', 'Both'];
  static const List<({String value, String label})> birthOrders = [
    (value: 'First', label: 'First'),
    (value: 'Second', label: 'Second'),
    (value: 'Third', label: 'Third'),
    (value: 'Only', label: 'Only Child'),
  ];

  static const List<String> vaPresets = [
    '6/6',
    '6/9',
    '6/12',
    '6/18',
    '6/24',
    '6/36',
    '6/60',
  ];

  static const List<String> outdoorDurations = [
    '<1 hr',
    '1-2 hrs',
    '2-4 hrs',
    '>4 hrs',
  ];
  static const List<String> sunExposures = [
    '<15 min',
    '15-30 min',
    '30-60 min',
    '>1 hr',
  ];
  static const List<String> nearWorkHours = [
    '<2 hrs',
    '2-4 hrs',
    '4-6 hrs',
    '>6 hrs',
  ];
  static const List<String> screenTimes = [
    '<1 hr',
    '1-3 hrs',
    '3-5 hrs',
    '>5 hrs',
  ];
  static const List<String> primaryDevices = [
    'TV',
    'Tablet',
    'Mobile',
    'Laptop/Desktop',
  ];
  static const List<String> readingDistances = ['<20 cm', '20-30 cm', '>30 cm'];
  static const List<String> viewingPostures = ['Low', 'High', 'Optimum'];
  static const List<String> dietaryHabits = [
    'Balanced',
    'Junk food-dominant',
    'Vegetarian',
    'Non-vegetarian',
    'Other',
  ];
  static const List<String> sleepDurations = [
    '<6 hrs',
    '6-7 hrs',
    '7-8 hrs',
    '>8 hrs',
  ];
  static const List<String> usualBedtimes = [
    'Before 9 PM',
    '9-10 PM',
    '10-11 PM',
    'After 11 PM',
  ];

  static const List<String> schoolTypes = ['Urban', 'Rural'];
  static const List<String> classroomStrengths = [
    'Small (<30)',
    'Moderate (30-50)',
    'High (>50)',
  ];
  static const List<String> seatingPositions = ['Front', 'Middle', 'Back'];
  static const List<({String value, String label})> teachingMethodologies = [
    (value: 'Digital', label: 'Digital (projectors/screens)'),
    (value: 'Traditional', label: 'Traditional (blackboard/books)'),
  ];
  static const List<String> lightingConditions = ['Dim', 'Adequate', 'Bright'];
  static const List<String> sunlightSources = [
    'Natural window sunlight',
    'Artificial light only',
    'Combination of both',
  ];

  static const List<String> spectacleCompliance = [
    'Always',
    'Sometimes',
    'Rarely',
  ];
  static const List<String> preventiveMeasures = [
    'Always',
    'Sometimes',
    'Never',
  ];
  static const List<String> awarenessSources = [
    'School campaign',
    'Family',
    'Doctor',
    'Internet/Media',
    'Other',
  ];
}

/// Shared Sections B-F + Visit Date form state used by both Baseline and Follow-up wizards.
class ClinicalFormData {
  // Visit Date (defaults to today; backdating unlocked explicitly)
  DateTime visitDate = DateTime.now();
  bool backdateVisit = false;

  // Section F: Ocular Examination
  final vaRightController = TextEditingController(text: '6/6');
  final vaLeftController = TextEditingController(text: '6/6');
  final bcvaRightController = TextEditingController();
  final bcvaLeftController = TextEditingController();
  final cycloRightController = TextEditingController();
  final cycloLeftController = TextEditingController();
  final sphereRightController = TextEditingController(text: '0.00');
  final sphereLeftController = TextEditingController(text: '0.00');
  final axialRightController = TextEditingController();
  final axialLeftController = TextEditingController();
  final cornealKRightController = TextEditingController();
  final cornealKLeftController = TextEditingController();
  final cctRightController = TextEditingController();
  final cctLeftController = TextEditingController();
  final anteriorSegRightController = TextEditingController();
  final anteriorSegLeftController = TextEditingController();
  final fundusRightController = TextEditingController();
  final fundusLeftController = TextEditingController();
  bool amblyopiaOrStrabismus = false;

  // Section B: Behavioral & Lifestyle
  TimeOfDay? outdoorTime;
  String? outdoorDuration = '1-2 hrs';
  String? sunExposure;
  String? nearWorkHours = '2-4 hrs';
  String? screenTime = '1-3 hrs';
  String? primaryDevice = 'Mobile';
  String? readingDistance = '20-30 cm';
  String? viewingPostureRatio;
  final Set<String> dietaryHabits = <String>{};
  final dietaryOtherController = TextEditingController();
  String? sleepDuration;
  String? usualBedtime;

  // Section C: Environmental Factors
  String? schoolType = 'Urban';
  String? classroomStrength;
  String? seatingPosition;
  String? teachingMethodology;
  String? lighting = 'Adequate';
  String? sunlightSource;

  // Section D: Clinical History
  bool diagnosedEarlier = false;
  final ageAtDiagnosisController = TextEditingController();
  bool powerChangedLast3Yrs = false;
  String? compliance = 'Always';
  final previousReController = TextEditingController();
  final previousLeController = TextEditingController();
  final currentReController = TextEditingController();
  final currentLeController = TextEditingController();

  // Section E: Awareness & Safety
  bool accessToVisionCare = false;
  bool awareEyeStrain = false;
  String? followsPreventiveMeasures;
  final Set<String> sourceOfAwareness = <String>{};
  final sourceOtherController = TextEditingController();

  String get formattedVisitDate {
    final y = visitDate.year.toString().padLeft(4, '0');
    final m = visitDate.month.toString().padLeft(2, '0');
    final d = visitDate.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String? get formattedOutdoorTime {
    final t = outdoorTime;
    if (t == null) return null;
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static String? textOrNull(TextEditingController controller) {
    final trimmed = controller.text.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int? intOrNull(TextEditingController controller) {
    final trimmed = controller.text.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed);
  }

  static double? doubleOrNull(TextEditingController controller) {
    final trimmed = controller.text.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed);
  }

  static String? _joinMulti(Set<String> values) {
    if (values.isEmpty) return null;
    return values.join(', ');
  }

  String calculateRiskLevel({String parentalMyopia = 'None'}) {
    final rightPower = double.tryParse(sphereRightController.text.trim()) ?? 0.0;
    final leftPower = double.tryParse(sphereLeftController.text.trim()) ?? 0.0;
    final worstPower = rightPower < leftPower ? rightPower : leftPower;

    if (worstPower <= -3.00 ||
        (parentalMyopia == 'Both' && worstPower <= -1.00)) {
      return 'HIGH RISK';
    }
    if (worstPower < -0.50 ||
        screenTime == '3-5 hrs' ||
        screenTime == '>5 hrs') {
      return 'MODERATE RISK';
    }
    return 'LOW RISK';
  }

  Map<String, dynamic> buildOcularPayload() => {
    'uncorrectedvisual_acuity_right_eye': textOrNull(vaRightController),
    'uncorrectedvisual_acuity_left_eye': textOrNull(vaLeftController),
    'bestcorrectedvisual_acuity_right_eye': textOrNull(bcvaRightController),
    'bestcorrectedvisual_acuity_left_eye': textOrNull(bcvaLeftController),
    'cycloplegic_auto_refraction_right_eye': textOrNull(cycloRightController),
    'cycloplegic_auto_refraction_left_eye': textOrNull(cycloLeftController),
    'spherical_power_right_eye': textOrNull(sphereRightController),
    'spherical_power_left_eye': textOrNull(sphereLeftController),
    'axial_length_right_eye': textOrNull(axialRightController),
    'axial_length_left_eye': textOrNull(axialLeftController),
    'corneal_curvature_right_eye': textOrNull(cornealKRightController),
    'corneal_curvature_left_eye': textOrNull(cornealKLeftController),
    'central_corneal_thickness_right_eye': textOrNull(cctRightController),
    'central_corneal_thickness_left_eye': textOrNull(cctLeftController),
    'anterior_segment_finding_right_eye': textOrNull(
      anteriorSegRightController,
    ),
    'anterior_segment_finding_left_eye': textOrNull(anteriorSegLeftController),
    'fundus_examination_finding_right_eye': textOrNull(fundusRightController),
    'fundus_examination_finding_left_eye': textOrNull(fundusLeftController),
    'amblyopia_or_strabismus': amblyopiaOrStrabismus,
  };

  Map<String, dynamic> buildLifestylePayload() => {
    'outdoor_time': formattedOutdoorTime,
    'outdoor_duration': outdoorDuration,
    'sun_exposure': sunExposure,
    'near_work_hours': nearWorkHours,
    'screen_time': screenTime,
    'primary_device': primaryDevice,
    'reading_distance': readingDistance,
    'viewing_posture_ratio': viewingPostureRatio,
    'dietary_habit': _joinMulti(dietaryHabits),
    'dietary_other': dietaryHabits.contains('Other')
        ? textOrNull(dietaryOtherController)
        : null,
    'sleep_duration': sleepDuration,
    'usual_bedtime': usualBedtime,
  };

  Map<String, dynamic> buildEnvironmentPayload() => {
    'school_type': schoolType,
    'classroom_strength': classroomStrength,
    'seating_position': seatingPosition,
    'teaching_methodology': teachingMethodology,
    'lighting': lighting,
    'sunlight_source': sunlightSource,
  };

  Map<String, dynamic> buildHistoryPayload() => {
    'diagnosed_earlier': diagnosedEarlier,
    'age_at_diagnosis':
        diagnosedEarlier ? intOrNull(ageAtDiagnosisController) : null,
    'power_changed_last_3yrs':
        diagnosedEarlier ? powerChangedLast3Yrs : false,
    'compliance': diagnosedEarlier ? compliance : null,
    'previous_re': diagnosedEarlier ? doubleOrNull(previousReController) : null,
    'previous_le': diagnosedEarlier ? doubleOrNull(previousLeController) : null,
    'current_re': diagnosedEarlier ? doubleOrNull(currentReController) : null,
    'current_le': diagnosedEarlier ? doubleOrNull(currentLeController) : null,
  };

  Map<String, dynamic> buildAwarenessPayload() => {
    'access_to_vision_care': accessToVisionCare,
    'aware_eye_strain': awareEyeStrain,
    'follows_preventive_measures': followsPreventiveMeasures,
    'source_of_awareness': _joinMulti(sourceOfAwareness),
    'source_other': sourceOfAwareness.contains('Other')
        ? textOrNull(sourceOtherController)
        : null,
  };

  void dispose() {
    vaRightController.dispose();
    vaLeftController.dispose();
    bcvaRightController.dispose();
    bcvaLeftController.dispose();
    cycloRightController.dispose();
    cycloLeftController.dispose();
    sphereRightController.dispose();
    sphereLeftController.dispose();
    axialRightController.dispose();
    axialLeftController.dispose();
    cornealKRightController.dispose();
    cornealKLeftController.dispose();
    cctRightController.dispose();
    cctLeftController.dispose();
    anteriorSegRightController.dispose();
    anteriorSegLeftController.dispose();
    fundusRightController.dispose();
    fundusLeftController.dispose();
    dietaryOtherController.dispose();
    ageAtDiagnosisController.dispose();
    previousReController.dispose();
    previousLeController.dispose();
    currentReController.dispose();
    currentLeController.dispose();
    sourceOtherController.dispose();
  }
}
