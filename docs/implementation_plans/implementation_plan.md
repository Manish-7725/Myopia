# Native Bluetooth Implementation Plan

Since you requested **full logic**, I will implement actual native Bluetooth scanning and connecting. 

To do this, we must use native platform APIs. We will use the highly recommended `flutter_blue_plus` package for Bluetooth Low Energy (BLE) operations, and `permission_handler` to request the necessary runtime permissions.

## User Review Required

> [!IMPORTANT]
> Adding native Bluetooth requires modifying your Android and iOS project files to request hardware permissions. Please review the changes below. Click **Proceed** if you approve.

---

## Proposed Changes

### 1. Dependencies (`pubspec.yaml`)
I will add the following packages:
- `flutter_blue_plus` (For scanning and connecting to BLE devices).
- `permission_handler` (For requesting Location and Bluetooth permissions at runtime).

### 2. Native Permissions
#### [MODIFY] Android (`android/app/src/main/AndroidManifest.xml`)
I will add the required Android Bluetooth permissions:
- `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, `BLUETOOTH_ADVERTISE` (For Android 12+)
- `ACCESS_FINE_LOCATION` (Required for BLE scanning on older Android versions).

#### [MODIFY] iOS (`ios/Runner/Info.plist`)
I will add the required iOS keys:
- `NSBluetoothAlwaysUsageDescription`
- `NSBluetoothPeripheralUsageDescription`
- `NSLocationWhenInUseUsageDescription`

### 3. Application Logic (`lib/home.dart`)
I will replace the mock data we just built in `home.dart` with actual `flutter_blue_plus` streams:
- **Initialization:** Request runtime permissions when the user taps "Scan".
- **Scanning:** Start a scan using `FlutterBluePlus.startScan()`.
- **State Management:** Listen to `FlutterBluePlus.scanResults` to populate the "Discovered Devices" list dynamically with real nearby devices.
- **Connection:** Implement the logic to connect to a selected `BluetoothDevice` and listen to its connection state to move it to the "Active Connection" section.

---

## Open Questions
- Do you want to filter the scan results by a specific Bluetooth Service UUID, or should I just show all nearby BLE devices for now? (Showing all is good for testing).
