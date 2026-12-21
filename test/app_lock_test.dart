import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/app_lock/data/app_lock_repository.dart';
import 'package:my_life_os/features/app_lock/data/biometric_service.dart';
import 'package:my_life_os/features/app_lock/domain/app_lock.dart';
import 'package:my_life_os/features/app_lock/presentation/providers/app_lock_provider.dart';

class MemoryStore implements LockKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class BrokenStore implements LockKeyValueStore {
  @override
  Future<String?> read(String key) async => throw Exception('no storage');

  @override
  Future<void> write(String key, String value) async =>
      throw Exception('no storage');

  @override
  Future<void> delete(String key) async => throw Exception('no storage');
}

class FakeBiometrics implements BiometricService {
  FakeBiometrics({this.available = true, this.result = true});

  bool available;
  bool result;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async => result;
}

ProviderContainer containerWith(
  MemoryStore store, {
  FakeBiometrics? biometrics,
}) {
  final container = ProviderContainer(
    overrides: [
      appLockRepositoryProvider.overrideWithValue(AppLockRepository(store)),
      biometricServiceProvider.overrideWithValue(
        biometrics ?? FakeBiometrics(),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('PinRules', () {
    test('accepts normal 4-6 digit PINs', () {
      expect(PinRules.problem('2580'), isNull);
      expect(PinRules.problem('13579'), isNull);
      expect(PinRules.problem('902104'), isNull);
    });

    test('rejects weak and malformed PINs', () {
      expect(PinRules.problem('123'), isNotNull); // too short
      expect(PinRules.problem('1234567'), isNotNull); // too long
      expect(PinRules.problem('12a4'), isNotNull); // not digits
      expect(PinRules.problem('0000'), isNotNull); // same digit
      expect(PinRules.problem('111111'), isNotNull); // same digit
      expect(PinRules.problem('1234'), isNotNull); // straight up
      expect(PinRules.problem('4321'), isNotNull); // straight down
      expect(PinRules.problem('012345'), isNotNull); // straight up
    });
  });

  group('PinHasher', () {
    test('verifies the right PIN and rejects wrong ones', () {
      final encoded = PinHasher.hash(
        '2580',
        List.filled(16, 7),
        iterationCount: 1000,
      );
      expect(PinHasher.verify('2580', encoded), isTrue);
      expect(PinHasher.verify('2581', encoded), isFalse);
      expect(PinHasher.verify('', encoded), isFalse);
    });

    test('same PIN with different salts hashes differently', () {
      final a = PinHasher.hash(
        '2580',
        List.filled(16, 1),
        iterationCount: 1000,
      );
      final b = PinHasher.hash(
        '2580',
        List.filled(16, 2),
        iterationCount: 1000,
      );
      expect(a, isNot(b));
      expect(PinHasher.verify('2580', a), isTrue);
      expect(PinHasher.verify('2580', b), isTrue);
    });

    test('damaged stored values never verify', () {
      expect(PinHasher.verify('2580', ''), isFalse);
      expect(PinHasher.verify('2580', 'nonsense'), isFalse);
      expect(PinHasher.verify('2580', '0\$AA==\$AA=='), isFalse);
      expect(PinHasher.verify('2580', '99999999\$AA==\$AA=='), isFalse);
    });

    test('stored form never contains the PIN', () {
      final encoded = PinHasher.hash(
        '2580',
        List.filled(16, 3),
        iterationCount: 1000,
      );
      expect(encoded.contains('2580'), isFalse);
    });
  });

  group('LockoutPolicy', () {
    test('first mistakes are free, then the wait grows', () {
      expect(LockoutPolicy.delayAfterFailures(1), Duration.zero);
      expect(LockoutPolicy.delayAfterFailures(4), Duration.zero);
      expect(LockoutPolicy.delayAfterFailures(5), const Duration(seconds: 30));
      expect(LockoutPolicy.delayAfterFailures(6), const Duration(minutes: 1));
      expect(LockoutPolicy.delayAfterFailures(7), const Duration(minutes: 2));
      expect(LockoutPolicy.delayAfterFailures(8), const Duration(minutes: 5));
      expect(LockoutPolicy.delayAfterFailures(20), const Duration(minutes: 10));
    });

    test('remaining wait counts down to zero', () {
      final now = DateTime(2026, 12, 21, 6);
      expect(LockoutPolicy.remaining(null, now), Duration.zero);
      expect(
        LockoutPolicy.remaining(now.add(const Duration(seconds: 30)), now),
        const Duration(seconds: 30),
      );
      expect(
        LockoutPolicy.remaining(now.subtract(const Duration(seconds: 1)), now),
        Duration.zero,
      );
    });
  });

  group('shouldAutoLock', () {
    final start = DateTime(2026, 12, 21, 6);
    AppLockSettings settings(
      AutoLockTimeout timeout, {
      bool enabled = true,
      bool hasPin = true,
    }) => AppLockSettings(enabled: enabled, hasPin: hasPin, timeout: timeout);

    test('never locks when off or no PIN is set (fails open)', () {
      expect(
        shouldAutoLock(
          settings: settings(AutoLockTimeout.immediately, enabled: false),
          backgroundedAt: start,
          now: start.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
      expect(
        shouldAutoLock(
          settings: settings(AutoLockTimeout.immediately, hasPin: false),
          backgroundedAt: start,
          now: start.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
    });

    test('immediately locks on any return from background', () {
      expect(
        shouldAutoLock(
          settings: settings(AutoLockTimeout.immediately),
          backgroundedAt: start,
          now: start,
        ),
        isTrue,
      );
    });

    test('timed lock waits for the full timeout', () {
      expect(
        shouldAutoLock(
          settings: settings(AutoLockTimeout.oneMinute),
          backgroundedAt: start,
          now: start.add(const Duration(seconds: 59)),
        ),
        isFalse,
      );
      expect(
        shouldAutoLock(
          settings: settings(AutoLockTimeout.oneMinute),
          backgroundedAt: start,
          now: start.add(const Duration(minutes: 1)),
        ),
        isTrue,
      );
      expect(
        shouldAutoLock(
          settings: settings(AutoLockTimeout.fiveMinutes),
          backgroundedAt: start,
          now: start.add(const Duration(minutes: 4)),
        ),
        isFalse,
      );
      expect(
        shouldAutoLock(
          settings: settings(AutoLockTimeout.fiveMinutes),
          backgroundedAt: null,
          now: start.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
    });
  });

  group('AppLockRepository', () {
    test('fresh install: lock off, no PIN', () async {
      final stored = await AppLockRepository(MemoryStore()).load();
      expect(stored.settings.enabled, isFalse);
      expect(stored.settings.lockArmed, isFalse);
      expect(stored.failures, 0);
    });

    test('broken storage fails open', () async {
      final stored = await AppLockRepository(BrokenStore()).load();
      expect(stored.settings.lockArmed, isFalse);
    });

    test(
      'PIN is stored hashed, settings round-trip, clear removes PIN',
      () async {
        final store = MemoryStore();
        final repo = AppLockRepository(store);
        await repo.setPin('2580');
        expect(store.values.values.join().contains('2580'), isFalse);
        expect(await repo.checkPin('2580'), isTrue);
        expect(await repo.checkPin('2581'), isFalse);

        await repo.saveSettings(
          const AppLockSettings(
            enabled: true,
            biometricEnabled: true,
            timeout: AutoLockTimeout.fiveMinutes,
            hasPin: true,
          ),
        );
        final stored = await repo.load();
        expect(stored.settings.lockArmed, isTrue);
        expect(stored.settings.biometricEnabled, isTrue);
        expect(stored.settings.timeout, AutoLockTimeout.fiveMinutes);

        await repo.clearPin();
        expect((await repo.load()).settings.hasPin, isFalse);
        expect(await repo.checkPin('2580'), isFalse);
      },
    );
  });

  group('AppLockController', () {
    test('starts unlocked when lock was never enabled', () async {
      final container = containerWith(MemoryStore());
      final controller = container.read(appLockProvider.notifier);
      await controller.initialize();
      final state = container.read(appLockProvider);
      expect(state.ready, isTrue);
      expect(state.locked, isFalse);
    });

    test('enable, lock now, wrong PIN counts, right PIN unlocks', () async {
      final store = MemoryStore();
      final container = containerWith(store);
      final controller = container.read(appLockProvider.notifier);
      await controller.initialize();
      await controller.enableWithPin('2580', biometric: true);
      expect(container.read(appLockProvider).settings.lockArmed, isTrue);
      expect(container.read(appLockProvider).locked, isFalse);

      controller.lockNow();
      expect(container.read(appLockProvider).locked, isTrue);
      expect(await controller.unlockWithPin('0001'), isFalse);
      expect(container.read(appLockProvider).locked, isTrue);
      expect(container.read(appLockProvider).failures, 1);
      expect(await controller.unlockWithPin('2580'), isTrue);
      expect(container.read(appLockProvider).locked, isFalse);
      expect(container.read(appLockProvider).failures, 0);
    });

    test('cold start with lock on starts locked; failures persist', () async {
      final store = MemoryStore();
      final first = containerWith(store);
      final c1 = first.read(appLockProvider.notifier);
      await c1.initialize();
      await c1.enableWithPin('2580', biometric: false);
      c1.lockNow();
      for (var i = 0; i < 5; i++) {
        expect(await c1.unlockWithPin('0001'), isFalse);
      }
      // Fifth failure starts the wait, and PIN entry is refused.
      expect(
        first.read(appLockProvider).lockoutRemaining(DateTime.now()),
        greaterThan(Duration.zero),
      );
      expect(await c1.unlockWithPin('2580'), isFalse);

      // A fresh container (app restart) sees the same locked state.
      final second = containerWith(store);
      final c2 = second.read(appLockProvider.notifier);
      await c2.initialize();
      final state = second.read(appLockProvider);
      expect(state.locked, isTrue);
      expect(state.failures, 5);
      expect(
        state.lockoutRemaining(DateTime.now()),
        greaterThan(Duration.zero),
      );
    });

    test('fingerprint unlock works and failure keeps PIN pad', () async {
      final biometrics = FakeBiometrics(result: false);
      final container = containerWith(MemoryStore(), biometrics: biometrics);
      final controller = container.read(appLockProvider.notifier);
      await controller.initialize();
      await controller.enableWithPin('2580', biometric: true);
      controller.lockNow();
      expect(await controller.unlockWithBiometric(), isFalse);
      expect(container.read(appLockProvider).locked, isTrue);
      biometrics.result = true;
      expect(await controller.unlockWithBiometric(), isTrue);
      expect(container.read(appLockProvider).locked, isFalse);
    });

    test('change PIN needs current PIN; disable clears everything', () async {
      final store = MemoryStore();
      final container = containerWith(store);
      final controller = container.read(appLockProvider.notifier);
      await controller.initialize();
      await controller.enableWithPin('2580', biometric: false);

      expect(await controller.changePin('0001', '3690'), isFalse);
      expect(await controller.changePin('2580', '3690'), isTrue);
      controller.lockNow();
      expect(await controller.unlockWithPin('2580'), isFalse);
      expect(await controller.unlockWithPin('3690'), isTrue);

      expect(await controller.verifyPin('3690'), isTrue);
      await controller.disable();
      final state = container.read(appLockProvider);
      expect(state.settings.lockArmed, isFalse);
      expect(state.settings.hasPin, isFalse);
      expect(store.values.values.join().contains('3690'), isFalse);
    });

    test('background/resume respects the chosen timeout', () async {
      final container = containerWith(MemoryStore());
      final controller = container.read(appLockProvider.notifier);
      await controller.initialize();
      await controller.enableWithPin('2580', biometric: false);
      await controller.setTimeout(AutoLockTimeout.immediately);
      controller.onBackground();
      controller.onResume();
      expect(container.read(appLockProvider).locked, isTrue);
      expect(await controller.unlockWithPin('2580'), isTrue);

      await controller.setTimeout(AutoLockTimeout.fiveMinutes);
      controller.onBackground();
      controller.onResume();
      expect(container.read(appLockProvider).locked, isFalse);
    });
  });
}
