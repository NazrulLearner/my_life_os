import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/app_lock_repository.dart';
import '../../data/biometric_service.dart';
import '../../domain/app_lock.dart';

final appLockRepositoryProvider = Provider<AppLockRepository>(
  (ref) => AppLockRepository(SecureLockStore()),
);

final biometricServiceProvider = Provider<BiometricService>(
  (ref) => LocalAuthBiometricService(),
);

/// Whether this phone can offer fingerprint unlock at all.
final biometricAvailableProvider = FutureProvider<bool>(
  (ref) => ref.watch(biometricServiceProvider).isAvailable(),
);

class AppLockState {
  const AppLockState({
    this.settings = const AppLockSettings(),
    this.ready = false,
    this.locked = false,
    this.failures = 0,
    this.lockedUntil,
  });

  final AppLockSettings settings;

  /// False only while the saved state is being read at app start.
  /// The UI shows a neutral cover then — never the data, and never
  /// for long: loading times out and fails open.
  final bool ready;

  /// True while the PIN pad covers the app.
  final bool locked;

  final int failures;
  final DateTime? lockedUntil;

  Duration lockoutRemaining(DateTime now) =>
      LockoutPolicy.remaining(lockedUntil, now);

  AppLockState copyWith({
    AppLockSettings? settings,
    bool? ready,
    bool? locked,
    int? failures,
    DateTime? lockedUntil,
    bool clearLockedUntil = false,
  }) {
    return AppLockState(
      settings: settings ?? this.settings,
      ready: ready ?? this.ready,
      locked: locked ?? this.locked,
      failures: failures ?? this.failures,
      lockedUntil: clearLockedUntil ? null : (lockedUntil ?? this.lockedUntil),
    );
  }
}

class AppLockController extends Notifier<AppLockState> {
  DateTime? _backgroundedAt;

  AppLockRepository get _repo => ref.read(appLockRepositoryProvider);
  BiometricService get _biometrics => ref.read(biometricServiceProvider);

  @override
  AppLockState build() => const AppLockState();

  /// Reads the saved lock state once at app start. If the lock is on,
  /// the app starts locked; any problem fails open (unlocked).
  Future<void> initialize() async {
    if (state.ready) return;
    try {
      final stored = await _repo.load().timeout(
        const Duration(seconds: 3),
        onTimeout: () => const StoredLockState(
          settings: AppLockSettings(),
          failures: 0,
          lockedUntil: null,
        ),
      );
      state = AppLockState(
        settings: stored.settings,
        ready: true,
        locked: stored.settings.lockArmed,
        failures: stored.failures,
        lockedUntil: stored.lockedUntil,
      );
    } catch (_) {
      state = const AppLockState(ready: true);
    }
  }

  /// The app went to the background; remember when, for auto-lock.
  void onBackground() {
    _backgroundedAt ??= DateTime.now();
  }

  /// The app came back: lock if it was away long enough.
  void onResume() {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (state.locked) return;
    if (shouldAutoLock(
      settings: state.settings,
      backgroundedAt: backgroundedAt,
      now: DateTime.now(),
    )) {
      state = state.copyWith(locked: true);
    }
  }

  void lockNow() {
    if (state.settings.lockArmed) {
      state = state.copyWith(locked: true);
    }
  }

  /// Tries the PIN. Returns true when the app is now unlocked.
  /// Wrong tries count up and, after a few, enforce a wait that
  /// survives force-closing the app.
  Future<bool> unlockWithPin(String pin) async {
    if (!state.locked) return true;
    if (state.lockoutRemaining(DateTime.now()) > Duration.zero) {
      return false;
    }
    if (await _repo.checkPin(pin)) {
      await _repo.saveFailures(0, null);
      state = state.copyWith(
        locked: false,
        failures: 0,
        clearLockedUntil: true,
      );
      return true;
    }
    final failures = state.failures + 1;
    final delay = LockoutPolicy.delayAfterFailures(failures);
    final until = delay == Duration.zero ? null : DateTime.now().add(delay);
    await _repo.saveFailures(failures, until);
    state = state.copyWith(
      failures: failures,
      lockedUntil: until,
      clearLockedUntil: until == null,
    );
    return false;
  }

  /// Tries fingerprint/face. Any failure leaves the PIN pad in place.
  Future<bool> unlockWithBiometric() async {
    if (!state.locked) return true;
    if (!state.settings.biometricEnabled) return false;
    final ok = await _biometrics.authenticate('Unlock My Life OS');
    if (!ok) return false;
    await _repo.saveFailures(0, null);
    state = state.copyWith(locked: false, failures: 0, clearLockedUntil: true);
    return true;
  }

  /// Turns the lock on with a newly chosen PIN. The caller has already
  /// shown the backup warning and confirmed the PIN twice.
  Future<void> enableWithPin(String pin, {required bool biometric}) async {
    await _repo.setPin(pin);
    final settings = state.settings.copyWith(
      enabled: true,
      hasPin: true,
      biometricEnabled: biometric,
    );
    await _repo.saveSettings(settings);
    state = state.copyWith(
      settings: settings,
      failures: 0,
      clearLockedUntil: true,
    );
  }

  /// Changes the PIN after the current one has been verified.
  Future<bool> changePin(String currentPin, String newPin) async {
    if (!await _repo.checkPin(currentPin)) return false;
    await _repo.setPin(newPin);
    state = state.copyWith(failures: 0, clearLockedUntil: true);
    return true;
  }

  /// Verifies the current PIN (for turning the lock off).
  Future<bool> verifyPin(String pin) => _repo.checkPin(pin);

  /// Turns the lock fully off and removes the PIN hash.
  Future<void> disable() async {
    final settings = state.settings.copyWith(
      enabled: false,
      biometricEnabled: false,
      hasPin: false,
    );
    await _repo.saveSettings(settings);
    await _repo.clearPin();
    state = state.copyWith(
      settings: settings,
      locked: false,
      failures: 0,
      clearLockedUntil: true,
    );
  }

  Future<void> setBiometric(bool enabled) async {
    final settings = state.settings.copyWith(biometricEnabled: enabled);
    await _repo.saveSettings(settings);
    state = state.copyWith(settings: settings);
  }

  Future<void> setTimeout(AutoLockTimeout timeout) async {
    final settings = state.settings.copyWith(timeout: timeout);
    await _repo.saveSettings(settings);
    state = state.copyWith(settings: settings);
  }
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(
  AppLockController.new,
);
