import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/app_lock.dart';

/// Tiny key/value contract so the repository is testable without a phone.
abstract interface class LockKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Real storage: Android Keystore-backed secure storage. This is NOT
/// the app database, so lock state and the PIN hash are never inside
/// a backup file, and restoring a backup never changes the lock.
class SecureLockStore implements LockKeyValueStore {
  SecureLockStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Everything the lock needs to remember between app runs.
class StoredLockState {
  const StoredLockState({
    required this.settings,
    required this.failures,
    required this.lockedUntil,
  });

  final AppLockSettings settings;
  final int failures;
  final DateTime? lockedUntil;
}

class AppLockRepository {
  AppLockRepository(this._store);

  final LockKeyValueStore _store;

  static const _kEnabled = 'app_lock_enabled';
  static const _kBiometric = 'app_lock_biometric';
  static const _kTimeout = 'app_lock_timeout';
  static const _kPinHash = 'app_lock_pin_hash';
  static const _kFailures = 'app_lock_failures';
  static const _kLockedUntil = 'app_lock_locked_until_ms';

  /// Reads the saved state. Any storage problem fails OPEN (lock off):
  /// a bug here must never trap the owner outside his own data.
  Future<StoredLockState> load() async {
    try {
      final hash = await _store.read(_kPinHash);
      final failures = int.tryParse(await _store.read(_kFailures) ?? '') ?? 0;
      final untilMs = int.tryParse(await _store.read(_kLockedUntil) ?? '');
      return StoredLockState(
        settings: AppLockSettings(
          enabled: await _store.read(_kEnabled) == '1',
          biometricEnabled: await _store.read(_kBiometric) == '1',
          timeout: AutoLockTimeout.fromName(await _store.read(_kTimeout)),
          hasPin: hash != null && hash.isNotEmpty,
        ),
        failures: failures < 0 ? 0 : failures,
        lockedUntil: untilMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(untilMs),
      );
    } catch (_) {
      return const StoredLockState(
        settings: AppLockSettings(),
        failures: 0,
        lockedUntil: null,
      );
    }
  }

  Future<void> saveSettings(AppLockSettings settings) async {
    await _store.write(_kEnabled, settings.enabled ? '1' : '0');
    await _store.write(_kBiometric, settings.biometricEnabled ? '1' : '0');
    await _store.write(_kTimeout, settings.timeout.name);
  }

  /// Stores a fresh salted hash of [pin]; the PIN itself is not kept.
  Future<void> setPin(String pin) async {
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    await _store.write(_kPinHash, PinHasher.hash(pin, salt));
    await saveFailures(0, null);
  }

  Future<bool> checkPin(String pin) async {
    final hash = await _store.read(_kPinHash);
    if (hash == null || hash.isEmpty) return false;
    return PinHasher.verify(pin, hash);
  }

  /// Turning the lock off removes the PIN hash too, so re-enabling
  /// always starts with choosing a PIN again.
  Future<void> clearPin() async {
    await _store.delete(_kPinHash);
    await saveFailures(0, null);
  }

  Future<void> saveFailures(int failures, DateTime? lockedUntil) async {
    await _store.write(_kFailures, '$failures');
    if (lockedUntil == null) {
      await _store.delete(_kLockedUntil);
    } else {
      await _store.write(
        _kLockedUntil,
        '${lockedUntil.millisecondsSinceEpoch}',
      );
    }
  }
}
