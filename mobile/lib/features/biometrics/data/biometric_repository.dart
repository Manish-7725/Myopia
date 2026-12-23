import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';

class BiometricMatchResult {
  final bool isMatch;
  final String? studentId;
  final String? name;
  final String? status;
  final String message;

  BiometricMatchResult({
    required this.isMatch,
    this.studentId,
    this.name,
    this.status,
    required this.message,
  });

  factory BiometricMatchResult.fromJson(Map<String, dynamic> json) {
    final rawStudent = json['student'];
    final student = rawStudent is Map
        ? Map<String, dynamic>.from(rawStudent)
        : null;
    final studentId = student?['student_id']?.toString();
    final hasValidStudent = studentId != null && studentId.isNotEmpty;
    return BiometricMatchResult(
      isMatch: hasValidStudent,
      studentId: hasValidStudent ? studentId : null,
      name: student?['name']?.toString(),
      status: student?['status']?.toString(),
      message: json['message']?.toString() ??
          (hasValidStudent ? 'Match found.' : 'No match found.'),
    );
  }
}

class BiometricRegistrationResult {
  final bool success;
  final String message;

  BiometricRegistrationResult({
    required this.success,
    required this.message,
  });

  factory BiometricRegistrationResult.fromJson(Map<String, dynamic> json) {
    return BiometricRegistrationResult(
      success: true,
      message: (json['message'] ?? 'Face registered successfully.').toString(),
    );
  }
}

class EyeAnalysisMetrics {
  final double interPupillaryDistancePx;
  final double headTiltDegrees;
  final double eyeNoseSymmetryRatio;
  final double detectorConfidence;
  final double rightEyeSharpness;
  final double leftEyeSharpness;
  final double rightEyeGlareRatio;
  final double leftEyeGlareRatio;
  final double rightEyeBrightness;
  final double leftEyeBrightness;
  final double brightnessAsymmetry;

  const EyeAnalysisMetrics({
    required this.interPupillaryDistancePx,
    required this.headTiltDegrees,
    required this.eyeNoseSymmetryRatio,
    required this.detectorConfidence,
    required this.rightEyeSharpness,
    required this.leftEyeSharpness,
    required this.rightEyeGlareRatio,
    required this.leftEyeGlareRatio,
    required this.rightEyeBrightness,
    required this.leftEyeBrightness,
    required this.brightnessAsymmetry,
  });

  static double _parseDouble(dynamic value, [double fallback = 0.0]) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? fallback;
  }

  factory EyeAnalysisMetrics.fromJson(Map<String, dynamic> json) {
    return EyeAnalysisMetrics(
      interPupillaryDistancePx: _parseDouble(json['inter_pupillary_distance_px']),
      headTiltDegrees: _parseDouble(json['head_tilt_degrees']),
      eyeNoseSymmetryRatio: _parseDouble(json['eye_nose_symmetry_ratio'], 1.0),
      detectorConfidence: _parseDouble(json['detector_confidence']),
      rightEyeSharpness: _parseDouble(json['right_eye_sharpness']),
      leftEyeSharpness: _parseDouble(json['left_eye_sharpness']),
      rightEyeGlareRatio: _parseDouble(json['right_eye_glare_ratio']),
      leftEyeGlareRatio: _parseDouble(json['left_eye_glare_ratio']),
      rightEyeBrightness: _parseDouble(json['right_eye_brightness']),
      leftEyeBrightness: _parseDouble(json['left_eye_brightness']),
      brightnessAsymmetry: _parseDouble(json['brightness_asymmetry']),
    );
  }
}

class EyeAnalysisResult {
  final bool success;
  final int faceCount;
  final String prediction;
  final double confidence;
  final String message;
  final String disclaimer;
  final bool customModelLoaded;
  final EyeAnalysisMetrics? metrics;
  final Uint8List? rightEyeCropBytes;
  final Uint8List? leftEyeCropBytes;
  final List<String> warnings;

  const EyeAnalysisResult({
    required this.success,
    required this.faceCount,
    required this.prediction,
    required this.confidence,
    required this.message,
    required this.disclaimer,
    required this.customModelLoaded,
    this.metrics,
    this.rightEyeCropBytes,
    this.leftEyeCropBytes,
    this.warnings = const [],
  });

  static Uint8List? _decodeDataUri(dynamic raw) {
    if (raw == null) return null;
    final str = raw.toString().trim();
    if (str.isEmpty) return null;
    final payload = str.contains(',') ? str.split(',').last.trim() : str;
    try {
      return base64Decode(payload);
    } catch (_) {
      return null;
    }
  }

