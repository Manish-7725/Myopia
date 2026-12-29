import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:mobile/core/constants/api_endpoints.dart';

class AppUpdateException implements Exception {
  final String message;

  const AppUpdateException(this.message);

  @override
  String toString() => message;
}

class InstalledAppVersion {
  final String versionName;
  final int versionCode;

  const InstalledAppVersion({
    required this.versionName,
    required this.versionCode,
  });

  String get displayLabel => 'v$versionName (build $versionCode)';
}

class AppUpdateRelease {
  static final RegExp _sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');

  final String versionName;
  final int versionCode;
  final String apkUrl;
  final String sha256;
  final String releaseNotes;
  final bool forceUpdate;

  const AppUpdateRelease({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    required this.sha256,
    required this.releaseNotes,
    this.forceUpdate = false,
  });

  String get displayLabel => 'v$versionName (build $versionCode)';

  factory AppUpdateRelease.fromJson(Map<String, dynamic> json) {
    final rawVersionName = (json['version_name'] ?? '').toString().trim();
    final rawVersionCode = json['version_code'];
    final versionCode = rawVersionCode is int
        ? rawVersionCode
        : int.tryParse(rawVersionCode?.toString() ?? '');
    final rawApkUrl = (json['apk_url'] ?? '').toString().trim();
    final rawSha256 = (json['sha256'] ?? '').toString().trim().toLowerCase();
    final rawNotes = (json['release_notes'] ?? '').toString().trim();
    final rawForce = json['force_update'];
    final forceUpdate = rawForce is bool
        ? rawForce
        : rawForce?.toString().toLowerCase() == 'true';

    if (rawVersionName.isEmpty) {
      throw const AppUpdateException('Update manifest is missing version_name.');
    }
    if (versionCode == null || versionCode <= 0) {
      throw const AppUpdateException('Update manifest has invalid version_code.');
    }
    if (!ApiEndpoints.isHttpsUrl(rawApkUrl)) {
      throw const AppUpdateException(
        'Update manifest APK URL must use HTTPS.',
      );
    }
    if (!_sha256Pattern.hasMatch(rawSha256)) {
      throw const AppUpdateException(
        'Update manifest is missing a valid SHA-256 checksum.',
      );
    }

    return AppUpdateRelease(
      versionName: rawVersionName,
      versionCode: versionCode,
      apkUrl: rawApkUrl,
      sha256: rawSha256,
      releaseNotes: rawNotes.isNotEmpty
          ? rawNotes
          : 'Performance improvements and bug fixes.',
      forceUpdate: forceUpdate,
    );
  }
}

class AppUpdateCheckResult {
  final InstalledAppVersion installed;
  final AppUpdateRelease? availableRelease;

  const AppUpdateCheckResult({
    required this.installed,
    required this.availableRelease,
  });

  bool get hasUpdate => availableRelease != null;
}

enum ApkInstallOutcome {
  launched,
  permissionRequired,
}

abstract class AppUpdatePlatformBridge {
  Future<InstalledAppVersion> getAppVersion();
  Future<String> getUpdateCacheDir();
  Future<String> computeFileSha256(String path);
  Future<ApkInstallOutcome> installApk(String path);
}

class MethodChannelAppUpdateBridge implements AppUpdatePlatformBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.myopiastudy.mobile/app_updater',
  );

  const MethodChannelAppUpdateBridge();

  @override
  Future<InstalledAppVersion> getAppVersion() async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'getAppVersion',
    );
    if (result == null) {
      throw const AppUpdateException('Unable to read installed app version.');
    }
    final versionName = (result['versionName'] ?? '0.0.0').toString();
    final rawCode = result['versionCode'];
    final versionCode = rawCode is int
        ? rawCode
        : int.tryParse(rawCode?.toString() ?? '') ?? 0;
    return InstalledAppVersion(
      versionName: versionName,
      versionCode: versionCode,
    );
  }

  @override
  Future<String> getUpdateCacheDir() async {
    final path = await _channel.invokeMethod<String>('getUpdateCacheDir');
    if (path == null || path.trim().isEmpty) {
      throw const AppUpdateException('Unable to prepare update cache folder.');
    }
    return path;
  }

  @override
  Future<String> computeFileSha256(String path) async {
    final digest = await _channel.invokeMethod<String>(
      'computeFileSha256',
      {'path': path},
    );
    if (digest == null || digest.trim().isEmpty) {
      throw const AppUpdateException('Unable to verify downloaded APK.');
    }
    return digest.trim().toLowerCase();
  }

  @override
  Future<ApkInstallOutcome> installApk(String path) async {
    final status = await _channel.invokeMethod<String>(
      'installApk',
      {'path': path},
    );
    switch (status) {
      case 'launched':
        return ApkInstallOutcome.launched;
      case 'permission_required':
        return ApkInstallOutcome.permissionRequired;
      default:
        throw const AppUpdateException(
          'Unable to launch Android package installer.',
        );
    }
  }
}

class AppUpdateService {
  static const String defaultManifestUrl = String.fromEnvironment(
    'UPDATE_MANIFEST_URL',
    defaultValue:
        'https://github.com/Manish-7725/Myopia/releases/latest/download/version.json',
  );

  final Dio _dio;
  final AppUpdatePlatformBridge _bridge;
  final String manifestUrl;
  final bool? isAndroidOverride;

