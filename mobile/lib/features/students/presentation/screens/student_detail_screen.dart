import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/responsive_layout.dart';
import 'package:mobile/features/biometrics/presentation/screens/face_scanner_screen.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/followup_entry_wizard.dart';
import 'package:mobile/features/students/data/student.dart';

class StudentDetailScreen extends StatefulWidget {
  final String studentId;
  final VoidCallback? onStartFollowup;

  const StudentDetailScreen({
    super.key,
    required this.studentId,
    this.onStartFollowup,
  });

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  final _repo = StudentRepository();
  StudentDetail? _detail;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final data = await _repo.fetchStudentDetail(widget.studentId);
      if (mounted) {
        setState(() {
          _detail = data;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _openFaceRegistration(StudentDetail student) async {
    final registered = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => FaceScannerScreen(
          studentId: student.studentId,
          studentName: student.name,
        ),
      ),
    );
    if (registered == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Face biometric registered for ${student.name}.'),
          backgroundColor: AppTheme.successColor,
        ),
      );
      _loadDetail();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = AppTheme.isTablet(context);
    final muted = AppTheme.mutedTextColor(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_detail != null ? _detail!.name : 'Student Profile'),
        actions: [
          if (_detail != null)
            IconButton(
              tooltip: 'Register / Update Face ID',
              icon: const Icon(Icons.face_retouching_natural),
              onPressed: () => _openFaceRegistration(_detail!),
            ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loadDetail,
          ),
        ],
      ),
      floatingActionButton: _detail == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () {
                if (widget.onStartFollowup != null) {
                  widget.onStartFollowup!();
                  return;
                }
                final student = _detail!;
                final navigator = Navigator.of(context);
                navigator
                    .push(
                      MaterialPageRoute(
                        builder: (_) => FollowupEntryWizard(
                          studentId: student.studentId,
                          studentName: student.name,
                          parentalMyopia: student.parentalMyopia,
                          onFinished: () => navigator.pop(),
                        ),
                      ),
                    )
                    .then((_) {
                      if (mounted) _loadDetail();
                    });
              },
              backgroundColor: AppTheme.primaryColor,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_chart),
              label: const Text('Record Follow-up'),
            ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 48,
                        color: AppTheme.errorColor,
                      ),
                      const SizedBox(height: 12),
                      Text(_errorMessage!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _loadDetail,
                        child: const Text('Try Again'),
                      ),
                    ],
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isTablet ? 900 : double.infinity,
                  ),
                  child: RefreshIndicator(
                    onRefresh: _loadDetail,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(18.0, 18.0, 18.0, 96.0),
                      children: [
                        // 1. Student Master Demographic Card
                        _buildDemographicCard(_detail!),
                        const SizedBox(height: 16),

                        // 2. Longitudinal Refraction Summary Card
                        if (_detail!.timeline.isNotEmpty) ...[
                          _buildProgressionCard(_detail!.timeline),
                          const SizedBox(height: 20),
                        ],

                        // 3. Clinical Timeline Section Header
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            const Text(
                              'Clinical Examination Timeline',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${_detail!.timeline.length} Recorded Visits',
                              style: TextStyle(
                                color: muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // 4. Timeline Items
                        if (_detail!.timeline.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24.0),
                            child: Center(
                              child: Text(
                                'No recorded clinical visits found for this student.',
                              ),
                            ),
                          )
                        else
                          ..._detail!.timeline.reversed.map(
                            (v) => _buildVisitCard(v),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildDemographicCard(StudentDetail s) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: AppTheme.primaryColor.withValues(
                    alpha: 0.15,
                  ),
                  child: Text(
                    s.name.isNotEmpty ? s.name[0].toUpperCase() : 'S',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          s.studentId,
                          style: const TextStyle(
                            color: AppTheme.primaryColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 28),
            _buildInfoRow('Age & Gender', '${s.age} yrs (${s.gender})'),
            _buildInfoRow(
              'School / Center',
              s.schoolName.isEmpty ? 'Not specified' : s.schoolName,
            ),
            if (s.height != null || s.weight != null)
              _buildInfoRow(
                'Physical Growth',
                '${s.height ?? '-'} cm | ${s.weight ?? '-'} kg',
              ),
            _buildInfoRow(
              'Family History',
              '${s.parentalMyopia} parental myopia',
            ),
            if (s.nextFollowUpDate != null)
              _buildInfoRow(
                'Next Follow-up Due',
                s.nextFollowUpDate!,
                isHighlight: true,
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                ),
                onPressed: () => _openFaceRegistration(s),
                icon: const Icon(Icons.face_retouching_natural),
                label: const Text('Register / Update Face ID'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressionCard(List<VisitTimelineItem> timeline) {
    final latestVisit = timeline.last;
    final ocular = latestVisit.ocular ?? {};
    final isDark = Theme.of(context).brightness == Brightness.dark;

    String valOrFallback(dynamic val, String fallback) {
      final str = val?.toString().trim() ?? '';
      return str.isEmpty ? fallback : str;
    }

    final sphOD = valOrFallback(ocular['spherical_power_right_eye'], '0.00');
    final sphOS = valOrFallback(ocular['spherical_power_left_eye'], '0.00');
    final axOD = valOrFallback(ocular['axial_length_right_eye'], '-');
    final axOS = valOrFallback(ocular['axial_length_left_eye'], '-');

    return Card(
      elevation: 1,
      color: isDark ? const Color(0xFF0F2928) : const Color(0xFFF0FDFA),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark ? const Color(0xFF115E59) : const Color(0xFFCCFBF1),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.visibility,
                  color: AppTheme.primaryColor,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Latest Refractive Status',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? const Color(0xFF5EEAD4)
                          : const Color(0xFF0F766E),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _buildMetricTile(
                    'Right Eye (OD)',
                    '$sphOD D',
                    'Axial: $axOD mm',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildMetricTile(
                    'Left Eye (OS)',
                    '$sphOS D',
                    'Axial: $axOS mm',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricTile(String label, String power, String sub) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: isDark
                  ? const Color(0xFF94A3B8)
                  : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            power,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            style: TextStyle(
              fontSize: 11,
              color: isDark
                  ? const Color(0xFF2DD4BF)
                  : const Color(0xFF0D9488),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisitCard(VisitTimelineItem v) {
    final ocular = v.ocular ?? {};
    final lifestyle = v.lifestyle ?? {};
    final env = v.environment ?? {};

    final isBaseline = v.visitType.toUpperCase() == 'BASELINE';

    String displayOrDash(dynamic val) {
      final str = val?.toString().trim() ?? '';
      return str.isEmpty ? '-' : str;
    }

    String displayUnitOrDash(dynamic val, String unit) {
      final str = val?.toString().trim() ?? '';
      return str.isEmpty ? '-' : '$str $unit';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 1,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isBaseline
                ? AppTheme.primaryColor.withValues(alpha: 0.12)
                : const Color(0xFF3B82F6).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            isBaseline ? Icons.flag_outlined : Icons.repeat,
            color: isBaseline ? AppTheme.primaryColor : const Color(0xFF3B82F6),
            size: 20,
          ),
        ),
        title: Text(
          isBaseline ? 'Baseline Intake' : 'Follow-up Visit',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        subtitle: Text(
          'Date: ${v.visitDate}',
          style: TextStyle(fontSize: 12, color: AppTheme.mutedTextColor(context)),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Divider(),
                const Text(
                  'Ocular Refraction & Biometry',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 6),
                _buildSubRow(
                  'Visual Acuity (OD/OS)',
                  '${displayOrDash(ocular['uncorrectedvisual_acuity_right_eye'])} | ${displayOrDash(ocular['uncorrectedvisual_acuity_left_eye'])}',
                ),
                _buildSubRow(
                  'Spherical Power (OD/OS)',
                  '${displayUnitOrDash(ocular['spherical_power_right_eye'], 'D')} | ${displayUnitOrDash(ocular['spherical_power_left_eye'], 'D')}',
                ),
                _buildSubRow(
                  'Axial Length (OD/OS)',
                  '${displayUnitOrDash(ocular['axial_length_right_eye'], 'mm')} | ${displayUnitOrDash(ocular['axial_length_left_eye'], 'mm')}',
                ),
                const SizedBox(height: 10),
                const Text(
                  'Lifestyle & Environment',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 6),
                _buildSubRow(
                  'Screen Time',
                  lifestyle['screen_time'] ?? 'Not recorded',
                ),
                _buildSubRow(
                  'Outdoor Activity',
                  lifestyle['outdoor_duration'] ?? 'Not recorded',
                ),
                _buildSubRow('Lighting', env['lighting'] ?? 'Not recorded'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, {bool isHighlight = false}) {
    return LabeledValueRow(
      label: label,
      value: value,
      fontSize: 13,
      valueColor: isHighlight ? AppTheme.accentColor(context) : null,
    );
  }

  Widget _buildSubRow(String label, String value) {
    return LabeledValueRow(
      label: label,
      value: value,
      fontSize: 12,
      valueWeight: FontWeight.w600,
      padding: const EdgeInsets.symmetric(vertical: 2.0),
    );
  }
}
