import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorageService {
  // 1. Initialize encrypted hardware storage for Android and iOS
  static const _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  final FlutterSecureStorage _storage;

  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ?? _defaultStorage;

  // 2. Storage key names
  static const _keyAccessToken = 'myopia_access_token';
  static const _keyRefreshToken = 'myopia_refresh_token';
  static const _keyUserRole = 'myopia_user_role';
  static const _keyUsername = 'myopia_username';
  static const _keyBiometricEnabled = 'myopia_biometric_lock';
  static const _keyQueueOwner = 'myopia_queue_owner';
  static const _keyServerUrl = 'myopia_server_url';
  static const _keySessionExpiresAt = 'myopia_session_expires_at';

  // 3. Save all credentials on successful login
  Future<void> saveAuthData({
    required String accessToken,
    required String refreshToken,
    required String role,
    required String username,
  }) async {
    await _storage.write(key: _keyAccessToken, value: accessToken);
    await _storage.write(key: _keyRefreshToken, value: refreshToken);
    await _storage.write(key: _keyUserRole, value: role);
    await _storage.write(key: _keyUsername, value: username);
  }

  // 4. Retrieve stored credentials
  Future<String?> getAccessToken() async =>
      await _storage.read(key: _keyAccessToken);

  Future<String?> getRefreshToken() async =>
      await _storage.read(key: _keyRefreshToken);

  Future<String?> getUserRole() async => await _storage.read(key: _keyUserRole);

  Future<String?> getUsername() async => await _storage.read(key: _keyUsername);

  // 5. Check if user already has an active session
  Future<bool> hasValidSession() async {
    final token = await getAccessToken();
    return token != null && token.isNotEmpty;
  }

  /// Checks whether a stored session exists and has not passed its absolute expiry.
  Future<bool> hasUsableSession() async {
    final access = await getAccessToken();
    final refresh = await getRefreshToken();
    final hasToken = (access != null && access.isNotEmpty) ||
        (refresh != null && refresh.isNotEmpty);
    if (!hasToken) return false;

    final expiresAt = await getSessionExpiresAt();
    if (expiresAt == null) return true;
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return nowSeconds < expiresAt;
  }

  Future<void> saveSessionExpiresAt(int epochSeconds) async {
    await _storage.write(
      key: _keySessionExpiresAt,
      value: epochSeconds.toString(),
    );
  }

  Future<int?> getSessionExpiresAt() async {
    final raw = await _storage.read(key: _keySessionExpiresAt);
    if (raw == null || raw.isEmpty) return null;
    return int.tryParse(raw);
  }

  // 6. Clear everything on Logout
  Future<void> clearAll() async {
    await _storage.delete(key: _keyAccessToken);
    await _storage.delete(key: _keyRefreshToken);
    await _storage.delete(key: _keyUserRole);
    await _storage.delete(key: _keyUsername);
    await _storage.delete(key: _keySessionExpiresAt);
  }

  Future<void> saveAccessToken(String accessToken) async {
    await _storage.write(key: _keyAccessToken, value: accessToken);
  }

  Future<void> saveUsername(String username) async {
    await _storage.write(key: _keyUsername, value: username);
  }

  Future<bool> isBiometricLockEnabled() async {
    final raw = await _storage.read(key: _keyBiometricEnabled);
    return raw != 'false';
  }

  Future<void> setBiometricLockEnabled(bool enabled) async {
    await _storage.write(
      key: _keyBiometricEnabled,
      value: enabled ? 'true' : 'false',
    );
  }

  Future<String?> getQueueOwner() async => await _storage.read(key: _keyQueueOwner);

  Future<void> saveQueueOwner(String username) async {
    await _storage.write(key: _keyQueueOwner, value: username);
  }

  /// Persist a newly refreshed access token and, when rotated by the backend,
  /// the replacement refresh token.
  Future<void> saveTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    await _storage.write(key: _keyAccessToken, value: accessToken);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _storage.write(key: _keyRefreshToken, value: refreshToken);
    }
  }

  Future<String?> getServerUrl() async => await _storage.read(key: _keyServerUrl);

  Future<void> saveServerUrl(String url) async {
    await _storage.write(key: _keyServerUrl, value: url);
  }

  Future<void> clearServerUrl() async {
    await _storage.delete(key: _keyServerUrl);
  }
}
