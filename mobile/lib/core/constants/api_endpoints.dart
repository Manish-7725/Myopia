import 'dart:async';
import 'dart:io';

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

  /// True when a build-time `--dart-define=API_BASE_URL=...` override is active.
  static bool get hasEnvOverride => _envBaseUrl.trim().isNotEmpty;

  // Smart default host:
  // - Android Emulator uses 10.0.2.2 to reach the host PC's localhost
  // - Physical phone (with adb reverse) or desktop/iOS uses 127.0.0.1
  static String get defaultBaseUrl {
    if (hasEnvOverride) {
      return normalizeBaseUrl(_envBaseUrl);
    }
    if (Platform.isAndroid) {
      return emulatorAndroidBaseUrl;
    }
    return loopbackBaseUrl;
  }

  // Can be changed dynamically at runtime (e.g. for USB adb reverse or clinic Wi-Fi).
  static String baseUrl = defaultBaseUrl;

  /// Updates [baseUrl] after normalizing whitespace and trailing slashes.
  static void setBaseUrl(String url) {
    final normalized = normalizeBaseUrl(url);
    if (normalized.isNotEmpty) {
      baseUrl = normalized;
    }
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
