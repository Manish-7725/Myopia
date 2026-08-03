import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../screens/qr_scanner_screen.dart';

class QRService {
  /// Navigates to the QRScannerScreen and waits for a string result.
  static Future<String?> openScanner(BuildContext context) async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Camera permission is required to scan QR codes.')),
        );
      }
      return null;
    }

    if (!context.mounted) return null;
    
    // Navigate and wait for result
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const QRScannerScreen()),
    );
    
    return result;
  }

  static Map<String, dynamic>? validateAndParse(String rawData) {
    // 1. Try strict JSON
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {}

    // 2. Try Standard WiFi QR code format (WIFI:S:NetworkName;T:WPA;P:Password;;)
    if (rawData.toUpperCase().startsWith('WIFI:')) {
      final ssidMatch = RegExp(r'S:(.*?);').firstMatch(rawData);
      final passMatch = RegExp(r'P:(.*?);').firstMatch(rawData);
      if (ssidMatch != null) {
        return {
          'ssid': ssidMatch.group(1),
          'password': passMatch?.group(1) ?? '',
        };
      }
    }

    // 3. Fallback: Aggressive text extraction for malformed JSON
    try {
      if (rawData.toLowerCase().contains('ssid')) {
         String ssid = '';
         String password = '';
         
         // Strip brackets and quotes, then split by comma or newline
         final cleanData = rawData.replaceAll(RegExp(r'[{}"\047]'), '');
         final parts = cleanData.split(RegExp(r'[,;\n]'));
         
         for (var part in parts) {
            // split by colon or equals sign
            final kv = part.split(RegExp(r'[:=]'));
            if (kv.length >= 2) {
               final key = kv[0].trim().toLowerCase();
               final val = kv.sublist(1).join(':').trim();
               if (key == 'ssid') ssid = val;
               if (key == 'password' || key == 'pass') password = val;
            }
         }
         
         if (ssid.isNotEmpty) {
            return {'ssid': ssid, 'password': password};
         }
      }
    } catch (_) {}

    return null;
  }
}
