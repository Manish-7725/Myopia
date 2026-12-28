import 'package:dio/dio.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';
import 'package:mobile/core/sync/sync_service.dart';

class UserProfile {
  final int id;
  final String username;
  final String email;
  final String role;

  const UserProfile({
    required this.id,
    required this.username,
    required this.email,
    required this.role,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] is int
          ? json['id'] as int
          : (int.tryParse(json['id']?.toString() ?? '') ?? 0),
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      role: json['role']?.toString() ?? 'user',
    );
  }
}

class ProfileUpdateResult {
  final String message;
  final UserProfile user;
  final bool requiresReauth;

  const ProfileUpdateResult({
    required this.message,
    required this.user,
    this.requiresReauth = false,
  });

  factory ProfileUpdateResult.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    final userMap = rawUser is Map
        ? Map<String, dynamic>.from(rawUser)
        : const <String, dynamic>{};
    return ProfileUpdateResult(
      message: json['message']?.toString() ?? 'Profile updated successfully.',
      user: UserProfile.fromJson(userMap),
      requiresReauth: json['requires_reauth'] == true,
    );
  }
}

class VerificationRequiredException implements Exception {
  final String message;
  final String email;

  const VerificationRequiredException(this.message, this.email);

  @override
  String toString() => 'Exception: $message';
}

class AuthRepository {
  static final Options _skipAuthOptions = Options(
    extra: const {'skipAuth': true},
  );

  final Dio _dio;
  final SecureStorageService _storage;

  AuthRepository({Dio? dio, SecureStorageService? storage})
    : _dio = dio ?? ApiClient().dio,
      _storage = storage ?? SecureStorageService();

