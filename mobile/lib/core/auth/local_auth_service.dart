import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

class LocalAuthOutcome {
  final bool authenticated;
  final String? errorMessage;

  const LocalAuthOutcome({
    required this.authenticated,
    this.errorMessage,
  });
}

class LocalAuthService {
  final LocalAuthentication _localAuth;
  final Future<bool> Function()? supportOverride;
  final Future<bool> Function(String reason)? authenticateOverride;

  LocalAuthService({
    LocalAuthentication? localAuth,
    this.supportOverride,
    this.authenticateOverride,
  }) : _localAuth = localAuth ?? LocalAuthentication();

  Future<bool> isDeviceSupported() async {
    try {
      if (supportOverride != null) {
        return await supportOverride!();
      }
      final supported = await _localAuth.isDeviceSupported();
      if (!supported) return false;
      final canCheckBiometrics = await _localAuth.canCheckBiometrics;
      if (!canCheckBiometrics) return false;
      final enrolled = await _localAuth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<LocalAuthOutcome> authenticateSession({
    String reason = 'Verify your identity to unlock your clinical session',
  }) async {
    try {
      final didAuthenticate = authenticateOverride != null
          ? await authenticateOverride!(reason)
          : await _localAuth.authenticate(
              localizedReason: reason,
              biometricOnly: true,
              persistAcrossBackgrounding: true,
            );
      return LocalAuthOutcome(
        authenticated: didAuthenticate,
        errorMessage: didAuthenticate ? null : 'Authentication was cancelled.',
      );
    } on LocalAuthException catch (e) {
      return LocalAuthOutcome(
        authenticated: false,
        errorMessage: e.description ?? 'Biometric authentication failed.',
      );
    } on MissingPluginException {
      return const LocalAuthOutcome(
        authenticated: false,
        errorMessage: 'Biometric authentication is unavailable on this device.',
      );
    } on PlatformException catch (e) {
      return LocalAuthOutcome(
        authenticated: false,
        errorMessage: e.message ?? 'Biometric authentication failed.',
      );
    } catch (_) {
      return const LocalAuthOutcome(
        authenticated: false,
        errorMessage: 'Biometric authentication failed.',
      );
    }
  }
}
