import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/responsive_layout.dart';
import 'package:mobile/features/clinical_entry/data/clinical_entry_repository.dart';
import 'package:mobile/features/clinical_entry/presentation/clinical_form_state.dart';
import 'package:mobile/features/clinical_entry/presentation/widgets/clinical_form_sections.dart';
import 'package:mobile/features/clinical_entry/presentation/widgets/dynamic_questions_section.dart';

class ClinicalEntryWizard extends StatefulWidget {
  final VoidCallback onFinished;

  const ClinicalEntryWizard({super.key, required this.onFinished});

  @override
  State<ClinicalEntryWizard> createState() => _ClinicalEntryWizardState();
}

class _ClinicalEntryWizardState extends State<ClinicalEntryWizard> {
  final _repo = ClinicalEntryRepository();
  final _dynamicController = DynamicQuestionsController();
  final _form = ClinicalFormData();

  int _currentStep = 0;
  bool _isSubmitting = false;

  // Biometrics
  Uint8List? _faceImageBytes;
  String? _base64FaceImage;

  // Step 1: Student Demographics (Section A)
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _schoolController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final _numSiblingsController = TextEditingController();
  final _siblingsMyopiaController = TextEditingController();
  String _gender = 'Male';
  String _parentalMyopia = 'None';
  String? _birthOrder;

  @override
  void initState() {
    super.initState();
    _loadDynamicQuestions();
  }

  Future<void> _loadDynamicQuestions() async {
    try {
      final questions = await _repo.fetchDynamicQuestions();
      if (!mounted || questions.isEmpty) return;
      setState(() => _dynamicController.setQuestions(questions));
    } catch (_) {
      // Offline or unconfigured environments proceed with base study fields.
    }
  }

  @override
  void dispose() {
    _dynamicController.dispose();
    _form.dispose();
    _nameController.dispose();
    _ageController.dispose();
    _schoolController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _numSiblingsController.dispose();
    _siblingsMyopiaController.dispose();
    super.dispose();
  }

