import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_iot/wifi_iot.dart';

class WiFiService {
  WiFiService._privateConstructor();
  static final WiFiService instance = WiFiService._privateConstructor();

  final ValueNotifier<bool> isConnected = ValueNotifier(false);
  final ValueNotifier<String?> currentIp = ValueNotifier(null);
  
  Timer? _statusTimer;

  Future<bool> _requestPermissions() async {
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) {
      return false; // web/desktop not well supported by wifi_iot
    }
    
    // Android requires location permissions for Wi-Fi scanning/connection
    if (defaultTargetPlatform == TargetPlatform.android) {
      final status = await Permission.locationWhenInUse.request();
      return status.isGranted;
    }
    
    return true;
  }

  /// Connect to a specific Wi-Fi network
  Future<bool> connect(String ssid, String password) async {
    final hasPermission = await _requestPermissions();
    if (!hasPermission) return false;

    try {
      final connected = await WiFiForIoTPlugin.connect(
        ssid,
        password: password,
        joinOnce: true, // For Android Q+, connects temporarily
        security: NetworkSecurity.WPA,
      );
      
      if (connected) {
        await _updateStatus();
      }
      return connected;
    } catch (e) {
      debugPrint('Error connecting to WiFi: $e');
      return false;
    }
  }

  /// Disconnects from the current programmatic network
  Future<bool> disconnect() async {
    try {
      final disconnected = await WiFiForIoTPlugin.disconnect();
      if (disconnected) {
        await _updateStatus();
      }
      return disconnected;
    } catch (e) {
      debugPrint('Error disconnecting: $e');
      return false;
    }
  }

  /// Checks if currently connected to any network via wifi_iot
  Future<bool> checkConnection() async {
    try {
      return await WiFiForIoTPlugin.isConnected();
    } catch (e) {
      return false;
    }
  }

  /// Gets the current IP address on the Wi-Fi network
  Future<String?> getIp() async {
    try {
      return await WiFiForIoTPlugin.getIP();
    } catch (e) {
      return null;
    }
  }

  /// Starts monitoring the Wi-Fi status periodically
  void startMonitoring({Duration interval = const Duration(seconds: 5)}) {
    _statusTimer?.cancel();
    _updateStatus(); // initial check
    _statusTimer = Timer.periodic(interval, (_) => _updateStatus());
  }
  
  /// Stops monitoring
  void stopMonitoring() {
    _statusTimer?.cancel();
    _statusTimer = null;
  }

  Future<void> _updateStatus() async {
    final connected = await checkConnection();
    isConnected.value = connected;
    
    if (connected) {
      currentIp.value = await getIp();
    } else {
      currentIp.value = null;
    }
  }
}