  AppUpdateService({
    Dio? dio,
    AppUpdatePlatformBridge? bridge,
    String? manifestUrl,
    this.isAndroidOverride,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 15),
                followRedirects: true,
                maxRedirects: 5,
              ),
            ),
        _bridge = bridge ?? const MethodChannelAppUpdateBridge(),
        manifestUrl = (manifestUrl ?? defaultManifestUrl).trim();

  bool get isSupported => isAndroidOverride ?? Platform.isAndroid;

  Future<InstalledAppVersion?> getInstalledVersion() async {
    if (!isSupported) return null;
    try {
      return await _bridge.getAppVersion();
    } catch (_) {
      return null;
    }
  }

  Future<AppUpdateCheckResult?> checkForUpdate({bool silent = true}) async {
    if (!isSupported) return null;
    if (!ApiEndpoints.isHttpsUrl(manifestUrl)) {
      if (silent) return null;
      throw const AppUpdateException('Update manifest URL must use HTTPS.');
    }

    try {
      final installed = await _bridge.getAppVersion();
      final response = await _dio.get<dynamic>(
        manifestUrl,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Accept': 'application/json'},
        ),
      );

      final parsedMap = _decodeManifestPayload(response.data);
      final latest = AppUpdateRelease.fromJson(parsedMap);

      final hasNewerBuild = latest.versionCode > installed.versionCode;
      return AppUpdateCheckResult(
        installed: installed,
        availableRelease: hasNewerBuild ? latest : null,
      );
    } on DioException catch (e) {
      if (silent) return null;
      if (e.response?.statusCode == 404) {
        throw const AppUpdateException(
          'No published mobile update release was found yet.',
        );
      }
      throw const AppUpdateException(
        'Could not reach the update server. Please check your internet connection.',
      );
    } on AppUpdateException {
      if (silent) return null;
      rethrow;
    } catch (_) {
      if (silent) return null;
      throw const AppUpdateException(
        'Unable to check for updates right now.',
      );
    }
  }

  Map<String, dynamic> _decodeManifestPayload(dynamic data) {
    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is String && data.trim().isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    }
    throw const AppUpdateException('Update manifest is not valid JSON.');
  }

  Future<String> downloadAndVerifyApk(
    AppUpdateRelease release, {
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (!isSupported) {
      throw const AppUpdateException(
        'In-app APK updates are supported on Android devices only.',
      );
    }
    if (!ApiEndpoints.isHttpsUrl(release.apkUrl)) {
      throw const AppUpdateException('Update APK URL must use HTTPS.');
    }

    final cacheDirPath = await _bridge.getUpdateCacheDir();
    final cacheDir = Directory(cacheDirPath);
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }

    final targetFilename = 'myopia-update-${release.versionCode}.apk';
    final targetPath = '${cacheDir.path}${Platform.pathSeparator}$targetFilename';
    final tempPath = '$targetPath.part';
    final targetFile = File(targetPath);

    // Reuse an already-verified download (e.g. after returning from Android's
    // "Allow from this source" permission screen).
    if (await targetFile.exists()) {
      try {
        final existingSha = await _bridge.computeFileSha256(targetPath);
        if (existingSha == release.sha256.toLowerCase()) {
          onProgress?.call(1.0);
          return targetPath;
        }
      } catch (_) {
        // Fall through and re-download cleanly.
      }
      await _safeDelete(targetFile);
    }

    // Remove older cached APK downloads to avoid wasting device storage.
    await _pruneOldApks(cacheDir, keepFilename: targetFilename);
    await _safeDelete(File(tempPath));

    try {
      await _dio.download(
        release.apkUrl,
        tempPath,
        cancelToken: cancelToken,
        deleteOnError: true,
        options: Options(
          receiveTimeout: const Duration(minutes: 5),
          followRedirects: true,
          maxRedirects: 5,
        ),
        onReceiveProgress: (received, total) {
          if (onProgress == null) return;
          if (total > 0) {
            onProgress((received / total).clamp(0.0, 1.0));
          } else {
            onProgress(null);
          }
        },
      );
    } on DioException catch (e) {
      await _safeDelete(File(tempPath));
      if (CancelToken.isCancel(e)) {
        throw const AppUpdateException('Update download was cancelled.');
      }
      throw const AppUpdateException(
        'Failed to download update package. Please try again.',
      );
    }

    final tempFile = File(tempPath);
    if (!await tempFile.exists()) {
      throw const AppUpdateException('Downloaded update file was not saved.');
    }

    await tempFile.rename(targetPath);
    final actualSha = await _bridge.computeFileSha256(targetPath);
    if (actualSha != release.sha256.toLowerCase()) {
      await _safeDelete(File(targetPath));
      throw const AppUpdateException(
        'Downloaded update failed security verification (SHA-256 mismatch).',
      );
    }

    return targetPath;
  }

  Future<ApkInstallOutcome> installVerifiedApk(String apkPath) async {
    if (!isSupported) {
      throw const AppUpdateException(
        'In-app APK updates are supported on Android devices only.',
      );
    }
    return _bridge.installApk(apkPath);
  }

  Future<void> _pruneOldApks(
    Directory cacheDir, {
    required String keepFilename,
  }) async {
    try {
      await for (final entity in cacheDir.list()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : '';
          if (name != keepFilename) {
            await _safeDelete(entity);
          }
        }
      }
    } catch (_) {
      // Best-effort cache cleanup.
    }
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}
