import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

// -------------------------------------------------------------------------- //
// Exception
// -------------------------------------------------------------------------- //

class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => message;
}

class EmailNotVerifiedException implements Exception {
  final String email;
  final String message;
  const EmailNotVerifiedException(this.email, this.message);

  @override
  String toString() => message;
}

// -------------------------------------------------------------------------- //
// Service
// -------------------------------------------------------------------------- //

class AuthService {
  /// Base URL of the Django backend.
  /// Android emulators require 10.0.2.2 to reach the host's localhost.
  static String get baseUrl {
    if (kIsWeb) return 'http://127.0.0.1:8000';
    if (Platform.isAndroid) return 'http://192.168.0.29:8000';
    return 'http://192.168.0.29:8000';
  }

  static const _storage = FlutterSecureStorage();

  // ── Storage keys ──────────────────────────────────────────────────────────
  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';
  static const _kUsername = 'username';
  static const _kRole = 'role';

  // ── Token helpers ─────────────────────────────────────────────────────────

  static Future<String?> getAccessToken() => _storage.read(key: _kAccess);
  static Future<String?> getRefreshToken() => _storage.read(key: _kRefresh);
  static Future<String?> getUsername() => _storage.read(key: _kUsername);
  static Future<String?> getRole() => _storage.read(key: _kRole);

  /// Returns true if a (potentially valid) access token exists locally.
  static Future<bool> isLoggedIn() async {
    final token = await getAccessToken();
    return token != null && token.isNotEmpty;
  }

  static Future<void> _saveSession(Map<String, dynamic> data) async {
    await _storage.write(key: _kAccess, value: data['access'] as String? ?? '');
    await _storage.write(
        key: _kRefresh, value: data['refresh'] as String? ?? '');
    final user = data['user'] as Map<String, dynamic>? ?? {};
    await _storage.write(
        key: _kUsername, value: user['username'] as String? ?? '');
    // Role can come from the top-level 'role' field or inside 'user'
    final role = (data['role'] ?? user['role'] ?? 'user').toString();
    await _storage.write(key: _kRole, value: role);
  }

  static Future<void> _clearSession() => _storage.deleteAll();

  // ── Common headers ────────────────────────────────────────────────────────

  static Map<String, String> _headers({String? accessToken}) => {
        'Content-Type': 'application/json',
        if (accessToken != null) 'Authorization': 'Bearer $accessToken',
      };

  // ── Error extractor ───────────────────────────────────────────────────────

  static String _extractError(Map<String, dynamic> data) {
    for (final key in ['error', 'detail', 'message', 'non_field_errors']) {
      final val = data[key];
      if (val == null) continue;
      if (val is List) return val.join(', ');
      return val.toString();
    }
    // Collect field-level validation errors (e.g. {'username': ['already taken']})
    final parts = data.entries.map((e) {
      final v = e.value;
      if (v is List) return '${e.key}: ${v.join(', ')}';
      return '${e.key}: $v';
    }).toList();
    return parts.isNotEmpty ? parts.join('\n') : 'An unexpected error occurred.';
  }

  // ── Public API ────────────────────────────────────────────────────────────

  /// Login with username or email + password.
  /// Saves tokens to secure storage on success.
  /// Throws [AuthException] on auth failures.
  static Future<Map<String, dynamic>> login(
      String username, String password) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/login/'),
      headers: _headers(),
      body: jsonEncode({'username': username, 'password': password}),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode == 200) {
      await _saveSession(data);
      return data;
    }

    if (response.statusCode == 403 && data['needs_verification'] == true) {
      throw EmailNotVerifiedException(
          data['email'] as String? ?? username, _extractError(data));
    }

    throw AuthException(_extractError(data));
  }

  /// Register a new account.
  /// The backend creates the user with is_active=False pending OTP verification.
  /// Returns the signup response body.
  /// Throws [AuthException] on validation failures.
  static Future<Map<String, dynamic>> signup({
    required String username,
    required String email,
    required String password,
    required String confirmPassword,
    String firstName = '',
    String lastName = '',
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/signup/'),
      headers: _headers(),
      body: jsonEncode({
        'username': username,
        'email': email,
        'password': password,
        'confirm_password': confirmPassword,
        'first_name': firstName,
        'last_name': lastName,
      }),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode == 201) return data;

    throw AuthException(_extractError(data));
  }

  /// Logout: blacklists the refresh token server-side, clears local storage.
  static Future<void> logout() async {
    final refreshToken = await getRefreshToken();
    try {
      await http.post(
        Uri.parse('$baseUrl/api/logout/'),
        headers: _headers(),
        body: jsonEncode({'refresh': refreshToken ?? ''}),
      );
    } catch (_) {
      // Always clear locally, even if the network call fails.
    }
    await _clearSession();
  }

  static Future<void> verifyOtp(String email, String otp) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/signup/verify-otp/'),
      headers: _headers(),
      body: jsonEncode({'email': email, 'otp': otp}),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw AuthException(_extractError(data));
    }
  }

  static Future<void> resendOtp(String email) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/signup/resend-otp/'),
      headers: _headers(),
      body: jsonEncode({'email': email}),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw AuthException(_extractError(data));
    }
  }

  /// Silently refresh the access token using the stored refresh token.
  /// Returns true on success, false if the session has expired.
  static Future<bool> refreshToken() async {
    final refreshToken = await getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) return false;

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/token/refresh/'),
        headers: _headers(),
        body: jsonEncode({'refresh': refreshToken}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        await _storage.write(
            key: _kAccess, value: data['access'] as String? ?? '');
        // Backend rotates refresh tokens — save the new one if returned.
        if (data.containsKey('refresh')) {
          await _storage.write(
              key: _kRefresh, value: data['refresh'] as String? ?? '');
        }
        return true;
      }
    } catch (_) {}

    await _clearSession();
    return false;
  }
}
