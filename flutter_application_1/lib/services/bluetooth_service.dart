import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' as fbp;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:permission_handler/permission_handler.dart';

enum DeviceSort { connected, signal, name }

enum BleConnectionStatus { disconnected, connecting, connected, disconnecting }

/// A UI-ready BLE device. A remote ID is a MAC address on Android and a stable
/// platform identifier on iOS, so it is the only key used to de-duplicate rows.
class BleDeviceRecord {
  const BleDeviceRecord({
    required this.device,
    required this.name,
    required this.rssi,
    required this.connectionState,
    required this.isFavorite,
    this.manufacturerData = const {},
  });

  final BluetoothDevice device;
  final String name;
  final int rssi;
  final BleConnectionStatus connectionState;
  final bool isFavorite;
  final Map<int, List<int>> manufacturerData;

  String get id => device.remoteId.str;
  bool get isConnected => connectionState == BleConnectionStatus.connected;
  bool get isBusy =>
      connectionState == BleConnectionStatus.connecting ||
      connectionState == BleConnectionStatus.disconnecting;

  BleDeviceRecord copyWith({
    BluetoothDevice? device,
    String? name,
    int? rssi,
    BleConnectionStatus? connectionState,
    bool? isFavorite,
    Map<int, List<int>>? manufacturerData,
  }) => BleDeviceRecord(
    device: device ?? this.device,
    name: name ?? this.name,
    rssi: rssi ?? this.rssi,
    connectionState: connectionState ?? this.connectionState,
    isFavorite: isFavorite ?? this.isFavorite,
    manufacturerData: manufacturerData ?? this.manufacturerData,
  );
}

class BluetoothService {
  BluetoothService._privateConstructor();
  static final BluetoothService instance =
      BluetoothService._privateConstructor();

  static const Duration defaultScanTimeout = Duration(seconds: 15);
  static const _lastDeviceKey = 'ble.lastDevice';
  static const _favoritesKey = 'ble.favorites';

  final ValueNotifier<bool> isScanning = ValueNotifier(false);
  final ValueNotifier<Duration> scanTimeout = ValueNotifier(defaultScanTimeout);
  final ValueNotifier<List<BleDeviceRecord>> devices = ValueNotifier([]);
  final ValueNotifier<List<BluetoothDevice>> connectedDevices = ValueNotifier(
    [],
  );
  final ValueNotifier<String?> statusMessage = ValueNotifier(null);
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  final Map<String, BleDeviceRecord> _records = {};
  final Map<String, StreamSubscription<BluetoothConnectionState>>
  _connectionSubscriptions = {};
  final Map<String, List<StreamSubscription<List<int>>>>
  _notificationSubscriptions = {};
  final Set<String> _favorites = {};
  StreamSubscription<List<ScanResult>>? _scanResultsSubscription;
  StreamSubscription<bool>? _isScanningSubscription;
  Timer? _scanTimer;
  bool _initialized = false;
  bool _disposed = false;
  DeviceSort _sort = DeviceSort.signal;

