import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

/// Generic API client that automatically attaches the Authorization header
/// and retries once with a fresh token when the server returns 401.
class ApiService {
  static Future<http.Response> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    Future<http.Response> makeCall(String? token) {
      final headers = {
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      final uri = Uri.parse('${AuthService.baseUrl}$path');
      final encoded = body != null ? jsonEncode(body) : null;

      return switch (method) {
        'GET' => http.get(uri, headers: headers),
        'POST' => http.post(uri, headers: headers, body: encoded),
        'PUT' => http.put(uri, headers: headers, body: encoded),
        'PATCH' => http.patch(uri, headers: headers, body: encoded),
        'DELETE' => http.delete(uri, headers: headers),
        _ => throw ArgumentError('Unsupported HTTP method: $method'),
      };
    }

    final token = await AuthService.getAccessToken();
    var response = await makeCall(token);

    // Auto-refresh once on 401 Unauthorized
    if (response.statusCode == 401) {
      final refreshed = await AuthService.refreshToken();
      if (refreshed) {
        final newToken = await AuthService.getAccessToken();
        response = await makeCall(newToken);
      }
    }

    return response;
  }

  // Convenience wrappers ────────────────────────────────────────────────────

  static Future<http.Response> get(String path) =>
      _request('GET', path);

  static Future<http.Response> post(String path, Map<String, dynamic> body) =>
      _request('POST', path, body: body);

  static Future<http.Response> put(String path, Map<String, dynamic> body) =>
      _request('PUT', path, body: body);

  static Future<http.Response> patch(String path, Map<String, dynamic> body) =>
      _request('PATCH', path, body: body);

  static Future<http.Response> delete(String path) =>
      _request('DELETE', path);
}
