import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';

enum SyncItemType { baseline, followup }

class SyncItem {
  final String id;
  final SyncItemType type;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final String? owner;

  SyncItem({
    required this.id,
    required this.type,
    required this.payload,
    required this.createdAt,
    this.owner,
  });

  SyncItem copyWithOwner(String newOwner) => SyncItem(
    id: id,
    type: type,
    payload: Map<String, dynamic>.from(payload),
    createdAt: createdAt,
    owner: newOwner,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'payload': payload,
    'createdAt': createdAt.toIso8601String(),
    if (owner != null && owner!.isNotEmpty) 'owner': owner,
  };

  factory SyncItem.fromJson(Map<String, dynamic> json) => SyncItem(
    id: json['id']?.toString() ?? '',
    type: json['type'] == 'followup'
        ? SyncItemType.followup
        : SyncItemType.baseline,
    payload: Map<String, dynamic>.from((json['payload'] as Map?) ?? const {}),
    createdAt:
        DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
        DateTime.now(),
    owner: json['owner']?.toString(),
  );
}

class SyncService {
  static const _storageKeyPrefix = 'myopia_offline_mutation_queue_';
  static const _rejectedStorageKeyPrefix = 'myopia_offline_rejected_queue_';
  static const _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static Future<void>? _activeLock;
  static int _sequence = 0;

  final FlutterSecureStorage _storage;
  final Dio _dio;
  final String? ownerOverride;

  SyncService({
    FlutterSecureStorage? storage,
    Dio? dio,
    this.ownerOverride,
  }) : _storage = storage ?? _defaultStorage,
       _dio = dio ?? ApiClient().dio;

  static String normalizeOwner(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
  }

  static String queueKeyForOwner(String owner) =>
      '$_storageKeyPrefix${normalizeOwner(owner)}';

  static String rejectedKeyForOwner(String owner) =>
      '$_rejectedStorageKeyPrefix${normalizeOwner(owner)}';

  Future<String?> _resolveOwner({String? explicitOwner}) async {
    final candidate = explicitOwner ?? ownerOverride;
    if (candidate != null && candidate.trim().isNotEmpty) {
      final normalized = normalizeOwner(candidate);
      return normalized.isEmpty ? null : normalized;
    }
    final activeUsername = await SecureStorageService(
      storage: _storage,
    ).getUsername();
    if (activeUsername == null || activeUsername.trim().isEmpty) {
      return null;
    }
    final normalized = normalizeOwner(activeUsername);
    return normalized.isEmpty ? null : normalized;
  }

  Future<T> _synchronized<T>(Future<T> Function() action) async {
    while (_activeLock != null) {
      try {
        await _activeLock;
      } catch (_) {}
    }
    final lock = Completer<void>();
    _activeLock = lock.future;
    try {
      return await action();
    } finally {
      _activeLock = null;
      lock.complete();
    }
  }

