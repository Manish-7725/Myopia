# Medical Device Bluetooth Integration Plan

This plan outlines the architecture for integrating Bluetooth Low Energy (BLE) ophthalmic diagnostic hardware (such as handheld autorefractors and digital lensmeters) with the Myopia Study platform.

## Architecture & Integration Approaches

### 1. Web Bluetooth API (Web Portal)
For the clinical web portal running in Chromium-based browsers (Chrome, Edge):
- **API:** Use the standard browser `navigator.bluetooth` Web API.
- **Pairing:** Initiate user-gesture pairing via `navigator.bluetooth.requestDevice()`.
- **Services & Characteristics:** Connect to standard Health Device / GATT services to stream refraction measurements directly into clinical entry forms.

### 2. Native Mobile & Hardware Bridge (Future Expansion)
For dedicated mobile or standalone examination workstations:
- Native platform BLE communication (CoreBluetooth on iOS, BluetoothGatt on Android).
- Data normalized to JSON matching the `OcularExamination` schema.
- Automatic population of spherical equivalent, cylinder, and axis fields in clinical visit records.

## Security & Data Privacy
- Hardware readings are verified and confirmed by the clinician before committing to the database.
- Bluetooth connections are encrypted at the transport layer.
