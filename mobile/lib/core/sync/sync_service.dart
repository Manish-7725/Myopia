import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';

enum SyncItemType { baseline, followup }

class SyncItem {
  final String id;
  final SyncItemType type;
  final Map<String, dynamic> payload;
  final DateTime createdAt;

  SyncItem({
    required this.id,
    required this.type,
    required this.payload,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'payload': payload,
        'createdAt': createdAt.toIso8601String(),
      };

  factory SyncItem.fromJson(Map<String, dynamic> json) => SyncItem(
        id: json['id']?.toString() ?? '',
        type: json['type'] == 'followup' ? SyncItemType.followup : SyncItemType.baseline,
        payload: Map<String, dynamic>.from((json['payload'] as Map?) ?? const {}),
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      );
}

class SyncService {
  static const _storageKey = 'myopia_offline_mutation_queue';
  static const _rejectedStorageKey = 'myopia_offline_rejected_queue';
  static const _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static Future<void>? _activeLock;
  static int _sequence = 0;

  final FlutterSecureStorage _storage;
  final Dio _dio;

  SyncService({FlutterSecureStorage? storage, Dio? dio})
      : _storage = storage ?? _defaultStorage,
        _dio = dio ?? ApiClient().dio;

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

  // 1. Get all pending items
  Future<List<SyncItem>> getQueue() async {
    final raw = await _storage.read(key: _storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => SyncItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getRejectedItems() async {
    final raw = await _storage.read(key: _rejectedStorageKey);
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

  // 2. Count pending items
  Future<int> getPendingCount() async {
    final queue = await getQueue();
    return queue.length;
  }

  // 3. Enqueue a new mutation
  Future<void> enqueue(SyncItemType type, Map<String, dynamic> payload) {
    return _synchronized(() async {
      final queue = await getQueue();
      final item = SyncItem(
        id: '${DateTime.now().microsecondsSinceEpoch}_${_sequence++}',
        type: type,
        payload: Map<String, dynamic>.from(payload),
        createdAt: DateTime.now(),
      );
      queue.add(item);
      await _storage.write(
        key: _storageKey,
        value: jsonEncode(queue.map((e) => e.toJson()).toList()),
      );
    });
  }

  // 4. Synchronize all queued items with the Django backend
  Future<Map<String, int>> syncAll() {
    return _synchronized(() async {
      final queue = await getQueue();
      if (queue.isEmpty) return {'synced': 0, 'failed': 0, 'dropped': 0};

      int synced = 0;
      int failed = 0;
      int dropped = 0;
      final remaining = <SyncItem>[];
      final newlyRejected = <Map<String, dynamic>>[];

      for (final item in queue) {
        try {
          final endpoint = item.type == SyncItemType.baseline
              ? ApiEndpoints.submitStudent
              : ApiEndpoints.submitFollowup;

          final response = await _dio.post(endpoint, data: item.payload);

          if (response.statusCode == 200 || response.statusCode == 201) {
            synced++;
          } else {
            failed++;
            remaining.add(item);
          }
        } on DioException catch (e) {
          failed++;
          final code = e.response?.statusCode;
          // Archive permanent 4xx validation/not-found errors (except auth/timeout/rate-limit)
          // so one rejected form is preserved for audit without blocking the rest of the queue.
          final isPermanentClientError = code != null &&
              code >= 400 &&
              code < 500 &&
              code != 401 &&
              code != 408 &&
              code != 429;
          if (!isPermanentClientError) {
            remaining.add(item);
          } else {
            dropped++;
            newlyRejected.add({
              ...item.toJson(),
              'statusCode': code,
              'error': e.response?.data?.toString() ?? e.message ?? 'Validation error',
              'rejectedAt': DateTime.now().toIso8601String(),
            });
          }
        } catch (_) {
          failed++;
          remaining.add(item);
        }
      }

      if (remaining.isEmpty) {
        await _storage.delete(key: _storageKey);
      } else {
        await _storage.write(
          key: _storageKey,
          value: jsonEncode(remaining.map((e) => e.toJson()).toList()),
        );
      }

      if (newlyRejected.isNotEmpty) {
        final existingRejected = await getRejectedItems();
        final combined = [...existingRejected, ...newlyRejected];
        await _storage.write(
          key: _rejectedStorageKey,
          value: jsonEncode(combined),
        );
      }

      return {'synced': synced, 'failed': failed, 'dropped': dropped};
    });
  }

  // 5. Clear queue
  Future<void> clearQueue() async {
    await _synchronized(() async {
      await _storage.delete(key: _storageKey);
      await _storage.delete(key: _rejectedStorageKey);
    });
  }
}