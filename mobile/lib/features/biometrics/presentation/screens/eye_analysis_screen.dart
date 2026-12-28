import 'dart:convert';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/biometrics/data/biometric_repository.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/routing/app_router.dart';

/// Standalone ephemeral eye-image capture and pre-screening analysis tool.
///
/// Supports both camera capture and gallery upload without writing anything
/// to the clinical database unless the clinician explicitly starts a screening.
class EyeAnalysisScreen extends StatefulWidget {
  final BiometricRepository? repository;
  final Future<Uint8List?> Function(ImageSource source)?
  imageBytesPickerOverride;
  final VoidCallback? onStartScreening;

  const EyeAnalysisScreen({
    super.key,
    this.repository,
    this.imageBytesPickerOverride,
    this.onStartScreening,
  });

  @override
  State<EyeAnalysisScreen> createState() => _EyeAnalysisScreenState();
}

class _EyeAnalysisScreenState extends State<EyeAnalysisScreen> {
  late final BiometricRepository _repo =
      widget.repository ?? BiometricRepository();
  final ImagePicker _imagePicker = ImagePicker();

  Uint8List? _selectedImageBytes;
  EyeAnalysisResult? _result;
  bool _isPicking = false;
  bool _isAnalyzing = false;

  bool get _isBusy => _isPicking || _isAnalyzing;

