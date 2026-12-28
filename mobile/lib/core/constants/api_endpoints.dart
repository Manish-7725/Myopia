import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

typedef HostReachabilityProbe = Future<bool> Function(
  String host,
  int port,
  Duration timeout,
);

class ApiEndpoints {
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String emulatorAndroidBaseUrl = 'http://10.0.2.2:8000';
  static const String loopbackBaseUrl = 'http://127.0.0.1:8000';

  /// Strips whitespace and trailing slashes from a user-supplied base URL.
  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// True when [raw] parses as a valid HTTPS origin URL.
  static bool isHttpsUrl(String raw) {
    final normalized = normalizeBaseUrl(raw);
    if (normalized.isEmpty) return false;
    final uri = Uri.tryParse(normalized);
    return uri != null &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.isNotEmpty;
  }

  /// True when a build-time `--dart-define=API_BASE_URL=...` override is active.
  static bool get hasEnvOverride => _envBaseUrl.trim().isNotEmpty;

  /// Resolves and validates the initial base URL for the current build mode.
  /// Release builds strictly require `--dart-define=API_BASE_URL=https://...`.
  static String resolveInitialBaseUrl({
    required bool isReleaseMode,
    required String envBaseUrl,
    bool? isAndroidOverride,
  }) {
    final normalizedEnv = normalizeBaseUrl(envBaseUrl);
    if (isReleaseMode) {
      if (!isHttpsUrl(normalizedEnv)) {
        throw StateError(
          'Release builds require --dart-define=API_BASE_URL=https://<host> '
          'with a valid HTTPS URL.',
        );
      }
      return normalizedEnv;
    }

    if (normalizedEnv.isNotEmpty) {
      return normalizedEnv;
    }
    final isAndroid = isAndroidOverride ?? Platform.isAndroid;
    return isAndroid ? emulatorAndroidBaseUrl : loopbackBaseUrl;
  }

  // Smart default host:
  // - Release builds require --dart-define=API_BASE_URL=https://...
  // - Android Emulator uses 10.0.2.2 to reach the host PC's localhost
  // - Physical phone (with adb reverse) or desktop/iOS uses 127.0.0.1
  static String get defaultBaseUrl {
    return resolveInitialBaseUrl(
      isReleaseMode: kReleaseMode,
      envBaseUrl: _envBaseUrl,
    );
  }

  // Can be changed dynamically at runtime in debug/profile builds (e.g. USB adb reverse or clinic Wi-Fi).
  static String baseUrl = kReleaseMode && !isHttpsUrl(_envBaseUrl)
      ? ''
      : defaultBaseUrl;

  /// Ensures [baseUrl] is valid for the current build mode (fails fast in release
  /// builds when `--dart-define=API_BASE_URL=https://...` was omitted or insecure).
  static String ensureConfiguredForBuild({
    bool isReleaseMode = kReleaseMode,
    String? envBaseUrlOverride,
    bool? isAndroidOverride,
  }) {
    final resolved = resolveInitialBaseUrl(
      isReleaseMode: isReleaseMode,
      envBaseUrl: envBaseUrlOverride ?? _envBaseUrl,
      isAndroidOverride: isAndroidOverride,
    );
    baseUrl = resolved;
    return resolved;
  }

  /// Updates [baseUrl] after normalizing whitespace and trailing slashes.
  /// Release builds reject non-HTTPS URLs.
  static void setBaseUrl(String url, {bool isReleaseMode = kReleaseMode}) {
    final normalized = normalizeBaseUrl(url);
    if (normalized.isEmpty) return;
    if (isReleaseMode && !isHttpsUrl(normalized)) {
      throw ArgumentError.value(
        url,
        'url',
        'Release builds only allow HTTPS API base URLs.',
      );
    }
    baseUrl = normalized;
  }

  static Future<bool> _defaultTcpProbe(
    String host,
    int port,
    Duration timeout,
  ) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  /// Races Android emulator host (`10.0.2.2`) against USB `adb reverse` (`127.0.0.1`)
  /// so switching between emulator and physical phone works without code edits.
  static Future<String> resolveReachableAndroidBaseUrl({
    bool? isAndroidOverride,
    Duration timeout = const Duration(milliseconds: 600),
    HostReachabilityProbe? probe,
  }) async {
    if (kReleaseMode) {
      return ensureConfiguredForBuild(
        isReleaseMode: true,
        isAndroidOverride: isAndroidOverride,
      );
    }
    if (hasEnvOverride) {
      return baseUrl;
    }
    final isAndroid = isAndroidOverride ?? Platform.isAndroid;
    if (!isAndroid) {
      return baseUrl;
    }

    final checkHost = probe ?? _defaultTcpProbe;
    final completer = Completer<String?>();
    const candidates = [
      (host: '10.0.2.2', url: emulatorAndroidBaseUrl),
      (host: '127.0.0.1', url: loopbackBaseUrl),
    ];

    var remaining = candidates.length;
    for (final candidate in candidates) {
      checkHost(candidate.host, 8000, timeout).then((ok) {
        if (ok && !completer.isCompleted) {
          completer.complete(candidate.url);
        } else {
          remaining--;
          if (remaining == 0 && !completer.isCompleted) {
            completer.complete(null);
          }
        }
      }).catchError((_) {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }

    final reachable = await completer.future;
    if (reachable != null) {
      baseUrl = reachable;
    }
    return baseUrl;
  }

  // 2. Authentication Endpoints (Django Accounts app)
  static String get login => '$baseUrl/api/login/';
  static String get refreshToken => '$baseUrl/api/token/refresh/';
  static String get logout => '$baseUrl/api/logout/';
  static String get userProfile => '$baseUrl/api/user/profile/';
  static String get adminProfile => '$baseUrl/api/admin/profile/';
  static String get signup => '$baseUrl/api/signup/';
  static String get verifyOtp => '$baseUrl/api/signup/verify-otp/';
  static String get resendOtp => '$baseUrl/api/signup/resend-otp/';
  static String get requestPasswordResetOtp => '$baseUrl/api/password-reset/request-otp/';
  static String get verifyPasswordResetOtp => '$baseUrl/api/password-reset/verify-otp/'; // <--- ADD THIS
  static String get resetPassword => '$baseUrl/api/password-reset/verify/';

  // 3. Clinical & Student Endpoints (Django Clinic app)
  static String get userOverview => '$baseUrl/api/user/overview/';
  static String get userStudents => '$baseUrl/api/user/students/';
  static String studentDetails(String studentId) =>
      '$baseUrl/api/user/student/$studentId/details/';
  static String get formQuestions => '$baseUrl/api/forms/questions/';
  static String get submitStudent => '$baseUrl/api/forms/submit-student/';
  static String get submitFollowup => '$baseUrl/api/forms/submit-followup/';

  // 4. Biometrics Endpoints (Django Face Recognition app)
  static String get faceIdentify => '$baseUrl/api/face/identify/';
  static String get faceRegister => '$baseUrl/api/face/register/';
  static String get faceAnalyzeEye => '$baseUrl/api/face/analyze-eye/';
}