  // 2. The Login Request
  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    try {
      // Send POST request to Django /api/login/
      final response = await _dio.post(
        ApiEndpoints.login,
        data: {'username': username.trim(), 'password': password},
        options: _skipAuthOptions,
      );

      // If Django returns 200 OK:
      if (response.statusCode == 200 && response.data is Map) {
        final data = Map<String, dynamic>.from(response.data as Map);

        final accessToken = data['access']?.toString() ?? '';
        final refreshToken = data['refresh']?.toString() ?? '';
        if (accessToken.isEmpty || refreshToken.isEmpty) {
          throw Exception('Server response missing authentication tokens');
        }
        final role = data['role']?.toString() ?? 'user';
        final rawUser = data['user'];
        final userObj = rawUser is Map
            ? Map<String, dynamic>.from(rawUser)
            : const <String, dynamic>{};
        final loggedInUsername =
            userObj['username']?.toString() ?? username.trim();

        // Offline queues are isolated per clinician username in SyncService, so
        // signing in as a different clinician never wipes or cross-syncs prior PHI.
        await _storage.saveQueueOwner(loggedInUsername);

        // Save tokens securely in phone's KeyStore:
        await _storage.saveAuthData(
          accessToken: accessToken,
          refreshToken: refreshToken,
          role: role,
          username: loggedInUsername,
        );
        final sessionExpiresAt = data['session_expires_at'];
        if (sessionExpiresAt is int) {
          await _storage.saveSessionExpiresAt(sessionExpiresAt);
        } else if (sessionExpiresAt != null) {
          final parsed = int.tryParse(sessionExpiresAt.toString());
          if (parsed != null) await _storage.saveSessionExpiresAt(parsed);
        }

        return data;
      } else {
        throw Exception('Login failed with status: ${response.statusCode}');
      }
    } on DioException catch (e) {
      // 3. Catch Network & Django Errors gracefully
      final raw = e.response?.data;
      if (raw is Map && raw['needs_verification'] == true) {
        final msg = (raw['error'] ?? raw['detail'] ?? 'Email not verified.')
            .toString();
        final email = raw['email']?.toString() ?? '';
        throw VerificationRequiredException(msg, email);
      }
      final serverError = _extractServerError(e);
      if (serverError != null) {
        throw Exception(serverError);
      } else if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.connectionError) {
        throw Exception(
          'Cannot reach Django server. Make sure your server is running!',
        );
      } else {
        throw Exception('Network error: ${e.message}');
      }
    }
  }

  // 4. Logout (best-effort server token blacklisting + local wipe)
  Future<void> logout() async {
    try {
      final refreshToken = await _storage.getRefreshToken();
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await _dio.post(
          ApiEndpoints.logout,
          data: {'refresh': refreshToken},
          options: _skipAuthOptions,
        );
      }
    } catch (_) {
      // Offline or expired tokens should still clear local session state.
    }
    await _storage.clearAll();
  }

  // 5. Submit Registration & Request OTP
  Future<Map<String, dynamic>> signup({
    required String username,
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    try {
      final response = await _dio.post(
        ApiEndpoints.signup,
        data: {
          'username': username,
          'email': email,
          'password': password,
          'confirm_password': confirmPassword,
        },
        options: _skipAuthOptions,
      );

      if ((response.statusCode == 201 || response.statusCode == 200) &&
          response.data is Map) {
        return Map<String, dynamic>.from(response.data as Map);
      } else {
        throw Exception('Signup failed');
      }
    } on DioException catch (e) {
      final serverError = _extractServerError(e);
      if (serverError != null) {
        throw Exception(serverError);
      }
      throw Exception('Network error during registration: ${e.message}');
    }
  }

  // 6. Verify 6-digit OTP code to activate account
  Future<Map<String, dynamic>> verifyOtp({
    required String email,
    required String otp,
  }) async {
    try {
      final response = await _dio.post(
        ApiEndpoints.verifyOtp,
        data: {'email': email, 'otp': otp},
        options: _skipAuthOptions,
      );

      if (response.statusCode == 200 && response.data is Map) {
        return Map<String, dynamic>.from(response.data as Map);
      } else {
        throw Exception('Verification failed');
      }
    } on DioException catch (e) {
      throw Exception(
        _extractServerError(e) ??
            'Network error during verification: ${e.message}',
      );
    }
  }

  // 7. Resend OTP code if expired
  Future<void> resendOtp({required String email}) async {
    try {
      await _dio.post(
        ApiEndpoints.resendOtp,
        data: {'email': email},
        options: _skipAuthOptions,
      );
    } on DioException catch (e) {
      throw Exception(_extractServerError(e) ?? 'Network error: ${e.message}');
    }
  }

  // 8. Request Password Reset OTP
  Future<Map<String, dynamic>> requestPasswordResetOtp({
    required String email,
  }) async {
    try {
      final response = await _dio.post(
        ApiEndpoints.requestPasswordResetOtp,
        data: {'email': email.trim()},
        options: _skipAuthOptions,
      );
      return response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{};
    } on DioException catch (e) {
      throw Exception(_extractServerError(e) ?? 'Network error: ${e.message}');
    }
  }

  // 9. Verify OTP & Set New Password
  Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
    required String confirmPassword,
  }) async {
    try {
      final response = await _dio.post(
        ApiEndpoints.resetPassword,
        data: {
          'email': email.trim(),
          'otp': otp.trim(),
          'new_password': newPassword,
          'confirm_password': confirmPassword,
        },
        options: _skipAuthOptions,
      );
      return response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{};
    } on DioException catch (e) {
      throw Exception(_extractServerError(e) ?? 'Network error: ${e.message}');
    }
  }

  // 10. Verify Reset OTP Code before entering new password
  Future<Map<String, dynamic>> verifyPasswordResetOtp({
    required String email,
    required String otp,
  }) async {
    try {
      final response = await _dio.post(
        ApiEndpoints.verifyPasswordResetOtp,
        data: {'email': email.trim(), 'otp': otp.trim()},
        options: _skipAuthOptions,
      );
      return response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{};
    } on DioException catch (e) {
      throw Exception(_extractServerError(e) ?? 'Network error: ${e.message}');
    }
  }

  Future<String> _profileEndpoint() async {
    final role = (await _storage.getUserRole())?.toLowerCase();
    return role == 'admin'
        ? ApiEndpoints.adminProfile
        : ApiEndpoints.userProfile;
  }

  // 11. Fetch authenticated clinician profile (GET /api/user/profile/ or /api/admin/profile/)
  Future<UserProfile> getProfile() async {
    try {
      final endpoint = await _profileEndpoint();
      final response = await _dio.get(endpoint);
      if (response.statusCode == 200 && response.data is Map) {
        final profile = UserProfile.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
        if (profile.username.isNotEmpty) {
          await _storage.saveUsername(profile.username);
        }
        return profile;
      }
      throw Exception('Failed to load profile');
    } on DioException catch (e) {
      throw Exception(_extractServerError(e) ?? 'Network error: ${e.message}');
    }
  }

  // 12. Update username and/or password (PUT /api/user/profile/ or /api/admin/profile/)
  Future<ProfileUpdateResult> updateProfile({
    required String username,
    String? currentPassword,
    String? newPassword,
  }) async {
    final trimmedUsername = username.trim();
    if (trimmedUsername.isEmpty) {
      throw Exception('Username is required.');
    }

    final payload = <String, dynamic>{'username': trimmedUsername};
    final wantsPasswordChange = newPassword != null && newPassword.isNotEmpty;
    if (wantsPasswordChange) {
      if (currentPassword == null || currentPassword.isEmpty) {
        throw Exception(
          'Current password is required to change your password.',
        );
      }
      payload['current_password'] = currentPassword;
      payload['password'] = newPassword;
    }

    try {
      final previousUsername = await _storage.getUsername();
      final endpoint = await _profileEndpoint();
      final response = await _dio.put(endpoint, data: payload);
      if (response.statusCode == 200 && response.data is Map) {
        final result = ProfileUpdateResult.fromJson(
          Map<String, dynamic>.from(response.data as Map),
        );
        if (!result.requiresReauth && result.user.username.isNotEmpty) {
          if (previousUsername != null &&
              previousUsername.trim().isNotEmpty &&
              previousUsername.trim().toLowerCase() !=
                  result.user.username.trim().toLowerCase()) {
            await SyncService(dio: _dio).migrateQueueOwner(
              fromOwner: previousUsername,
              toOwner: result.user.username,
            );
          }
          await _storage.saveUsername(result.user.username);
          await _storage.saveQueueOwner(result.user.username);
        }
        return result;
      }

      throw Exception('Failed to update profile');
    } on DioException catch (e) {
      throw Exception(_extractServerError(e) ?? 'Network error: ${e.message}');
    }
  }

  Future<bool> hasSavedSession() => _storage.hasUsableSession();

  Future<String?> getSavedUsername() => _storage.getUsername();

  Future<bool> isBiometricLockEnabled() => _storage.isBiometricLockEnabled();

  Future<void> setBiometricLockEnabled(bool enabled) =>
      _storage.setBiometricLockEnabled(enabled);

  String? _extractServerError(DioException e) {
    final raw = e.response?.data;
    if (raw is! Map || raw.isEmpty) return null;
    if (raw['detail'] != null) return raw['detail'].toString();
    if (raw['error'] != null) return raw['error'].toString();
    final first = raw.values.first;
    if (first is List && first.isNotEmpty) {
      return first.first.toString();
    }
    return first?.toString();
  }
}
