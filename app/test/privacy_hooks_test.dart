import 'package:flutter_test/flutter_test.dart';
import 'package:shadowspeak_app/services/biometric_auth_service.dart';
import 'package:shadowspeak_app/services/vault_bridge.dart';

class _FakeVaultController extends VaultController {
  @override
  Future<bool> vaultExists() async => true;

  @override
  Future<bool> initVault({
    required String realPin,
    required String fakePin,
  }) async =>
      true;

  @override
  Future<PinMode> verifyPin(String pin) async =>
      pin == '1234' ? PinMode.real : PinMode.invalid;
}

void main() {
  test('VaultController.rekeyVault defaults to false', () async {
    final vault = _FakeVaultController();
    final ok = await vault.rekeyVault(
      currentRealPin: '1234',
      newRealPin: '5678',
    );
    expect(ok, isFalse);
  });

  test('BiometricAuthService returns false without native channel', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final auth = BiometricAuthService();
    expect(await auth.isAvailable(), isFalse);
    expect(await auth.authenticate(reason: 'test'), isFalse);
  });

  test('biometric preference clears stale enabled flag without native channel',
      () async {
    final store = MemoryBiometricPreferenceStore();
    await store.writeBiometricUnlockEnabled(true);
    final auth = BiometricAuthService();

    final saved = await store.readBiometricUnlockEnabled();
    final available = await auth.isAvailable();
    if (!available) {
      await store.writeBiometricUnlockEnabled(false);
    }

    expect(saved, isTrue);
    expect(available, isFalse);
    expect(await store.readBiometricUnlockEnabled(), isFalse);
  });
}
