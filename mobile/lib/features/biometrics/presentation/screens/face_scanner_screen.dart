import 'dart:io';

import 'package:camera/camera.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/biometrics/data/biometric_repository.dart';
import 'package:mobile/features/students/presentation/screens/student_detail_screen.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/followup_entry_wizard.dart';

class FaceScannerScreen extends StatefulWidget {
  final String? studentId;
  final String? studentName;

  const FaceScannerScreen({super.key, this.studentId, this.studentName});

  @override
  State<FaceScannerScreen> createState() => _FaceScannerScreenState();
}

class _FaceScannerScreenState extends State<FaceScannerScreen>
    with WidgetsBindingObserver {
  final _repo = BiometricRepository();
  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  int _selectedCameraIndex = 0;
  bool _isInitializing = true;
  bool _isScanning = false;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (!_isScanning) {
        final oldController = _controller;
        _controller = null;
        oldController?.dispose();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (mounted && _controller == null && !_isInitializing) {
        setState(() => _isInitializing = true);
        _initCamera();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (!mounted) return;
      if (_cameras.isNotEmpty) {
        // Default to front or back camera
        final controller = CameraController(
          _cameras[_selectedCameraIndex],
          ResolutionPreset.medium,
          enableAudio: false,
        );
        _controller = controller;
        await controller.initialize();
        if (!mounted) {
          await controller.dispose();
          if (identical(_controller, controller)) _controller = null;
          return;
        }
      } else {
        _cameraError = 'No camera found on this device.';
      }
    } catch (e) {
      _cameraError = 'Unable to access camera: $e';
    } finally {
      if (mounted) setState(() => _isInitializing = false);
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _isInitializing || _isScanning) return;
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    final previousController = _controller;
    _controller = null;
    if (mounted) setState(() => _isInitializing = true);
    await previousController?.dispose();
    if (!mounted) return;

    final nextController = CameraController(
      _cameras[_selectedCameraIndex],
      ResolutionPreset.medium,
      enableAudio: false,
    );
    _controller = nextController;
    try {
      await nextController.initialize();
      if (!mounted) {
        await nextController.dispose();
        if (identical(_controller, nextController)) _controller = null;
        return;
      }
      _cameraError = null;
    } catch (e) {
      _cameraError = 'Unable to switch camera: $e';
    } finally {
      if (mounted) setState(() => _isInitializing = false);
    }
  }

  bool get _isRegistrationMode =>
      widget.studentId != null && widget.studentId!.trim().isNotEmpty;

  Future<void> _captureAndProcess() async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _isScanning) {
      return;
    }

    setState(() => _isScanning = true);

    try {
      final imageFile = await _controller!.takePicture();
      final tempFile = File(imageFile.path);
      final String base64String;
      try {
        base64String = await _repo.fileToBase64(tempFile);
      } finally {
        try {
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        } catch (_) {}
      }

      if (_isRegistrationMode) {
        final regResult = await _repo.registerFace(
          studentId: widget.studentId!,
          base64Image: base64String,
        );
        if (!mounted) return;
        setState(() => _isScanning = false);
        if (regResult.success) {
          await _showRegistrationSuccessDialog(regResult.message);
        } else {
          _showRetryDialog(
            title: 'Registration Failed',
            message: regResult.message,
          );
        }
        return;
      }

      final result = await _repo.identifyFace(base64String);

      if (mounted) {
        setState(() => _isScanning = false);

        if (result.isMatch && result.studentId != null) {
          _showMatchDialog(result);
        } else {
          _showRetryDialog(title: 'No Match Found', message: result.message);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isScanning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Scan error: $e'),
            backgroundColor: AppTheme.errorColor,
          ),
        );
      }
    }
  }

  void _showMatchDialog(BiometricMatchResult res) {
    final accent = AppTheme.accentColor(context);
    final muted = AppTheme.mutedTextColor(context);
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: accent.withValues(alpha: 0.15),
                    child: Icon(Icons.check_circle, color: accent, size: 36),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Student Identified!',
                          style: TextStyle(
                            fontSize: 13,
                            color: muted,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          res.name ?? 'Student',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          res.studentId!,
                          style: TextStyle(
                            fontSize: 14,
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                ),
                onPressed: () {
                  final navigator = Navigator.of(context);
                  final router = GoRouter.maybeOf(context);
                  Navigator.pop(ctx);
                  if (navigator.canPop()) {
                    navigator.pushReplacement(
                      MaterialPageRoute(
                        builder: (_) =>
                            StudentDetailScreen(studentId: res.studentId!),
                      ),
                    );
                  } else if (router != null) {
                    router.push(AppRoutes.studentDetailPath(res.studentId!));
                  } else {
                    navigator.push(
                      MaterialPageRoute(
                        builder: (_) =>
                            StudentDetailScreen(studentId: res.studentId!),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.person_outline),
                label: const Text('View Clinical History & Timeline'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                ),
                onPressed: () {
                  final navigator = Navigator.of(context);
                  final router = GoRouter.maybeOf(context);
                  Navigator.pop(ctx);
                  final route = MaterialPageRoute(
                    builder: (_) => FollowupEntryWizard(
                      studentId: res.studentId!,
                      studentName: res.name ?? 'Student',
                      onFinished: () {
                        if (navigator.canPop()) {
                          navigator.pop();
                        } else {
                          router?.go(AppRoutes.dashboard);
                        }
                      },
                    ),
                  );
                  if (navigator.canPop()) {
                    navigator.pushReplacement(route);
                  } else {
                    navigator.push(route);
                  }
                },
                icon: const Icon(Icons.repeat),
                label: const Text('Record Follow-up Visit'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showRegistrationSuccessDialog(String message) async {
    final trimmedName = widget.studentName?.trim() ?? '';
    final studentLabel = trimmedName.isNotEmpty
        ? '$trimmedName (${widget.studentId})'
        : widget.studentId!;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(
          Icons.verified_user,
          color: AppTheme.successColor,
          size: 48,
        ),
        title: const Text('Face Registered'),
        content: Text(
          '$message\n\nBiometric profile linked to $studentLabel.',
          textAlign: TextAlign.center,
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      Navigator.pop(context, true);
    }
  }

  void _showRetryDialog({required String title, required String message}) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(
          Icons.face_retouching_off,
          color: AppTheme.warningColor,
          size: 48,
        ),
        title: Text(title),
        content: Text(
          '$message\n\nPlease ensure good lighting and align the child\'s face squarely within the oval viewfinder.',
          textAlign: TextAlign.center,
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Try Again'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRegister = _isRegistrationMode;
    final trimmedName = widget.studentName?.trim() ?? '';
    final bannerLabel = isRegister
        ? 'Align ${trimmedName.isNotEmpty ? trimmedName : widget.studentId!}\'s face to register biometrics'
        : 'Align student\'s face within the oval guide';

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          isRegister
              ? 'Register Student Face'
              : 'Biometric AI Re-Identification',
        ),
        actions: [
          if (_cameras.length > 1)
            IconButton(
              tooltip: 'Switch camera',
              icon: const Icon(Icons.flip_camera_ios),
              onPressed: _switchCamera,
            ),
        ],
      ),
      body: _isInitializing
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            )
          : _cameraError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text(
                  _cameraError!,
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Stack(
              fit: StackFit.expand,
              children: [
                // Camera Feed
                CameraPreview(_controller!),

                // Oval Medical Viewfinder Mask
                CustomPaint(painter: _ViewfinderOverlayPainter()),

                // Top Instruction Banner & Bottom Shutter Controls
                Positioned.fill(
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 20,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              bannerLabel,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_isScanning)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTheme.primaryColor,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    isRegister
                                        ? 'Registering face biometric...'
                                        : 'Comparing biometrics...',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            FloatingActionButton.large(
                              tooltip: isRegister
                                  ? 'Capture and register face'
                                  : 'Capture and identify face',
                              backgroundColor: AppTheme.primaryColor,
                              onPressed: _captureAndProcess,
                              child: const Icon(
                                Icons.camera,
                                color: Colors.white,
                                size: 40,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _ViewfinderOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.55);

    final ovalRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.42),
      width: size.width * 0.72,
      height: size.height * 0.44,
    );

    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(ovalRect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(path, backgroundPaint);

    final borderPaint = Paint()
      ..color = AppTheme.primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    canvas.drawOval(ovalRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