  factory EyeAnalysisResult.fromJson(Map<String, dynamic> json) {
    final rawMetrics = json['metrics'];
    final metrics = rawMetrics is Map
        ? EyeAnalysisMetrics.fromJson(Map<String, dynamic>.from(rawMetrics))
        : null;
    final rawCrops = json['eye_crops'];
    final crops = rawCrops is Map
        ? Map<String, dynamic>.from(rawCrops)
        : const <String, dynamic>{};
    final rawWarnings = json['warnings'];
    final warnings = rawWarnings is List
        ? rawWarnings.map((w) => w.toString()).toList()
        : const <String>[];

    final rawConf = json['confidence'];
    final confidence = rawConf is num
        ? rawConf.toDouble()
        : (double.tryParse(rawConf?.toString() ?? '') ?? 0.0);

    final rawCount = json['face_count'];
    final faceCount = rawCount is int
        ? rawCount
        : (int.tryParse(rawCount?.toString() ?? '') ?? 0);

    return EyeAnalysisResult(
      success: true,
      faceCount: faceCount,
      prediction: (json['prediction'] ?? 'Analysis Complete').toString(),
      confidence: confidence,
      message: (json['message'] ?? '').toString(),
      disclaimer: (json['disclaimer'] ??
              'This analysis is for screening support and research purposes. Consult a licensed optometrist for diagnosis.')
          .toString(),
      customModelLoaded: json['custom_model_loaded'] == true,
      metrics: metrics,
      rightEyeCropBytes: _decodeDataUri(crops['right_eye']),
      leftEyeCropBytes: _decodeDataUri(crops['left_eye']),
      warnings: warnings,
    );
  }
}

class BiometricRepository {
  final Dio _dio;

  BiometricRepository({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  String _formatDataUri(String trimmedBase64) {
    return trimmedBase64.startsWith('data:image')
        ? trimmedBase64
        : 'data:image/jpeg;base64,$trimmedBase64';
  }

  String _extractDioErrorMessage(
    DioException e, {
    required String mapFallback,
    required String networkFallback,
  }) {
    final errData = e.response?.data;
    if (errData is Map) {
      return (errData['error'] ?? errData['detail'] ?? mapFallback).toString();
    }
    return e.message ?? networkFallback;
  }

  Future<BiometricMatchResult> identifyFace(String base64Image) async {
    final trimmed = base64Image.trim();
    if (trimmed.isEmpty) {
      return BiometricMatchResult(
        isMatch: false,
        message: 'No image data captured.',
      );
    }

    try {
      final response = await _dio.post(
        ApiEndpoints.faceIdentify,
        data: {'image': _formatDataUri(trimmed)},
      );

      if (response.statusCode == 200 && response.data is Map) {
        return BiometricMatchResult.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
      }

      return BiometricMatchResult(isMatch: false, message: 'No match found.');
    } on DioException catch (e) {
      return BiometricMatchResult(
        isMatch: false,
        message: _extractDioErrorMessage(
          e,
          mapFallback: 'No match found.',
          networkFallback: 'Network error during facial identification',
        ),
      );
    }
  }

  Future<BiometricRegistrationResult> registerFace({
    required String studentId,
    required String base64Image,
  }) async {
    final trimmedId = studentId.trim();
    if (trimmedId.isEmpty) {
      return BiometricRegistrationResult(
        success: false,
        message: 'Student ID is required for face registration.',
      );
    }

    final trimmedImage = base64Image.trim();
    if (trimmedImage.isEmpty) {
      return BiometricRegistrationResult(
        success: false,
        message: 'No image data captured.',
      );
    }

    try {
      final response = await _dio.post(
        ApiEndpoints.faceRegister,
        data: {
          'student_id': trimmedId,
          'image': _formatDataUri(trimmedImage),
        },
      );

      if (response.statusCode == 200 && response.data is Map) {
        return BiometricRegistrationResult.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
      }

      return BiometricRegistrationResult(
        success: false,
        message: 'Failed to register face biometric.',
      );
    } on DioException catch (e) {
      return BiometricRegistrationResult(
        success: false,
        message: _extractDioErrorMessage(
          e,
          mapFallback: 'Failed to register face biometric.',
          networkFallback: 'Network error during face registration',
        ),
      );
    }
  }

  Future<EyeAnalysisResult> analyzeEyeImage(String base64Image) async {
    final trimmedImage = base64Image.trim();
    if (trimmedImage.isEmpty) {
      return const EyeAnalysisResult(
        success: false,
        faceCount: 0,
        prediction: 'No Image Selected',
        confidence: 0.0,
        message: 'Please capture or select an image first.',
        disclaimer: '',
        customModelLoaded: false,
      );
    }

    try {
      final response = await _dio.post(
        ApiEndpoints.faceAnalyzeEye,
        data: {'image': _formatDataUri(trimmedImage)},
      );

      if (response.statusCode == 200 && response.data is Map) {
        return EyeAnalysisResult.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
      }

      return const EyeAnalysisResult(
        success: false,
        faceCount: 0,
        prediction: 'Analysis Failed',
        confidence: 0.0,
        message: 'Unexpected response from eye analysis endpoint.',
        disclaimer: '',
        customModelLoaded: false,
      );
    } on DioException catch (e) {
      final isReachabilityError =
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.connectionError;
      return EyeAnalysisResult(
        success: false,
        faceCount: 0,
        prediction: 'Analysis Failed',
        confidence: 0.0,
        message: isReachabilityError
            ? 'Cannot reach Django server. Make sure your server is running!'
            : _extractDioErrorMessage(
                e,
                mapFallback: 'Unable to analyze eye image.',
                networkFallback: 'Network error during eye analysis.',
              ),
        disclaimer: '',
        customModelLoaded: false,
      );
    }
  }

  Future<String> fileToBase64(File file) async {
    final bytes = await file.readAsBytes();
    return base64Encode(bytes);
  }
}