  DeviceSort get sort => _sort;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _favorites.addAll(await _readFavorites());
    _isScanningSubscription = FlutterBluePlus.isScanning.listen((value) {
      isScanning.value = value;
      if (!value) _scanTimer?.cancel();
    });
    _scanResultsSubscription = FlutterBluePlus.scanResults.listen(
      _mergeScanResults,
    );
    await _restoreConnectedDevices();
    unawaited(_reconnectLastDevice());
  }

  /// Called by the panel lifecycle. A finite timeout prevents background scans
  /// from running indefinitely when no peripheral is discovered.
  Future<String?> openPanel({Duration? timeout}) => startScan(timeout: timeout);

  Future<void> closePanel() => stopScan();

  Future<String?> refresh({Duration? timeout}) =>
      startScan(timeout: timeout, clearResults: true);

  Future<String?> toggleScan({Duration? timeout}) async {
    if (isScanning.value) {
      await stopScan();
      return null;
    }
    return startScan(timeout: timeout);
  }

  Future<String?> startScan({
    Duration? timeout,
    bool clearResults = false,
  }) async {
    if (_disposed) return 'Bluetooth service is unavailable.';
    final effectiveTimeout = timeout ?? scanTimeout.value;
    final permissionError = await requestPermissions();
    if (permissionError != null) return permissionError;

    final adapterState = await FlutterBluePlus.adapterState.first;
    if (adapterState != BluetoothAdapterState.on) {
      if (!kIsWeb && Platform.isAndroid) {
        try {
          await FlutterBluePlus.turnOn();
        } catch (_) {
          return 'Turn on Bluetooth to scan for devices.';
        }
      } else {
        return 'Turn on Bluetooth in device settings to scan.';
      }
    }

    if (clearResults) {
      _records.removeWhere(
        (_, record) => !record.isConnected && !record.isBusy,
      );
      _publish();
    }
    if (isScanning.value) await FlutterBluePlus.stopScan();
    try {
      await FlutterBluePlus.startScan(timeout: effectiveTimeout);
      _scanTimer?.cancel();
      _scanTimer = Timer(
        effectiveTimeout + const Duration(seconds: 1),
        stopScan,
      );
      return null;
    } catch (error) {
      return 'Unable to start BLE scan: $error';
    }
  }

  Future<void> stopScan() async {
    _scanTimer?.cancel();
    _scanTimer = null;
    if (isScanning.value) await FlutterBluePlus.stopScan();
  }

  Future<String?> requestPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    final androidVersion = int.tryParse(
      RegExp(
            r'Android\s+(\d+)',
          ).firstMatch(Platform.operatingSystemVersion)?.group(1) ??
          '',
    );
    // Android 12+ has dedicated nearby-device permissions. Android 11 and
    // below need location permission to discover BLE advertisements.
    final permissions = androidVersion != null && androidVersion <= 30
        ? [Permission.locationWhenInUse]
        : [Permission.bluetoothScan, Permission.bluetoothConnect];
    final statuses = await permissions.request();
    final denied = statuses.entries
        .where((entry) => !entry.value.isGranted)
        .toList();
    if (denied.isEmpty) return null;
    if (denied.any((entry) => entry.value.isPermanentlyDenied)) {
      return 'Bluetooth permission is blocked. Enable it in system settings and try again.';
    }
    return 'Bluetooth scanning and connection permissions are required.';
  }

  Future<String?> connectToDevice(
    BluetoothDevice device, {
    bool remember = true,
  }) async {
    final id = device.remoteId.str;
    final previous = _records[id];
    if (previous?.isConnected == true ||
        previous?.connectionState == BleConnectionStatus.connecting) {
      return null;
    }
    final permissionError = await requestPermissions();
    if (permissionError != null) return permissionError;
    await stopScan();
    _upsert(device, state: BleConnectionStatus.connecting);
    _listenToDeviceState(device);
    try {
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        mtu: 247,
      );
      if (remember) await _storage.write(key: _lastDeviceKey, value: id);
      await discoverServices(device);
      return null;
    } catch (error) {
      _upsert(device, state: BleConnectionStatus.disconnected);
      return 'Unable to connect to ${_displayName(device)}: $error';
    }
  }

  Future<String?> disconnectDevice(BluetoothDevice device) async {
    _upsert(device, state: BleConnectionStatus.disconnecting);
    try {
      await device.disconnect();
      return null;
    } catch (error) {
      _upsert(device, state: BleConnectionStatus.connected);
      return 'Unable to disconnect ${_displayName(device)}: $error';
    }
  }

  Future<List<fbp.BluetoothService>> discoverServices(
    BluetoothDevice device,
  ) async {
    try {
      return await device.discoverServices();
    } catch (error) {
      statusMessage.value =
          'Service discovery failed for ${_displayName(device)}: $error';
      rethrow;
    }
  }

  Future<List<int>> readCharacteristic(
    BluetoothCharacteristic characteristic,
  ) => characteristic.read();

  Future<void> writeCharacteristic(
    BluetoothCharacteristic characteristic,
    List<int> value, {
    bool withoutResponse = false,
  }) => characteristic.write(value, withoutResponse: withoutResponse);

  /// Enables notifications or indications and returns a stream subscription.
  /// The subscription is cancelled automatically when the device disconnects.
  Future<StreamSubscription<List<int>>> subscribeToCharacteristic(
    BluetoothCharacteristic characteristic,
    void Function(List<int> value) onValue,
  ) async {
    await characteristic.setNotifyValue(true);
    final subscription = characteristic.onValueReceived.listen(onValue);
    final id = characteristic.device.remoteId.str;
    _notificationSubscriptions.putIfAbsent(id, () => []).add(subscription);
    characteristic.device.cancelWhenDisconnected(subscription);
    return subscription;
  }

  Future<void> unsubscribeFromCharacteristic(
    BluetoothCharacteristic characteristic,
  ) async {
    await characteristic.setNotifyValue(false);
  }

  Future<void> toggleFavorite(BluetoothDevice device) async {
    final id = device.remoteId.str;
    if (!_favorites.add(id)) _favorites.remove(id);
    await _storage.write(
      key: _favoritesKey,
      value: jsonEncode(_favorites.toList()),
    );
    final record = _records[id];
    if (record != null) {
      _records[id] = record.copyWith(isFavorite: _favorites.contains(id));
    }
    _publish();
  }

  void setSort(DeviceSort value) {
    _sort = value;
    _publish();
  }

  void setScanTimeout(Duration value) {
    scanTimeout.value = value;
  }

  void _mergeScanResults(List<ScanResult> results) {
    for (final result in results) {
      _upsert(
        result.device,
        rssi: result.rssi,
        name: _scanName(result),
        manufacturerData: result.advertisementData.manufacturerData,
      );
    }
  }

  void _upsert(
    BluetoothDevice device, {
    int? rssi,
    String? name,
    BleConnectionStatus? state,
    Map<int, List<int>>? manufacturerData,
  }) {
    final id = device.remoteId.str;
    final current = _records[id];
    _records[id] =
        (current ??
                BleDeviceRecord(
                  device: device,
                  name: name ?? _displayName(device),
                  rssi: rssi ?? -127,
                  connectionState: state ?? BleConnectionStatus.disconnected,
                  isFavorite: _favorites.contains(id),
                  manufacturerData: manufacturerData ?? const {},
                ))
            .copyWith(
              device: device,
              name: name ?? current?.name,
              rssi: rssi,
              connectionState: state,
              isFavorite: _favorites.contains(id),
              manufacturerData: manufacturerData,
            );
    _publish();
  }

  void _listenToDeviceState(BluetoothDevice device) {
    final id = device.remoteId.str;
    if (_connectionSubscriptions.containsKey(id)) return;
    final subscription = device.connectionState.listen((state) async {
      if (state == BluetoothConnectionState.connected) {
        _upsert(device, state: BleConnectionStatus.connected);
        try {
          await discoverServices(device);
        } catch (_) {
          // The user can still use the connection or retry discovery later.
        }
      } else {
        _upsert(device, state: BleConnectionStatus.disconnected);
        await _cancelNotifications(id);
        statusMessage.value = '${_displayName(device)} disconnected.';
      }
    });
    _connectionSubscriptions[id] = subscription;
  }

  Future<void> _restoreConnectedDevices() async {
    for (final device in FlutterBluePlus.connectedDevices) {
      _upsert(device, state: BleConnectionStatus.connected);
      _listenToDeviceState(device);
    }
  }

  Future<void> _reconnectLastDevice() async {
    final id = await _storage.read(key: _lastDeviceKey);
    if (id == null || id.isEmpty) return;
    final permissionError = await requestPermissions();
    if (permissionError != null) return;
    final device = BluetoothDevice.fromId(id);
    _upsert(device, state: BleConnectionStatus.connecting);
    _listenToDeviceState(device);
    try {
      await device.connect(
        license: License.nonprofit,
        autoConnect: true,
        mtu: null,
      );
    } catch (_) {
      _upsert(device, state: BleConnectionStatus.disconnected);
    }
  }

  Future<Set<String>> _readFavorites() async {
    final saved = await _storage.read(key: _favoritesKey);
    if (saved == null) return {};
    try {
      return (jsonDecode(saved) as List).whereType<String>().toSet();
    } catch (_) {
      return {};
    }
  }

  String _scanName(ScanResult result) {
    final advertised = result.advertisementData.advName;
    return result.device.platformName.isNotEmpty
        ? result.device.platformName
        : advertised.isNotEmpty
        ? advertised
        : 'Unknown device';
  }

  String _displayName(BluetoothDevice device) =>
      device.platformName.isNotEmpty ? device.platformName : 'Unknown device';

  void _publish() {
    final list = _records.values.toList()
      ..sort((a, b) {
        switch (_sort) {
          case DeviceSort.connected:
            final aRank = a.isConnected
                ? 0
                : a.isBusy
                ? 1
                : 2;
            final bRank = b.isConnected
                ? 0
                : b.isBusy
                ? 1
                : 2;
            return aRank != bRank
                ? aRank.compareTo(bRank)
                : b.rssi.compareTo(a.rssi);
          case DeviceSort.signal:
            return b.rssi.compareTo(a.rssi);
          case DeviceSort.name:
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }
      });
    devices.value = List.unmodifiable(list);
    connectedDevices.value = list
        .where((record) => record.isConnected)
        .map((record) => record.device)
        .toList();
  }

  Future<void> _cancelNotifications(String id) async {
    final subscriptions = _notificationSubscriptions.remove(id) ?? [];
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await stopScan();
    await _scanResultsSubscription?.cancel();
    await _isScanningSubscription?.cancel();
    for (final subscription in _connectionSubscriptions.values) {
      await subscription.cancel();
    }
    for (final id in _notificationSubscriptions.keys.toList()) {
      await _cancelNotifications(id);
    }
    _connectionSubscriptions.clear();
    _initialized = false;
  }
}
