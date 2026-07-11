import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class BluetoothService {
  // Singleton Pattern
  BluetoothService._privateConstructor();
  static final BluetoothService instance = BluetoothService._privateConstructor();

  // Reactive State (UI can listen to these without Provider/Riverpod)
  final ValueNotifier<bool> isScanning = ValueNotifier<bool>(false);
  final ValueNotifier<List<ScanResult>> discoveredDevices = ValueNotifier<List<ScanResult>>([]);
  final ValueNotifier<List<BluetoothDevice>> connectedDevices = ValueNotifier<List<BluetoothDevice>>([]);

  // Stream Subscriptions
  StreamSubscription<List<ScanResult>>? _scanResultsSubscription;
  StreamSubscription<bool>? _isScanningSubscription;
  final Map<String, StreamSubscription<BluetoothConnectionState>> _connectionSubscriptions = {};

  /// Initialize the service (Call this once, typically in initState of your main screen)
  void init() {
    // Listen to scanning state
    _isScanningSubscription = FlutterBluePlus.isScanning.listen((state) {
      isScanning.value = state;
    });

    // Listen to scan results
    _scanResultsSubscription = FlutterBluePlus.scanResults.listen((results) {
      discoveredDevices.value = results.toList();
    });

    // Restore already connected devices
    _initConnectedDevices();
  }

  /// Dispose when the app closes
  void dispose() {
    _scanResultsSubscription?.cancel();
    _isScanningSubscription?.cancel();
    for (var sub in _connectionSubscriptions.values) {
      sub.cancel();
    }
    _connectionSubscriptions.clear();
    
    isScanning.dispose();
    discoveredDevices.dispose();
    connectedDevices.dispose();
  }

  Future<void> _initConnectedDevices() async {
    final currentConnected = FlutterBluePlus.connectedDevices;
    connectedDevices.value = List.from(currentConnected);

    for (var device in currentConnected) {
      _listenToDeviceState(device);
    }
  }

  void _listenToDeviceState(BluetoothDevice device) {
    if (_connectionSubscriptions.containsKey(device.remoteId.str)) return;

    final subscription = device.connectionState.listen((state) {
      final currentList = List<BluetoothDevice>.from(connectedDevices.value);
      
      if (state == BluetoothConnectionState.disconnected) {
        currentList.removeWhere((d) => d.remoteId == device.remoteId);
        _connectionSubscriptions[device.remoteId.str]?.cancel();
        _connectionSubscriptions.remove(device.remoteId.str);
      } else if (state == BluetoothConnectionState.connected) {
        if (!currentList.any((d) => d.remoteId == device.remoteId)) {
          currentList.add(device);
        }
      }
      
      connectedDevices.value = currentList;
    });

    _connectionSubscriptions[device.remoteId.str] = subscription;
  }

  /// Request necessary permissions for Android
  Future<String?> requestPermissions() async {
    if (Platform.isAndroid) {
      Map<Permission, PermissionStatus> statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
      ].request();

      bool allGranted = statuses.values.every((status) => status.isGranted);
      if (!allGranted) {
        return 'Bluetooth and Location permissions are required.';
      }
    }
    return null; // Success
  }

  /// Toggles the Bluetooth scan
  /// Returns an error message if something went wrong, or null if successful.
  Future<String?> toggleScan() async {
    if (isScanning.value) {
      await FlutterBluePlus.stopScan();
      return null;
    }

    final permissionError = await requestPermissions();
    if (permissionError != null) return permissionError;

    if (await FlutterBluePlus.adapterState.first == BluetoothAdapterState.off) {
      if (Platform.isAndroid) {
        try {
          await FlutterBluePlus.turnOn();
        } catch (e) {
          return 'Failed to turn on Bluetooth: $e';
        }
      } else {
        return 'Please turn on Bluetooth in your device settings.';
      }
    }

    discoveredDevices.value = [];

    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
      return null;
    } catch (e) {
      return 'Scan failed: $e';
    }
  }

  Future<String?> connectToDevice(BluetoothDevice device) async {
    await FlutterBluePlus.stopScan();
    try {
      await device.connect(license: License.nonprofit, timeout: const Duration(seconds: 10));
      _listenToDeviceState(device);
      return null;
    } catch (e) {
      return 'Failed to connect: $e';
    }
  }

  Future<String?> disconnectDevice(BluetoothDevice device) async {
    try {
      await device.disconnect();
      return null;
    } catch (e) {
      return 'Failed to disconnect: $e';
    }
  }
}