  Future<void> _pickImage(ImageSource source) async {
    if (_isBusy) return;
    setState(() => _isPicking = true);

    try {
      Uint8List? bytes;
      if (widget.imageBytesPickerOverride != null) {
        bytes = await widget.imageBytesPickerOverride!(source);
      } else {
        final XFile? picked = await _imagePicker.pickImage(
          source: source,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 85,
        );
        if (picked != null) {
          bytes = await picked.readAsBytes();
        }
      }

      if (!mounted) return;
      if (bytes != null && bytes.lengthInBytes > 5 * 1024 * 1024) {
        _showSnackBar(
          'Selected image exceeds the 5 MB limit. Please choose a smaller photo.',
          AppTheme.warningColor,
        );
        return;
      }
      if (bytes != null && bytes.isNotEmpty) {
        setState(() {
          _selectedImageBytes = bytes;
          _result = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(
        'Could not load image: ${e.toString().replaceFirst('Exception: ', '')}',
        AppTheme.errorColor,
      );
    } finally {
      if (mounted) {
        setState(() => _isPicking = false);
      }
    }
  }

  void _clearSelection() {
    if (_isBusy) return;
    setState(() {
      _selectedImageBytes = null;
      _result = null;
    });
  }

  Future<void> _analyzeSelectedImage() async {
    final bytes = _selectedImageBytes;
    if (bytes == null || _isBusy) return;

    setState(() => _isAnalyzing = true);
    try {
      final result = await _repo.analyzeEyeImage(base64Encode(bytes));
      if (!mounted) return;

      if (!result.success) {
        setState(() => _result = result);
        _showSnackBar(result.message, AppTheme.errorColor);
        return;
      }

      setState(() => _result = result);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(
        e.toString().replaceFirst('Exception: ', ''),
        AppTheme.errorColor,
      );
    } finally {
      if (mounted) {
        setState(() => _isAnalyzing = false);
      }
    }
  }

  void _handleStartBlankScreening() {
    if (widget.onStartScreening != null) {
      widget.onStartScreening!();
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(true); }
      else{
        GoRouter.maybeOf(context)?.go(
          AppRoutes.dashboard);
        
      }
    }

  void _showSnackBar(String message, Color backgroundColor) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = AppTheme.isTablet(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Eye Image Analysis')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isTablet ? 720 : 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildIntroBanner(context),
                  const SizedBox(height: 16),
                  _buildSourceButtonsCard(context),
                  if (_selectedImageBytes != null) ...[
                    const SizedBox(height: 16),
                    _buildPreviewAndSubmitCard(context),
                  ],
                  if (_result != null) ...[
                    const SizedBox(height: 16),
                    _buildResultSection(context, _result!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIntroBanner(BuildContext context) {
    final accent = AppTheme.accentColor(context);
    final muted = AppTheme.mutedTextColor(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.remove_red_eye_outlined,
                color: accent,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Quick Ocular Pre-Screening',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Take a front-facing photo or pick one from the gallery to inspect eye-region crops, lighting, and alignment. Nothing is saved unless you start a screening.',
                    style: TextStyle(fontSize: 13, color: muted, height: 1.35),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceButtonsCard(BuildContext context) {
    final accent = AppTheme.accentColor(context);
    final textScale = AppTheme.textScaleFactor(context);

    final cameraButton = ElevatedButton.icon(
      onPressed: _isBusy ? null : () => _pickImage(ImageSource.camera),
      icon: const Icon(Icons.photo_camera_outlined),
      label: const Text('Take Photo'),
    );

    final galleryButton = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(side: BorderSide(color: accent)),
      onPressed: _isBusy ? null : () => _pickImage(ImageSource.gallery),
      icon: Icon(Icons.photo_library_outlined, color: accent),
      label: Text('Gallery Photo', style: TextStyle(color: accent)),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackVertically =
                constraints.maxWidth < 340 || textScale >= 1.25;
            if (stackVertically) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  cameraButton,
                  const SizedBox(height: 12),
                  galleryButton,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: cameraButton),
                const SizedBox(width: 12),
                Expanded(child: galleryButton),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPreviewAndSubmitCard(BuildContext context) {
    final muted = AppTheme.mutedTextColor(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Selected Image',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _isBusy ? null : _clearSelection,
                  icon: Icon(Icons.close, size: 18, color: muted),
                  label: Text('Clear', style: TextStyle(color: muted)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                constraints: const BoxConstraints(maxHeight: 240),
                color: Colors.black12,
                child: Image.memory(_selectedImageBytes!, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _isBusy ? null : _analyzeSelectedImage,
              icon: _isAnalyzing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.analytics_outlined),
              label: Text(
                _isAnalyzing ? 'Analyzing Eye Image...' : 'Analyze Eye Image',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultSection(BuildContext context, EyeAnalysisResult result) {
    final muted = AppTheme.mutedTextColor(context);
    final isOptimal =
        result.success && result.faceCount == 1 && result.warnings.isEmpty;
    final Color statusColor;
    final IconData statusIcon;
    if (!result.success || result.faceCount == 0) {
      statusColor = AppTheme.errorColor;
      statusIcon = Icons.warning_amber_rounded;
    } else if (isOptimal) {
      statusColor = AppTheme.successColor;
      statusIcon = Icons.check_circle_outline;
    } else {
      statusColor = AppTheme.warningColor;
      statusIcon = Icons.info_outline;
    }

    final confidencePct = (result.confidence * 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Verdict Header Banner
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: statusColor.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(statusIcon, color: statusColor, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          result.prediction,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _InfoPill(
                              label: 'Confidence: $confidencePct%',
                              color: statusColor,
                            ),
                            _InfoPill(
                              label: 'Faces: ${result.faceCount}',
                              color: AppTheme.infoColor,
                            ),
                            _InfoPill(
                              label: result.customModelLoaded
                                  ? 'Custom Eye Model'
                                  : 'YuNet Pre-Screening',
                              color: AppTheme.primaryColor,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (result.message.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                result.message,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],

            // 2. Right & Left Eye Crop Thumbnails
            if (result.rightEyeCropBytes != null ||
                result.leftEyeCropBytes != null) ...[
              const SizedBox(height: 16),
              Text(
                'Extracted Eye Regions',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (result.rightEyeCropBytes != null)
                    Expanded(
                      child: _EyeCropTile(
                        title: 'Right Eye (OD)',
                        bytes: result.rightEyeCropBytes!,
                      ),
                    ),
                  if (result.rightEyeCropBytes != null &&
                      result.leftEyeCropBytes != null)
                    const SizedBox(width: 12),
                  if (result.leftEyeCropBytes != null)
                    Expanded(
                      child: _EyeCropTile(
                        title: 'Left Eye (OS)',
                        bytes: result.leftEyeCropBytes!,
                      ),
                    ),
                ],
              ),
            ],

            // 3. Ocular Quality & Alignment Metrics
            if (result.metrics != null) ...[
              const SizedBox(height: 16),
              Text(
                'Ocular Quality & Alignment',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              _buildMetricsWrap(context, result.metrics!),
            ],

            // 4. Disclaimer
            if (result.disclaimer.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.medical_information_outlined,
                      size: 18,
                      color: muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        result.disclaimer,
                        style: TextStyle(
                          fontSize: 12,
                          color: muted,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // 5. Optional Screening Handoff (nothing saved automatically)
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _handleStartBlankScreening,
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Start New Screening'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _clearSelection,
              icon: const Icon(Icons.refresh),
              label: const Text('Analyze Another Photo'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricsWrap(BuildContext context, EyeAnalysisMetrics metrics) {
    final maxGlarePct =
        (metrics.rightEyeGlareRatio > metrics.leftEyeGlareRatio
            ? metrics.rightEyeGlareRatio
            : metrics.leftEyeGlareRatio) *
        100;
    final avgSharpness =
        (metrics.rightEyeSharpness + metrics.leftEyeSharpness) / 2;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _MetricCard(label: 'Sharpness', value: avgSharpness.toStringAsFixed(1)),
        _MetricCard(
          label: 'Glare',
          value: '${maxGlarePct.toStringAsFixed(1)}%',
        ),
        _MetricCard(
          label: 'Head Tilt',
          value: '${metrics.headTiltDegrees.toStringAsFixed(1)}°',
        ),
        _MetricCard(
          label: 'Symmetry',
          value: '${metrics.eyeNoseSymmetryRatio.toStringAsFixed(2)}x',
        ),
        _MetricCard(
          label: 'Eye Span',
          value: '${metrics.interPupillaryDistancePx.toStringAsFixed(0)} px',
        ),
      ],
    );
  }
}

class _InfoPill extends StatelessWidget {
  final String label;
  final Color color;

  const _InfoPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _EyeCropTile extends StatelessWidget {
  final String title;
  final Uint8List bytes;

  const _EyeCropTile({required this.title, required this.bytes});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              bytes,
              height: 88,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;

  const _MetricCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.mutedTextColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: muted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
