import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/responsive_layout.dart';
import 'package:mobile/features/clinical_entry/data/clinical_entry_repository.dart';
import 'package:mobile/features/clinical_entry/presentation/clinical_form_state.dart';
import 'package:mobile/features/clinical_entry/presentation/widgets/clinical_form_sections.dart';
import 'package:mobile/features/clinical_entry/presentation/widgets/dynamic_questions_section.dart';

class FollowupEntryWizard extends StatefulWidget {
  final String studentId;
  final String studentName;
  final String parentalMyopia;
  final VoidCallback onFinished;

  const FollowupEntryWizard({
    super.key,
    required this.studentId,
    required this.studentName,
    this.parentalMyopia = 'None',
    required this.onFinished,
  });

  @override
  State<FollowupEntryWizard> createState() => _FollowupEntryWizardState();
}

class _FollowupEntryWizardState extends State<FollowupEntryWizard> {
  final _repo = ClinicalEntryRepository();
  final _dynamicController = DynamicQuestionsController();
  final _form = ClinicalFormData();

  int _currentStep = 0;
  bool _isSubmitting = false;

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
    super.dispose();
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
    setState(() => _isSubmitting = true);

    final dynamicResponses = _dynamicController.buildPayload();
    final payload = {
      'student_id': widget.studentId,
      'visit_date': _form.formattedVisitDate,
      'ocular': _form.buildOcularPayload(),
      'lifestyle': _form.buildLifestylePayload(),
      'environment': _form.buildEnvironmentPayload(),
      'history': _form.buildHistoryPayload(),
      'awareness': _form.buildAwarenessPayload(),
      if (dynamicResponses.isNotEmpty) 'dynamic_responses': dynamicResponses,
    };

    try {
      final res = await _repo.submitFollowupVisit(payload);

      if (mounted) {
        setState(() => _isSubmitting = false);
        final isOffline = res['status'] == 'offline_queued';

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
              isOffline ? 'Saved to Offline Queue' : 'Follow-up Visit Recorded',
            ),
            content: Text(
              isOffline
                  ? 'Connection to clinical server failed. Follow-up visit for ${widget.studentName} (${widget.studentId}) was saved locally and will sync automatically when online.'
                  : 'Longitudinal visit for ${widget.studentName} (${widget.studentId}) has been successfully saved to the cloud database.',
              textAlign: TextAlign.center,
            ),
            actions: [
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.onFinished();
                },
                child: const Text('Return to Profile'),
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
    if (_currentStep < 3) {
      setState(() => _currentStep++);
    } else {
      _handleSubmit();
    }
  }

  void _handleStepCancel() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = AppTheme.isTablet(context);
    final accent = AppTheme.accentColor(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Record Follow-up Visit'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isTablet ? 800 : double.infinity,
            ),
            child: Column(
              children: [
                // Patient Banner
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  color: accent.withValues(alpha: 0.08),
                  child: Row(
                    children: [
                      Icon(Icons.person, color: accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${widget.studentName} • ${widget.studentId}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Follow-up Mode',
                              style: TextStyle(
                                fontSize: 12,
                                color: accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Stepper
                Expanded(
                  child: Stepper(
                    type: StepperType.vertical,
                    currentStep: _currentStep,
                    onStepContinue: _handleStepContinue,
                    onStepCancel: _handleStepCancel,
                    controlsBuilder: (context, details) =>
                        const SizedBox.shrink(),
                    steps: [
                      Step(
                        title: const Text('Ocular Exam'),
                        isActive: _currentStep >= 0,
                        state: _currentStep > 0
                            ? StepState.complete
                            : StepState.indexed,
                        content: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            VisitDateSelectorCard(
                              form: _form,
                              onChanged: () => setState(() {}),
                            ),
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
                        isActive: _currentStep >= 1,
                        state: _currentStep > 1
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
                        title: const Text('Compliance'),
                        isActive: _currentStep >= 2,
                        state: _currentStep > 2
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
                            const SizedBox(height: 16),
                            AwarenessSection(
                              form: _form,
                              onChanged: () => setState(() {}),
                            ),
                            DynamicQuestionsSection(
                              controller: _dynamicController,
                              sections: const ['C', 'D', 'E'],
                              onChanged: () => setState(() {}),
                            ),
                          ],
                        ),
                      ),
                      Step(
                        title: const Text('Review & Save'),
                        isActive: _currentStep >= 3,
                        content: _buildStepReview(),
                      ),
                    ],
                  ),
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
              primaryLabel: _currentStep == 3 ? 'Save Follow-up' : 'Continue',
              isSubmitting: _isSubmitting,
              onContinue: _handleStepContinue,
              onBack: _handleStepCancel,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepReview() {
    final riskLevel = _form.calculateRiskLevel(
      parentalMyopia: widget.parentalMyopia,
    );
    final riskColor = _getRiskColor(riskLevel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                'Follow-up Risk Level: $riskLevel',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: riskColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Ready to record longitudinal clinical progression into the central study registry.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.mutedTextColor(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Card(
          elevation: 1,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildRow('Visit Date', _form.formattedVisitDate),
                _buildRow(
                  'Right Eye (OD)',
                  'UCVA: ${_form.vaRightController.text} | Sph: ${_form.sphereRightController.text} D',
                ),
                _buildRow(
                  'Left Eye (OS)',
                  'UCVA: ${_form.vaLeftController.text} | Sph: ${_form.sphereLeftController.text} D',
                ),
                if (_form.bcvaRightController.text.isNotEmpty ||
                    _form.bcvaLeftController.text.isNotEmpty)
                  _buildRow(
                    'BCVA',
                    'OD: ${_form.bcvaRightController.text} | OS: ${_form.bcvaLeftController.text}',
                  ),
                if (_form.axialRightController.text.isNotEmpty ||
                    _form.axialLeftController.text.isNotEmpty)
                  _buildRow(
                    'Axial Length',
                    'OD: ${_form.axialRightController.text} mm | OS: ${_form.axialLeftController.text} mm',
                  ),
                const Divider(height: 18),
                _buildRow(
                  'Lifestyle',
                  '${_form.outdoorDuration ?? '-'} outdoors | ${_form.screenTime ?? '-'} screen',
                ),
                _buildRow(
                  'Spectacle Wear',
                  _form.diagnosedEarlier
                      ? (_form.compliance ?? '-')
                      : 'Not diagnosed earlier',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRow(String label, String value) {
    return LabeledValueRow(label: label, value: value);
  }
}
