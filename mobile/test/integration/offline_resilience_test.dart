import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/sync/sync_service.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/clinical_entry/data/clinical_entry_repository.dart';
import 'package:mobile/features/dashboard/presentation/screens/overview_screen.dart';

class _MockOfflineAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _MockOfflineAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final client = ApiClient();
  final Map<String, String> secureStore = {};

  setUpAll(() {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      final args = methodCall.arguments as Map?;
      final key = args?['key']?.toString();
      switch (methodCall.method) {
        case 'read':
          return key != null ? secureStore[key] : null;
        case 'write':
          final value = args?['value']?.toString();
          if (key != null && value != null) {
            secureStore[key] = value;
          } else if (key != null) {
            secureStore.remove(key);
          }
          return null;
        case 'delete':
          if (key != null) secureStore.remove(key);
          return null;
        case 'deleteAll':
          secureStore.clear();
          return null;
        case 'containsKey':
          return key != null && secureStore.containsKey(key);
        default:
          return null;
      }
    });
  });

  setUp(() {
    secureStore
      ..clear()
      ..['myopia_access_token'] = 'offline_test_access_token'
      ..['myopia_refresh_token'] = 'offline_test_refresh_token'
      ..['myopia_username'] = 'dr_field';
  });

  group('Tier 4: Offline Resilience & Network Drop Tests', () {
    test('1. Queues baseline and follow-up visits locally when network drops', () async {
      client.dio.httpClientAdapter = _MockOfflineAdapter((options) async {
        if (options.path == ApiEndpoints.submitStudent) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            message: 'Simulated Airplane Mode',
          );
        }
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.receiveTimeout,
          message: 'Simulated weak cellular timeout',
        );
      });

      final repo = ClinicalEntryRepository();
      final baselineRes = await repo.submitBaselineIntake({
        'name': 'Offline Baseline Child',
        'age': 9,
        'gender': 'Male',
      });
      final followupRes = await repo.submitFollowupVisit({
        'student_id': 'STU-2026-0042',
        'ocular': {'spherical_power_right_eye': '-1.50'},
      });

      expect(baselineRes['status'], 'offline_queued');
      expect(baselineRes['student_id'], 'QUEUED-OFFLINE');
      expect(followupRes['status'], 'offline_queued');
      expect(followupRes['student_id'], 'STU-2026-0042');

      final syncService = SyncService();
      final queue = await syncService.getQueue();
      expect(queue.length, 2);
      expect(queue[0].type, SyncItemType.baseline);
      expect(queue[0].payload['name'], 'Offline Baseline Child');
      expect(queue[1].type, SyncItemType.followup);
      expect(queue[1].payload['student_id'], 'STU-2026-0042');
    });

    test('2. Retains transient 503 failures while syncing recovered items', () async {
      final syncService = SyncService();
      await syncService.enqueue(SyncItemType.baseline, {'name': 'Retryable Child'});
      await syncService.enqueue(SyncItemType.followup, {'student_id': 'STU-OK'});

      client.dio.httpClientAdapter = _MockOfflineAdapter((options) async {
        if (options.path == ApiEndpoints.submitStudent) {
          return _jsonResponse({'detail': 'Service temporarily unavailable'}, 503);
        }
        return _jsonResponse({'status': 'success', 'student_id': 'STU-OK'}, 201);
      });

      final res = await syncService.syncAll();
      expect(res['synced'], 1);
      expect(res['failed'], 1);

      final remaining = await syncService.getQueue();
      expect(remaining.length, 1);
      expect(remaining.first.type, SyncItemType.baseline);
      expect(remaining.first.payload['name'], 'Retryable Child');
    });

    test('3. Drops permanent 400 validation error without blocking valid items behind it', () async {
      final syncService = SyncService();
      await syncService.enqueue(SyncItemType.baseline, {'name': 'Invalid Schema'});
      await syncService.enqueue(SyncItemType.followup, {'student_id': 'STU-VALID'});

      client.dio.httpClientAdapter = _MockOfflineAdapter((options) async {
        if (options.path == ApiEndpoints.submitStudent) {
          return _jsonResponse({'age': ['Age must be a valid integer.']}, 400);
        }
        return _jsonResponse({'status': 'success', 'student_id': 'STU-VALID'}, 201);
      });

      final res = await syncService.syncAll();
      expect(res['synced'], 1);
      expect(res['failed'], 1);
      expect(res['dropped'], 1);
      expect(await syncService.getPendingCount(), 0);
      final rejected = await syncService.getRejectedItems();
      expect(rejected.length, 1);
      expect(rejected.first['statusCode'], 400);
    });

    testWidgets(
      '4. OverviewScreen displays amber offline banner and clears queue on Tap to Sync',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(600, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final syncService = SyncService();
        await syncService.enqueue(SyncItemType.baseline, {
          'name': 'Queued Field Student',
          'age': 10,
          'gender': 'Female',
        });
        expect(await syncService.getPendingCount(), 1);

        int uploadCalls = 0;
        client.dio.httpClientAdapter = _MockOfflineAdapter((options) async {
          if (options.path == ApiEndpoints.userOverview) {
            return _jsonResponse({
              'total_visits': 12 + uploadCalls,
              'total_students': 8 + uploadCalls,
              'today_entries': 2 + uploadCalls,
              'followup_count': 4,
              'pending_count': 1,
              'overdue_count': 0,
            }, 200);
          }
          if (options.path == ApiEndpoints.submitStudent) {
            uploadCalls++;
            return _jsonResponse({
              'status': 'success',
              'student_id': 'STU-2026-0888',
            }, 201);
          }
          return _jsonResponse({'error': 'Unexpected endpoint'}, 404);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: OverviewScreen(
              onStartScreening: () {},
              onViewStudents: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final offlineBanner = find.text(
          'Offline Queue: 1 screening(s) pending • Tap to Sync',
        );
        expect(offlineBanner, findsOneWidget);

        await tester.tap(offlineBanner);
        await tester.pumpAndSettle();

        expect(uploadCalls, 1);
        expect(await syncService.getPendingCount(), 0);
        expect(
          find.text('Sync complete: 1 uploaded, 0 pending'),
          findsOneWidget,
        );
        expect(
          find.text('Online Mode: Cloud database connected & live synced'),
          findsOneWidget,
        );
      },
    );

    test('4b. SyncService persists queue per item and keeps 403/404 retryable', () async {
      final syncService = SyncService();
      await syncService.enqueue(SyncItemType.baseline, {'name': 'Item 1'});
      await syncService.enqueue(SyncItemType.followup, {'student_id': 'STU-403'});
      await syncService.enqueue(SyncItemType.followup, {'student_id': 'STU-404'});

      int? queueLenBeforeItem2Finish;
      client.dio.httpClientAdapter = _MockOfflineAdapter((options) async {
        if (options.path == ApiEndpoints.submitStudent) {
          return _jsonResponse({'status': 'created', 'student_id': 'STU-1'}, 201);
        }
        final reqId = (options.data as Map?)?['student_id'];
        if (reqId == 'STU-403') {
          // Item 1 must already be removed from storage before later items finish.
          queueLenBeforeItem2Finish = await syncService.getPendingCount();
          return _jsonResponse({'detail': 'Forbidden'}, 403);
        }
        return _jsonResponse({'detail': 'Not found'}, 404);
      });

      final res = await syncService.syncAll();
      expect(queueLenBeforeItem2Finish, 2);
      expect(res['synced'], 1);
      expect(res['failed'], 2);
      expect(res['dropped'], 0);
      expect(await syncService.getPendingCount(), 2);
      expect(await syncService.getRejectedItems(), isEmpty);
    });

    test('5. Offline queues are strictly user-scoped without wiping or cross-syncing another clinician', () async {
      final syncService = SyncService();

      // Clinician A queues a screening offline.
      secureStore['myopia_username'] = 'dr_alice';
      await syncService.enqueue(SyncItemType.baseline, {'name': 'Alice Patient'});
      expect(await syncService.getPendingCount(), 1);

      // Clinician B logs in via AuthRepository on the same shared tablet.
      client.dio.httpClientAdapter = _MockOfflineAdapter((options) async {
        if (options.path == ApiEndpoints.login) {
          return _jsonResponse({
            'access': 'bob_access',
            'refresh': 'bob_refresh',
            'role': 'user',
            'user': {'id': 2, 'username': 'dr_bob', 'role': 'user'},
          }, 200);
        }
        return _jsonResponse({'status': 'created', 'student_id': 'STU-SYNC'}, 201);
      });

      final authRepo = AuthRepository(dio: client.dio);
      await authRepo.login(username: 'dr_bob', password: 'Password123!');

      // Clinician B sees 0 pending items and syncing does NOT upload Alice's PHI.
      expect(await syncService.getPendingCount(), 0);
      int uploadCalls = 0;
      final uploadedNames = <String>[];
      client.dio.httpClientAdapter = _MockOfflineAdapter((options) async {
        uploadCalls++;
        final data = options.data as Map?;
        if (data?['name'] != null) uploadedNames.add(data!['name'].toString());
        return _jsonResponse({'status': 'created', 'student_id': 'STU-SYNC'}, 201);
      });
      final bobSync = await syncService.syncAll();
      expect(bobSync['synced'], 0);
      expect(uploadCalls, 0);

      // Clinician B queues their own screening offline.
      await syncService.enqueue(SyncItemType.baseline, {'name': 'Bob Patient'});
      expect(await syncService.getPendingCount(), 1);

      // Clinician A signs back in -> Alice's queued record was NOT wiped and syncs only Alice's item.
      secureStore['myopia_username'] = 'dr_alice';
      expect(await syncService.getPendingCount(), 1);
      final aliceSync = await syncService.syncAll();
      expect(aliceSync['synced'], 1);
      expect(uploadedNames, ['Alice Patient']);
      expect(await syncService.getPendingCount(), 0);

      // Bob's record is still safely waiting in Bob's isolated queue.
      secureStore['myopia_username'] = 'dr_bob';
      expect(await syncService.getPendingCount(), 1);
      final bobQueue = await syncService.getQueue();
      expect(bobQueue.single.payload['name'], 'Bob Patient');
    });

    test('6. Unauthenticated state cannot enqueue or cross-sync, and username rename migrates queue', () async {
      final syncService = SyncService();

      // Logged-out state refuses to enqueue PHI and sees an empty queue.
      secureStore.remove('myopia_username');
      expect(await syncService.getQueue(), isEmpty);
      await expectLater(
        syncService.enqueue(SyncItemType.baseline, {'name': 'Orphan Child'}),
        throwsStateError,
      );

      // Clinician renames username -> queued items migrate cleanly to the new owner key.
      secureStore['myopia_username'] = 'dr_oldname';
      await syncService.enqueue(SyncItemType.baseline, {'name': 'Migrated Child'});
      expect(await syncService.getPendingCount(), 1);

      await syncService.migrateQueueOwner(
        fromOwner: 'dr_oldname',
        toOwner: 'dr_newname',
      );
      expect(await syncService.getPendingCount(owner: 'dr_oldname'), 0);
      expect(await syncService.getPendingCount(owner: 'dr_newname'), 1);
      final migrated = await syncService.getQueue(owner: 'dr_newname');
      expect(migrated.single.owner, 'dr_newname');
      expect(migrated.single.payload['name'], 'Migrated Child');
    });
  });
}
