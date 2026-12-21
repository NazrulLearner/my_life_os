import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Pure app-lock logic: PIN rules, PIN hashing, lockout delays and the
/// auto-lock decision. No storage or UI here, so it is fully testable.
///
/// The PIN itself is never stored. Only a salted, iterated hash
/// (PBKDF2-HMAC-SHA256) is kept, in secure storage — never in the
/// database and never in a backup file.

/// How long the app may stay in the background before it locks again.
enum AutoLockTimeout {
  immediately(Duration.zero, 'Immediately'),
  oneMinute(Duration(minutes: 1), 'After 1 minute'),
  fiveMinutes(Duration(minutes: 5), 'After 5 minutes');

  const AutoLockTimeout(this.duration, this.label);

  final Duration duration;
  final String label;

  static AutoLockTimeout fromName(String? name) =>
      AutoLockTimeout.values.firstWhere(
        (t) => t.name == name,
        orElse: () => AutoLockTimeout.oneMinute,
      );
}

/// The owner's app-lock choices. Lock is OFF unless he turns it on.
class AppLockSettings {
  const AppLockSettings({
    this.enabled = false,
    this.biometricEnabled = false,
    this.timeout = AutoLockTimeout.oneMinute,
    this.hasPin = false,
  });

  final bool enabled;
  final bool biometricEnabled;
  final AutoLockTimeout timeout;

  /// True when a PIN hash exists in secure storage.
  final bool hasPin;

  /// The lock only ever engages with both the switch on and a PIN set.
  /// Anything else fails open, so a half-finished setup can never
  /// trap the owner outside his own data.
  bool get lockArmed => enabled && hasPin;

  AppLockSettings copyWith({
    bool? enabled,
    bool? biometricEnabled,
    AutoLockTimeout? timeout,
    bool? hasPin,
  }) {
    return AppLockSettings(
      enabled: enabled ?? this.enabled,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      timeout: timeout ?? this.timeout,
      hasPin: hasPin ?? this.hasPin,
    );
  }
}

/// PIN acceptance rules. Returns a friendly problem, or null if fine.
abstract final class PinRules {
  static const int minLength = 4;
  static const int maxLength = 6;

  static String? problem(String pin) {
    if (pin.length < minLength || pin.length > maxLength) {
      return 'Use $minLength to $maxLength digits.';
    }
    if (!RegExp(r'^\d+$').hasMatch(pin)) return 'Digits only, please.';
    if (RegExp(r'^(\d)\1+$').hasMatch(pin)) {
      return 'That PIN is too easy to guess. '
          'Please do not use the same digit again and again.';
    }
    if (_isStraightRun(pin)) {
      return 'That PIN is too easy to guess. '
          'Please do not use digits in a straight line like 1234.';
    }
    return null;
  }

  static bool _isStraightRun(String pin) {
    var up = true;
    var down = true;
    for (var i = 1; i < pin.length; i++) {
      final diff = pin.codeUnitAt(i) - pin.codeUnitAt(i - 1);
      if (diff != 1) up = false;
      if (diff != -1) down = false;
    }
    return up || down;
  }
}

/// Salted, iterated PIN hashing (PBKDF2-HMAC-SHA256, 32-byte output).
abstract final class PinHasher {
  static const int iterations = 60000;
  static const int _keyLength = 32;

  /// Hashes [pin] with [salt] (random bytes from the caller).
  /// Returns `iterations$saltBase64$hashBase64` for storage.
  static String hash(
    String pin,
    List<int> salt, {
    int iterationCount = iterations,
  }) {
    final derived = _pbkdf2(utf8.encode(pin), salt, iterationCount);
    return '$iterationCount\$${base64Encode(salt)}\$${base64Encode(derived)}';
  }

  /// Constant-time check of [pin] against a stored [encoded] hash.
  /// A damaged stored value simply does not match.
  static bool verify(String pin, String encoded) {
    try {
      final parts = encoded.split(r'$');
      if (parts.length != 3) return false;
      final count = int.parse(parts[0]);
      if (count <= 0 || count > 1000000) return false;
      final salt = base64Decode(parts[1]);
      final expected = base64Decode(parts[2]);
      final actual = _pbkdf2(utf8.encode(pin), salt, count);
      if (actual.length != expected.length) return false;
      var diff = 0;
      for (var i = 0; i < actual.length; i++) {
        diff |= actual[i] ^ expected[i];
      }
      return diff == 0;
    } catch (_) {
      return false;
    }
  }

  static List<int> _pbkdf2(
    List<int> password,
    List<int> salt,
    int iterationCount,
  ) {
    final hmac = Hmac(sha256, password);
    // One block is enough: the output length equals the hash length.
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final result = List<int>.of(u);
    for (var i = 1; i < iterationCount; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < _keyLength; j++) {
        result[j] ^= u[j];
      }
    }
    return result;
  }
}

/// Wrong-PIN slowdown. The first few mistakes are free (typing slips),
/// then each further mistake waits longer. The failure count and the
/// wait-until time are persisted, so force-closing the app does not
/// reset the wait.
abstract final class LockoutPolicy {
  static const int freeAttempts = 5;

  static Duration delayAfterFailures(int failures) {
    if (failures < freeAttempts) return Duration.zero;
    return switch (failures) {
      5 => const Duration(seconds: 30),
      6 => const Duration(minutes: 1),
      7 => const Duration(minutes: 2),
      8 => const Duration(minutes: 5),
      _ => const Duration(minutes: 10),
    };
  }

  /// How much of the wait is left at [now]; zero when PIN entry is open.
  static Duration remaining(DateTime? lockedUntil, DateTime now) {
    if (lockedUntil == null) return Duration.zero;
    final left = lockedUntil.difference(now);
    return left.isNegative ? Duration.zero : left;
  }
}

/// Should coming back to the app at [now] ask for the PIN, given it
/// went to the background at [backgroundedAt]?
bool shouldAutoLock({
  required AppLockSettings settings,
  required DateTime? backgroundedAt,
  required DateTime now,
}) {
  if (!settings.lockArmed) return false;
  if (backgroundedAt == null) return false;
  if (settings.timeout == AutoLockTimeout.immediately) return true;
  return now.difference(backgroundedAt) >= settings.timeout.duration;
}