  Future<List<SyncItem>> _readQueueForOwner(String owner) async {
    final raw = await _storage.read(key: queueKeyForOwner(owner));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => SyncItem.fromJson(Map<String, dynamic>.from(e)))
          .where(
            (item) =>
                item.owner == null ||
                item.owner!.isEmpty ||
                normalizeOwner(item.owner!) == owner,
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _readRejectedForOwner(String owner) async {
    final raw = await _storage.read(key: rejectedKeyForOwner(owner));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeQueueForOwner(String owner, List<SyncItem> items) async {
    final key = queueKeyForOwner(owner);
    if (items.isEmpty) {
      await _storage.delete(key: key);
    } else {
      await _storage.write(
        key: key,
        value: jsonEncode(items.map((e) => e.toJson()).toList()),
      );
    }
  }

  Future<void> _writeRejectedForOwner(
    String owner,
    List<Map<String, dynamic>> items,
  ) async {
    final key = rejectedKeyForOwner(owner);
    if (items.isEmpty) {
      await _storage.delete(key: key);
    } else {
      await _storage.write(key: key, value: jsonEncode(items));
    }
  }

  // 1. Get all pending items for the active (or specified) clinician
  Future<List<SyncItem>> getQueue({String? owner}) async {
    final activeOwner = await _resolveOwner(explicitOwner: owner);
    if (activeOwner == null) return [];
    return _readQueueForOwner(activeOwner);
  }

  Future<List<Map<String, dynamic>>> getRejectedItems({String? owner}) async {
    final activeOwner = await _resolveOwner(explicitOwner: owner);
    if (activeOwner == null) return [];
    return _readRejectedForOwner(activeOwner);
  }

  // 2. Count pending items for the active (or specified) clinician
  Future<int> getPendingCount({String? owner}) async {
    final queue = await getQueue(owner: owner);
    return queue.length;
  }

  // 3. Enqueue a new mutation scoped to the active clinician
  Future<void> enqueue(
    SyncItemType type,
    Map<String, dynamic> payload, {
    String? owner,
  }) {
    return _synchronized(() async {
      final activeOwner = await _resolveOwner(explicitOwner: owner);
      if (activeOwner == null) {
        throw StateError(
          'Cannot queue offline submission without an authenticated clinician.',
        );
      }
      final queue = await _readQueueForOwner(activeOwner);
      final item = SyncItem(
        id: '${DateTime.now().microsecondsSinceEpoch}_${_sequence++}',
        type: type,
        payload: Map<String, dynamic>.from(payload),
        createdAt: DateTime.now(),
        owner: activeOwner,
      );
      queue.add(item);
      await _writeQueueForOwner(activeOwner, queue);
    });
  }

  // 4. Synchronize all queued items belonging to the active clinician
  Future<Map<String, int>> syncAll({String? owner}) {
    return _synchronized(() async {
      final activeOwner = await _resolveOwner(explicitOwner: owner);
      if (activeOwner == null) return {'synced': 0, 'failed': 0, 'dropped': 0};

      final queue = await _readQueueForOwner(activeOwner);
      if (queue.isEmpty) return {'synced': 0, 'failed': 0, 'dropped': 0};

      int synced = 0;
      int failed = 0;
      int dropped = 0;
      final persisted = List<SyncItem>.from(queue);

      for (final item in queue) {
        // Re-check owner before every upload so a user switch or logout mid-sync
        // can never cross-submit another clinician's PHI.
        final currentOwner = await _resolveOwner(explicitOwner: owner);
        if (currentOwner != activeOwner) {
          break;
        }
        if (item.owner != null &&
            item.owner!.isNotEmpty &&
            normalizeOwner(item.owner!) != activeOwner) {
          continue;
        }

        try {
          final endpoint = item.type == SyncItemType.baseline
              ? ApiEndpoints.submitStudent
              : ApiEndpoints.submitFollowup;

          final response = await _dio.post(endpoint, data: item.payload);

          if (response.statusCode == 200 || response.statusCode == 201) {
            synced++;
            persisted.removeWhere((e) => e.id == item.id);
            await _writeQueueForOwner(activeOwner, persisted);
          } else {
            failed++;
          }
        } on DioException catch (e) {
          failed++;
          final code = e.response?.statusCode;
          // Only archive 400/422 payload validation rejections; keep 401/403/404/408/429 retryable.
          final isPermanentClientError = code == 400 || code == 422;
          if (isPermanentClientError) {
            dropped++;
            persisted.removeWhere((e) => e.id == item.id);
            await _writeQueueForOwner(activeOwner, persisted);

            final existingRejected = await _readRejectedForOwner(activeOwner);
            final combined = [
              ...existingRejected,
              {
                ...item.toJson(),
                'owner': activeOwner,
                'statusCode': code,
                'error':
                    e.response?.data?.toString() ??
                    e.message ??
                    'Validation error',
                'rejectedAt': DateTime.now().toIso8601String(),
              },
            ];
            await _writeRejectedForOwner(activeOwner, combined);
          }
        } catch (_) {
          failed++;
        }
      }

      return {'synced': synced, 'failed': failed, 'dropped': dropped};
    });
  }

  // 5. Migrate a clinician's queues when they rename their username in profile settings
  Future<void> migrateQueueOwner({
    required String fromOwner,
    required String toOwner,
  }) async {
    await _synchronized(() async {
      final source = normalizeOwner(fromOwner);
      final target = normalizeOwner(toOwner);
      if (source.isEmpty || target.isEmpty || source == target) return;

      final sourcePending = await _readQueueForOwner(source);
      if (sourcePending.isNotEmpty) {
        final targetPending = await _readQueueForOwner(target);
        final merged = [
          ...targetPending,
          ...sourcePending.map((item) => item.copyWithOwner(target)),
        ];
        await _writeQueueForOwner(target, merged);
        await _storage.delete(key: queueKeyForOwner(source));
      }

      final sourceRejected = await _readRejectedForOwner(source);
      if (sourceRejected.isNotEmpty) {
        final targetRejected = await _readRejectedForOwner(target);
        final mergedRejected = [
          ...targetRejected,
          ...sourceRejected.map((entry) => {...entry, 'owner': target}),
        ];
        await _writeRejectedForOwner(target, mergedRejected);
        await _storage.delete(key: rejectedKeyForOwner(source));
      }
    });
  }

  // 6. Clear only the active (or specified) clinician's queue
  Future<void> clearQueue({String? owner}) async {
    await _synchronized(() async {
      final activeOwner = await _resolveOwner(explicitOwner: owner);
      if (activeOwner == null) return;
      await _storage.delete(key: queueKeyForOwner(activeOwner));
      await _storage.delete(key: rejectedKeyForOwner(activeOwner));
    });
  }
}