  // Camera modal to capture student photo
  Future<void> _captureStudentPhoto() async {
    List<CameraDescription> cameras = [];
    try {
      cameras = await availableCameras();
    } catch (_) {}

    if (!mounted) return;

    if (cameras.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No camera hardware detected on device.'),
          backgroundColor: AppTheme.warningColor,
        ),
      );
      return;
    }

    int camIndex = cameras.indexWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
    );
    if (camIndex == -1) camIndex = 0;

    final controller = CameraController(
      cameras[camIndex],
      ResolutionPreset.medium,
      enableAudio: false,
    );

    Future<void>? pendingCapture;
    bool isTakingPicture = false;
    try {
      await controller.initialize();
      if (!mounted) return;

      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.black,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) {
          final previewHeight = math.min(
            380.0,
            MediaQuery.sizeOf(ctx).height * 0.45,
          );
          return StatefulBuilder(
            builder: (ctx, setSheetState) => SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16.0,
                        vertical: 12.0,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Flexible(
                            child: Text(
                              'Student Facial Photo',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        height: previewHeight,
                        width: math.min(
                          300.0,
                          MediaQuery.sizeOf(ctx).width - 48,
                        ),
                        child: CameraPreview(controller),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        'Center the child\'s face and keep lighting even',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FloatingActionButton(
                          backgroundColor: AppTheme.primaryColor,
                          onPressed: isTakingPicture
                              ? null
                              : () async {
                                  if (isTakingPicture ||
                                      controller.value.isTakingPicture) {
                                    return;
                                  }
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  setSheetState(() => isTakingPicture = true);
                                  pendingCapture = () async {
                                    try {
                                      final file = await controller
                                          .takePicture();
                                      final tempFile = File(file.path);
                                      final Uint8List bytes;
                                      try {
                                        bytes = await tempFile.readAsBytes();
                                      } finally {
                                        try {
                                          if (await tempFile.exists()) {
                                            await tempFile.delete();
                                          }
                                        } catch (_) {}
                                      }
                                      final base64Str =
                                          'data:image/jpeg;base64,${base64Encode(bytes)}';

                                      if (mounted) {
                                        setState(() {
                                          _faceImageBytes = bytes;
                                          _base64FaceImage = base64Str;
                                        });
                                      }
                                      if (ctx.mounted) Navigator.pop(ctx);
                                    } catch (e) {
                                      if (mounted) {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Failed to take photo: $e',
                                            ),
                                          ),
                                        );
                                      }
                                    } finally {
                                      if (ctx.mounted) {
                                        setSheetState(
                                          () => isTakingPicture = false,
                                        );
                                      }
                                    }
                                  }();
                                  await pendingCapture;
                                },
                          child: isTakingPicture
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt,
                                  color: Colors.white,
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          );
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unable to initialize camera: $e'),
            backgroundColor: AppTheme.errorColor,
          ),
        );
      }
    } finally {
      if (pendingCapture != null) {
        try {
          await pendingCapture;
        } catch (_) {}
      }
      await controller.dispose();
    }
  }

  Color _getRiskColor(String risk) {
    switch (risk) {
      case 'HIGH RISK':
        return AppTheme.errorColor;
      case 'MODERATE RISK':
        return AppTheme.warningColor;
      default:
        return AppTheme.successColor;
    }
  }

  Future<void> _handleSubmit() async {
    final parsedAge = int.tryParse(_ageController.text.trim());
    if (parsedAge == null || parsedAge < 1 || parsedAge > 25) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter a valid Age between 1 and 25'),
            backgroundColor: AppTheme.warningColor,
          ),
        );
      }
      return;
    }

    setState(() => _isSubmitting = true);

    final dynamicResponses = _dynamicController.buildPayload();
    final payload = {
      'visit_date': _form.formattedVisitDate,
      'name': _nameController.text.trim(),
      'age': parsedAge,
      'gender': _gender,
      'school_name': ClinicalFormData.textOrNull(_schoolController),
      'height': ClinicalFormData.doubleOrNull(_heightController),
      'weight': ClinicalFormData.doubleOrNull(_weightController),
      'parental_myopia': _parentalMyopia,
      'num_siblings': ClinicalFormData.intOrNull(_numSiblingsController),
      'birth_order': _birthOrder,
      'siblings_myopia': ClinicalFormData.intOrNull(_siblingsMyopiaController),
      if (_base64FaceImage != null) 'face_image': _base64FaceImage,
      'ocular': _form.buildOcularPayload(),
      'lifestyle': _form.buildLifestylePayload(),
      'environment': _form.buildEnvironmentPayload(),
      'history': _form.buildHistoryPayload(),
      'awareness': _form.buildAwarenessPayload(),
      if (dynamicResponses.isNotEmpty) 'dynamic_responses': dynamicResponses,
    };

    try {
      final res = await _repo.submitBaselineIntake(payload);

      if (mounted) {
        setState(() => _isSubmitting = false);
        final isOffline = res['status'] == 'offline_queued';
        final studentId = res['student_id'] ?? 'Enrolled';

        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            icon: Icon(
              isOffline ? Icons.cloud_upload_outlined : Icons.check_circle,
              color: isOffline ? AppTheme.warningColor : AppTheme.successColor,
              size: 48,
            ),
            title: Text(
              isOffline ? 'Saved to Offline Queue' : 'Examination Submitted',
            ),
            content: Text(
              isOffline
                  ? 'Connection to clinical server failed. Examination for ${_nameController.text.trim()} was saved locally and will sync automatically when online.'
                  : 'Student has been enrolled successfully into the Myopia Study.\n\nAssigned Study ID: $studentId',
              textAlign: TextAlign.center,
            ),
            actions: [
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.onFinished();
                },
                child: const Text('Return to Overview'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            backgroundColor: AppTheme.errorColor,
          ),
        );
      }
    }
  }

  void _handleStepContinue() {
    if (_currentStep == 0) {
      final name = _nameController.text.trim();
      final ageText = _ageController.text.trim();
      if (name.isEmpty || ageText.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter Student Full Name and Age'),
            backgroundColor: AppTheme.warningColor,
          ),
        );
        return;
      }
      final parsedAge = int.tryParse(ageText);
      if (parsedAge == null || parsedAge < 3 || parsedAge > 25) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter a valid Age between 3 and 25'),
            backgroundColor: AppTheme.warningColor,
          ),
        );
        return;
      }
    }

    if (_currentStep < 4) {
      setState(() => _currentStep++);
    } else {
      _handleSubmit();
    }
  }

  Future<void> _handleCloseAttempt() async {
    final hasProgress =
        _currentStep > 0 ||
        _nameController.text.trim().isNotEmpty ||
        _ageController.text.trim().isNotEmpty ||
        _faceImageBytes != null;
    if (!hasProgress) {
      widget.onFinished();
      return;
    }

    final shouldDiscard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard Screening?'),
        content: const Text(
          'You  have unsaved student details or a photo. Closing now will lose this screening.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Editing'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (shouldDiscard == true && mounted) {
      widget.onFinished();
    }
  }

  void _handleStepCancel() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else {
      _handleCloseAttempt();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = AppTheme.isTablet(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('New Clinical Examination'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: _handleCloseAttempt,
        ),
      ),

      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isTablet ? 800 : double.infinity,
            ),

            child: Stepper(
              type: StepperType.vertical,
              currentStep: _currentStep,
              onStepContinue: _handleStepContinue,
              onStepCancel: _handleStepCancel,
              controlsBuilder: (context, details) => const SizedBox.shrink(),
              steps: [
                Step(
                  title: const Text('Demographics'),
                  isActive: _currentStep >= 0,
                  state: _currentStep > 0
                      ? StepState.complete
                      : StepState.indexed,
                  content: _buildStepDemographics(),
                ),

                Step(
                  title: const Text('Ocular Exam'),
                  isActive: _currentStep >= 1,
                  state: _currentStep > 1
                      ? StepState.complete
                      : StepState.indexed,
                  content: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OcularExamSection(
                        form: _form,
                        onChanged: () => setState(() {}),
                      ),
                      DynamicQuestionsSection(
                        controller: _dynamicController,
                        sections: const ['F'],
                        onChanged: () => setState(() {}),
                      ),
                    ],
                  ),
                ),
                
                Step(
                  title: const Text('Lifestyle'),
                  isActive: _currentStep >= 2,
                  state: _currentStep > 2
                      ? StepState.complete
                      : StepState.indexed,
                  content: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LifestyleSection(
                        form: _form,
                        onChanged: () => setState(() {}),
                      ),
                      DynamicQuestionsSection(
                        controller: _dynamicController,
                        sections: const ['B'],
                        onChanged: () => setState(() {}),
                      ),
                    ],
                  ),
                ),
                Step(
                  title: const Text('Environment & History'),
                  isActive: _currentStep >= 3,
                  state: _currentStep > 3
                      ? StepState.complete
                      : StepState.indexed,
                  content: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      EnvironmentSection(
                        form: _form,
                        onChanged: () => setState(() {}),
                      ),
                      const SizedBox(height: 16),
                      ClinicalHistorySection(
                        form: _form,
                        onChanged: () => setState(() {}),
                      ),
                      DynamicQuestionsSection(
                        controller: _dynamicController,
                        sections: const ['C', 'D'],
                        onChanged: () => setState(() {}),
                      ),
                    ],
                  ),
                ),
                Step(
                  title: const Text('Review & Risk'),
                  isActive: _currentStep >= 4,
                  content: _buildStepReview(),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isTablet ? 800 : double.infinity,
            ),
            child: WizardNavigationBar(
              currentStep: _currentStep,
              primaryLabel: _currentStep == 4
                  ? 'Submit Examination'
                  : 'Continue',
              isSubmitting: _isSubmitting,
              onContinue: _handleStepContinue,
              onBack: _handleStepCancel,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepDemographics() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VisitDateSelectorCard(form: _form, onChanged: () => setState(() {})),
        // Biometric Face Photo Avatar
        Center(
          child: Column(
            children: [
              GestureDetector(
                onTap: _captureStudentPhoto,
                child: Stack(
                  children: [
                    CircleAvatar(
                      radius: 46,
                      backgroundColor: AppTheme.primaryColor.withValues(
                        alpha: 0.12,
                      ),
                      backgroundImage: _faceImageBytes != null
                          ? MemoryImage(_faceImageBytes!)
                          : null,
                      child: _faceImageBytes == null
                          ? const Icon(
                              Icons.add_a_photo_outlined,
                              size: 34,
                              color: AppTheme.primaryColor,
                            )
                          : null,
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: CircleAvatar(
                        radius: 15,
                        backgroundColor: AppTheme.primaryColor,
                        child: Icon(
                          _faceImageBytes != null
                              ? Icons.check
                              : Icons.camera_alt,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _faceImageBytes != null
                    ? 'Biometric Photo Attached ✓'
                    : 'Tap to Capture Biometric Photo (Optional)',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _faceImageBytes != null
                      ? AppTheme.successColor
                      : AppTheme.mutedTextColor(context),
                ),
              ),
              if (_faceImageBytes != null)
                TextButton(
                  onPressed: () => setState(() {
                    _faceImageBytes = null;
                    _base64FaceImage = null;
                  }),
                  child: const Text(
                    'Remove Photo',
                    style: TextStyle(color: AppTheme.errorColor, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _nameController,
          decoration: const InputDecoration(
            labelText: 'Student Full Name *',
            prefixIcon: Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 14),
        ResponsiveFieldPair(
          first: TextFormField(
            controller: _ageController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Age (Years) *',
              prefixIcon: Icon(Icons.cake_outlined),
            ),
          ),
          second: DropdownButtonFormField<String>(
            initialValue: _gender,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Gender'),
            items: ClinicalFormOptions.genders
                .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                .toList(),
            onChanged: (val) => setState(() => _gender = val!),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _schoolController,
          decoration: const InputDecoration(
            labelText: 'School / Study Center',
            prefixIcon: Icon(Icons.school_outlined),
          ),
        ),
        const SizedBox(height: 14),
        ResponsiveFieldPair(
          first: TextFormField(
            controller: _heightController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Height (cm)',
              prefixIcon: Icon(Icons.height),
            ),
          ),
          second: TextFormField(
            controller: _weightController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Weight (kg)',
              prefixIcon: Icon(Icons.monitor_weight_outlined),
            ),
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _parentalMyopia,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Family History: Parental Myopia',
          ),
          items: ClinicalFormOptions.parentalMyopia
              .map((p) => DropdownMenuItem(value: p, child: Text(p)))
              .toList(),
          onChanged: (val) => setState(() => _parentalMyopia = val!),
        ),
        const SizedBox(height: 14),
        ResponsiveFieldPair(
          first: TextFormField(
            controller: _numSiblingsController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Siblings (Count)',
              prefixIcon: Icon(Icons.group_outlined),
            ),
          ),
          second: DropdownButtonFormField<String?>(
            initialValue: _birthOrder,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Birth Order'),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Not specified'),
              ),
              ...ClinicalFormOptions.birthOrders.map(
                (b) => DropdownMenuItem<String?>(
                  value: b.value,
                  child: Text(b.label),
                ),
              ),
            ],
            onChanged: (val) => setState(() => _birthOrder = val),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _siblingsMyopiaController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Siblings with Myopia',
            prefixIcon: Icon(Icons.visibility_outlined),
          ),
        ),
        DynamicQuestionsSection(
          controller: _dynamicController,
          sections: const ['A'],
          onChanged: () => setState(() {}),
        ),
      ],
    );
  }

  Widget _buildStepReview() {
    final riskLevel = _form.calculateRiskLevel(parentalMyopia: _parentalMyopia);
    final riskColor = _getRiskColor(riskLevel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AwarenessSection(form: _form, onChanged: () => setState(() {})),
        DynamicQuestionsSection(
          controller: _dynamicController,
          sections: const ['E'],
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 16),

        // Risk Assessment Badge
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: riskColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: riskColor.withValues(alpha: 0.4),
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              Text(
                'Calculated Risk: $riskLevel',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: riskColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Automated clinical risk stratification based on Spherical Power, Screen Time, and Parental Myopia.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.mutedTextColor(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Summary Card
        Card(
          elevation: 1,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_faceImageBytes != null) ...[
                  Center(
                    child: CircleAvatar(
                      radius: 36,
                      backgroundImage: MemoryImage(_faceImageBytes!),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _buildSummaryRow('Visit Date', _form.formattedVisitDate),
                _buildSummaryRow('Student Name', _nameController.text),
                _buildSummaryRow(
                  'Age & Gender',
                  '${_ageController.text} yrs, $_gender',
                ),
                _buildSummaryRow(
                  'School',
                  _schoolController.text.isEmpty
                      ? 'Not specified'
                      : _schoolController.text,
                ),
                _buildSummaryRow('Parental Myopia', _parentalMyopia),
                if (_birthOrder != null ||
                    _numSiblingsController.text.isNotEmpty)
                  _buildSummaryRow(
                    'Family',
                    'Siblings: ${_numSiblingsController.text.isEmpty ? '-' : _numSiblingsController.text} | Order: ${_birthOrder ?? '-'}',
                  ),
                const Divider(height: 20),
                _buildSummaryRow(
                  'Right Eye (OD)',
                  'UCVA: ${_form.vaRightController.text} | Sph: ${_form.sphereRightController.text} D',
                ),
                _buildSummaryRow(
                  'Left Eye (OS)',
                  'UCVA: ${_form.vaLeftController.text} | Sph: ${_form.sphereLeftController.text} D',
                ),
                if (_form.bcvaRightController.text.isNotEmpty ||
                    _form.bcvaLeftController.text.isNotEmpty)
                  _buildSummaryRow(
                    'BCVA',
                    'OD: ${_form.bcvaRightController.text} | OS: ${_form.bcvaLeftController.text}',
                  ),
                if (_form.axialRightController.text.isNotEmpty ||
                    _form.axialLeftController.text.isNotEmpty)
                  _buildSummaryRow(
                    'Axial Length',
                    'OD: ${_form.axialRightController.text} mm | OS: ${_form.axialLeftController.text} mm',
                  ),
                const Divider(height: 20),
                _buildSummaryRow(
                  'Lifestyle',
                  '${_form.outdoorDuration ?? '-'} outdoors | ${_form.screenTime ?? '-'} screen',
                ),
                _buildSummaryRow(
                  'Lighting / School',
                  '${_form.lighting ?? '-'} lighting | ${_form.schoolType ?? '-'}',
                ),
                _buildSummaryRow(
                  'Prior Diagnosis',
                  _form.diagnosedEarlier
                      ? 'Yes (${_form.compliance ?? '-'})'
                      : 'No',
                ),
                if (_faceImageBytes != null)
                  _buildSummaryRow(
                    'Biometric Photo',
                    'Captured & Ready to Enroll',
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow(String label, String value) {
    return LabeledValueRow(label: label, value: value);
  }
}
