import 'package:local_auth/local_auth.dart';

/// Fingerprint/face unlock, behind an interface so the rest of the
/// app (and the tests) never depend on the plugin directly.
abstract interface class BiometricService {
  /// True only when the phone has biometric hardware AND the owner
  /// has a fingerprint/face enrolled. Any problem means false —
  /// PIN unlock always remains available.
  Future<bool> isAvailable();

  /// Shows the system fingerprint prompt. True only on success;
  /// cancel, failure and errors all return false (use the PIN then).
  Future<bool> authenticate(String reason);
}

class LocalAuthBiometricService implements BiometricService {
  LocalAuthBiometricService([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> isAvailable() async {
    try {
      if (!await _auth.canCheckBiometrics) return false;
      final enrolled = await _auth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // Fingerprint/face only: the fallback is the app PIN pad,
        // not the phone's own PIN.
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}
