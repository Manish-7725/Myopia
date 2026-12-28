import 'dart:async';

import 'package:dio/dio.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';

class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  factory ApiClient() => _instance;

  late final Dio dio;
  final SecureStorageService _storage = SecureStorageService();
  Future<String?>? _refreshFuture;
  void Function()? onSessionExpired;

  ApiClient._internal() {
    dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 12),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'X-Client-Type': 'mobile',
        },
      ),
    );

    // Add JWT Auth Interceptor
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.extra['skipAuth'] != true) {
            final token = await _storage.getAccessToken();
            if (token != null && token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          }
          return handler.next(options);
        },
        onError: (DioException error, handler) async {
          final req = error.requestOptions;
          final isRetry = req.extra['_retry'] == true;
          final skipAuth = req.extra['skipAuth'] == true;

          // If 401 Unauthorized, attempt automatic single-flight token refresh
          if (error.response?.statusCode == 401 && !isRetry && !skipAuth) {
            final newAccessToken = await _refreshAccessToken();
            if (newAccessToken != null && newAccessToken.isNotEmpty) {
              req.extra['_retry'] = true;
              req.headers['Authorization'] = 'Bearer $newAccessToken';
              try {
                final retryResponse = await dio.fetch(req);
                return handler.resolve(retryResponse);
              } on DioException catch (retryErr) {
                return handler.next(retryErr);
              }
            }
          }
          return handler.next(error);
        },
      ),
    );
  }

  /// Coalesces concurrent 401 refresh calls so rotated refresh tokens are
  /// only redeemed once and both new access & refresh tokens are persisted.
  Future<String?> _refreshAccessToken() {
    final inFlight = _refreshFuture;
    if (inFlight != null) return inFlight;

    final future = _executeRefresh();
    _refreshFuture = future;
    future.whenComplete(() {
      if (identical(_refreshFuture, future)) {
        _refreshFuture = null;
      }
    });
    return future;
  }

  Future<String?> _executeRefresh() async {
    final refreshToken = await _storage.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      await _storage.clearAll();
      onSessionExpired?.call();
      return null;
    }

    final refreshDio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 12),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'X-Client-Type': 'mobile',
        },
      ),
    );
    refreshDio.httpClientAdapter = dio.httpClientAdapter;

    bool shouldClearSession = false;
    try {
      final refreshResponse = await refreshDio.post(
        ApiEndpoints.refreshToken,
        data: {'refresh': refreshToken},
      );

      final data = refreshResponse.data;
      if (refreshResponse.statusCode == 200 &&
          data is Map &&
          data['access'] is String) {
        final newAccessToken = data['access'] as String;
        final newRefreshToken = data['refresh'] as String?;
        await _storage.saveTokens(
          accessToken: newAccessToken,
          refreshToken: newRefreshToken,
        );
        final expiresAt = data['session_expires_at'];
        if (expiresAt is int) {
          await _storage.saveSessionExpiresAt(expiresAt);
        } else if (expiresAt != null) {
          final parsed = int.tryParse(expiresAt.toString());
          if (parsed != null) await _storage.saveSessionExpiresAt(parsed);
        }
        return newAccessToken;
      }

      if (refreshResponse.statusCode == 401 ||
          refreshResponse.statusCode == 403) {
        shouldClearSession = true;
      }
    } on DioException catch (e) {
      // Only clear stored credentials when the server explicitly rejects the session.
      // Preserve tokens and offline screening queue on timeouts, offline errors, or 5xx.
      final statusCode = e.response?.statusCode;
      if (statusCode == 401 || statusCode == 403) {
        shouldClearSession = true;
      }
    } catch (_) {
      // Keep local tokens intact for transient unexpected errors.
    }

    if (shouldClearSession) {
      await _storage.clearAll();
      onSessionExpired?.call();
    }
    return null;
  }
}
