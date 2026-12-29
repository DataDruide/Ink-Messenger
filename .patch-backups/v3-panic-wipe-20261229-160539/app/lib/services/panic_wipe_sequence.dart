typedef PanicWipeOperation = Future<void> Function();

Future<void> runPanicWipeSequence({
  required PanicWipeOperation invalidateSessions,
  required PanicWipeOperation cryptoShred,
  required PanicWipeOperation removeVaultFile,
  required PanicWipeOperation deleteIdentitySeed,
  required PanicWipeOperation deleteScreenSaverVerifier,
  required PanicWipeOperation deleteBackendSecureStorage,
  required PanicWipeOperation deleteProfileAlias,
  PanicWipeOperation? activatePanicGuard,
  PanicWipeOperation? wipeV3Data,
}) async {
  Object? firstError;

  Future<bool> attempt(PanicWipeOperation operation) async {
    try {
      await operation();
      return true;
    } catch (error) {
      firstError ??= error;
      return false;
    }
  }

  // Ohne bestätigten persistenten nativen Schutz beginnt keine Löschung.
  if (activatePanicGuard != null) {
    final guardActive = await attempt(activatePanicGuard);
    if (!guardActive) {
      throw StateError(
        'Panic-Wipe abgebrochen: Der native Panic-Schutz konnte '
        'nicht dauerhaft aktiviert werden. $firstError',
      );
    }
  }

  final sessionsInvalidated = await attempt(invalidateSessions);

  if (sessionsInvalidated) {
    // Der Crypto-Shred muss erfolgreich sein, bevor V3-Daten
    // oder die Vault-Datei entfernt werden.
    final shredSucceeded = await attempt(cryptoShred);

    if (shredSucceeded) {
      if (wipeV3Data != null) {
        await attempt(wipeV3Data);
      }

      await attempt(removeVaultFile);
    }
  }

  await attempt(deleteIdentitySeed);
  await attempt(deleteScreenSaverVerifier);
  await attempt(deleteBackendSecureStorage);
  await attempt(deleteProfileAlias);

  if (firstError != null) {
    throw StateError('Panic-Wipe unvollständig: $firstError');
  }
}
